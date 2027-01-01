import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ice_code_mobile/app/i18n.dart';
import 'package:ice_code_mobile/data/preferences.dart';
import 'package:ice_code_mobile/features/update/update_dialog.dart';
import 'package:ice_code_mobile/features/update/update_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('dev.icecode.mobile/updates');
const _architectures = ['armeabi-v7a', 'arm64-v8a', 'x86_64'];
const _fileName = 'ICE-Code-Mobile-v0.10.0-arm64-v8a.apk';
const _bytes = [0, 1, 2, 3, 4, 5];
final _hash = sha256.convert(_bytes).toString();

Map<String, dynamic> _release({bool digest = true, String tag = 'v0.10.0'}) => {
  'tag_name': tag,
  'body': '## Release notes\n\nImproved layout',
  'prerelease': tag.contains('-'),
  'draft': false,
  'assets': [
    {'name': 'ICE-Code-Mobile-v0.10.0-preview-arm64-v8a.apk'},
    for (final abi in _architectures)
      {
        'name': 'ICE-Code-Mobile-$tag-$abi.apk',
        'size': _bytes.length,
        if (digest) 'digest': 'sha256:$_hash',
        'browser_download_url': 'https://untrusted.invalid/wrong.apk',
      },
  ],
};

http.Response _latest({bool digest = true}) => http.Response(
  jsonEncode(_release(digest: digest)),
  200,
  headers: {'etag': '"stable"'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory directory;
  late String installed;
  String? installError;
  final methods = <MethodCall>[];

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ice-update-');
    installed = '0.9.8';
    methods.clear();
    installError = null;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(_channel, (call) async {
      methods.add(call);
      if (call.method == 'appInfo') {
        return {
          'version': installed,
          'abi': 'arm64-v8a',
          'directory': directory.path,
        };
      }
      if (call.method == 'install' && installError != null) {
        throw PlatformException(code: installError!);
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_channel, null);
    directory.deleteSync(recursive: true);
  });

  test('默认只接受正式版本及与当前 ABI 精确对应的 APK', () {
    for (final abi in _architectures) {
      final release = AndroidRelease.parse(_release(), abi);
      expect(release.fileName, 'ICE-Code-Mobile-v0.10.0-$abi.apk');
      expect(release.hasApk, isTrue);
    }
    final unmatched = _release()
      ..['assets'] = [
        {'name': 'ICE-Code-Mobile-v0.10.0-preview-arm64-v8a.apk'},
      ];
    expect(AndroidRelease.parse(unmatched, 'arm64-v8a').hasApk, isFalse);
    expect(AndroidRelease.parse(_release(), 'x86').hasApk, isFalse);
    for (final change in [
      {'draft': true},
      {'prerelease': true},
      {'tag_name': 'v0.10.0-nightly', 'prerelease': true},
      {'tag_name': 'v0.10.0-rc.1'},
      {'tag_name': '../0.10.0'},
    ]) {
      expect(
        () => AndroidRelease.parse({..._release(), ...change}, 'arm64-v8a'),
        throwsA(UpdateFailure.invalidRelease),
      );
    }
  });

  test('Nightly 列表按语义版本选取，跳过草稿、其他预发布和不匹配的安装包', () {
    final entries = [
      _release(tag: 'v0.10.0-nightly.2'),
      _release(tag: 'v0.10.0-nightly.10'),
      _release(tag: 'v0.10.0-nightly'),
      _release(tag: 'v0.11.0-nightly')..['draft'] = true,
      _release(tag: 'v0.12.0-rc.1'),
      _release(tag: 'v0.13.0-beta'),
      _release(tag: 'v0.14.0-nightly.01'),
      _release(tag: 'v0.15.0-nightly')..['prerelease'] = false,
      _release(tag: 'v0.16.0-nightly/../other'),
      _release(tag: 'v0.17.0-nightly')..['assets'] = [],
    ];
    for (final abi in _architectures) {
      final selected = AndroidRelease.select(entries, abi)!;
      expect(selected.fileName, 'ICE-Code-Mobile-v0.10.0-nightly.10-$abi.apk');
      final stable = AndroidRelease.select([...entries, _release()], abi)!;
      expect(stable.version.toString(), '0.10.0');
    }
    expect(AndroidRelease.select([], 'arm64-v8a'), isNull);
    expect(
      AndroidRelease.select([_release(tag: 'v1.0.0-rc.1')], 'arm64-v8a'),
      isNull,
    );
  });

  test('Nightly 自动发现新版，缓存恢复后仍按完整标签下载、校验和安装', () async {
    installed = '0.1.0-nightly';
    const tag = 'v0.1.0-nightly.1';
    const name = 'ICE-Code-Mobile-$tag-arm64-v8a.apk';
    var checks = 0;
    final downloads = <Uri>[];
    UpdateService create() => UpdateService(
      createClient: () => MockClient((request) async {
        if (request.url.host == 'api.github.com') {
          expect(request.url.path, '/repos/un4gt/ice-code-mobile/releases');
          expect(request.headers['Authorization'], isNull);
          if (++checks > 1) {
            expect(request.headers['If-None-Match'], '"nightly"');
            return http.Response('', 304);
          }
          return http.Response(
            jsonEncode([_release(tag: tag, digest: false)]),
            200,
            headers: {'etag': '"nightly"'},
          );
        }
        downloads.add(request.url);
        if (request.url.path.endsWith('SHA256SUMS.txt')) {
          return http.Response('$_hash  $name\n', 200);
        }
        return http.Response.bytes(_bytes, 200);
      }),
    );
    final initial = create();
    expect(await initial.check(automatic: true), isTrue);
    expect(initial.includeNightly, isTrue);
    final service = create();
    expect(await service.check(automatic: true), isFalse);
    expect(checks, 1);
    expect(service.available, isTrue);
    expect(await service.check(), isTrue);
    await service.prepareApk();
    expect(service.downloaded, isTrue);
    expect(downloads.map((uri) => uri.toString()), [
      'https://github.com/un4gt/ice-code-mobile/releases/download/$tag/SHA256SUMS.txt',
      'https://github.com/un4gt/ice-code-mobile/releases/download/$tag/$name',
    ]);
    await service.prepareApk(install: true);
    expect(methods.last.method, 'install');
    expect(methods.last.arguments, {'version': '0.1.0-nightly.1'});
    installed = '0.1.0-nightly.1';
    expect(await create().check(), isFalse);
    installed = '0.1.0-nightly.2';
    expect(await create().check(), isFalse);
  });

  test('切换更新通道立即重查，独立保存 ETag、启动间隔和用户选择', () async {
    final feeds = <String>[];
    UpdateService create() => UpdateService(
      createClient: () => MockClient((request) async {
        final feed = request.url.pathSegments.last;
        final isNightly = feed == 'releases';
        final etag = isNightly ? '"nightly"' : '"stable"';
        if (feeds.contains(feed)) {
          expect(request.headers['If-None-Match'], etag);
          feeds.add(feed);
          return http.Response('', 304);
        }
        feeds.add(feed);
        expect(request.headers['If-None-Match'], isNull);
        if (!isNightly) return _latest();
        return http.Response(
          jsonEncode([_release(tag: 'v0.11.0-nightly')]),
          200,
          headers: {'etag': etag},
        );
      }),
    );
    final service = create();
    expect(await service.check(), isTrue);
    expect(service.includeNightly, isFalse);
    expect(await service.check(includeNightly: true), isTrue);
    expect(service.latest!.version.toString(), '0.11.0-nightly');
    final restored = create();
    expect(await restored.check(automatic: true), isFalse);
    expect(restored.includeNightly, isTrue);
    expect(await restored.check(includeNightly: false), isTrue);
    expect(restored.latest!.version.toString(), '0.10.0');
    installed = '0.10.0-nightly';
    final optedOut = create();
    expect(await optedOut.check(), isTrue);
    expect(optedOut.includeNightly, isFalse);
    expect(feeds, ['latest', 'releases', 'latest', 'latest']);
  });

  test('启动开关、十二小时间隔、跨启动 ETag 与预发布升级', () async {
    var requests = 0;
    UpdateService create() => UpdateService(
      createClient: () => MockClient((request) async {
        requests++;
        expect(
          request.url.toString(),
          'https://api.github.com/repos/un4gt/ice-code-mobile/releases/latest',
        );
        expect(request.headers['Authorization'], isNull);
        expect(request.headers['Cookie'], isNull);
        if (requests == 1) return _latest();
        expect(request.headers['If-None-Match'], '"stable"');
        return http.Response('', 304);
      }),
    );
    final service = create();
    expect(await service.check(automatic: true, enabled: false), isFalse);
    expect(requests, 0);
    expect(await service.check(automatic: true), isTrue);
    final next = create();
    expect(await next.check(automatic: true), isFalse);
    expect(requests, 1);
    expect(next.available, isTrue);
    expect(await next.check(), isTrue);
    expect(requests, 2);
    installed = '0.10.0-rc.1';
    expect(await create().check(), isTrue);
    installed = '0.10.0';
    expect(await create().check(), isFalse);
    installed = '1.0.0';
    expect(await create().check(), isFalse);
  });

  test('未发布、限流及损坏响应独立处理，手动检查可恢复', () async {
    final responses = [
      http.Response('', 404),
      http.Response('', 429),
      http.Response('bad json', 200),
      _latest(),
    ];
    final service = UpdateService(
      createClient: () => MockClient((_) async => responses.removeAt(0)),
    );
    expect(await service.check(), isFalse);
    expect(service.latest, isNull);
    expect(service.failure, isNull);
    expect(await service.check(), isFalse);
    expect(service.failure, UpdateFailure.rateLimit);
    expect(await service.check(), isFalse);
    expect(service.failure, UpdateFailure.invalidRelease);
    expect(await service.check(), isTrue);
    expect(service.failure, isNull);
  });

  test('下载后再确认安装，授权返回及重启后复用，缓存变动后拦截安装', () async {
    var downloads = 0;
    UpdateService create() => UpdateService(
      createClient: () => MockClient((request) async {
        if (request.url.host == 'api.github.com') return _latest();
        downloads++;
        expect(
          request.url.toString(),
          'https://github.com/un4gt/ice-code-mobile/releases/download/v0.10.0/$_fileName',
        );
        return http.Response.bytes(_bytes, 200);
      }),
    );
    final service = create();
    await service.check();
    final phases = <UpdatePhase>[];
    service.addListener(() => phases.add(service.phase));
    await Future.wait([service.prepareApk(), service.prepareApk()]);
    expect(
      phases,
      containsAll([UpdatePhase.downloading, UpdatePhase.verifying]),
    );
    expect(service.received, _bytes.length);
    expect(service.downloaded, isTrue);
    expect(methods.map((call) => call.method), ['appInfo']);
    final file = directory.listSync().single as File;
    expect(file.uri.pathSegments.last, _fileName);
    expect(file.readAsBytesSync(), _bytes);

    installError = 'permission_required';
    await service.prepareApk(install: true);
    expect(service.failure, UpdateFailure.permission);
    await service.openSettings();
    expect(methods.last.method, 'openSettings');
    final restored = create();
    await restored.check();
    expect(restored.downloaded, isTrue);
    installError = 'signature_mismatch';
    await restored.prepareApk(install: true);
    expect(restored.failure, UpdateFailure.signature);
    installError = null;
    await restored.prepareApk(install: true);
    expect(methods.last.method, 'install');
    expect(methods.last.arguments, {'version': '0.10.0'});
    expect(downloads, 1);
    final count = methods.length;
    file.writeAsBytesSync(_bytes.reversed.toList());
    await restored.prepareApk(install: true);
    expect(restored.failure, UpdateFailure.checksum);
    expect(restored.downloaded, isFalse);
    expect(file.existsSync(), isFalse);
    expect(methods.length, count);
  });

  for (final separator in ['  ', ' *']) {
    test('无 digest 时按 SHA256SUMS「$separator」校验，损坏或中断不残留文件', () async {
      final bodies = [
        _bytes.reversed.toList(),
        [0, 1],
        _bytes,
      ];
      final service = UpdateService(
        createClient: () => MockClient((request) async {
          if (request.url.host == 'api.github.com') {
            return _latest(digest: false);
          }
          if (request.url.path.endsWith('/SHA256SUMS.txt')) {
            return http.Response(
              '$_hash  other.apk\n$_hash$separator$_fileName\n',
              200,
            );
          }
          return http.Response.bytes(bodies.removeAt(0), 200);
        }),
      );
      await service.check();
      for (var i = 0; i < 2; i++) {
        await service.prepareApk();
        expect(service.failure, UpdateFailure.checksum);
        expect(service.busy, isFalse);
        expect(directory.listSync(), isEmpty);
      }
      await service.prepareApk();
      expect(service.downloaded, isTrue);
      directory.listSync().single.deleteSync();
      await service.prepareApk(install: true);
      expect(service.failure, UpdateFailure.missingFile);
      expect(service.downloaded, isFalse);
      expect(methods.map((call) => call.method), ['appInfo']);
    });
  }

  test('分块下载取消或断网后清除临时文件，可重新下载', () async {
    var attempt = 0;
    Stream<List<int>> download() async* {
      attempt++;
      yield _bytes.sublist(0, 3);
      if (attempt == 2) throw const SocketException('connection closed');
      yield _bytes.sublist(3);
    }

    final service = UpdateService(
      createClient: () => MockClient.streaming((request, _) async {
        if (request.url.host == 'api.github.com') {
          return http.StreamedResponse(Stream.value(_latest().bodyBytes), 200);
        }
        return http.StreamedResponse(download(), 200);
      }),
    );
    await service.check();
    service.addListener(() {
      if (attempt == 1 &&
          service.phase == UpdatePhase.downloading &&
          service.received == 3) {
        service.cancelDownload();
      }
    });
    await service.prepareApk();
    expect(service.failure, isNull);
    expect(service.downloaded, isFalse);
    expect(directory.listSync(), isEmpty);
    await service.prepareApk();
    expect(service.failure, UpdateFailure.network);
    expect(directory.listSync(), isEmpty);
    await service.prepareApk();
    expect(service.downloaded, isTrue);
    expect(service.failure, isNull);
  });

  testWidgets('更新提示支持窄屏、查看版本说明和关闭自动检查', (tester) async {
    final prefs = AppPreferences(enableDiskPersistence: true);
    final updates = UpdateService(
      createClient: () => MockClient((_) async => _latest()),
    );
    await tester.runAsync(() => updates.check());
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showUpdateDialog(
              context,
              prefs,
              automatic: true,
              service: updates,
            ),
            child: const Text('test'),
          ),
        ),
        builder: (_, child) =>
            IceLocaleScope(languageCode: 'zh', child: child!),
      ),
    );
    await tester.tap(find.text('test'));
    await tester.pumpAndSettle();
    expect(find.text('下载更新'), findsOneWidget);
    expect(find.text('接收 Nightly 更新'), findsOneWidget);
    expect(find.text('v0.9.8  →  v0.10.0'), findsOneWidget);
    expect(
      find.textContaining('Improved layout', findRichText: true),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('启动时检查更新'));
    await tester.tap(find.text('启动时检查更新'));
    await tester.pumpAndSettle();
    final restored = AppPreferences(enableDiskPersistence: true);
    await restored.load();
    expect(restored.checkUpdatesOnLaunch, isFalse);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
