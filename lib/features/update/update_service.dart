import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:pub_semver/pub_semver.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _repository = 'un4gt/ice-code-mobile';
const _timeout = Duration(seconds: 20);
final _latest = Uri.https(
  'api.github.com',
  '/repos/$_repository/releases/latest',
);
final _releases = Uri.https('api.github.com', '/repos/$_repository/releases', {
  'per_page': '20',
});
final _releaseTag = RegExp(
  r'^v(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})(-nightly(?:\.[1-9]\d{0,8})?)?$',
);
final _sha256 = RegExp(r'^[0-9a-f]{64}$');

enum UpdateFailure {
  network,
  rateLimit,
  invalidRelease,
  checksum,
  storage,
  missingFile,
  permission,
  signature,
  oldBuild,
  invalidApk,
  system,
}

enum UpdatePhase { idle, checking, downloading, verifying, installing }

class AndroidRelease {
  AndroidRelease._(
    this.version,
    this.notes,
    this.fileName,
    this.size,
    this.digest,
  );

  final Version version;
  final String notes;
  final String fileName;
  final int size;
  final String? digest;

  bool get hasApk => size > 0;

  // Never follow a URL supplied by release notes, an asset or local preferences.
  Uri assetUri(String name) => Uri.https(
    'github.com',
    '/$_repository/releases/download/v$version/$name',
  );

  static Version? _version(
    Map<String, dynamic> data, {
    required bool includeNightly,
  }) {
    final tag = data['tag_name'];
    if (data['draft'] == true || tag is! String || !_releaseTag.hasMatch(tag)) {
      return null;
    }
    final version = Version.parse(tag.substring(1));
    if (version.isPreRelease != (data['prerelease'] == true)) return null;
    if (version.isPreRelease && !includeNightly) return null;
    return version;
  }

  // GitHub's /latest excludes prereleases. Its release list is ordered by
  // publication, so compare versions and prefer an APK for the installed ABI.
  static AndroidRelease? select(List<dynamic> entries, String? abi) {
    AndroidRelease? best;
    AndroidRelease? missingApk;
    for (final entry in entries) {
      if (entry is! Map<String, dynamic>) throw UpdateFailure.invalidRelease;
      final version = _version(entry, includeNightly: true);
      if (version == null || (best != null && version <= best.version)) {
        continue;
      }
      final candidate = _fromVersion(entry, abi, version);
      if (candidate.hasApk) {
        best = candidate;
      } else if (missingApk == null || version > missingApk.version) {
        missingApk = candidate;
      }
    }
    return best ?? missingApk;
  }

  static AndroidRelease parse(
    Map<String, dynamic> data,
    String? abi, {
    bool includeNightly = false,
  }) {
    final version = _version(data, includeNightly: includeNightly);
    if (version == null) throw UpdateFailure.invalidRelease;
    return _fromVersion(data, abi, version);
  }

  static AndroidRelease _fromVersion(
    Map<String, dynamic> data,
    String? abi,
    Version version,
  ) {
    final assets = data['assets'];
    if (assets is! List) {
      throw UpdateFailure.invalidRelease;
    }
    final name = 'ICE-Code-Mobile-v$version-$abi.apk';
    final notes = (data['body'] as String? ?? '').trim();
    final asset = assets
        .whereType<Map>()
        .where((a) => a['name'] == name)
        .singleOrNull;
    if (asset == null ||
        !const {'arm64-v8a', 'armeabi-v7a', 'x86_64'}.contains(abi)) {
      return AndroidRelease._(version, notes, name, 0, null);
    }
    final size = asset['size'];
    final digest = asset['digest'];
    if (size is! int || size <= 0 || size > 256 * 1024 * 1024) {
      throw UpdateFailure.invalidRelease;
    }
    if (digest != null &&
        (digest is! String ||
            !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest))) {
      throw UpdateFailure.invalidRelease;
    }
    return AndroidRelease._(
      version,
      notes,
      name,
      size,
      (digest as String?)?.substring(7),
    );
  }
}

