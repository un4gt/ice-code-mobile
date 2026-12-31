import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';

import 'connection_test.dart' show MemoryVault, until;
import 'support/ice_server.dart';

Json boundedSnapshot({int sequence = 7, String text = '最新'}) {
  final event = detailFixture(
    'Win',
    't0',
    count: 1,
    text: text,
    sequence: sequence,
    runs: [
      {'id': 'active', 'threadId': 't0', 'ordinal': 9, 'status': 'running'},
    ],
  );
  event.addAll({
    'epoch': 'epoch',
    'historyCursor': 'opaque+cursor=/1',
    'hasMoreHistory': true,
    'latestLocalTurnOrdinal': 9,
    'turnItemsOmitLocalVisible': true,
  });
  final projection = event['projection'] as Json;
  projection['turnItems'] = [];
  return event;
}

Json historyPage({String? nextCursor}) => {
  'snapshotSequence': 99,
  'nextCursor': nextCursor,
  'hasMoreHistory': nextCursor != null,
  'items': [
    {
      'sourceThreadId': 'parent',
      'sourceItemId': 'i0',
      'position': 0,
      'item': {'type': 'user_message', 'messageId': 'prior', 'revision': 4},
    },
    {
      'sourceThreadId': 't0',
      'sourceItemId': 'tool',
      'position': 1,
      'item': {
        'type': 'command_execution',
        'input': 'dir',
        'output': '…',
        'iceTruncated': true,
      },
    },
    {
      'sourceThreadId': 't0',
      'sourceItemId': 'i0',
      'position': 2,
      'item': {'type': 'user_message', 'messageId': 'm0', 'text': '旧版本'},
    },
  ],
  'messages': [
    {'id': 'prior', 'text': '之前'},
    {'id': 'm0', 'text': '旧版本'},
  ],
  'runs': [
    {'id': 'old', 'status': 'completed', 'ordinal': 8},
    {'id': 'active', 'status': 'completed', 'ordinal': 9},
  ],
  'subagents': [
    {'id': 'child', 'title': '子任务'},
  ],
};

