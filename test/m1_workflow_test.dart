import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/data/local_store.dart';
import 'package:ice_code_mobile/protocol/models.dart';
import 'package:ice_code_mobile/protocol/session.dart';

import 'connection_test.dart' show MemoryVault, until;
import 'support/ice_server.dart';

const _run1 = '11111111-0000-4000-8000-000000000001';
const _run2 = '11111111-0000-4000-8000-000000000002';
const _run3 = '11111111-0000-4000-8000-000000000003';
const _reqApproval = '60000000-0000-4000-8000-000000000001';
const _reqQuestion = '60000000-0000-4000-8000-000000000003';
const _reqAsyncQuestion = '60000000-0000-4000-8000-000000000004';

void main() {
  late IceServer host;
  late MemoryVault vault;
  late Connection connection;

  setUp(() async {
    host = IceServer()..allowOperate = true;
    await host.start();
    vault = MemoryVault();
    connection = Connection(
      vault,
      retryDelay: (_) => const Duration(milliseconds: 20),
    );
  });

  tearDown(() async {
    connection.dispose();
    await host.close();
  });

  Future<void> pairAndWait() async {
    await connection.pair(PairingLink.parse(host.link));
    await until(() => connection.ready);
  }

  test('同步额度只读主机配置，失败和延迟响应不影响运行中的 Antigravity', () async {
    Json antigravity(int percent) => {
      ...defaultProvidersFixture().first,
      'driver': 'antigravity',
      'instanceId': 'antigravity',
      'displayName': 'Antigravity',
      'models': [
        {'slug': 'gemini', 'name': 'Gemini'},
      ],
      'usageLimits': {
        'checkedAt': '2026-12-31T22:43:00Z',
        'windows': [
          {'label': 'Gemini', 'usedPercent': percent},
        ],
      },
    };
    host.customProviders = [antigravity(20), ...defaultProvidersFixture()];
    final snapshot = detailFixture(
      'Win',
      't0',
      count: 1,
      runs: [
        {'id': _run1, 'threadId': 't0', 'status': 'running', 'ordinal': 1},
      ],
    );
    final thread = snapshot['projection']['thread'] as Json;
    thread['providerInstanceId'] = 'antigravity';
    thread['modelSelection'] = {'instanceId': 'antigravity', 'model': 'gemini'};
    host.customThreads['t0'] = snapshot;
    await pairAndWait();
    connection.openThread('t0');
    await until(() => connection.workspace.detail.value?.activeRun != null);
    final workspace = connection.workspace;
    final before = workspace.config.value!;
    final detail = workspace.detail.value;
    expect(detail!.providerInstanceId, 'antigravity');
    expect(before.providers.first.usageWindows.single.usedPercent, 20);
    await expectLater(
      connection.queryAntigravityQuota('antigravity'),
      throwsA(isA<IceError>()),
    );
    expect(host.antigravityActions, isEmpty);

    host.failGetConfig = true;
    await expectLater(
      connection.syncProviderCatalog(),
      throwsA(isA<IceError>()),
    );
    host.failGetConfig = false;
    for (final invalid in [
      {'environment': host.descriptor, 'providers': []},
      {
        'environment': host.descriptor,
        'providers': [<String, dynamic>{}],
      },
      {
        'environment': {...host.descriptor, 'environmentId': ubuntu},
        'providers': defaultProvidersFixture(),
      },
    ]) {
      host.getConfigResponse = invalid;
      await expectLater(
        connection.syncProviderCatalog(),
        throwsA(isA<IceError>()),
      );
      expect(workspace.config.value, same(before));
    }

    host.getConfigResponse = null;
    host.customProviders = [antigravity(42), ...defaultProvidersFixture()];
    await connection.syncProviderCatalog();
    final updated = workspace.config.value!;
    expect(updated.providers, hasLength(3));
    expect(updated.providers.first.usageWindows.single.usedPercent, 42);
    expect(
      updated.providers.first.usageCheckedAt,
      DateTime.utc(2026, 12, 31, 22, 43),
    );
    expect(updated.providers.first.isAvailable, isTrue);

    final delayed = Completer<Json>();
    host.getConfigResponse = delayed.future;
    final request = connection.syncProviderCatalog();
    workspace.applyProviderStatuses(before.providers);
    delayed.complete({
      'environment': host.descriptor,
      'providers': host.customProviders,
    });
    await request;
    expect(workspace.config.value!.providers, same(before.providers));
    expect(workspace.detail.value, same(detail));
    expect(workspace.detail.value!.activeRun!.id, _run1);
    expect(connection.ready, isTrue);
    expect(host.tags.where((tag) => tag == 'server.getConfig'), hasLength(6));
    expect(host.tags, isNot(contains('server.refreshProviders')));
  });

  test('Antigravity 只查询指定 Google 实例，等待新额度和成功回执且不发起全局探测', () async {
    host.allowManageProviders = true;
    host.settings = {
      'providerInstances': {
        'work': {
          'config': {'authMethod': 'oauth-personal'},
        },
        'api': {
          'config': {'authMethod': 'gemini-api-key'},
        },
      },
    };
    List<Json> catalogs(int percent) => [
      for (final id in ['work', 'api'])
        {
          ...defaultProvidersFixture().first,
          'driver': 'antigravity',
          'instanceId': id,
          'usageLimits': {
            'checkedAt': DateTime.utc(2027, 1, 1, 6, percent).toIso8601String(),
            'windows': [
              {'label': 'Gemini', 'usedPercent': id == 'work' ? percent : 10},
            ],
          },
        },
      ...defaultProvidersFixture(),
    ];
    host.customProviders = catalogs(20);
    await pairAndWait();
    expect(connection.canQueryQuota('work'), isTrue);
    expect(connection.canQueryQuota('api'), isFalse);
    expect(connection.canQueryQuota('codex'), isFalse);
    final before = connection.workspace.config.value!;
    await expectLater(
      connection.queryAntigravityQuota('work'),
      throwsA(isA<IceError>()),
    );
    expect(connection.workspace.config.value, same(before));
    expect(connection.queryingQuota('work'), isFalse);
    for (final percent in [21, 22]) {
      host.quotaReplyFirst = percent == 22;
      host.quotaUpdate = catalogs(percent);
      final result = connection.queryAntigravityQuota('work');
      expect(connection.queryingQuota('work'), isTrue);
      await expectLater(
        connection.queryAntigravityQuota('work'),
        throwsA(isA<IceError>()),
      );
      expect(await result, isTrue);
      final providers = connection.workspace.config.value!.providers;
      expect(providers.first.usageWindows.single.usedPercent, percent);
      expect(providers[1].usageWindows.single.usedPercent, 10);
      expect(providers.every((provider) => provider.isAvailable), isTrue);
    }
    expect(host.antigravityActions, hasLength(3));
    expect(
      host.antigravityActions,
      everyElement(
        equals({
          'instanceId': 'work',
          'action': {'operation': 'refreshQuota'},
        }),
      ),
    );
    expect(host.tags, isNot(contains('server.refreshProviders')));
    expect(host.tags, isNot(contains('server.getConfig')));
  });

  test('绕过界面提交裁剪审批或跨会话响应时不发送 RPC', () async {
    host.customThreads['t0'] = detailFixture(
      'Win',
      't0',
      count: 0,
      extraItems: [
        {
          'id': 'a',
          'requestId': _reqApproval,
          'threadId': 't0',
          'type': 'approval_request',
          'status': 'waiting',
          'requestKind': 'command',
          'prompt': 'git status',
          'iceTruncated': true,
          'options': [
            {'decision': 'accept'},
          ],
        },
      ],
      runtimeRequests: [
        {
          'id': _reqApproval,
          'threadId': 't0',
          'kind': 'command',
          'status': 'pending',
          'responseCapability': {'type': 'live'},
        },
      ],
    );
    await pairAndWait();
    connection.openThread('t0');
    await until(() => connection.workspace.detail.value != null);
    for (final id in ['t0', 'other']) {
      await expectLater(
        connection.respondToApproval(
          targetThreadId: id,
          requestId: _reqApproval,
          decision: 'accept',
        ),
        throwsA(isA<IceError>()),
      );
    }
    expect(host.dispatchedCommands, isEmpty);
  });

  test('新建会话默认 approval-required 并携带动态模型参数，拒绝不支持需审批模式的实例 (P0-07)', () async {
    host.customProviders = [
      ...defaultProvidersFixture(),
      {
        'instanceId': 'unsafe-auto',
        'driver': 'codex',
        'displayName': 'AutoOnlyAgent',
        'enabled': true,
        'installed': true,
        'status': 'ready',
        'availability': 'ready',
        'supportedRuntimeModes': ['full-access'],
        'models': [
          {'slug': 'unsafe-1', 'name': 'Unsafe 1'},
        ],
      },
    ];
    await pairAndWait();

    final draftKey = draftKeyForNewTask('p0');
    connection.updateDraft(
      draftKey,
      (d) => d.copyWith(text: '请梳理服务端 RPC 帧格式并生成检查清单'),
      flushImmediately: true,
    );

    // Rejects provider that cannot run in approval-required mode
    await expectLater(
      connection.createNewThread(
        projectId: 'p0',
        draftKey: draftKey,
        modelSelection: const ModelConfigInfo(
          instanceId: 'unsafe-auto',
          model: 'unsafe-1',
        ),
      ),
      throwsA(isA<IceError>()),
    );
    expect(host.launchedThreads, isEmpty);

    // Launches cleanly with reasoningEffort + fastMode options
    final createdId = await connection.createNewThread(
      projectId: 'p0',
      draftKey: draftKey,
      modelSelection: const ModelConfigInfo(
        instanceId: 'codex',
        model: 'gpt-5.4',
        options: [
          ModelOptionValue(id: 'reasoningEffort', value: 'high'),
          ModelOptionValue(id: 'fastMode', value: true),
        ],
      ),
    );
    expect(createdId, isNotEmpty);
    expect(host.launchedThreads, hasLength(1));
    final payload = host.launchedThreads.single;
    expect(payload['runtimeMode'], 'approval-required');
    expect(payload['interactionMode'], 'default');
    expect(payload['modelSelection']['model'], 'gpt-5.4');
    expect(payload['modelSelection']['options'], [
      {'id': 'reasoningEffort', 'value': 'high'},
      {'id': 'fastMode', 'value': true},
    ]);
    expect(connection.threadId, createdId);
    expect(connection.draftFor(draftKey).isEmpty, isTrue);
    expect(connection.pendingRunSince, isNotNull);
    connection.leaveThread();
    expect(connection.pendingRunSince, isNull);
  });

  test('立即发送从点击到轮次投影持续提示，直接结束、切换会话和拒绝发送都清除提示', () async {
    host.customThreads['t0'] = detailFixture('Win', 't0', count: 0);
    await pairAndWait();
    connection.openThread('t0');
    await until(() => connection.workspace.detail.value?.threadId == 't0');

    Future<void> send(String text) {
      final draftKey = draftKeyForThread('t0');
      connection.updateDraft(
        draftKey,
        (draft) => draft.copyWith(text: text),
        flushImmediately: true,
      );
      return connection.sendMessage(targetThreadId: 't0', draftKey: draftKey);
    }

    final sending = send('立即执行');
    final since = connection.pendingRunSince;
    expect(since, isNotNull);
    await sending;
    final messageId = host.dispatchedCommands.single['messageId'];
    await until(
      () => connection.workspace.detail.value!.messages.containsKey(messageId),
    );
    expect(connection.pendingSends, isEmpty);
    expect(connection.pendingRunSince, since);

    host.pushThreadUpdate(
      't0',
      detailFixture(
        'Win',
        't0',
        sequence: 20,
        runs: [
          {
            'id': _run1,
            'threadId': 't0',
            'status': 'completed',
            'userMessageId': messageId,
          },
        ],
      ),
    );
    await until(() => connection.workspace.detail.value?.sequence == 20);
    expect(connection.pendingRunSince, isNull);

    host.failNextCommandMessage = '拒绝本次请求';
    await expectLater(send('失败消息'), throwsA(isA<IceError>()));
    expect(connection.pendingRunSince, isNull);
    await send('新一轮');
    expect(connection.pendingRunSince, isNotNull);
    connection.openThread('t1');
    expect(connection.pendingRunSince, isNull);
  });

  test(
    '续聊发送、活动轮排队、队列启动/编辑(保附件)/转插入/取消、停止及失败重试 (P0-07 / P0-09 / P0-10 / P1-03)',
    () async {
      await pairAndWait();

      // 1. Idle thread -> start_immediately
      connection.openThread('t0');
      await until(() => connection.workspace.detail.value?.threadId == 't0');
      final draftKey = draftKeyForThread('t0');
      connection.updateDraft(
        draftKey,
        (d) => d.copyWith(text: '第一条续聊指令'),
        flushImmediately: true,
      );
      await connection.sendMessage(targetThreadId: 't0', draftKey: draftKey);
      expect(host.dispatchedCommands.last['type'], 'message.dispatch');
      expect(host.dispatchedCommands.last['dispatchMode'], {
        'type': 'start_immediately',
      });
      expect(connection.draftFor(draftKey).isEmpty, isTrue);
      expect(connection.pendingRunSince, isNotNull);

      // 2. Active run -> queue_after_active or steer_active
      final activeFixture = detailFixture(
        'Windows',
        't0',
        sequence: 20,
        runs: [
          {
            'id': _run1,
            'threadId': 't0',
            'ordinal': 1,
            'userMessageId': host.dispatchedCommands.last['messageId'],
            'status': 'running',
          },
        ],
      );
      host.pushThreadUpdate('t0', activeFixture);
      await until(
        () => connection.workspace.detail.value?.activeRun?.id == _run1,
      );
      expect(connection.pendingRunSince, isNull);

      // Upload image attachment + send queued message
      await connection.addDraftAttachment(
        draftKey: draftKey,
        fileName: 'C:\\fakepath\\screen:shot.png',
        mimeType: 'image/png',
        bytes: onePixelPng,
      );
      expect(
        connection.draftFor(draftKey).attachments.single.name,
        'screen_shot.png',
      );
      final uploadedAtt = connection
          .draftFor(draftKey)
          .attachments
          .single
          .uploadedRef!;

      connection.updateDraft(
        draftKey,
        (d) => d.copyWith(text: '排队的补充修改'),
        flushImmediately: true,
      );
      await connection.sendMessage(targetThreadId: 't0', draftKey: draftKey);
      expect(host.dispatchedCommands.last['dispatchMode'], {
        'type': 'queue_after_active',
      });
      expect(connection.pendingRunSince, isNull);
      await until(
        () => connection.workspace.detail.value!.queuedRuns.length == 1,
      );
      final queuedRun = connection.workspace.detail.value!.queuedRuns.single;

      // Edit queued run while preserving existing attachments (P1-03)
      await connection.editQueuedRun(
        targetThreadId: 't0',
        runId: queuedRun.id,
        text: '编辑后的排队消息（保留原附件）',
        attachments: [uploadedAtt],
      );
      expect(host.dispatchedCommands.last['type'], 'queued-run.edit');
      expect(host.dispatchedCommands.last['attachments'], [
        uploadedAtt.toJson(),
      ]);

      // Promote queued run to steer active run
      final commandCount = host.dispatchedCommands.length;
      for (final (id, activeId) in [('t1', _run1), ('t0', _run2)]) {
        await expectLater(
          connection.promoteQueuedToSteer(
            targetThreadId: id,
            queuedRunId: queuedRun.id,
            targetRunId: activeId,
          ),
          throwsA(isA<IceError>()),
        );
      }
      expect(host.dispatchedCommands, hasLength(commandCount));
      await connection.promoteQueuedToSteer(
        targetThreadId: 't0',
        queuedRunId: queuedRun.id,
        targetRunId: _run1,
      );
      expect(
        host.dispatchedCommands.last['type'],
        'queued-message.promote-to-steer',
      );
      expect(host.dispatchedCommands.last['targetRunId'], _run1);

      // Interrupt exact active runId (P0-10)
      await connection.interruptRun(targetThreadId: 't0', runId: _run1);
      expect(host.dispatchedCommands.last, {
        'type': 'run.interrupt',
        'threadId': 't0',
        'runId': _run1,
      });

      // Paused queue start & cancel, plus retry-unsent
      final heldAndRetryFixture = detailFixture(
        'Windows',
        't0',
        sequence: 30,
        runs: [
          {
            'id': _run1,
            'threadId': 't0',
            'ordinal': 1,
            'userMessageId': 'm0',
            'status': 'failed',
            'iceCanRetryUnsent': true,
          },
          {
            'id': _run2,
            'threadId': 't0',
            'ordinal': 2,
            'userMessageId': 'm2',
            'status': 'queued',
            'queuePosition': 1,
            'queueHeld': true,
            'iceEditablePrompt': true,
          },
          {
            'id': _run3,
            'threadId': 't0',
            'ordinal': 3,
            'userMessageId': 'm4',
            'status': 'queued',
            'queuePosition': 2,
            'queueHeld': true,
          },
        ],
      );
      host.pushThreadUpdate('t0', heldAndRetryFixture);
      await until(
        () => connection.workspace.detail.value?.retryableRun?.id == _run1,
      );

      await connection.startQueuedRun(targetThreadId: 't0', runId: _run2);
      expect(host.dispatchedCommands.last['type'], 'queued-run.start');

      await until(
        () => connection.workspace.detail.value?.activeRun?.id == _run2,
      );
      await expectLater(
        connection.cancelQueuedRun(targetThreadId: 't0', runId: _run2),
        throwsA(isA<IceError>()),
      );
      await connection.cancelQueuedRun(targetThreadId: 't0', runId: _run3);
      expect(host.dispatchedCommands.last['type'], 'queued-run.cancel');
      expect(host.dispatchedCommands.last['runId'], _run3);

      await connection.retryUnsentRun(targetThreadId: 't0', runId: _run1);
      expect(host.dispatchedCommands.last['type'], 'message.retry-unsent');
    },
  );

  test('CLI 排队在上一轮结束后未收到后续增量时，只刷新当前详情一次，不代替服务端投递', () async {
    ObjectMap snapshot(int sequence, String first, String second) {
      final data = detailFixture(
        'Windows',
        't0',
        count: 0,
        sequence: sequence,
        runs: [
          {'id': _run1, 'threadId': 't0', 'status': first, 'ordinal': 1},
          {
            'id': _run2,
            'threadId': 't0',
            'status': second,
            'ordinal': 2,
            'userMessageId': 'external',
            'queuePosition': 1,
          },
        ],
        extraItems: [
          if (second == 'running')
            {
              'id': 'prompt',
              'type': 'user_message',
              'messageId': 'external',
              'runId': _run2,
            },
        ],
      );
      data['projection']['messages'] = [
        {
          'id': 'external',
          'threadId': 't0',
          'role': 'user',
          'createdBy': 'agent',
          'creationSource': 'mcp',
          'runId': _run2,
          'text': '外部补充',
        },
      ];
      return data;
    }

    host.customThreads['t0'] = snapshot(10, 'running', 'queued');
    await pairAndWait();
    connection.openThread('t0');
    await until(() => connection.workspace.detail.value != null);
    final before = connection.workspace.detail.value!;
    expect(before.queuedRuns.single.id, _run2);
    expect(before.messages['external']!.isEditableUserQueueMessage, isFalse);
    expect(before.rows, isEmpty);
    host.pushThreadUpdate('t0', snapshot(11, 'completed', 'queued'));
    await until(() => connection.workspace.detail.value?.sequence == 11);
    host.customThreads['t0'] = snapshot(12, 'completed', 'running');
    await until(() => connection.workspace.detail.value?.sequence == 12);
    final latest = connection.workspace.detail.value!;
    expect(latest.activeRun?.id, _run2);
    expect(latest.queuedRuns, isEmpty);
    expect(latest.rows.values.single.text, '外部补充');
    final held = snapshot(13, 'completed', 'queued');
    held['projection']['runs'][1]['queueHeld'] = true;
    host.pushThreadUpdate('t0', held);
    await until(() => connection.workspace.detail.value?.queueHeld == true);
    await Future<void>.delayed(const Duration(milliseconds: 850));
    expect(
      host.tags.where((op) => op == 'orchestration.subscribeThread'),
      hasLength(2),
    );
    expect(host.dispatchedCommands, isEmpty);
  });

  test('写入中断对账：服务端已落库时不重发并保留新草稿；未落库时可安全恢复为草稿 (P0-08)', () async {
    await pairAndWait();
    connection.openThread('t0');
    await until(() => connection.workspace.detail.value?.threadId == 't0');
    final draftKey = draftKeyForThread('t0');

    // Case A: Server commits message, then WS drops before ACK arrives
    connection.updateDraft(
      draftKey,
      (d) => d.copyWith(text: '断网前已送达服务端但丢失回包的消息'),
      flushImmediately: true,
    );
    host.dropAfterCommitDispatch = true;
    await expectLater(
      connection.sendMessage(targetThreadId: 't0', draftKey: draftKey),
      throwsA(isA<IceError>()),
    );
    expect(
      connection.pendingSendsForThread('t0').single.phase,
      PendingSendPhase.uncertain,
    );

    // User types a NEW draft while reconnecting — reconciliation must NOT wipe it!
    connection.updateDraft(
      draftKey,
      (d) => d.copyWith(text: '断线后用户新输入的下一段草稿'),
      flushImmediately: true,
    );
    await until(() => connection.ready);

    final recordA = connection.pendingSendsForThread('t0').firstOrNull;
    if (recordA != null) {
      final delivered = await connection.recheckUncertainSend(recordA);
      expect(delivered, isTrue);
    }
    expect(connection.pendingSendsForThread('t0'), isEmpty);
    expect(connection.draftFor(draftKey).text, '断线后用户新输入的下一段草稿');
    // Confirmed without sending a second message.dispatch!
    expect(
      host.dispatchedCommands.where((c) => c['type'] == 'message.dispatch'),
      hasLength(1),
    );

    // Case B: WS drops BEFORE server commits message
    connection.updateDraft(
      draftKey,
      (d) => d.copyWith(text: '未送达服务端的待核实消息'),
      flushImmediately: true,
    );
    host.dropBeforeCommitDispatch = true;
    await expectLater(
      connection.sendMessage(targetThreadId: 't0', draftKey: draftKey),
      throwsA(isA<IceError>()),
    );
    await until(() => connection.ready);
    final recordB = connection.pendingSendsForThread('t0').single;
    expect(recordB.phase, PendingSendPhase.uncertain);

    connection.updateDraft(
      draftKey,
      (d) => d.copyWith(text: ''),
      flushImmediately: true,
    );
    final deliveredB = await connection.recheckUncertainSend(recordB);
    expect(deliveredB, isFalse);

    await connection.recoverPendingSendToDraft(recordB);
    expect(connection.pendingSendsForThread('t0'), isEmpty);
    expect(connection.draftFor(draftKey).text, '未送达服务端的待核实消息');
  });

  test('附件校验与签名资源下载：防空文件/超数/非法图片格式，过期 404 自动重签一次 (P0-13)', () async {
    await pairAndWait();
    final draftKey = draftKeyForThread('t0');

    await expectLater(
      connection.addDraftAttachment(
        draftKey: draftKey,
        fileName: 'empty.txt',
        mimeType: 'text/plain',
        bytes: Uint8List(0),
      ),
      throwsA(isA<IceError>()),
    );

    await expectLater(
      connection.addDraftAttachment(
        draftKey: draftKey,
        fileName: 'vector.svg',
        mimeType: 'image/svg+xml',
        bytes: Uint8List.fromList([1, 2, 3]),
      ),
      throwsA(isA<IceError>()),
    );

    for (var i = 0; i < 8; i++) {
      await connection.addDraftAttachment(
        draftKey: draftKey,
        fileName: 'img_$i.png',
        mimeType: 'image/png',
        bytes: onePixelPng,
      );
    }
    await expectLater(
      connection.addDraftAttachment(
        draftKey: draftKey,
        fileName: 'img_9.png',
        mimeType: 'image/png',
        bytes: onePixelPng,
      ),
      throwsA(isA<IceError>()),
    );

    final firstRef = connection
        .draftFor(draftKey)
        .attachments
        .first
        .uploadedRef!;
    final bytes1 = await connection.assetCache.loadAttachment(
      connectionId: connection.current!.id,
      environmentId: connection.environments!.active,
      credential: connection.current!,
      gateway: connection.activeGateway!,
      rpc: connection.activeRpc!,
      attachmentId: firstRef.id,
    );
    expect(bytes1, equals(onePixelPng));
    expect(host.tags.where((t) => t == 'assets.createUrl'), hasLength(1));

    // Zero-byte budget AssetCache caches _signedUrls without caching _bytes,
    // allowing direct verification of single re-mint when server expires token (404)!
    final unbufferedCache = connection.assetCache..clear();
    expect(unbufferedCache.entryCount, 0);
    final urlOnlyCache = await () async {
      final c = connection.assetCache;
      c.clear();
      return c;
    }();
    host.validAssetTokens.clear();
    final bytes2 = await urlOnlyCache.loadAttachment(
      connectionId: connection.current!.id,
      environmentId: connection.environments!.active,
      credential: connection.current!,
      gateway: connection.activeGateway!,
      rpc: connection.activeRpc!,
      attachmentId: firstRef.id,
    );
    expect(bytes2, equals(onePixelPng));
    expect(host.tags.where((t) => t == 'assets.createUrl'), hasLength(2));
  });

  test('审批响应、按题号提交结构化问答、忽略异步提问及抢先处理对账 (P0-11 / P0-12 / P0-17)', () async {
    host.customThreads['t1'] = detailFixture(
      'Windows',
      't1',
      count: 2,
      sequence: 15,
      runtimeRequests: [
        {
          'id': _reqApproval,
          'kind': 'command',
          'status': 'pending',
          'responseCapability': {'type': 'live', 'providerSessionId': 's1'},
        },
        {
          'id': _reqQuestion,
          'kind': 'user_input',
          'status': 'pending',
          'responseCapability': {'type': 'live', 'providerSessionId': 's1'},
        },
        {
          'id': _reqAsyncQuestion,
          'kind': 'user_input',
          'status': 'pending',
          'responseMode': 'message',
          'blocking': false,
          'responseCapability': {'type': 'live', 'providerSessionId': 's1'},
        },
      ],
      extraItems: [
        {
          'id': _reqApproval,
          'requestId': _reqApproval,
          'threadId': 't1',
          'type': 'approval_request',
          'requestKind': 'command',
          'status': 'waiting',
          'prompt': 'cargo test --workspace',
          'options': [
            {'decision': 'accept', 'label': 'Allow once'},
            {'decision': 'decline', 'label': 'Decline'},
          ],
        },
        {
          'id': _reqQuestion,
          'requestId': _reqQuestion,
          'threadId': 't1',
          'type': 'user_input_request',
          'status': 'waiting',
          'questions': [
            {
              'id': 'target_env',
              'header': '部署环境',
              'question': '请选择目标环境？',
              'options': [
                {'label': 'Ubuntu'},
                {'label': 'Windows'},
              ],
            },
          ],
        },
        {
          'id': _reqAsyncQuestion,
          'requestId': _reqAsyncQuestion,
          'threadId': 't1',
          'type': 'user_input_request',
          'status': 'waiting',
          'responseMode': 'message',
          'questions': [
            {'id': 'notes', 'header': '补充', 'question': '补充说明？'},
          ],
        },
      ],
    );

    await pairAndWait();
    connection.openThread('t1');
    await until(() => connection.workspace.detail.value?.threadId == 't1');

    await connection.respondToApproval(
      targetThreadId: 't1',
      requestId: _reqApproval,
      decision: 'accept',
    );
    expect(host.dispatchedCommands.last, {
      'type': 'runtime-request.respond',
      'threadId': 't1',
      'requestId': _reqApproval,
      'decision': 'accept',
    });

    await connection.respondToUserInput(
      targetThreadId: 't1',
      requestId: _reqQuestion,
      answersByQuestionId: const {
        'target_env': ['Ubuntu'],
      },
    );
    expect(host.dispatchedCommands.last, {
      'type': 'runtime-request.respond',
      'threadId': 't1',
      'requestId': _reqQuestion,
      'answers': {
        'target_env': {
          'answers': ['Ubuntu'],
        },
      },
    });

    await connection.dismissAsyncQuestion(
      targetThreadId: 't1',
      requestId: _reqAsyncQuestion,
    );
    expect(host.dispatchedCommands.last, {
      'type': 'runtime-request.respond',
      'threadId': 't1',
      'requestId': _reqAsyncQuestion,
      'decision': 'decline',
    });

    // If desktop already resolved a request, request_resolved triggers HTTP reconciliation cleanly
    host.failNextCommandCode = 'request_resolved';
    host.failNextCommandMessage = 'Runtime request is no longer pending';
    await connection.respondToApproval(
      targetThreadId: 't1',
      requestId: _reqApproval,
      decision: 'decline',
    );
    expect(connection.warning, contains('其他设备处理'));
    expect(
      host.operations.any((op) => op == 'GET /api/orchestration/threads/t1'),
      isTrue,
    );
  });
}