Future<String> _hashFile(String filePath) async {
  final digest = await sha256.bind(File(filePath).openRead()).first;
  return digest.toString();
}

class UpdateService extends ChangeNotifier {
  UpdateService({http.Client Function()? createClient})
    : _createClient = createClient ?? http.Client.new;

  static final shared = UpdateService();
  static bool get supported => !kIsWeb && Platform.isAndroid;
  static const _channel = MethodChannel('dev.icecode.mobile/updates');
  static const _nightlyKey = 'ice.update.includeNightly';
  bool _includeNightly = false;
  bool get includeNightly => _includeNightly;
  String get _cacheKey =>
      _includeNightly ? 'ice.update.nightly.latest' : 'ice.update.latest';
  String get _lastCheckKey =>
      _includeNightly ? 'ice.update.nightly.checkedAt' : 'ice.update.checkedAt';
  final http.Client Function() _createClient;
  late SharedPreferences _prefs;
  late Directory _directory;
  String? _etag;
  http.Client? _downloadClient;

  Version? installed;
  String? abi;
  AndroidRelease? latest;
  DateTime? lastChecked;
  UpdateFailure? failure;
  UpdatePhase phase = UpdatePhase.idle;
  int received = 0;
  bool downloaded = false;

  bool get busy => phase != UpdatePhase.idle;
  bool get available =>
      installed != null && latest != null && latest!.version > installed!;
  File get _apk => File(path.join(_directory.path, latest!.fileName));

  Future<void> _initialize() async {
    if (installed != null) return;
    final info = await _channel.invokeMapMethod<String, String?>('appInfo');
    _prefs = await SharedPreferences.getInstance();
    _directory = Directory(info!['directory']!);
    abi = info['abi'];
    installed = Version.parse(info['version']!.split('+').first);
    _includeNightly =
        _prefs.getBool(_nightlyKey) ??
        (installed!.preRelease.firstOrNull == 'nightly');
    _restoreChannel();
  }

  void _restoreChannel() {
    // ETags and automatic check intervals belong to a specific GitHub feed.
    latest = null;
    _etag = null;
    lastChecked = null;
    downloaded = false;
    final timestamp = _prefs.getInt(_lastCheckKey);
    if (timestamp != null) {
      lastChecked = DateTime.fromMillisecondsSinceEpoch(timestamp);
    }
    final cache = _prefs.getString(_cacheKey);
    if (cache == null) return;
    try {
      final data = jsonDecode(cache) as Map<String, dynamic>;
      if (data['abi'] != abi) return;
      latest = AndroidRelease.parse(data, abi, includeNightly: _includeNightly);
      _etag = data['etag'] as String?;
    } catch (_) {
      // A stale cache must not prevent a fresh check.
      latest = null;
      _etag = null;
    }
  }

  Future<void> _cacheRelease(AndroidRelease release) async {
    await _prefs.setString(
      _cacheKey,
      jsonEncode({
        'abi': abi,
        'etag': _etag,
        'tag_name': 'v${release.version}',
        'prerelease': release.version.isPreRelease,
        'body': release.notes,
        'assets': [
          if (release.hasApk)
            {
              'name': release.fileName,
              'size': release.size,
              if (release.digest != null) 'digest': 'sha256:${release.digest}',
            },
        ],
      }),
    );
  }

