import 'dart:typed_data';

import 'gateway.dart';
import 'session.dart';
import 'snapshots.dart';
import 'ws_types_io.dart' if (dart.library.js_interop) 'ws_types_web.dart';

/// Web preview placeholder gateway (browser sessions cannot attach arbitrary
/// HttpOnly Cookie headers cross-origin; interactive preview uses seeded or
/// injected mock gateways).
class HttpGateway implements Gateway {
  HttpGateway({Future<String?> Function()? readDeviceName});

  @override
  void close() {}

  Never _unsupported() =>
      throw const IceError('Web 浏览器预览模式不支持原生 Cookie 直连，请使用原生移动端或预览沙盒');

  @override
  Future<Grant> pair(PairingLink link) async => _unsupported();

  @override
  Future<Grant> verify(Credential key) async => _unsupported();

  @override
  Future<Environments> environments(Credential key) async => _unsupported();

  @override
  Future<void> select(Credential key, String environmentId) async =>
      _unsupported();

  @override
  Future<void> describe(Credential key, String environmentId) async =>
      _unsupported();

  @override
  Future<PlatformWebSocket> connect(Credential key) async => _unsupported();

  @override
  Future<void> logout(Credential key) async => _unsupported();

  @override
  Future<Shell> fetchShellSnapshot(Credential key) async => _unsupported();

  @override
  Future<Transcript> fetchThreadSnapshot(
    Credential key,
    String threadId,
  ) async => _unsupported();

  @override
  Future<AttachmentRef> uploadAttachment(
    Credential key, {
    required String name,
    required String mimeType,
    required String type,
    required Uint8List bytes,
    void Function(int sent, int total)? onProgress,
  }) async => _unsupported();

  @override
  Future<Uint8List> downloadAssetBytes(
    Credential key,
    String relativeUrl, {
    int maxBytes = 20 * 1024 * 1024,
  }) async => _unsupported();

  @override
  Future<UsageSummaryResult> fetchEnvironmentUsage(
    Credential key,
    String environmentId, {
    required String sinceDay,
    required String untilDay,
    required String timeZone,
    String? resolution,
    String? sinceTime,
    String? untilTime,
  }) async => _unsupported();
}
