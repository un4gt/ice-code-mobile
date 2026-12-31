import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/protocol/gateway.dart';
import 'package:ice_code_mobile/protocol/rpc.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'connection_test.dart' show MemoryVault, until;
import 'support/ice_server.dart';

class DelayedGateway extends HttpGateway {
  final response = Completer<Grant>();
  @override
  Future<Grant> verify(Credential key) => response.future;
}

// Deliver the burst synchronously before the isolate returns the first frame.
class BurstSocket extends StreamView<dynamic> implements WebSocket {
  BurstSocket(this.input) : super(input.stream);
  final StreamController<String> input;
  final sent = <Json>[];
  @override
  void add(dynamic data) => sent.add(jsonDecode(data as String) as Json);
  @override
  Future<void> close([int? code, String? reason]) => input.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late IceServer host;
  late MemoryVault vault;
  late Connection connection;
  setUp(() async {
    host = IceServer();
    await host.start();
    vault = MemoryVault();
    connection = Connection(vault);
  });
  tearDown(() async {
    connection.dispose();
    await host.close();
  });

  Future<void> pair() async {
    await connection.pair(PairingLink.parse(host.link));
    await until(() => connection.ready);
  }

  test('旧代认证响应迟到，不能撤销同源新配对', () async {
    await pair();
    final old = connection.current!;
    final delayed = DelayedGateway();
    var first = true;
    connection.dispose();
    connection = Connection(
      vault,
      createGateway: () {
        if (!first) return HttpGateway();
        first = false;
        return delayed;
      },
    );
    connection.profiles.add(old);
    final pending = connection.activate(old);
    connection.pause();
    connection.resume();
    await until(() => connection.ready);
    connection.disconnect();
    await pair();
    final fresh = connection.current!;
    expect(fresh.id, isNot(old.id));
    delayed.response.completeError(const IceError('已失效', status: 401));
    await pending;
    expect(connection.current, fresh);
    expect(connection.ready, isTrue);
    expect(vault.data.length, 2);
    connection.disconnect();
    await connection.remove(old, expired: true);
    expect(vault.data.single.id, fresh.id);
  });

  test('仅授权 Ubuntu 时不请求 Windows，撤去读取权限后清除目录', () async {
    host.active = ubuntu;
    host.ubuntuOnly = true;
    await pair();
    expect(connection.environments!.choices.single.id, ubuntu);
    await connection.switchEnvironment(windows);
    expect(host.operations, isNot(contains('POST /api/auth/environment')));
    expect(
      connection.workspace.directory.value!.threads['t0']!.title,
      contains('Ubuntu'),
    );
    host.allowRead = false;
    await connection.retry();
    expect(connection.phase, Phase.stopped);
    expect(connection.workspace.directory.value, isNull);
    expect(host.connects, 1);
  });

  test('目标离线时保留选择器，切回在线环境不恢复旧阅读位置', () async {
    host.ubuntuOnline = false;
    await pair();
    connection.workspace.remember('t0', 700);
    await connection.switchEnvironment(ubuntu);
    expect(connection.phase, Phase.retrying);
    expect(connection.environments!.selected.online, isFalse);
    expect(connection.workspace.directory.value, isNull);
    await connection.switchEnvironment(windows);
    await until(() => connection.ready);
    expect(connection.workspace.position('t0'), 0);
    expect(connection.subscriptions, 2);
    expect(host.connects, 2);
  });

  test('目录改名同步，归档移除当前详情并清理位置', () async {
    await pair();
    connection.openThread('t0');
    final space = connection.workspace;
    await until(() => space.detail.value != null);
    space.remember('t0', 120);
    final socket = host.sockets.single;
    final sub = host.shellSubscription!;
    socket.add(chunk(sub, shellFixture('新名称', 13, sequence: 13)));
    await until(() => space.directory.value!.threads.length == 13);
    expect(space.directory.value!.threads['t0']!.title, contains('新名称'));
    final archived = shellFixture('测试', 0, sequence: 15);
    archived['snapshot']['archivedThreads'] = [
      {'id': 't0'},
    ];
    socket.add(chunk(sub, archived));
    await until(() => connection.threadId == null);
    expect(connection.warning, contains('归档'));
    expect(space.position('t0'), 0);
    expect(space.detail.value, isNull);
    expect(connection.subscriptions, 2);
  });

