import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/connection/vault.dart';
import 'package:ice_code_mobile/data/home_directory.dart';
import 'package:ice_code_mobile/protocol/gateway.dart';
import 'package:ice_code_mobile/protocol/rpc.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';
import 'support/ice_server.dart';

class MemoryVault extends Vault {
  final data = <Credential>[];
  @override
  Future<List<Credential>> load() async => data.toList();
  @override
  Future<void> save(Credential key) async => data.add(key);
  @override
  Future<void> remove(String id) async =>
      data.removeWhere((key) => key.id == id);
}

Future<void> until(bool Function() condition) async {
  for (var i = 0; i < 400; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('等待状态超时');
}

void main() {
  test('主仓四帧按实际字段解码，普通两行，审批三行，不拼接重复正文', () async {
    Future<Update> replay(String name) async {
      final frame = Frame.decode(
        await File('test/fixtures/$name.json').readAsString(),
      );
      expect(frame.updates.last, isA<Synchronized>());
      return frame.updates.first;
    }

    expect(
      ((await replay('config')) as Configuration)
          .environment['orchestrationProtocolVersion'],
      2,
    );
    expect(((await replay('shell-empty')) as Shell).projects, isEmpty);
    final ordinary = await replay('thread-ordinary') as Transcript;
    expect(ordinary.rows.values.map((r) => r.text), ['hello', 'echo hello']);
    final approval = await replay('thread-approval') as Transcript;
    expect(approval.rows.length, 3);
    expect(approval.rows.values.last.pending, isTrue);
    expect(approval.rows.values.last.text, 'fixture');
    expect(approval.pendingApprovals.single.approvalOptions.length, 2);
  });

  late IceServer host;
  late MemoryVault vault;
  late Connection connection;
  setUp(() async {
    host = IceServer();
    await host.start();
    vault = MemoryVault();
    connection = Connection(
      vault,
      retryDelay: (_) => const Duration(milliseconds: 15),
    );
  });
  tearDown(() async {
    connection.dispose();
    await host.close();
  });
  Future<void> pair() async {
    await connection.pair(PairingLink.parse(host.link));
    await until(() => connection.ready);
  }

  test('同一项目和会话 ID，切换响应丢失仍按服务端选择，退订无副作用', () async {
    await pair();
    final space = connection.workspace;
    expect(connection.subscriptions, 2);
    expect(host.tags, [
      'subscribeServerConfig',
      'orchestration.subscribeShell',
    ]);
    connection.openThread('t0');
    await until(() => space.detail.value != null);
    expect(connection.subscriptions, 3);
    final old = host.threadSubscription!;
    connection.leaveThread();
    await until(() => host.interrupts == 1);
    expect(connection.subscriptions, 2);
    connection.openThread('t0');
    await until(() => space.detail.value != null);
    final ws = host.sockets.last;
    ws.add(chunk(old, detailFixture('stale', 't0', sequence: 99)));
    ws.add(
      chunk(host.threadSubscription!, detailFixture('新的', 't0', sequence: 5)),
    );
    ws.add(
      chunk(host.threadSubscription!, detailFixture('旧的', 't0', sequence: 4)),
    );
    ws.add(
      chunk(host.threadSubscription!, detailFixture('同号', 't0', sequence: 5)),
    );
    await until(
      () => space.detail.value!.rows.values.first.text.contains('同号'),
    );
    host.loseSelection = true;
    space.includeOlder = true;
    space.collapsedProjects.add('p0');
    space.remember('t0', 380);
    await connection.switchEnvironment(ubuntu);
    await until(() => connection.ready);
    expect(space.detail.value, isNull);
    expect(space.includeOlder, isFalse);
    expect(space.collapsedProjects, isEmpty);
    expect(space.position('t0'), 0);
    expect(space.directory.value!.threads['t0']!.title, contains('Ubuntu'));
    space.collapsedProjects.add('p1');
    space.remember('t0', 140);
    await connection.switchEnvironment(windows);
    await until(() => connection.ready);
    expect(space.collapsedProjects, isEmpty);
    expect(space.position('t0'), 0);
    expect(space.directory.value!.threads['t0']!.title, contains('Windows'));
    expect(host.tags.toSet(), {
      'subscribeServerConfig',
      'orchestration.subscribeShell',
      'orchestration.subscribeThread',
    });
  });

  test('正在阅读的会话归整后保持详情订阅，恢复同环境时仍使用完整索引', () async {
    await pair();
    final space = connection.workspace;
    connection.openThread('t3');
    await until(() => space.detail.value != null);
    space.remember('t3', 260);
    final next = shellFixture('Windows', host.count, sequence: 3);
    next['snapshot']['threads'][3]['settledAt'] = '2026-01-01T00:00:00Z';
    host.sockets.single.add(chunk(host.shellSubscription!, next));
    await until(() => space.directory.value?.sequence == 3);
    final shell = space.directory.value!;
    expect(
      homeDirectory(shell, DateTime.now()).entries.any((e) => e.thread == 't3'),
      isFalse,
    );
    expect(shell.threads.containsKey('t3'), isTrue);
    expect(space.detail.value?.threadId, 't3');
    expect(connection.subscriptions, 3);
    expect(host.interrupts, 0);
    space.includeOlder = true;
    space.collapsedProjects.add('p1');
    connection.pause();
    expect(space.detail.value?.threadId, 't3');
    expect(connection.threadReady, isFalse);
    connection.resume();
    await until(() => connection.threadReady);
    expect(space.position('t3'), 260);
    expect(space.includeOlder, isTrue);
    expect(space.collapsedProjects, {'p1'});
    connection.disconnect();
    expect(space.position('t3'), 0);
    expect(space.includeOlder, isFalse);
    expect(space.collapsedProjects, isEmpty);
  });

  test('前后台 20 次、稳定连接后断网恢复 10 次，撤销后清理凭据、缓存、连接', () async {
    connection.dispose();
    connection = Connection(
      vault,
      retryDelay: (_) => const Duration(milliseconds: 15),
      stableAfter: const Duration(milliseconds: 30),
    );
    await pair();
    connection.openThread('t0');
    await until(() => connection.threadReady);
    for (var i = 0; i < 20; i++) {
      final snapshot = connection.workspace.detail.value;
      connection.pause();
      expect(connection.subscriptions, 0);
      expect(connection.workspace.detail.value, same(snapshot));
      connection.resume();
      connection.resume();
      await until(() => connection.threadReady);
      expect(connection.subscriptions, 3);
    }
    expect(host.connects, 21);
    for (var i = 0; i < 10; i++) {
      await host.disconnect();
      await until(
        () =>
            host.connects == 22 + i &&
            connection.threadReady &&
            connection.attempts == 0,
      );
      expect(connection.subscriptions, 3);
      expect(host.sockets.length, 1);
    }
    host.revoked = true;
    await host.disconnect();
    await until(() => connection.phase == Phase.pairing);
    expect(vault.data, isEmpty);
    expect(connection.workspace.directory.value, isNull);
    expect(connection.workspace.detail.value, isNull);
  });
  test('140 MiB 历史不预取，超大详情可在原连接内重试，目录继续同步', () async {
    host.count = 250;
    host.historyBytes = 140 * 1024 * 1024;
    await pair();
    expect(connection.workspace.directory.value!.threads.length, 250);
    expect(host.tags, isNot(contains('orchestration.subscribeThread')));
    for (final id in ['t0', 't1', 't249']) {
      connection.openThread(id);
      await until(() => connection.workspace.detail.value != null);
      expect(
        connection.workspace.detail.value!.rows.values.first.text.length,
        greaterThanOrEqualTo(host.historyBytes ~/ 250),
      );
      expect(connection.subscriptions, 3);
      connection.leaveThread();
      expect(connection.workspace.detail.value, isNull);
      expect(connection.subscriptions, 2);
    }
    // Three copies in the wire projection exceed the 16 Mi code-unit budget.
    host.historyBytes = 6 * 1024 * 1024 * host.count;
    final rpc = connection.activeRpc!;
    final directory = connection.workspace.directory.value;
    connection.openThread('t2');
    await until(() => connection.detailError != null && host.interrupts == 4);
    expect(connection.threadId, 't2');
    expect(connection.detailError, contains('过大'));
    expect(connection.ready, isTrue);
    expect(connection.activeRpc, same(rpc));
    expect(connection.workspace.directory.value, same(directory));
    expect(connection.workspace.detail.value, isNull);
    expect(connection.warning, isNull);
    expect(connection.subscriptions, 2);
    final rejection = connection.diagnostics.records.last;
    expect(rejection.operation, 'orchestration.subscribeThread');
    expect(rejection.outcome, 'frame_too_large');
    expect(rejection.bytesReceived, greaterThan(rpc.maxUnits));
    expect(rejection.waiting, 0);
    expect(rejection.bufferedUnits, 0);
    expect(rejection.formatLine(), isNot(contains('t2')));
    expect(await rpc.probe(), {});
    host.pushShellUpdate(shellFixture('目录更新', host.count, sequence: 12));
    await until(() => connection.workspace.directory.value?.sequence == 12);

    host.historyBytes = 0;
    connection.openThread('t2');
    await until(() => connection.workspace.detail.value?.threadId == 't2');
    expect(connection.detailError, isNull);
    expect(connection.subscriptions, 3);
    expect(host.connects, 1);
    expect(
      host.tags.where((tag) => tag == 'orchestration.subscribeThread'),
      hasLength(5),
    );
  });

  test('详情后台解码失败、身份错误和服务端终止均可局部重试', () async {
    await pair();
    final rpc = connection.activeRpc!;
    final bad = detailFixture('private-body', 't0', text: 'x' * 150000);
    bad['projection']['thread']['id'] = null;
    host.customThreads['t0'] = bad;
    connection.openThread('t0');
    await until(() => connection.detailError != null && host.interrupts == 1);
    final failure = connection.diagnostics.records.last;
    expect(failure.outcome, 'decode_error');
    expect(failure.formatLine(), isNot(contains('private-body')));
    expect(connection.subscriptions, 2);
    expect(connection.threadId, 't0');

    host.customThreads['t0'] = detailFixture('wrong', 't1');
    connection.openThread('t0');
    await until(() => host.interrupts == 2);
    expect(connection.detailError, contains('身份不一致'));
    expect(connection.diagnostics.records.last.outcome, 'invalid_update');

    host.customThreads.remove('t0');
    connection.openThread('t0');
    await until(() => connection.workspace.detail.value != null);
    final old = host.threadSubscription!;
    host.sockets.single.add(
      jsonEncode({
        '_tag': 'Exit',
        'exit': {
          '_tag': 'Failure',
          'cause': [
            {'_tag': 'Interrupt'},
          ],
        },
        'requestId': old,
      }),
    );
    await until(() => connection.detailError != null);
    expect(connection.diagnostics.records.last.outcome, 'cancelled');
    expect(connection.subscriptions, 2);
    expect(connection.workspace.detail.value, isNull);
    connection.openThread('t1');
    host.sockets.single.add('{"_tag":"Chunk","requestId":"$old","values":[');
    await until(() => connection.workspace.detail.value?.threadId == 't1');
    expect(connection.activeRpc, same(rpc));
    expect(connection.ready, isTrue);
    expect(host.connects, 1);
  });
  test('配置身份不匹配时不显示目录', () async {
    host.wrongConfig = true;
    await connection.pair(PairingLink.parse(host.link));
    await until(() => connection.phase == Phase.stopped);
    expect(connection.workspace.directory.value, isNull);
    expect(connection.subscriptions, 0);
  });
  test('重复断开详情后只恢复目录，可手动重试，删除会话自动退订', () async {
    await pair();
    host.dropDetail = true;
    connection.openThread('t0');
    await until(
      () =>
          connection.ready &&
          host.connects == 3 &&
          connection.subscriptions == 2,
    );
    expect(connection.threadId, isNull);
    host.dropDetail = false;
    connection.openThread('t0');
    await until(() => connection.workspace.detail.value != null);
    host.sockets.last.add(
      chunk(host.shellSubscription!, shellFixture('test', 0, sequence: 2)),
    );
    await until(() => connection.threadId == null);
    expect(connection.subscriptions, 2);
  });
  test('目录连续断开后停止重试并保留环境选项', () async {
    host.dropDirectory = true;
    await connection.pair(PairingLink.parse(host.link));
    await until(() => connection.phase == Phase.stopped);
    expect(host.connects, 5);
    expect(connection.environments!.choices.length, 2);
    host.dropDirectory = false;
    await connection.retry();
    await until(() => connection.ready);
  });
  test('读请求与 Ping 独立，过大的出站与入站消息受限', () async {
    final gateway = HttpGateway();
    addTearDown(gateway.close);
    final grant = await gateway.pair(PairingLink.parse(host.link));
    final socket = await gateway.connect(grant.credential);
    IceError? error;
    final rpc = Rpc(
      socket,
      (e) => error = e,
      maxUnits: 512,
      idle: const Duration(milliseconds: 15),
    );
    addTearDown(rpc.close);
    expect(await rpc.probe(), {});
    expect(
      () => rpc.subscribe(Topic.thread, (_) {}, (_) {}, threadId: '中' * 100000),
      throwsA(isA<IceError>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(error, isNull);
    host.sockets.single.add('a' * 513);
    await until(() => error != null);
    expect(error, isA<LoadFailure>());
    expect(rpc.subscriptions, 0);
  });

  test('长 Shell 只保留短预览，未知条目降级，流式内容覆盖', () async {
    final large = shellFixture('test', 40, latest: 'a' * 98304);
    final raw = chunk('shell', large);
    expect(utf8.encode(raw).length, greaterThan(3 * 1024 * 1024));
    final parsed = await decodeLargeFrame(raw);
    final snapshot = parsed.updates.first as Shell;
    expect(
      snapshot.threads.values.every((s) => s.preview.length <= 101),
      isTrue,
    );
    final detail = detailFixture('test', 't0', count: 2);
    detail['projection']['visibleTurnItems'][0]['item']['type'] = 'unknown';
    expect(Transcript(detail).rows.values.first.text, contains('电脑'));
  });
}