void main() {
  test('跨来源的同名条目独立追踪修订号，实时重排仍保留已加载的历史前缀', () {
    final page = historyPage();
    final window = Transcript(boundedSnapshot()).prependHistory(page);
    final update = window.applyDelta(
      ThreadDelta(
        prevSequence: 7,
        sequence: 8,
        changes: [
          for (final source in ['parent', 't0'])
            {
              'type': 'turn-item.text-appended',
              'sourceThreadId': source,
              'itemId': 'i0',
              'baseRevision': source == 'parent' ? 4 : 0,
              'textDelta': '+',
            },
          {
            'type': 'turn-item.created',
            'position': 1,
            'payload': {
              'id': 'new',
              'type': 'assistant_message',
              'text': '新消息',
            },
          },
        ],
      ),
    );
    expect(update.outcome, DeltaOutcome.applied);
    expect(update.transcript.rows.values.map((row) => row.text), [
      '之前+',
      'dir',
      '最新+',
      '新消息',
    ]);
  });

  group('WS 历史窗口', () {
    late IceServer host;
    late Connection connection;

    setUp(() async {
      host = IceServer()..threadSnapshotPagination = true;
      await host.start();
      connection = Connection(MemoryVault());
    });
    tearDown(() async {
      connection.dispose();
      await host.close();
    });

    Future<void> open() async {
      await connection.pair(PairingLink.parse(host.link));
      await until(() => connection.ready);
      connection.openThread('t0');
      await until(() => connection.workspace.detail.value != null);
    }

    Future<void> append(int sequence, int baseRevision) async {
      host.sockets.single.add(
        chunk(host.threadSubscription!, {
          'kind': 'delta',
          'epoch': 'epoch',
          'threadId': 't0',
          'prevSequence': sequence,
          'sequence': sequence + 1,
          'changes': [
            {
              'type': 'message.text-appended',
              'messageId': 'm0',
              'itemId': 'i0',
              'baseRevision': baseRevision,
              'revision': baseRevision + 1,
              'textDelta': '+',
            },
          ],
        }),
      );
      await until(
        () => connection.workspace.detail.value?.sequence == sequence + 1,
      );
    }

    test('旧主机使用原有订阅参数，完整快照无需历史请求', () async {
      host.threadSnapshotPagination = false;
      await open();
      expect(host.threadSubscriptionPayload, {
        'threadId': 't0',
        'acceptDeltaV1': true,
        'acceptTextDeltaV1': true,
        'requestCompletionMarker': true,
      });
      await connection.loadEarlierHistory();
      expect(host.historyRequests, isEmpty);
    });

    test('紧凑首屏与历史分页保留实时版本、增量序号和阅读窗口，单项按需加载', () async {
      host.customThreads['t0'] = boundedSnapshot();
      final pending = Completer<Json>();
      host.historyPages['opaque+cursor=/1'] = pending.future;
      host.historyPages['second'] = historyPage();
      await open();
      expect(host.threadSubscriptionPayload, {
        'threadId': 't0',
        'acceptBoundedSnapshot': true,
        'acceptCompactTurnItems': true,
        'acceptDeltaV1': true,
        'acceptTextDeltaV1': true,
        'requestCompletionMarker': true,
      });
      final source = connection.workspace.detail;
      expect(source.value!.rows.values.single.text, '最新');
      expect(source.value!.latestLocalTurnOrdinal, 9);
      expect(host.historyRequests, isEmpty);
      final first = connection.loadEarlierHistory();
      await connection.loadEarlierHistory();
      await until(() => host.historyRequests.isNotEmpty);
      await append(7, 0);
      pending.complete(historyPage(nextCursor: 'second'));
      await first;
      expect(host.historyRequests.single, {
        'threadId': 't0',
        'cursor': 'opaque+cursor=/1',
      });
      final merged = source.value!;
      expect(merged.sequence, 8);
      expect(merged.historyCursor, 'second');
      expect(merged.rows.values.map((row) => row.text), ['之前', 'dir', '最新+']);
      expect(merged.messages['m0']!.text, '最新+');
      expect(merged.runs.map((run) => run.id), ['old', 'active']);
      expect(merged.activeRun?.id, 'active');
      expect(merged.subagents.single.id, 'child');
      await append(8, 1);
      expect(source.value!.rows.values.last.text, '最新++');
      expect(host.itemRequests, isEmpty);
      const key = (source: 't0', item: 'tool');
      host.fullItems['tool'] = {
        'id': 'tool',
        'threadId': 't0',
        'output': '完整结果',
      };
      expect((await connection.fetchTurnItem(key))['output'], '完整结果');
      expect(host.itemRequests.single, {'threadId': 't0', 'itemId': 'tool'});
      await connection.loadEarlierHistory();
      expect(source.value!.hasMoreHistory, isFalse);
      expect(source.value!.rows.length, 3);
      expect(host.historyRequests.last['cursor'], 'second');
      await connection.loadEarlierHistory();
      expect(host.historyRequests, hasLength(2));
      host.pushThreadUpdate('t0', boundedSnapshot(sequence: 10, text: '替换'));
      await until(() => source.value?.sequence == 10);
      expect(source.value!.rows.values.single.text, '替换');
      expect(source.value!.historyCursor, 'opaque+cursor=/1');
      await append(10, 0);
      expect(source.value!.rows.values.single.text, '替换+');
      expect(host.interrupts, 0);
    });

    test('分页响应不完整时可手动重试，收到 invalid_cursor 后只重订阅一次当前详情', () async {
      host.customThreads['t0'] = boundedSnapshot();
      await open();
      final shell = host.shellSubscription;
      final config = host.configSubscription;
      final original = host.threadSubscription;
      host.historyPages['opaque+cursor=/1'] = {'bad': true};
      await connection.loadEarlierHistory();
      expect(connection.historyError, isNotNull);
      expect(connection.workspace.detail.value?.rows.length, 1);
      expect(host.threadSubscription, original);
      host.historyPages.clear();
      host.customThreads['t0'] = boundedSnapshot(sequence: 12);
      await connection.loadEarlierHistory();
      await until(() => connection.workspace.detail.value?.sequence == 12);
      // The replacement has the same cursor and the server still rejects it.
      // A round trip flushes any automatic requests queued by the snapshot.
      await connection.activeRpc!.probe();
      expect(host.historyRequests, hasLength(2));
      expect(host.interrupts, 1);
      expect(
        host.tags.where((tag) => tag == 'orchestration.subscribeThread'),
        hasLength(2),
      );
      expect(host.threadSubscription, isNot(original));
      expect(
        host.threadSubscriptionPayload!.containsKey('afterSequence'),
        isFalse,
      );
      expect(host.shellSubscription, shell);
      expect(host.configSubscription, config);
      expect(host.connects, 1);
      expect(connection.loadingHistory, isFalse);
      expect(connection.historyError, isNull);
      expect(
        connection.diagnostics.records.map((r) => r.outcome),
        contains('invalid_cursor'),
      );
    });

    test('相同文案、近似错误码、非 Fail 原因均不触发重订阅，只有明确的 code 生效', () async {
      const message = 'History cursor expired, stale or invalid';
      host.customThreads['t0'] = boundedSnapshot();
      await open();
      final original = host.threadSubscription;
      final detail = connection.workspace.detail.value;
      final otherCauses = [
        failCause(message),
        failCause(message, code: 'invalid_history_cursor'),
        failCause(message, code: 'cursor_expired'),
        failCause(message, code: 'unavailable'),
        {
          '_tag': 'Fail',
          'error': {'_tag': 'invalid_cursor', 'message': message},
        },
        {
          '_tag': 'Die',
          'defect': {'code': 'invalid_cursor', 'message': message},
        },
      ];
      for (final cause in otherCauses) {
        host.historyFailureCause = cause;
        await connection.loadEarlierHistory();
        expect(connection.historyError, isNotNull);
        expect(connection.loadingHistory, isFalse);
        expect(connection.workspace.detail.value, same(detail));
      }
      await connection.activeRpc!.probe();
      expect(host.threadSubscription, original);
      expect(host.interrupts, 0);
      expect(host.historyRequests, hasLength(otherCauses.length));

      host.historyFailureCause = [failCause(message, code: 'invalid_cursor')];
      await connection.loadEarlierHistory();
      await until(() => !connection.loadingHistory);
      await connection.activeRpc!.probe();
      expect(host.threadSubscription, isNot(original));
      expect(host.interrupts, 1);
      expect(host.historyRequests, hasLength(otherCauses.length + 1));
      expect(connection.historyError, isNull);
    });

    test('不同 RPC 共用结构化错误码分类，非分页请求不能触发详情重订阅', () async {
      host.allowOperate = true;
      host.customThreads['t0'] = boundedSnapshot();
      await open();
      final rpc = connection.activeRpc!;
      final original = host.threadSubscription;
      for (final code in [
        'invalid_cursor',
        'request_resolved',
        'other',
        null,
      ]) {
        host.failNextCommandCode = code;
        host.failNextCommandMessage = 'Runtime request is no longer pending';
        await expectLater(
          rpc.dispatchCommand({'type': 'thread.pin', 'threadId': 't0'}),
          throwsA(
            isA<IceError>().having(
              (e) => e.code,
              'code',
              code ?? 'rpc_failure',
            ),
          ),
        );
      }
      await rpc.probe();
      expect(host.threadSubscription, original);
      expect(host.interrupts, 0);
      expect(host.historyRequests, isEmpty);
    });

    test('本地缺失或重复游标只报告分页失败，不重订阅', () async {
      host.customThreads['t0'] = boundedSnapshot()..remove('historyCursor');
      await open();
      await connection.loadEarlierHistory();
      expect(connection.historyError, isNotNull);
      expect(host.historyRequests, isEmpty);
      host.pushThreadUpdate('t0', boundedSnapshot(sequence: 8));
      await until(() => connection.workspace.detail.value?.sequence == 8);
      for (final next in [null, '', 'opaque+cursor=/1']) {
        host.historyPages['opaque+cursor=/1'] = historyPage(nextCursor: next)
          ..['hasMoreHistory'] = true;
        await connection.loadEarlierHistory();
        expect(connection.historyError, isNotNull);
        expect(connection.workspace.detail.value!.rows, hasLength(1));
      }
      await connection.activeRpc!.probe();
      expect(host.historyRequests, hasLength(3));
      expect(host.interrupts, 0);
    });

    for (final replacement in ['WS 快照', 'HTTP 快照', '切换会话']) {
      test('$replacement 后忽略旧窗口迟到的 invalid_cursor', () async {
        host.customThreads['t0'] = boundedSnapshot();
        final delayed = Completer<Json>();
        host.historyFailureCause = delayed.future;
        await open();
        final loading = connection.loadEarlierHistory();
        await until(() => host.historyRequests.isNotEmpty);
        switch (replacement) {
          case 'WS 快照':
            host.pushThreadUpdate('t0', boundedSnapshot(text: '新窗口'));
          case 'HTTP 快照':
            host.customThreads['t0'] = boundedSnapshot(text: '新窗口');
            await connection.reconcileCurrentThreadViaHttp();
          case '切换会话':
            connection.openThread('t1');
        }
        await until(
          () =>
              connection.workspace.detail.value != null &&
              !connection.loadingHistory,
        );
        final current = connection.workspace.detail.value;
        final subscription = host.threadSubscription;
        delayed.complete(failCause('已失效', code: 'invalid_cursor'));
        await loading;
        await connection.activeRpc!.probe();
        expect(host.threadSubscription, subscription);
        expect(connection.workspace.detail.value, same(current));
        expect(connection.historyError, isNull);
        expect(connection.loadingHistory, isFalse);
        expect(host.historyRequests, hasLength(1));
      });
    }

    test('完整快照即使复用相同游标也会丢弃上一窗口的延迟分页', () async {
      host.customThreads['t0'] = boundedSnapshot();
      final pending = Completer<Json>();
      host.historyPages['opaque+cursor=/1'] = pending.future;
      await open();
      final loading = connection.loadEarlierHistory();
      await until(() => host.historyRequests.isNotEmpty);
      host.pushThreadUpdate('t0', boundedSnapshot(text: '同游标新快照'));
      await until(
        () =>
            connection.workspace.detail.value!.rows.values.single.text ==
            '同游标新快照',
      );
      pending.complete(historyPage());
      await loading;
      expect(
        connection.workspace.detail.value!.rows.values.single.text,
        '同游标新快照',
      );
      expect(connection.loadingHistory, isFalse);
    });
  });
}