  test('解码期间积压超过 8 条时只停止一次', () async {
    final input = StreamController<String>(sync: true);
    final errors = <IceError>[];
    final rpc = Rpc(BurstSocket(input), errors.add);
    addTearDown(rpc.close);
    input.add(chunk('s1', shellFixture('test', 1, latest: 'a' * 150000)));
    for (var i = 0; i < 8; i++) {
      input.add('{"_tag":"Pong"}');
    }
    expect(errors, isEmpty);
    expect(rpc.peakWaiting, 8);
    input.add('{"_tag":"Pong"}');
    expect(errors.single, isA<LoadFailure>());
    await input.done;
  });

  test('详情积压给目录让出队列，退订后的迟到大帧不影响新详情', () async {
    final input = StreamController<String>(sync: true);
    final socket = BurstSocket(input);
    final rpc = Rpc(
      socket,
      (error) => fail(error.message),
      maxWaiting: 1,
      maxUnits: 300000,
    );
    addTearDown(rpc.close);
    final directory = Completer<void>();
    final shell = rpc.subscribe(Topic.shell, (_) {
      if (!directory.isCompleted) directory.complete();
    }, (error) => fail(error.message));
    final errors = <IceError>[];
    final old = rpc.subscribe(
      Topic.thread,
      (_) => fail('已经取消的详情不应再应用'),
      errors.add,
      threadId: 't0',
    );
    input.add(
      chunk(old, detailFixture('old', 't0', count: 1, text: 'a' * 50000)),
    );
    input.add(chunk(old, detailFixture('old', 't0', sequence: 2)));
    input.add(chunk(shell, shellFixture('active', 1), initial: true));
    expect(errors.single.message, contains('更新过快'));
    expect(socket.sent.last, {'_tag': 'Interrupt', 'requestId': old});
    await directory.future;
    expect(rpc.subscriptions, 1);

    final loaded = Completer<void>();
    final next = rpc.subscribe(
      Topic.thread,
      (_) {
        if (!loaded.isCompleted) loaded.complete();
      },
      errors.add,
      threadId: 't1',
    );
    input.add(chunk(old, {'body': 'x' * rpc.maxUnits}));
    input.add(chunk(next, detailFixture('new', 't1'), initial: true));
    await loaded.future;
    expect(errors, hasLength(1));
    expect(rpc.subscriptions, 2);
  });

  test('超大子会话响应只拒绝对应查询，忽略正文中的同名 requestId', () async {
    final input = StreamController<String>(sync: true);
    final socket = BurstSocket(input);
    final rpc = Rpc(socket, (error) => fail(error.message), maxUnits: 1024);
    addTearDown(rpc.close);
    final current = rpc.subscribe(
      Topic.thread,
      (_) {},
      (error) => fail(error.message),
      threadId: 't0',
    );
    final child = rpc.getThreadProjection('child');
    input.add(
      jsonEncode({
        '_tag': 'Exit',
        'exit': {
          '_tag': 'Success',
          'value': {'requestId': current, 'text': 'a' * 1400},
        },
        'requestId': socket.sent.last['id'],
      }),
    );
    await expectLater(child, throwsA(isA<IceError>()));
    expect(rpc.isClosed, isFalse);
    expect(rpc.subscriptions, 1);
  });

  test('RPC 超时不影响后续请求，初始快照超时后退订', () async {
    final gateway = HttpGateway();
    addTearDown(gateway.close);
    final grant = await gateway.pair(PairingLink.parse(host.link));
    final socket = await gateway.connect(grant.credential);
    final rpc = Rpc(
      socket,
      (e) => fail(e.message),
      queryTimeout: const Duration(milliseconds: 300),
    );
    addTearDown(rpc.close);
    host.ignoreProbe = true;
    await expectLater(rpc.probe(), throwsA(isA<TimeoutException>()));
    host.ignoreProbe = false;
    expect(await rpc.probe(), {});
    host.ignoreShell = true;
    final error = Completer<IceError>();
    rpc.subscribe(Topic.shell, (_) => fail('服务端不应返回目录'), error.complete);
    expect((await error.future).retry, true);
    await until(() => host.interrupts == 1);
    expect(rpc.subscriptions, 0);
  });
}
