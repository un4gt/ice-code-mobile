import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/protocol/gateway.dart';
import 'package:ice_code_mobile/protocol/session.dart';

const token = '00000000-0000-4000-8000-000000000001';
const session = '00000000-0000-4000-8000-000000000002';
const cookie = '00000000-0000-4000-8000-000000000003';

void main() {
  test('只接收 Ice 的唯一片段令牌，HTTP 仅允许本地地址', () {
    for (final origin in [
      'https://ice.example:3456',
      'http://192.168.1.3:3774',
      'http://[fd00::1]:8080',
    ]) {
      final parsed = PairingLink.parse('  $origin/pair#token=$token  ');
      expect(parsed.origin.origin, origin);
      expect(parsed.credential, token);
    }
    for (final raw in [
      'http://ice.example',
      'https://ice.example:0',
      'https://a:b@ice.example',
      'file://host',
      'https://ice.example/path',
      'https://ice.example/?token=$token',
      'https://ice.example:65536',
      'https://ice.example/..',
    ]) {
      expect(
        () => PairingLink.parse('$raw/pair#token=$token'),
        throwsA(isA<IceError>()),
      );
    }
    for (final fragment in [
      'token=$token&token=$token',
      'token=bad',
      'token=',
      'TOKEN=$token',
    ]) {
      expect(
        () => PairingLink.parse('https://ice.example/pair#$fragment'),
        throwsA(isA<IceError>()),
      );
    }
  });

  late HttpServer server;
  late Uri origin;
  late HttpGateway gateway;
  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin = Uri.parse('http://127.0.0.1:${server.port}');
    gateway = HttpGateway();
  });
  tearDown(() async {
    gateway.close();
    await server.close(force: true);
  });

  test('HTTP 409 按 JSON code 分类，缺失、异码和非 JSON 响应不推断游标失效', () async {
    final key = Credential(
      'a',
      origin,
      'ice_session_3774',
      cookie,
      session,
      DateTime.utc(2040),
    );
    const hint = 'History cursor expired, stale or invalid';
    final cases = [
      ('{"code":"invalid_cursor","message":"请重新打开记录"}', 'invalid_cursor'),
      ('{"code":"invalid_cursor","message":"$hint"}', 'invalid_cursor'),
      ('{"code":"other","message":"$hint"}', 'other'),
      ('{"message":"$hint"}', null),
      ('{"_tag":"invalid_cursor","message":"$hint"}', null),
      ('<html>$hint</html>', null),
    ];
    var requests = 0;
    server.listen((request) async {
      request.response
        ..statusCode = HttpStatus.conflict
        ..headers.contentType = ContentType.json
        ..write(cases[requests++].$1);
      await request.response.close();
    });
    for (final (_, expected) in cases) {
      await expectLater(
        gateway.fetchThreadSnapshot(key, 't0'),
        throwsA(
          isA<IceError>()
              .having((e) => e.status, 'status', 409)
              .having((e) => e.code, 'code', expected),
        ),
      );
    }
    expect(requests, cases.length);
  });

  for (final ws in [false, true]) {
    test('${ws ? "WebSocket" : "HTTP"} 拒绝同主机不同端口跳转，不发送第二次请求', () async {
      final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => target.close(force: true));
      var hits = 0;
      target.listen((request) {
        hits++;
        request.response.close();
      });
      var first = 0;
      server.listen((request) async {
        first++;
        expect(request.headers.value('cookie'), 'ice_session_3774=$cookie');
        await request.response.redirect(
          Uri.parse('http://127.0.0.1:${target.port}/another'),
        );
      });
      final key = Credential(
        'a',
        origin,
        'ice_session_3774',
        cookie,
        session,
        DateTime.utc(2040),
      );
      if (ws) {
        await expectLater(
          gateway.connect(key),
          throwsA(isA<WebSocketException>()),
        );
      } else {
        await expectLater(gateway.verify(key), throwsA(isA<IceError>()));
      }
      expect(first, 1);
      expect(hits, 0);
    });
  }
  test('设备名只在配对时提交，空名称省略，User-Agent 保持应用名', () async {
    var reads = 0;
    final named = HttpGateway(
      readDeviceName: () async => ++reads == 1 ? '  工作手机 📱  ' : '  ',
    );
    addTearDown(named.close);
    final requests = <Map<String, dynamic>>[];
    server.listen((request) async {
      expect(request.headers.value('user-agent'), 'ICE Code Mobile');
      if (request.uri.path == '/api/auth/session') {
        expect(request.method, 'GET');
        expect(reads, requests.length);
        request.response.write(
          '{"auth":{"sessionCookieName":"ice_session_3774"}}',
        );
      } else {
        expect(request.uri.path, '/api/auth/browser-session');
        requests.add(jsonDecode(await utf8.decoder.bind(request).join()));
        request.response.statusCode = 401;
      }
      await request.response.close();
    });
    final link = PairingLink.parse('$origin/pair#token=$token');
    await expectLater(named.pair(link), throwsA(isA<IceError>()));
    await expectLater(named.pair(link), throwsA(isA<IceError>()));
    expect(requests, [
      {'credential': token, 'deviceName': '工作手机 📱'},
      {'credential': token},
    ]);
  });

  test('入口 Cookie 名不同于公网端口，权限优先，地址无令牌，可恢复和注销', () async {
    final grant = {
      'authenticated': true,
      'sessionId': session,
      'sessionMethod': 'browser-session-cookie',
      'expiresAt': '2040-01-01T00:00:00Z',
      'permissions': ['orchestration:read'],
      'scopes': ['orchestration:operate'],
    };
    var used = false;
    server.listen((r) async {
      expect(r.uri.hasQuery, false);
      final signed = r.headers.value('cookie') == 'ice_session_3774=$cookie';
      switch (r.uri.path) {
        case '/api/auth/session':
          r.response.write(
            jsonEncode({
              'authenticated': false,
              if (signed) ...grant,
              'auth': {'sessionCookieName': 'ice_session_3774'},
            }),
          );
        case '/api/auth/browser-session':
          expect(signed, false);
          expect(jsonDecode(await utf8.decoder.bind(r).join()), {
            'credential': token,
          });
          if (used) {
            r.response.statusCode = 401;
          } else {
            used = true;
            r.response.cookies.add(
              Cookie('ice_session_3774', cookie)..path = '/',
            );
            r.response.write(jsonEncode(grant));
          }
        case '/api/auth/logout':
          expect(signed, true);
          r.response.write('{"revoked":true}');
        default:
          fail('Unexpected path');
      }
      await r.response.close();
    });
    final link = PairingLink.parse('$origin/pair#token=$token');
    final result = await gateway.pair(link);
    expect(result.permissions, ['orchestration:read']);
    final restored = Credential.fromJson(
      jsonDecode(jsonEncode(result.credential)),
    );
    expect(restored.cookie, 'ice_session_3774=$cookie');
    expect((await gateway.verify(restored)).canRead, true);
    await expectLater(gateway.pair(link), throwsA(isA<IceError>()));
    await gateway.logout(restored);
  });
}
