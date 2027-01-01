import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../app/branding.dart';
import 'gateway.dart';
import 'session.dart';
import 'snapshots.dart';

// WebSocket.connect calls openUrl internally. Reject redirects before the
// upgrade request, including redirects to another port on the same host.
class RedirectFreeUpgradeClient implements HttpClient {
  RedirectFreeUpgradeClient(this.client);
  final HttpClient client;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = await client.openUrl(method, url);
    request.followRedirects = false;
    return request;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class HttpGateway implements Gateway {
  HttpGateway({this.readDeviceName});

  final Future<String?> Function()? readDeviceName;
  final _client = HttpClient()
    ..userAgent = appDisplayName
    ..connectionTimeout = const Duration(seconds: 10);

  @override
  void close() => _client.close(force: true);

  Future<IceError> _httpError(HttpClientResponse response) async {
    final status = response.statusCode;
    final reason = switch (status) {
      >= 300 && < 400 => '服务器要求跳转，请直接使用分享入口',
      400 => '请求参数或协议版本不被服务器接受',
      401 => '认证失败，请检查配对是否已失效',
      403 => '访问被拒绝，当前配对缺少所需权限或环境授权',
      404 => '请求的会话或资源不存在',
      413 => '上传内容超出服务器允许的大小限制',
      502 || 503 => '目标环境暂时不可用，请检查电脑上的连接',
      _ => '请求失败（HTTP $status）',
    };
    final fallback = IceError(
      reason,
      status: status,
      retry: status == 502 || status == 503,
    );
    if (status < 400 || response.contentLength == 0) return fallback;
    // Proxies may send HTML, large bodies or a partial response. Preserve the
    // HTTP status in all cases and never surface an arbitrary body as a label.
    const maxErrorBytes = 64 * 1024;
    final bytes = BytesBuilder(copy: false);
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        if (bytes.length + chunk.length > maxErrorBytes) return fallback;
        bytes.add(chunk);
      }
      final body = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (body is Json) {
        return RpcFailureCause.fromError(
          body,
        ).toIceError(httpFallback: fallback);
      }
    } on Exception {
      return fallback;
    }
    return fallback;
  }

  Future<Json> _request(
    Uri origin,
    String path, {
    Credential? key,
    Json? body,
    Map<String, String>? headers,
    Cookie? recovery,
    int maxResponseBytes = 1024 * 1024,
    void Function(List<Cookie>)? receiveCookies,
  }) async {
    final url = origin.resolve(path);
    if (url.origin != origin.origin ||
        (key != null && key.origin.origin != url.origin)) {
      throw const IceError('已拒绝向其他地址发送凭据');
    }
    final request = await _client.openUrl(body == null ? 'GET' : 'POST', url);
    request.followRedirects = false;
    if (recovery != null) request.cookies.add(recovery);
    if (key != null) request.headers.set(HttpHeaders.cookieHeader, key.cookie);
    if (headers != null) {
      for (final entry in headers.entries) {
        request.headers.set(entry.key, entry.value);
      }
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw await _httpError(response);
    }
    receiveCookies?.call(response.cookies);
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 15))) {
      if (bytes.length + chunk.length > maxResponseBytes) {
        throw const IceError('入口响应过大，已停止读取');
      }
      bytes.add(chunk);
    }
    return jsonDecode(utf8.decode(bytes.takeBytes())) as Json;
  }

  @override
  Future<Grant> pair(PairingLink link) async {
    final origin = link.origin;
    final policy = await _request(origin, '/api/auth/session');
    final name = requiredId(policy['auth']['sessionCookieName']);
    final deviceName = (await readDeviceName?.call())?.trim();
    Cookie? issued;
    Json body;
    try {
      body = await _request(
        origin,
        '/api/auth/browser-session',
        body: {
          'credential': link.credential,
          if (deviceName != null && deviceName.isNotEmpty)
            'deviceName': String.fromCharCodes(deviceName.runes.take(80)),
        },
        receiveCookies: (cookies) {
          final matches = cookies
              .where((cookie) => cookie.name == name)
              .toList();
          if (matches.length != 1 ||
              matches.single.path != '/' ||
              (matches.single.secure && origin.scheme != 'https') ||
              matches.single.domain != null) {
            throw const IceError('入口未设置有效的会话 Cookie');
          }
          issued = matches.single;
        },
      );
    } on IceError catch (e) {
      if (e.status == 401) {
        throw const IceError('分享链接无效、已使用或已过期，请重新生成', status: 401);
      }
      rethrow;
    } catch (_) {
      if (issued == null) rethrow;
      uuid(issued!.value);
      body = await _request(origin, '/api/auth/session', recovery: issued);
      if (body['authenticated'] != true) {
        throw const IceError('未能恢复配对，请重新生成链接');
      }
    }
    return Grant.verify(
      Credential.issue(origin, (
        name: issued!.name,
        value: issued!.value,
      ), body),
      body,
    );
  }

  @override
  Future<Grant> verify(Credential key) async {
    final result = await _request(key.origin, '/api/auth/session', key: key);
    if (result['authenticated'] != true ||
        result['auth']['sessionCookieName'] != key.name) {
      throw const IceError('授权已失效，请重新配对', status: 401);
    }
    return Grant.verify(key, result);
  }

  @override
  Future<Environments> environments(Credential key) async => Environments(
    await _request(key.origin, '/api/auth/environments', key: key),
  );

  @override
  Future<void> select(Credential key, String environmentId) async {
    final result = await _request(
      key.origin,
      '/api/auth/environment',
      key: key,
      body: {'environmentId': environmentId},
    );
    if (result['activeEnvironmentId'] != environmentId) {
      throw const IceError('服务器未确认切换，请检查当前环境');
    }
  }

  @override
  Future<void> describe(Credential key, String environmentId) async {
    checkEnvironment(
      await _request(key.origin, '/.well-known/t3/environment', key: key),
      environmentId,
    );
  }

  @override
  Future<WebSocket> connect(Credential key) async {
    final url = key.origin.replace(
      scheme: key.origin.scheme == 'https' ? 'wss' : 'ws',
      path: '/ws',
    );
    var abandoned = false;
    final pending = WebSocket.connect(
      url.toString(),
      customClient: RedirectFreeUpgradeClient(_client),
      headers: {HttpHeaders.cookieHeader: key.cookie},
    );
    return pending
        .then((socket) {
          if (abandoned) unawaited(socket.close());
          return socket;
        })
        .timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            abandoned = true;
            throw TimeoutException('WebSocket');
          },
        );
  }

  @override
  Future<void> logout(Credential key) async {
    final response = await _request(
      key.origin,
      '/api/auth/logout',
      key: key,
      body: {},
    );
    if (response['revoked'] != true) {
      throw const IceError('未能确认撤销，请在电脑上检查授权');
    }
  }

  @override
  Future<Shell> fetchShellSnapshot(Credential key) async {
    final json = await _request(
      key.origin,
      '/api/orchestration/shell',
      key: key,
      headers: const {'x-t3-orchestration-protocol': '2'},
      maxResponseBytes: 32 * 1024 * 1024,
    );
    return Shell(json);
  }

  @override
  Future<Transcript> fetchThreadSnapshot(
    Credential key,
    String threadId,
  ) async {
    final encoded = Uri.encodeComponent(threadId);
    final json = await _request(
      key.origin,
      '/api/orchestration/threads/$encoded',
      key: key,
      headers: const {'x-t3-orchestration-protocol': '2'},
      maxResponseBytes: 32 * 1024 * 1024,
    );
    return Transcript(json);
  }

  @override
  Future<AttachmentRef> uploadAttachment(
    Credential key, {
    required String name,
    required String mimeType,
    required String type,
    required Uint8List bytes,
    void Function(int sent, int total)? onProgress,
  }) async {
    if (bytes.isEmpty) {
      throw const IceError('不能上传空文件（0 字节）');
    }
    final query = [
      'name=${Uri.encodeQueryComponent(name)}',
      'mimeType=${Uri.encodeQueryComponent(mimeType)}',
      'sizeBytes=${bytes.length}',
      'type=${Uri.encodeQueryComponent(type)}',
    ].join('&');
    final url = key.origin.resolve('/api/orchestration/attachments?$query');
    if (url.origin != key.origin.origin) {
      throw const IceError('已拒绝向其他地址上传附件');
    }
    final request = await _client.openUrl('POST', url);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.cookieHeader, key.cookie);
    request.headers.contentType = ContentType.binary;
    request.contentLength = bytes.length;

    const chunkSize = 32 * 1024;
    var offset = 0;
    while (offset < bytes.length) {
      final end = (offset + chunkSize) < bytes.length
          ? (offset + chunkSize)
          : bytes.length;
      request.add(Uint8List.sublistView(bytes, offset, end));
      offset = end;
      onProgress?.call(offset, bytes.length);
      if (offset < bytes.length) {
        await request.flush().timeout(const Duration(seconds: 30));
      }
    }

    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw await _httpError(response);
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 15))) {
      if (out.length + chunk.length > 64 * 1024) {
        throw const IceError('上传响应异常');
      }
      out.add(chunk);
    }
    return AttachmentRef.fromJson(
      jsonDecode(utf8.decode(out.takeBytes())) as Json,
    );
  }

  @override
  Future<Uint8List> downloadAssetBytes(
    Credential key,
    String relativeUrl, {
    int maxBytes = 20 * 1024 * 1024,
  }) async {
    if (!relativeUrl.startsWith('/')) {
      throw const IceError('拒绝加载非同源相对资源路径');
    }
    final url = key.origin.resolve(relativeUrl);
    if (url.origin != key.origin.origin) {
      throw const IceError('已拒绝跨源资源下载');
    }
    final request = await _client.openUrl('GET', url);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.cookieHeader, key.cookie);
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw await _httpError(response);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
      if (builder.length + chunk.length > maxBytes) {
        throw const IceError('图片或资源超出本地预览预算');
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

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
  }) async {
    final safeId = uuid(environmentId);
    final json = await _request(
      key.origin,
      '/api/auth/environments/$safeId/usage',
      key: key,
      body: {
        'sinceDay': sinceDay,
        'untilDay': untilDay,
        'timeZone': timeZone,
        'resolution': ?resolution,
        'sinceTime': ?sinceTime,
        'untilTime': ?untilTime,
      },
      maxResponseBytes: 8 * 1024 * 1024,
    );
    return UsageSummaryResult.fromJson(json);
  }
}
