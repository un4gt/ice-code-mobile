import 'dart:typed_data';

import 'session.dart';
import 'snapshots.dart';
import 'ws_types_io.dart' if (dart.library.js_interop) 'ws_types_web.dart';

export 'gateway_io.dart' if (dart.library.js_interop) 'gateway_web.dart';

abstract interface class Gateway {
  Future<Grant> pair(PairingLink link);
  Future<Grant> verify(Credential key);
  Future<Environments> environments(Credential key);
  Future<void> select(Credential key, String environmentId);
  Future<void> describe(Credential key, String environmentId);
  Future<PlatformWebSocket> connect(Credential key);
  Future<void> logout(Credential key);
  Future<Shell> fetchShellSnapshot(Credential key);
  Future<Transcript> fetchThreadSnapshot(Credential key, String threadId);
  Future<AttachmentRef> uploadAttachment(
    Credential key, {
    required String name,
    required String mimeType,
    required String type,
    required Uint8List bytes,
    void Function(int sent, int total)? onProgress,
  });
  Future<Uint8List> downloadAssetBytes(
    Credential key,
    String relativeUrl, {
    int maxBytes = 20 * 1024 * 1024,
  });
  Future<UsageSummaryResult> fetchEnvironmentUsage(
    Credential key,
    String environmentId, {
    required String sinceDay,
    required String untilDay,
    required String timeZone,
    String? resolution,
    String? sinceTime,
    String? untilTime,
  });
  void close();
}
