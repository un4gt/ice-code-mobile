import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';

import 'connection_test.dart' show MemoryVault, until;
import 'support/ice_server.dart';

void main() {
  test('同一批次的 queued_turn 以最终轮次状态决定可见性，显式可见标志优先', () {
    const queued = {
      'id': 'r2',
      'threadId': 't0',
      'userMessageId': 'm2',
      'status': 'queued',
      'queuePosition': 1,
    };
    final initial = Transcript(
      detailFixture('Win', 't0', count: 0, runs: [queued]),
    );
    const prompt = {
      'type': 'turn-item.updated',
      'payload': {
        'id': 'prompt',
        'threadId': 't0',
        'runId': 'r2',
        'type': 'user_message',
        'messageId': 'm2',
        'inputIntent': 'queued_turn',
        'text': 'CLI 消息',
      },
    };
    final started = {
      'type': 'run.updated',
      'payload': {...queued, 'status': 'running'},
    };
    Transcript apply(List<Json> changes) => initial
        .applyDelta(
          ThreadDelta(
            sequence: 2,
            prevSequence: 1,
            threadId: 't0',
            changes: changes,
          ),
        )
        .transcript;
    expect(apply([prompt]).rows, isEmpty);
    for (final changes in [
      [prompt, started],
      [started, prompt],
    ]) {
      final next = apply(changes);
      expect(next.activeRun?.id, 'r2');
      expect(next.queuedRuns, isEmpty);
      expect(next.rows.values.single.text, 'CLI 消息');
    }
    expect(
      apply([
        {...prompt, 'visible': false},
        started,
      ]).rows,
      isEmpty,
    );
    expect(
      apply([
        {...prompt, 'visible': true},
      ]).rows,
      hasLength(1),
    );
  });

  test('常驻后台解码 Isolate 连续处理 25 帧大快照并严格保序', () async {
    final futures = <Future<Frame>>[
      for (var seq = 1; seq <= 25; seq++)
        decodeLargeFrame(
          chunk(
            's1',
            shellFixture('Batch', 4, sequence: seq, latest: 'x' * 140000),
          ),
          topicTag: 'orchestration.subscribeShell',
        ),
    ];
    final frames = await Future.wait(futures);
    expect(frames.length, 25);
    for (var i = 0; i < 25; i++) {
      final shell = frames[i].updates.single as Shell;
      expect(shell.sequence, i + 1);
    }
  });

  test('ShellDelta 原子批次合并项目/会话增删改与归档，并识别重复和断层', () {
    final baseRaw = shellFixture('Win', 3, sequence: 100);
    final base = Shell(
      baseRaw['snapshot'] as Map<String, dynamic>,
      epoch: 'ep-1',
    );
    expect(base.sequence, 100);
    expect(base.epoch, 'ep-1');
    expect(base.threads.keys, containsAll(['t0', 't1', 't2']));

    final deltaFrame = Frame.decode(
      jsonEncode({
        '_tag': 'Chunk',
        'requestId': 's2',
        'values': [
          {
            'kind': 'delta',
            'epoch': 'ep-1',
            'prevSequence': 100,
            'sequence': 105,
            'changes': [
              {
                'kind': 'thread.updated',
                'location': 'active',
                'thread': {
                  'id': 't99',
                  'projectId': 'p9',
                  'title': '新项目中的会话（乱序先到）',
                  'status': 'running',
                  'providerInstanceId': 'codex',
                  'modelSelection': {
                    'instanceId': 'codex',
                    'model': 'gpt-5.4',
                    'options': [],
                  },
                  'runtimeMode': 'approval-required',
                  'interactionMode': 'default',
                  'updatedAt': '2026-12-28T14:00:00Z',
                  'latestVisibleMessage': {'text': '流式启动预览'},
                },
              },
              {
                'kind': 'project.updated',
                'project': {
                  'id': 'p9',
                  'title': 'New Project',
                  'workspaceRoot': '/repo/new',
                },
              },
              {
                'kind': 'thread.updated',
                'location': 'archive',
                'thread': {
                  'id': 't1',
                  'projectId': 'p1',
                  'title': '归档会话 t1',
                  'archivedAt': '2026-12-28T14:01:00Z',
                },
              },
              {
                'kind': 'thread.removed',
                'location': 'active',
                'threadId': 't2',
              },
            ],
          },
        ],
      }),
      topicTag: 'orchestration.subscribeShell',
    );

    final delta = deltaFrame.updates.single as ShellDelta;
    final applied = base.applyDelta(delta);
    expect(applied.outcome, DeltaOutcome.applied);
    final next = applied.shell;
    expect(next.sequence, 105);
    expect(next.projects.containsKey('p9'), isTrue);
    expect(next.threads.containsKey('t99'), isTrue);
    expect(next.threads['t99']!.running, isTrue);
    expect(next.threads.containsKey('t1'), isFalse);
    expect(next.archivedIds.contains('t1'), isTrue);
    expect(next.threads.containsKey('t2'), isFalse);

    // 重复批次忽略
    final dup = next.applyDelta(delta);
    expect(dup.outcome, DeltaOutcome.ignoredDuplicate);

    // 序列断层触发重同步
    final gap = next.applyDelta(
      ShellDelta(
        prevSequence: 108,
        sequence: 110,
        epoch: 'ep-1',
        changes: const [],
      ),
    );
    expect(gap.outcome, DeltaOutcome.resyncRequired);

    // Epoch 变更触发重同步
    final epochChanged = next.applyDelta(
      ShellDelta(
        prevSequence: 105,
        sequence: 106,
        epoch: 'ep-2',
        changes: const [],
      ),
    );
    expect(epochChanged.outcome, DeltaOutcome.resyncRequired);
  });

  test('ThreadDelta 支持流式 message.text-appended、思考与命令输出增量、审批状态清除及修订号校验', () {
    final initEvent = detailFixture('Win', 't0', count: 2, sequence: 50);
    initEvent['epoch'] = 'ep-thread';
    var transcript = Transcript(initEvent);
    expect(transcript.sequence, 50);
    expect(transcript.rows.length, 2);

    // 1. 新增运行 + 空思考条目 + 空流式回复 + 待审批请求
    final step1 = ThreadDelta.fromJson({
      'kind': 'delta',
      'epoch': 'ep-thread',
      'threadId': 't0',
      'prevSequence': 50,
      'sequence': 54,
      'changes': [
        {
          'type': 'run.created',
          'payload': {
            'id': 'run-2',
            'threadId': 't0',
            'ordinal': 2,
            'providerInstanceId': 'codex',
            'modelSelection': {'instanceId': 'codex', 'model': 'gpt-5.4'},
            'runtimeMode': 'approval-required',
            'interactionMode': 'default',
            'status': 'running',
            'userMessageId': 'm0',
          },
        },
        {
          'type': 'turn-item.updated',
          'payload': {
            'id': 'run-2:reason-1',
            'threadId': 't0',
            'runId': 'run-2',
            'type': 'reasoning',
            'title': '思考中',
            'text': '',
            'status': 'running',
            'streaming': true,
          },
        },
        {
          'type': 'turn-item.updated',
          'payload': {
            'id': 'run-2:cmd-1',
            'threadId': 't0',
            'runId': 'run-2',
            'type': 'command_execution',
            'input': 'cargo test',
            'output': '',
            'status': 'running',
          },
        },
        {
          'type': 'message.updated',
          'payload': {
            'id': 'm-stream',
            'threadId': 't0',
            'runId': 'run-2',
            'role': 'assistant',
            'createdBy': 'agent',
            'creationSource': 'provider',
            'text': '你好',
            'streaming': true,
            'attachments': [],
          },
        },
        {
          'type': 'turn-item.updated',
          'payload': {
            'id': 'message:m-stream',
            'threadId': 't0',
            'runId': 'run-2',
            'messageId': 'm-stream',
            'type': 'assistant_message',
            'text': '你好',
            'status': 'running',
            'streaming': true,
          },
        },
        {
          'type': 'runtime-request.updated',
          'payload': {
            'id': 'req-1',
            'kind': 'command',
            'status': 'pending',
            'responseCapability': {'type': 'live'},
          },
        },
        {
          'type': 'turn-item.updated',
          'payload': {
            'id': 'item-req-1',
            'threadId': 't0',
            'runId': 'run-2',
            'requestId': 'req-1',
            'type': 'approval_request',
            'prompt': '允许执行 cargo test？',
            'status': 'running',
            'options': [
              {'decision': 'accept', 'label': '允许'},
              {'decision': 'decline', 'label': '拒绝'},
            ],
          },
        },
      ],
    });

    final res1 = transcript.applyDelta(step1);
    expect(res1.outcome, DeltaOutcome.applied);
    transcript = res1.transcript;
    expect(transcript.activeRun?.id, 'run-2');
    expect(transcript.pendingApprovals.length, 1);
    expect(
      transcript.rows[(source: 't0', item: 'run-2:reason-1')]!.text,
      '思考中',
    );

    // 2. 流式追加正文 + 思考内容（不应残留“思考中”前缀）+ 终端输出 + 审批完成
    final step2 = ThreadDelta.fromJson({
      'kind': 'delta',
      'epoch': 'ep-thread',
      'threadId': 't0',
      'prevSequence': 54,
      'sequence': 58,
      'changes': [
        {
          'type': 'turn-item.text-appended',
          'itemId': 'run-2:reason-1',
          'field': 'text',
          'baseRevision': 0,
          'revision': 1,
          'textDelta': '先核对增量游标，',
        },
        {
          'type': 'turn-item.text-appended',
          'itemId': 'run-2:reason-1',
          'field': 'text',
          'baseRevision': 1,
          'revision': 2,
          'textDelta': '再验证回退快照。',
          'streaming': false,
          'status': 'completed',
        },
        {
          'type': 'turn-item.text-appended',
          'itemId': 'run-2:cmd-1',
          'field': 'output',
          'baseRevision': 0,
          'revision': 1,
          'textDelta': 'test result: ok. 12 passed\n',
          'status': 'completed',
        },
        {
          'type': 'message.text-appended',
          'messageId': 'm-stream',
          'baseRevision': 0,
          'revision': 1,
          'textDelta': '，增量协议',
          'streaming': true,
        },
        {
          'type': 'message.text-appended',
          'messageId': 'm-stream',
          'baseRevision': 1,
          'revision': 2,
          'textDelta': '已就绪！',
          'streaming': false,
        },
        {
          'type': 'runtime-request.updated',
          'payload': {
            'id': 'req-1',
            'kind': 'command',
            'status': 'resolved',
            'responseCapability': {'type': 'live'},
          },
        },
      ],
    });

    final res2 = transcript.applyDelta(step2);
    expect(res2.outcome, DeltaOutcome.applied);
    transcript = res2.transcript;
    expect(transcript.messages['m-stream']!.text, '你好，增量协议已就绪！');
    expect(
      transcript.rows[(source: 't0', item: 'message:m-stream')]!.text,
      '你好，增量协议已就绪！',
    );
    expect(
      transcript.rows[(source: 't0', item: 'message:m-stream')]!.streaming,
      isFalse,
    );
    expect(
      transcript.rows[(source: 't0', item: 'run-2:reason-1')]!.text,
      '先核对增量游标，再验证回退快照。',
    );
    expect(
      transcript.rows[(source: 't0', item: 'run-2:cmd-1')]!.output,
      'test result: ok. 12 passed\n',
    );
    expect(transcript.pendingApprovals, isEmpty);

    // 3. 修订号不连续（包括漏掉首帧 baseRevision=0 直接收到 baseRevision=1）时要求重同步，绝不错误拼接
    final badRev = ThreadDelta.fromJson({
      'kind': 'delta',
      'epoch': 'ep-thread',
      'threadId': 't0',
      'prevSequence': 58,
      'sequence': 59,
      'changes': [
        {
          'type': 'message.text-appended',
          'messageId': 'm-stream',
          'baseRevision': 9,
          'revision': 10,
          'textDelta': '错位片段',
        },
      ],
    });
    expect(transcript.applyDelta(badRev).outcome, DeltaOutcome.resyncRequired);

    final missedFirstAppend = ThreadDelta.fromJson({
      'kind': 'delta',
      'epoch': 'ep-thread',
      'threadId': 't0',
      'prevSequence': 58,
      'sequence': 59,
      'changes': [
        {
          'type': 'message.text-appended',
          'messageId': 'm0',
          'baseRevision': 1,
          'revision': 2,
          'textDelta': '漏掉0->1直接到1->2',
        },
      ],
    });
    expect(
      transcript.applyDelta(missedFirstAppend).outcome,
      DeltaOutcome.resyncRequired,
    );
  });

  test('Connection 接收增量流并在单订阅序列断层时局部自愈而不中断整条连接', () async {
    final host = IceServer();
    await host.start();
    final vault = MemoryVault();
    final connection = Connection(vault);
    addTearDown(() async {
      connection.dispose();
      await host.close();
    });

    await connection.pair(PairingLink.parse(host.link));
    await until(() => connection.ready);
    connection.openThread('t0');
    await until(() => connection.workspace.detail.value != null);

    final ws = host.sockets.single;
    final shellSubBefore = host.shellSubscription!;
    final threadSubBefore = host.threadSubscription!;
    final initialConnects = host.connects;

    // 推送一条合法的 ShellDelta 更新 t0 标题
    ws.add(
      chunk(shellSubBefore, {
        'kind': 'delta',
        'prevSequence': 1,
        'sequence': 2,
        'changes': [
          {
            'kind': 'thread.updated',
            'location': 'active',
            'thread': {
              'id': 't0',
              'projectId': 'p0',
              'title': '通过增量更新的标题',
              'status': 'running',
              'providerInstanceId': 'codex',
              'modelSelection': {
                'instanceId': 'codex',
                'model': 'gpt-5.4',
                'options': [],
              },
              'runtimeMode': 'approval-required',
              'interactionMode': 'default',
              'updatedAt': '2026-12-28T15:00:00Z',
              'latestVisibleMessage': {'text': '增量摘要'},
            },
          },
        ],
      }),
    );
    await until(
      () =>
          connection.workspace.directory.value?.threads['t0']?.title ==
          '通过增量更新的标题',
    );
    expect(connection.workspace.directory.value!.sequence, 2);

    // 推送一条合法的 ThreadDelta 流式追加 m1 正文
    final oldM1 = connection.workspace.detail.value!.messages['m1']!.text;
    ws.add(
      chunk(threadSubBefore, {
        'kind': 'delta',
        'threadId': 't0',
        'prevSequence': 1,
        'sequence': 3,
        'changes': [
          {
            'type': 'message.text-appended',
            'messageId': 'm1',
            'itemId': 'i1',
            'baseRevision': 0,
            'revision': 1,
            'textDelta': '【流式新增】',
            'streaming': true,
          },
        ],
      }),
    );
    await until(
      () =>
          connection.workspace.detail.value!.messages['m1']!.text ==
          '$oldM1【流式新增】',
    );
    expect(
      connection.workspace.detail.value!.rows[(source: 't0', item: 'i1')]!.text,
      '$oldM1【流式新增】',
    );

    // 模拟 ThreadDelta 序列断层 -> 仅重订阅 Thread，不重连整条 WebSocket，Shell 保持原订阅！
    host.customThreads['t0'] = detailFixture(
      'Resynced',
      't0',
      count: 2,
      sequence: 10,
      text: '局部重同步恢复成功',
    );
    ws.add(
      chunk(threadSubBefore, {
        'kind': 'delta',
        'threadId': 't0',
        'prevSequence': 8,
        'sequence': 10,
        'changes': const [],
      }),
    );
    await until(
      () =>
          connection.workspace.detail.value?.sequence == 10 &&
          connection.workspace.detail.value!.messages['m1']!.text ==
              '局部重同步恢复成功',
    );
    expect(host.connects, initialConnects);
    expect(host.shellSubscription, shellSubBefore);
    expect(host.threadSubscription, isNot(threadSubBefore));
    expect(connection.ready, isTrue);
  });
}