  Future<bool> check({
    bool automatic = false,
    bool enabled = true,
    bool? includeNightly,
  }) async {
    if (busy) return false;
    phase = UpdatePhase.checking;
    failure = null;
    notifyListeners();
    http.Client? client;
    try {
      await _initialize();
      if (includeNightly != null && _includeNightly != includeNightly) {
        await _prefs.setBool(_nightlyKey, includeNightly);
        _includeNightly = includeNightly;
        _restoreChannel();
      }
      notifyListeners();
      final elapsed = lastChecked == null
          ? null
          : DateTime.now().difference(lastChecked!);
      if (automatic &&
          (!enabled ||
              (elapsed != null &&
                  !elapsed.isNegative &&
                  elapsed < const Duration(hours: 12)))) {
        return false;
      }
      client = _createClient();
      final response = await _request(
        client,
        _includeNightly ? _releases : _latest,
        etag: _etag,
      );
      switch (response.statusCode) {
        case HttpStatus.ok:
          final body = await _readText(response, 512 * 1024);
          final data = jsonDecode(body);
          final release = _includeNightly
              ? AndroidRelease.select(data as List<dynamic>, abi)
              : AndroidRelease.parse(data as Map<String, dynamic>, abi);
          latest = release;
          if (release == null) {
            _etag = null;
            await _prefs.remove(_cacheKey);
          } else {
            _etag = response.headers['etag'];
            await _cacheRelease(release);
          }
        case HttpStatus.notModified:
          if (latest == null) throw UpdateFailure.invalidRelease;
        case HttpStatus.notFound:
          // A public repository with no stable releases returns 404.
          latest = null;
          _etag = null;
          await _prefs.remove(_cacheKey);
        case HttpStatus.forbidden || 429:
          throw UpdateFailure.rateLimit;
        default:
          throw UpdateFailure.network;
      }
      lastChecked = DateTime.now();
      await _prefs.setInt(_lastCheckKey, lastChecked!.millisecondsSinceEpoch);
      return available;
    } catch (error) {
      failure = _classify(error);
      return false;
    } finally {
      client?.close();
      downloaded = false;
      if (installed != null) {
        try {
          await _cleanCache();
          downloaded = available && latest!.hasApk && await _apk.exists();
        } on FileSystemException {
          // Android can evict cache files at any time.
        }
      }
      phase = UpdatePhase.idle;
      notifyListeners();
    }
  }

  Future<void> _cleanCache() async {
    if (!await _directory.exists()) return;
    final keep = available && latest!.hasApk ? latest!.fileName : null;
    await for (final file in _directory.list(followLinks: false)) {
      final name = path.basename(file.path);
      if (file is File &&
          name.startsWith('ICE-Code-Mobile-v') &&
          name != keep) {
        await file.delete();
      }
    }
  }

  Future<http.StreamedResponse> _request(
    http.Client client,
    Uri uri, {
    String? etag,
  }) {
    final request = http.Request('GET', uri);
    request.headers['User-Agent'] = 'ICE-Code-Mobile-Android';
    if (uri == _latest || uri == _releases) {
      request.headers['Accept'] = 'application/vnd.github+json';
      if (etag != null) request.headers['If-None-Match'] = etag;
    }
    return client.send(request).timeout(_timeout);
  }

