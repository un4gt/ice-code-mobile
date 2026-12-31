import 'dart:io';
import 'dart:typed_data';

import '../protocol/session.dart';

bool get isNativeMobileRuntime => Platform.isAndroid || Platform.isIOS;

IceError? classifyPlatformNetworkError(Object error) {
  if (error is TlsException) {
    return const IceError('无法验证服务器证书，请检查分享地址和系统时间');
  }
  if (error is WebSocketException) {
    final status = error.httpStatusCode;
    if (status != null && status >= 300 && status < 400) {
      return const IceError('已拒绝 WebSocket 跳转');
    }
    return IceError(
      '实时连接失败，请检查入口和目标环境',
      status: status,
      retry: status == null || status == 502 || status == 503,
    );
  }
  if (error is IOException) {
    return const IceError('无法连接，请检查网络及电脑上的分享服务', retry: true);
  }
  return null;
}

Future<Uint8List?> readLocalFileBytesIfExists(String path) async {
  final file = File(path);
  if (await file.exists()) {
    return file.readAsBytes();
  }
  return null;
}
