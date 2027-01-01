import 'dart:typed_data';

import '../protocol/gateway.dart';
import '../protocol/models.dart';
import '../protocol/rpc.dart';
import '../protocol/session.dart';

/// In-memory byte-budgeted LRU cache for signed attachments and workspace
/// images. Signed URLs are never persisted to disk or logs.
/// Re-mints at most once on expiry or HTTP 404.
class AssetCache {
  AssetCache({this.maxBytes = 24 * 1024 * 1024});

  final int maxBytes;
  final _signedUrls = <String, SignedAssetUrl>{};
  final _bytes = <String, Uint8List>{};
  final _inflight = <String, Future<Uint8List>>{};
  int _currentBytes = 0;
  int _generation = 0;

  int get currentBytes => _currentBytes;
  int get entryCount => _bytes.length;

  void _rememberUrl(String key, SignedAssetUrl url) {
    _signedUrls.remove(key);
    if (_signedUrls.length >= 256) _signedUrls.remove(_signedUrls.keys.first);
    _signedUrls[key] = url;
  }

  // Invalidate signed URLs and downloads without dropping verified image bytes.
  void invalidateRequests() {
    _generation++;
    _signedUrls.clear();
    _inflight.clear();
  }

  void clear() {
    invalidateRequests();
    _bytes.clear();
    _currentBytes = 0;
  }

  String _attachmentKey(
    String connectionId,
    String environmentId,
    String attachmentId,
  ) => '$connectionId|$environmentId|att|$attachmentId';

  String _workspaceMediaKey(
    String connectionId,
    String environmentId,
    String threadId,
    String path,
  ) => '$connectionId|$environmentId|media|$threadId|$path';

  Future<Uint8List> loadAttachment({
    required String connectionId,
    required String environmentId,
    required Credential credential,
    required Gateway gateway,
    required Rpc rpc,
    required String attachmentId,
  }) => _load(
    cacheKey: _attachmentKey(connectionId, environmentId, attachmentId),
    credential: credential,
    gateway: gateway,
    rpc: rpc,
    resource: {
      '_tag': 'attachment',
      'attachmentId': attachmentId,
      'disposition': 'inline',
    },
  );

  Future<Uint8List> loadWorkspaceMedia({
    required String connectionId,
    required String environmentId,
    required Credential credential,
    required Gateway gateway,
    required Rpc rpc,
    required String threadId,
    required String path,
  }) => _load(
    cacheKey: _workspaceMediaKey(connectionId, environmentId, threadId, path),
    credential: credential,
    gateway: gateway,
    rpc: rpc,
    resource: {
      '_tag': 'media-file',
      'threadId': threadId,
      'path': path,
      'disposition': 'inline',
    },
  );

  Future<Uint8List> _load({
    required String cacheKey,
    required Credential credential,
    required Gateway gateway,
    required Rpc rpc,
    required Json resource,
  }) {
    final hit = _bytes.remove(cacheKey);
    if (hit != null) {
      _bytes[cacheKey] = hit;
      return Future.value(hit);
    }
    final active = _inflight[cacheKey];
    if (active != null) return active;

    final generation = _generation;
    final task = () async {
      try {
        return await _fetchWithSingleRemint(
          generation: generation,
          cacheKey: cacheKey,
          credential: credential,
          gateway: gateway,
          rpc: rpc,
          resource: resource,
        );
      } finally {
        if (_generation == generation) _inflight.remove(cacheKey);
      }
    }();
    _inflight[cacheKey] = task;
    return task;
  }

  Future<Uint8List> _fetchWithSingleRemint({
    required int generation,
    required String cacheKey,
    required Credential credential,
    required Gateway gateway,
    required Rpc rpc,
    required Json resource,
  }) async {
    void checkCurrent() {
      if (generation != _generation) throw const IceError('图片请求已失效');
    }

    var signed = _signedUrls[cacheKey];
    var mintedFresh = false;
    if (signed == null || signed.isExpired(DateTime.now())) {
      signed = await rpc.createAssetUrl(resource);
      checkCurrent();
      _rememberUrl(cacheKey, signed);
      mintedFresh = true;
    }
    try {
      final data = await gateway.downloadAssetBytes(
        credential,
        signed.relativeUrl,
      );
      checkCurrent();
      _putBytes(cacheKey, data);
      return data;
    } on IceError catch (error) {
      if (error.status == 404 && !mintedFresh) {
        checkCurrent();
        _signedUrls.remove(cacheKey);
        final reminted = await rpc.createAssetUrl(resource);
        checkCurrent();
        _rememberUrl(cacheKey, reminted);
        final data = await gateway.downloadAssetBytes(
          credential,
          reminted.relativeUrl,
        );
        checkCurrent();
        _putBytes(cacheKey, data);
        return data;
      }
      rethrow;
    }
  }

  void _putBytes(String key, Uint8List bytes) {
    if (bytes.length > maxBytes) return;
    final old = _bytes.remove(key);
    if (old != null) _currentBytes -= old.length;
    while (_currentBytes + bytes.length > maxBytes && _bytes.isNotEmpty) {
      final oldestKey = _bytes.keys.first;
      final removed = _bytes.remove(oldestKey)!;
      _signedUrls.remove(oldestKey);
      _currentBytes -= removed.length;
    }
    _bytes[key] = bytes;
    _currentBytes += bytes.length;
  }
}
