import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/data/local_store.dart';
import 'package:ice_code_mobile/protocol/gateway.dart';
import 'package:ice_code_mobile/protocol/session.dart';

import 'connection_test.dart' show MemoryVault, until;
import 'recovery_test.dart' show DelayedGateway;
import 'support/ice_server.dart';

class _DelayedWrite extends MemoryCipherLocalStore {
  final started = Completer<void>();
  final resumeWrite = Completer<void>();

  @override
  Future<void> savePendingSend({
    required PendingSendRecord record,
    required Uint8List cipherKey,
  }) async {
    if (record.phase == PendingSendPhase.inFlight) {
      started.complete();
      await resumeWrite.future;
    }
    await super.savePendingSend(record: record, cipherKey: cipherKey);
  }
}

class _DelayedDownload extends HttpGateway {
  final started = Completer<void>();
  final response = Completer<Uint8List>();

  @override
  Future<Uint8List> downloadAssetBytes(
    Credential key,
    String relativeUrl, {
    int maxBytes = 20 * 1024 * 1024,
  }) {
    started.complete();
    return response.future;
  }
}

void main() {
  late IceServer host;
  late MemoryVault vault;
  late Connection conn;

  setUp(() async {
    host = IceServer()..allowOperate = true;
    await host.start();
    vault = MemoryVault();
  });
  tearDown(() async {
    conn.dispose();
    await host.close();
  });

  Future<void> open([Connection? custom]) async {
    conn = custom ?? Connection(vault);
    await conn.pair(PairingLink.parse(host.link));
    await until(() => conn.ready);
    conn.openThread('t0');
    await until(() => conn.canOperateThread);
  }

  Future<Uint8List> image({Gateway? gateway}) => conn.assetCache.loadAttachment(
    connectionId: conn.current!.id,
    environmentId: conn.environments!.active,
    credential: conn.current!,
    gateway: gateway ?? conn.activeGateway!,
    rpc: conn.activeRpc!,
    attachmentId: 'attachment-a',
  );

  Iterable<String> events() => conn.diagnostics.records.map((r) => r.operation);

  for (final seconds in [12, 119, 120, 299, 300]) {
    test('计时器未执行，回前台按包含休眠的 $seconds 秒复核连接与缓存', () async {
      host.threadSnapshotPagination = true;
      host.customShellEvent = shellFixture('Windows', 12, sequence: 20)
        ..['epoch'] = 'directory-epoch';
      host.customThreads['t0'] = detailFixture('Windows', 't0', sequence: 12)
        ..['epoch'] = 'detail-epoch';
      await open();
      await image();
      final space = conn.workspace;
      final directory = space.directory.value;
      final detail = space.detail.value;
      space.remember('t0', 260, itemKey: (source: 't0', item: 'i1'));
      conn.updateDraft('t0', (d) => d.copyWith(text: '保留这段草稿'));
      conn.onAppInactive();
      expect(conn.canOperateThread, isTrue);
      expect(conn.inBackground, isFalse);
      conn.scheduleBackgroundPause();
      conn.scheduleBackgroundPause();
      expect(
        events().where((op) => op == 'lifecycle.background'),
        hasLength(1),
      );
      expect(conn.canOperateThread, isFalse);
      expect(conn.subscriptions, 3);
      conn.resume(elapsed: Duration(seconds: seconds));
      conn.resume(elapsed: const Duration(seconds: 500));
      expect(conn.viewLocked, isTrue);
      expect(conn.canOperateThread, isFalse);
      expect(conn.subscriptions, seconds < 120 ? 3 : 0);
      expect(space.directory.value, seconds < 300 ? same(directory) : isNull);
      expect(space.detail.value, seconds < 300 ? same(detail) : isNull);
      expect(conn.assetCache.entryCount, seconds < 300 ? 1 : 0);
      expect(conn.threadId, 't0');
      await until(() => conn.canOperateThread);
      expect(host.connects, seconds < 120 ? 1 : 2);
      expect(conn.subscriptions, 3);
      expect(host.tags.contains('server.probe'), seconds < 120);
      expect(events().contains('ws.background_deadline'), seconds >= 120);
      expect(events().contains('cache.expired'), seconds >= 300);
      expect(events(), contains('recovery.completed'));
      expect(space.position('t0'), 260);
      expect(space.anchor('t0')?.itemKey, (source: 't0', item: 'i1'));
      expect(conn.draftFor('t0').text, '保留这段草稿');
      expect(host.historyRequests, isEmpty);
      final useDelta = seconds >= 120 && seconds < 300;
      expect(
        host.shellSubscriptionPayload!['afterSequence'],
        useDelta ? 20 : null,
      );
      expect(
        host.shellSubscriptionPayload!['epoch'],
        useDelta ? 'directory-epoch' : null,
      );
      expect(
        host.threadSubscriptionPayload!['afterSequence'],
        useDelta ? 12 : null,
      );
      expect(
        host.threadSubscriptionPayload!['epoch'],
        useDelta ? 'detail-epoch' : null,
      );
      expect(host.threadSubscriptionPayload!['acceptBoundedSnapshot'], isTrue);
      expect(
        conn.diagnostics.records
            .singleWhere((r) => r.operation == 'lifecycle.resume')
            .elapsedMs,
        seconds * 1000,
      );
    });
  }

  test('后台两个计时器独立释放，恢复前保留 ID 和阅读锚点', () async {
    await open(
      Connection(
        vault,
        backgroundGrace: const Duration(milliseconds: 60),
        maxIdle: const Duration(milliseconds: 350),
      ),
    );
    conn.workspace.remember('t0', 180);
    await image();
    conn.scheduleBackgroundPause();
    await until(() => conn.phase == Phase.paused);
    expect(conn.activeRpc, isNull);
    expect(conn.activeGateway, isNull);
    expect(conn.workspace.detail.value, isNotNull);
    expect(conn.assetCache.entryCount, 1);
    conn.scheduleBackgroundPause();
    await until(() => conn.workspace.directory.value == null);
    expect(conn.assetCache.entryCount, 0);
    expect(conn.threadId, 't0');
    expect(conn.workspace.position('t0'), 180);
    expect(host.connects, 1);
    conn.resume();
    await until(() => conn.canOperateThread);
    expect(events().where((op) => op == 'cache.expired'), hasLength(1));
  });

  for (final queued in [false, true]) {
    test(queued ? '进入后台取消已排队重试' : '后台提前断线保留缓存，直至回前台才恢复', () async {
      await open(
        Connection(vault, retryDelay: (_) => const Duration(milliseconds: 200)),
      );
      if (!queued) conn.scheduleBackgroundPause();
      await host.disconnect();
      if (queued) {
        await until(() => conn.phase == Phase.retrying);
        conn.scheduleBackgroundPause();
      }
      await until(() => conn.phase == Phase.paused);
      await Future<void>.delayed(const Duration(milliseconds: 310));
      expect(host.connects, 1);
      expect(conn.subscriptions, 0);
      expect(conn.workspace.detail.value, isNotNull);
      expect(
        events(),
        containsAll(['ws.transport_closed', 'retry.background_suppressed']),
      );
      conn.resume(elapsed: const Duration(seconds: 119));
      await until(() => conn.canOperateThread);
      expect(host.connects, 2);
      expect(events(), isNot(contains('ws.background_deadline')));
    });
  }

  test('探活无响应仅重建一次，重复 resume 不创建并发订阅', () async {
    await open(
      Connection(vault, probeTimeout: const Duration(milliseconds: 350)),
    );
    host.ignoreProbe = true;
    conn.scheduleBackgroundPause();
    conn.resume();
    await until(() => host.tags.contains('server.probe'));
    conn.resume();
    await until(() => conn.canOperateThread);
    expect(host.connects, 2);
    expect(host.tags.where((tag) => tag == 'server.probe'), hasLength(1));
    expect(events(), contains('ws.probe_failed'));
    expect(conn.subscriptions, 3);
  });

  test('探活期间收到断线通知，立即重建一次且不再排队重试', () async {
    await open(
      Connection(vault, retryDelay: (_) => const Duration(seconds: 30)),
    );
    host.ignoreProbe = true;
    conn.scheduleBackgroundPause();
    conn.resume();
    await until(() => host.tags.contains('server.probe'));
    await host.disconnect();
    await until(() => conn.canOperateThread);
    expect(host.connects, 2);
    expect(conn.subscriptions, 3);
    expect(events(), contains('recovery.transport_lost'));
    expect(events(), isNot(contains('retry.scheduled')));
    expect(events().where((op) => op == 'recovery.completed'), hasLength(1));
  });

  test('带着卡住的目录订阅回前台，只重建一次', () async {
    host.ignoreShell = true;
    conn = Connection(vault, probeTimeout: const Duration(milliseconds: 240));
    await conn.pair(PairingLink.parse(host.link));
    await until(() => host.shellSubscriptionPayload != null);
    expect(conn.phase, Phase.syncing);
    conn.scheduleBackgroundPause();
    host.ignoreShell = false;
    conn.resume();
    conn.resume();
    await until(() => conn.ready);
    expect(host.connects, 2);
    expect(conn.subscriptions, 2);
    expect(events(), contains('recovery.stalled'));
  });

  test('认证卡住后回前台，旧请求的迟到 401 不得撤销恢复后的配对', () async {
    await open();
    final key = conn.current!;
    conn.dispose();
    final delayed = DelayedGateway();
    var first = true;
    conn = Connection(
      vault,
      probeTimeout: const Duration(milliseconds: 220),
      createGateway: () {
        if (!first) return HttpGateway();
        first = false;
        return delayed;
      },
    )..profiles.add(key);
    final pending = conn.activate(key);
    conn.scheduleBackgroundPause();
    conn.resume();
    await until(() => conn.ready);
    delayed.response.completeError(const IceError('失效', status: 401));
    await pending;
    expect(conn.current, same(key));
    expect(conn.ready, isTrue);
    expect(events(), contains('recovery.stalled'));
  });

  test('目录先就绪时详情写入继续冻结，详情同步完成后解锁', () async {
    await open();
    conn.updateDraft('t0', (d) => d.copyWith(text: '等待详情'));
    conn.scheduleBackgroundPause();
    host.deferThreadSync = true;
    host.customThreads['t0'] = detailFixture('最新', 't0', sequence: 8);
    conn.resume(elapsed: const Duration(seconds: 120));
    await until(() => conn.workspace.detail.value?.sequence == 8);
    expect(conn.canOperate, isTrue);
    expect(conn.canOperateThread, isFalse);
    await expectLater(
      conn.sendMessage(targetThreadId: 't0', draftKey: 't0'),
      throwsA(isA<IceError>()),
    );
    expect(host.dispatchedCommands, isEmpty);
    host.threadSocket!.add(
      chunk(host.threadSubscription!, {'kind': 'synchronized'}),
    );
    await until(() => conn.canOperateThread);
    expect(conn.draftFor('t0').text, '等待详情');
  });

  test('本地写入期间进入后台，未发出的消息保留为草稿且不自动重发', () async {
    final store = _DelayedWrite();
    await open(Connection(vault, localStore: store));
    conn.updateDraft('t0', (draft) => draft.copyWith(text: '留在草稿'));
    final send = conn.sendMessage(targetThreadId: 't0', draftKey: 't0');
    await store.started.future;
    conn.scheduleBackgroundPause();
    store.resumeWrite.complete();
    await expectLater(send, throwsA(isA<IceError>()));
    conn.resume(elapsed: const Duration(seconds: 120));
    await until(() => conn.canOperateThread);
    expect(host.dispatchedCommands, isEmpty);
    expect(conn.pendingSends, isEmpty);
    expect(conn.draftFor('t0').text, '留在草稿');
  });

  test('连接总时限到达时即使网关仍未返回也结束调用，迟到结果失效', () async {
    await open();
    final key = conn.current!;
    conn.dispose();
    final delayed = DelayedGateway();
    conn = Connection(
      vault,
      connectionTimeout: const Duration(milliseconds: 150),
      retryDelay: (_) => const Duration(seconds: 30),
      createGateway: () => delayed,
    )..profiles.add(key);
    await conn.activate(key).timeout(const Duration(seconds: 3));
    expect(conn.phase, Phase.retrying);
    expect(events(), contains('connection.deadline'));
    delayed.response.completeError(const IceError('失效', status: 401));
    await Future<void>.delayed(Duration.zero);
    expect(vault.data, [key]);
    expect(conn.phase, Phase.retrying);
  });

  test('缺少 epoch 时重取完整窗口，低序号首帧必须替换缓存', () async {
    host.customShellEvent = shellFixture('之前', 12, sequence: 28);
    host.customThreads['t0'] = detailFixture('之前', 't0', sequence: 35);
    await open();
    conn.scheduleBackgroundPause();
    host.customShellEvent = shellFixture('重启', 12, sequence: 1);
    host.customThreads['t0'] = detailFixture('重启', 't0', sequence: 1);
    conn.resume(elapsed: const Duration(seconds: 121));
    await until(() => conn.canOperateThread);
    expect(
      host.shellSubscriptionPayload!.containsKey('afterSequence'),
      isFalse,
    );
    expect(
      host.threadSubscriptionPayload!.containsKey('afterSequence'),
      isFalse,
    );
    expect(conn.workspace.directory.value!.sequence, 1);
    expect(conn.workspace.detail.value!.sequence, 1);
    expect(conn.workspace.detail.value!.messages['m1']!.text, contains('重启'));
  });

  test('连接释放后目录和详情各自续传增量，失效时只重取详情', () async {
    host.customShellEvent = shellFixture('Windows', 12)..['epoch'] = 'shell-1';
    host.customThreads['t0'] = detailFixture('Windows', 't0')
      ..['epoch'] = 'thread-1';
    host.threadSnapshotPagination = true;
    await open();
    final original = conn.workspace.detail.value!.messages['m1']!.text;
    conn.scheduleBackgroundPause();
    host.customShellEvent = {
      'kind': 'delta',
      'epoch': 'shell-1',
      'prevSequence': 1,
      'sequence': 5,
      'changes': [
        {'kind': 'thread.removed', 'location': 'active', 'threadId': 't2'},
      ],
    };
    host.customThreads['t0'] = {
      'kind': 'delta',
      'threadId': 't0',
      'epoch': 'thread-1',
      'prevSequence': 1,
      'sequence': 6,
      'changes': [
        {
          'type': 'message.text-appended',
          'messageId': 'm1',
          'itemId': 'i1',
          'baseRevision': 0,
          'revision': 1,
          'textDelta': '续传',
        },
      ],
    };
    conn.resume(elapsed: const Duration(seconds: 125));
    await until(() => conn.threadReady);
    expect(conn.workspace.directory.value!.sequence, 5);
    expect(conn.workspace.directory.value!.threads.containsKey('t2'), isFalse);
    expect(conn.workspace.detail.value!.messages['m1']!.text, '$original续传');
    final shellSub = host.shellSubscription;
    final threadSub = host.threadSubscription!;
    host.customThreads['t0'] = detailFixture('恢复', 't0', sequence: 9);
    host.threadSocket!.add(chunk(threadSub, {'kind': 'snapshot-required'}));
    await until(
      () => conn.threadReady && conn.workspace.detail.value?.sequence == 9,
    );
    expect(host.connects, 2);
    expect(host.shellSubscription, shellSub);
    expect(host.threadSubscription, isNot(threadSub));
    expect(
      host.threadSubscriptionPayload!.containsKey('afterSequence'),
      isFalse,
    );
    expect(host.threadSubscriptionPayload!['acceptBoundedSnapshot'], isTrue);
    expect(host.historyRequests, isEmpty);
  });

  test('内存压力优先释放图片，再回收快照', () async {
    await open();
    await image();
    conn.scheduleBackgroundPause();
    conn.onMemoryPressure();
    expect(conn.assetCache.currentBytes, 0);
    expect(conn.workspace.detail.value, isNotNull);
    expect(conn.subscriptions, 3);
    conn.onMemoryPressure();
    expect(conn.workspace.detail.value, isNull);
    expect(conn.subscriptions, 0);
    expect(conn.threadId, 't0');
    conn.resume();
    await until(() => conn.threadReady);
  });

  test('短暂停留期间撤销授权，清空快照和配对，迟到图片不得回填', () async {
    await open();
    final delayed = _DelayedDownload();
    addTearDown(delayed.close);
    final request = image(gateway: delayed);
    await delayed.started.future;
    conn.scheduleBackgroundPause();
    host.revoked = true;
    conn.resume();
    await until(() => conn.phase == Phase.pairing);
    delayed.response.complete(onePixelPng);
    await expectLater(request, throwsA(isA<IceError>()));
    expect(conn.assetCache.entryCount, 0);
    expect(conn.workspace.directory.value, isNull);
    expect(conn.workspace.detail.value, isNull);
    expect(conn.threadId, isNull);
    expect(vault.data, isEmpty);
    expect(events(), contains('auth.expired'));
    expect(events(), isNot(contains('ws.probe_failed')));
  });

  test('权限收紧后清除原视图与图片，按只读授权重新同步', () async {
    await open();
    await image();
    final revision = conn.privacyRevision;
    conn.scheduleBackgroundPause();
    host.allowOperate = false;
    conn.resume();
    expect(conn.viewLocked, isTrue);
    await until(() => conn.ready);
    expect(conn.privacyRevision, greaterThan(revision));
    expect(conn.assetCache.entryCount, 0);
    expect(conn.workspace.detail.value, isNull);
    expect(events(), contains('auth.permissions'));
    expect(conn.canOperate, isFalse);
    conn.openThread('t0');
    await until(() => conn.threadReady);
    expect(conn.canOperateThread, isFalse);
    expect(vault.data, hasLength(1));
  });

  test('后台活动环境变化，即使同一会话 ID 也不复用内容和草稿', () async {
    await open();
    await image();
    conn.updateDraft('t0', (d) => d.copyWith(text: '旧环境'));
    conn.workspace.remember('t0', 220);
    conn.scheduleBackgroundPause();
    host.active = ubuntu;
    conn.resume();
    await until(() => conn.ready);
    expect(conn.environments!.active, ubuntu);
    expect(
      conn.workspace.directory.value!.threads['t0']!.title,
      contains('Ubuntu'),
    );
    expect(conn.workspace.detail.value, isNull);
    expect(conn.workspace.position('t0'), 0);
    expect(conn.assetCache.currentBytes, 0);
    expect(conn.draftFor('t0').text, isEmpty);
    expect(conn.subscriptions, 2);
  });
}