  Future<String> _readText(http.StreamedResponse response, int limit) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(_timeout)) {
      if (bytes.length + chunk.length > limit) {
        throw UpdateFailure.invalidRelease;
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }

  Future<String> _expectedHash(
    http.Client client,
    AndroidRelease release,
  ) async {
    if (release.digest != null) return release.digest!;
    final response = await _request(client, release.assetUri('SHA256SUMS.txt'));
    if (response.statusCode != HttpStatus.ok) throw UpdateFailure.checksum;
    final contents = await _readText(response, 4096);
    // GNU sha256sum uses a space for text mode and '*' for binary mode.
    final separator = RegExp(r' [ *]');
    final hashes = const LineSplitter()
        .convert(contents)
        .map((line) => line.split(separator))
        .where((parts) => parts.length == 2 && parts.last == release.fileName)
        .map((parts) => parts.first);
    final value = hashes.singleOrNull;
    if (value == null || !_sha256.hasMatch(value)) throw UpdateFailure.checksum;
    // Keep the verified checksum with this ETag for an offline install.
    latest = AndroidRelease._(
      release.version,
      release.notes,
      release.fileName,
      release.size,
      value,
    );
    await _cacheRelease(latest!);
    return value;
  }

  Future<void> _download(
    http.Client client,
    AndroidRelease release,
    File part,
  ) async {
    phase = UpdatePhase.downloading;
    received = 0;
    notifyListeners();
    final response = await _request(client, release.assetUri(release.fileName));
    if (response.statusCode != HttpStatus.ok) throw UpdateFailure.network;
    if (response.contentLength != null &&
        response.contentLength != release.size) {
      throw UpdateFailure.checksum;
    }
    final output = await part.open(mode: FileMode.write);
    var percent = 0;
    try {
      await for (final chunk in response.stream.timeout(_timeout)) {
        if (_downloadClient == null) return;
        if (received + chunk.length > release.size) {
          throw UpdateFailure.checksum;
        }
        await output.writeFrom(chunk);
        received += chunk.length;
        final next = received * 100 ~/ release.size;
        if (percent != next) {
          percent = next;
          notifyListeners();
        }
      }
    } finally {
      await output.close();
    }
    if (received != release.size) throw UpdateFailure.checksum;
  }

  void cancelDownload() {
    _downloadClient?.close();
    _downloadClient = null;
  }

  Future<void> prepareApk({bool install = false}) async {
    final release = latest;
    if (busy || !available || release == null || !release.hasApk) return;
    if (install && !downloaded) return;
    failure = null;
    phase = UpdatePhase.verifying;
    final client = _createClient();
    _downloadClient = client;
    final apk = _apk;
    final part = File('${apk.path}.part');
    notifyListeners();
    try {
      await _directory.create(recursive: true);
      downloaded = await apk.exists();
      if (install && !downloaded) throw UpdateFailure.missingFile;
      final expected = await _expectedHash(client, release);
      if (_downloadClient == null) return;
      if (!downloaded) await _download(client, release, part);
      if (_downloadClient == null) return;
      phase = UpdatePhase.verifying;
      notifyListeners();
      final file = downloaded ? apk : part;
      if (await file.length() != release.size ||
          await compute(_hashFile, file.path) != expected) {
        downloaded = false;
        await file.delete();
        throw UpdateFailure.checksum;
      }
      if (!downloaded) await part.rename(apk.path);
      downloaded = true;
      if (install && _downloadClient != null) {
        phase = UpdatePhase.installing;
        notifyListeners();
        await _channel.invokeMethod<void>('install', {
          'version': release.version.toString(),
        });
      }
    } catch (error) {
      if (_downloadClient != null) failure = _classify(error);
    } finally {
      client.close();
      _downloadClient = null;
      try {
        if (await part.exists()) await part.delete();
      } on FileSystemException {
        // A leftover .part can never be installed. Clean it on the next attempt.
      }
      phase = UpdatePhase.idle;
      notifyListeners();
    }
  }

  Future<void> openSettings() => _invoke('openSettings');
  Future<void> openReleases() => _invoke('openReleases');

  Future<void> _invoke(String method) async {
    if (busy) return;
    phase = UpdatePhase.installing;
    failure = null;
    notifyListeners();
    try {
      await _channel.invokeMethod<void>(method);
    } catch (error) {
      failure = _classify(error);
    } finally {
      phase = UpdatePhase.idle;
      notifyListeners();
    }
  }

  UpdateFailure _classify(Object error) => switch (error) {
    UpdateFailure value => value,
    PlatformException(code: 'permission_required') => UpdateFailure.permission,
    PlatformException(code: 'signature_mismatch') => UpdateFailure.signature,
    PlatformException(code: 'old_build') => UpdateFailure.oldBuild,
    PlatformException(code: 'invalid_apk') => UpdateFailure.invalidApk,
    PlatformException() || MissingPluginException() => UpdateFailure.system,
    FileSystemException() => UpdateFailure.storage,
    FormatException() || TypeError() => UpdateFailure.invalidRelease,
    _ => UpdateFailure.network,
  };
}
