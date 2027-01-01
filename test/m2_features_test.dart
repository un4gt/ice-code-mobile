import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/data/diagnostics.dart';
import 'package:ice_code_mobile/data/home_directory.dart';
import 'package:ice_code_mobile/data/local_store.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';

import 'connection_test.dart' show MemoryVault, until;
import 'support/ice_server.dart';

void main() {
  group('配对地址解析增强与二维码载荷提取', () {
    test(
      '支持局域网私网 IP、Tailscale 100.64/10、.ts.net、.local 与单段主机名，仍拒绝公网明文 HTTP',
      () {
        for (final valid in [
          'http://100.92.41.8:3774/pair#token=$fixtureToken',
          'http://my-workstation.local:3774/pair#token=$fixtureToken',
          'http://devbox.tail1234.ts.net:3774/pair#token=$fixtureToken',
          'http://workstation:3774/pair#token=$fixtureToken',
          'https://ice.public.example:443/pair#token=$fixtureToken',
        ]) {
          final link = PairingLink.parse(valid);
          expect(link.credential, fixtureToken);
        }

        expect(
          () => PairingLink.parse(
            'http://ice.public.example/pair#token=$fixtureToken',
          ),
          throwsA(isA<IceError>()),
        );

        final encoded = Uri.encodeQueryComponent(
          'http://192.168.1.25:3774/pair#token=$fixtureToken',
        );
        final qrLink = PairingLink.parse('t3code://pair?pairingUrl=$encoded');
        expect(qrLink.origin.origin, 'http://192.168.1.25:3774');
        expect(qrLink.credential, fixtureToken);

        final proseLink = PairingLink.parse(
          '请在手机打开分享链接 https://my-pc.ts.net:3774/pair#token=$fixtureToken 完成连接',
        );
        expect(proseLink.origin.origin, 'https://my-pc.ts.net:3774');
      },
    );
  });

  group('后台宽限窗口、多配对恢复、同名环境短 ID 区分与脱敏诊断 (P0-16)', () {
    test('同名环境自动附加 6 位短 ID 区分；诊断日志彻底过滤 URL、Token、Cookie 与正文', () {
      const env1 = '10000000-0000-4000-8000-000000a1b2c3';
      const env2 = '10000000-0000-4000-8000-000000d4e5f6';
      final envs = Environments({
        'activeEnvironmentId': env1,
        'environments': [
          {'id': env1, 'label': 'Ubuntu', 'online': true},
          {'id': env2, 'label': 'Ubuntu', 'online': true},
          {'id': windows, 'label': 'Windows', 'online': true},
        ],
      });
      expect(envs.displayLabel(envs.choices[0]), contains('Ubuntu'));
      expect(
        envs.displayLabel(envs.choices[0]),
        isNot(equals(envs.displayLabel(envs.choices[1]))),
      );
      expect(envs.displayLabel(envs.choices[2]), 'Windows');

      final log = DiagnosticsLog();
      log.record(
        generation: 2,
        operation:
            'orchestration.dispatchCommand https://secret.host:3774/pair#token=$fixtureToken Cookie: ice_session=secret',
        outcome: 'failed_SECRET_PROMPT_CONTENT',
        elapsedMs: 48,
        bytesSent: 512,
        bytesReceived: 1024,
        subscriptions: 3,
      );
      log.record(
        generation: 2,
        operation: 'https://evil.host:3774/pair#token=$fixtureToken',
        outcome: 'SECRET_USER_ANSWER',
        elapsedMs: 12,
      );
      final report = log.exportReport(
        phase: 'ready',
        activeSubscriptions: 3,
        reconnectAttempts: 0,
        imageCacheBytes: 4096,
      );
      expect(report, contains('op=orchestration.dispatchCommand'));
      expect(report, contains('op=redacted_op'));
      expect(report, isNot(contains('secret.host')));
      expect(report, isNot(contains('evil.host')));
      expect(report, isNot(contains(fixtureToken)));
      expect(report, isNot(contains('ice_session')));
      expect(report, isNot(contains('SECRET_PROMPT_CONTENT')));
      expect(report, isNot(contains('SECRET_USER_ANSWER')));
    });

    test('120 秒宽限期内切回前台复核同一连接，超时释放，多配对按 lastActiveId 恢复', () async {
      final host = IceServer();
      await host.start();
      addTearDown(host.close);
      final vault = MemoryVault();
      var conn = Connection(
        vault,
        backgroundGrace: const Duration(milliseconds: 120),
      );

      await conn.pair(PairingLink.parse(host.link));
      await until(() => conn.ready);
      conn.openThread('t0');
      await until(() => conn.workspace.detail.value != null);
      expect(conn.subscriptions, 3);
      final firstConnects = host.connects;

      // Short background switch (<120ms grace): zero disconnect!
      conn.scheduleBackgroundPause();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      conn.resume();
      expect(conn.ready, isFalse);
      await until(() => conn.threadReady);
      expect(conn.ready, isTrue);
      expect(conn.subscriptions, 3);
      expect(host.connects, firstConnects);

      // Long background switch (>120ms grace): releases WS cleanly
      conn.scheduleBackgroundPause();
      await until(() => conn.phase == Phase.paused);
      expect(conn.subscriptions, 0);
      conn.dispose();

      // Multi-profile vault restores lastActiveId automatically
      final activeId = vault.data.single.id;
      vault.data.insert(
        0,
        Credential(
          '99999999-0000-4000-8000-000000000099',
          Uri.parse('https://unused.example:3774'),
          'ice_session_3774',
          '99999999-0000-4000-8000-000000000098',
          '99999999-0000-4000-8000-000000000097',
          DateTime.utc(2040),
        ),
      );
      await vault.saveLastActiveId(activeId);

      conn = Connection(vault);
      addTearDown(conn.dispose);
      await conn.start();
      await until(() => conn.ready);
      expect(conn.current?.id, activeId);
    });
  });

  group('Inbox V2 分组排序、搜索竞态隔离与 M2 远端查询 (P1-01 / P1-02 / P1-04)', () {
    test('活跃会话按返回时间排序，状态标记不改变顺序，待处理筛选保留原相对顺序', () {
      final now = DateTime.utc(2026, 12, 28, 12);
      final shell = Shell({
        'schemaVersion': 1,
        'snapshotSequence': 1,
        'projects': [
          {'id': 'p0', 'title': 'Core'},
        ],
        'threads': [
          {
            'id': 't-ready',
            'title': '普通完成',
            'projectId': 'p0',
            'status': 'completed',
            'updatedAt': '2026-12-28T11:00:00Z',
            'lastVisitedAt': '2026-12-28T11:30:00Z',
            'latestRunCompletedAt': '2026-12-28T11:00:00Z',
          },
          {
            'id': 't-failed',
            'title': '构建失败',
            'projectId': 'p0',
            'status': 'failed',
            'updatedAt': '2026-12-28T10:00:00Z',
          },
          {
            'id': 't-unseen',
            'title': '后台刚跑完未读',
            'projectId': 'p0',
            'status': 'completed',
            'updatedAt': '2026-12-28T10:30:00Z',
            'latestRunCompletedAt': '2026-12-28T10:30:00Z',
            'lastVisitedAt': '2026-12-28T09:00:00Z',
          },
          {
            'id': 't-work',
            'title': '正在编译',
            'projectId': 'p0',
            'status': 'running',
            'updatedAt': '2026-12-28T08:00:00Z',
          },
          {
            'id': 't-question',
            'title': '询问参数',
            'projectId': 'p0',
            'status': 'waiting',
            'pendingRuntimeRequest': {'kind': 'user_input'},
            'updatedAt': '2026-12-28T07:00:00Z',
          },
          {
            'id': 't-approval',
            'title': '请求命令批准',
            'projectId': 'p0',
            'status': 'waiting',
            'pendingRuntimeRequest': {'kind': 'command'},
            'updatedAt': '2026-12-28T06:00:00Z',
          },
          {
            'id': 't-snoozed',
            'title': '明天再看',
            'projectId': 'p0',
            'status': 'completed',
            'snoozedUntil': '2026-12-29T09:00:00Z',
            'updatedAt': '2026-12-28T11:50:00Z',
          },
          {
            'id': 't-settled',
            'title': '上周归整',
            'projectId': 'p0',
            'status': 'completed',
            'settledOverride': 'settled',
            'updatedAt': '2026-12-28T11:40:00Z',
          },
        ],
        'archivedThreads': [],
      });

      final inbox = buildInboxDirectory(shell, now);
      expect(inbox.pendingCount, 2);
      expect(inbox.runningCount, 1);
      expect(inbox.failedCount, 1);
      expect(inbox.workingRows.map((r) => r.thread.id), ['t-work']);
      expect(inbox.snoozedRows.map((r) => r.thread.id), ['t-snoozed']);
      expect(inbox.settledRows.map((r) => r.thread.id), ['t-settled']);
      expect(inbox.activeRows.map((r) => r.thread.id), [
        't-ready',
        't-unseen',
        't-failed',
        't-question',
        't-approval',
      ]);
      expect(inbox.activeRows[1].visualStatus, InboxVisualStatus.unseenDone);

      final pendingOnly = buildInboxDirectory(
        shell,
        now,
        filter: ThreadInboxFilter.pending,
      );
      expect(pendingOnly.activeRows.map((r) => r.thread.id), [
        't-question',
        't-approval',
      ]);
      expect(pendingOnly.workingRows, isEmpty);

      final runningOnly = buildInboxDirectory(
        shell,
        now,
        filter: ThreadInboxFilter.running,
      );
      expect(runningOnly.workingRows.map((r) => r.thread.id), ['t-work']);
      expect(runningOnly.activeRows, isEmpty);

      // Subagent running promotes idle parent to Working; pending approval returns it to Active
      final subagentShell = Shell({
        'schemaVersion': 1,
        'snapshotSequence': 2,
        'projects': [
          {'id': 'p0', 'title': 'Core'},
        ],
        'threads': [
          {
            'id': 'parent-working',
            'title': '主会话等待后台子代理',
            'projectId': 'p0',
            'status': 'completed',
            'updatedAt': '2026-12-28T11:00:00Z',
          },
          {
            'id': 'child-running',
            'title': '子代理执行中',
            'projectId': 'p0',
            'status': 'running',
            'latestRunStartedAt': '2026-12-28T11:50:00Z',
            'lineage': {
              'parentThreadId': 'parent-working',
              'relationshipToParent': 'subagent',
            },
            'updatedAt': '2026-12-28T11:50:00Z',
          },
        ],
        'archivedThreads': [],
      });
      final subInbox = buildInboxDirectory(subagentShell, now);
      expect(subInbox.workingRows.map((r) => r.thread.id), ['parent-working']);
      expect(subInbox.activeRows, isEmpty);
    });

    test('远端搜索代次隔离（旧慢请求不覆盖新快请求）、单轮 Diff、工作区文件预览、双种子代理与多环境用量部分失败隔离', () async {
      final host = IceServer()
        ..allowOperate = true
        ..allowReadFiles = true
        ..allowReadDiagnostics = true;
      await host.start();
      addTearDown(host.close);
      final vault = MemoryVault();
      final connection = Connection(vault);
      addTearDown(connection.dispose);

      await connection.pair(PairingLink.parse(host.link));
      await until(() => connection.ready);

      // 1. Search generation isolation: slow 'ab' must be dropped after newer 'abc' starts
      host.searchDelays['ab'] = const Duration(milliseconds: 90);
      host.searchDelays['abc'] = Duration.zero;
      final slowFuture = connection.searchRemoteThreads('ab');
      final fastFuture = connection.searchRemoteThreads('abc');
      final fastResults = await fastFuture;
      final staleResults = await slowFuture;
      expect(fastResults.single.snippet, contains('abc'));
      expect(staleResults, isEmpty);

      // 2. Single-turn Diff uses (turnCount - 1 .. turnCount)
      final singleDiff = await connection.fetchTurnDiff(
        targetThreadId: 't0',
        turnCount: 3,
      );
      expect(singleDiff.fromTurnCount, 2);
      expect(singleDiff.toTurnCount, 3);
      expect(singleDiff.diff, contains('turn 2..3'));

      // 3. Workspace directory & file preview (with threadId worktree + binary + truncated)
      final dirEntries = await connection.listWorkspaceDirectory(
        projectId: 'p0',
        targetThreadId: 't0',
      );
      expect(dirEntries.map((e) => e.name), containsAll(['lib', 'README.md']));

      final textPreview = await connection.previewWorkspaceFile(
        projectId: 'p0',
        targetThreadId: 't0',
        path: 'lib/large_main.dart',
      );
      expect(textPreview.text, contains('worktree=t0'));
      expect(textPreview.truncated, isTrue);
      expect(textPreview.isBinary, isFalse);

      final binPreview = await connection.previewWorkspaceFile(
        projectId: 'p0',
        targetThreadId: 't0',
        path: 'assets/logo.bin',
      );
      expect(binPreview.isBinary, isTrue);

      // 4. App-owned child subagent & Provider-native subagent
      host.customThreads['child-sub-1'] = detailFixture(
        'Windows',
        'child-sub-1',
        count: 2,
        text: '应用托管子会话结论已就绪',
      );
      final appSubTranscript = await connection.fetchChildSubagentTranscript(
        'child-sub-1',
      );
      expect(appSubTranscript.rows.values.last.text, contains('应用托管子会话结论已就绪'));

      final nativeSub = await connection.fetchNativeSubagentHistory(
        parentThreadId: 't0',
        path: const ['agent-alpha', 'worker-1'],
      );
      expect(nativeSub.model, 'gpt-5.4-mini');
      expect(
        nativeSub.turns.single.replies.single,
        contains('agent-alpha/worker-1'),
      );

      // 5. Cross-environment Usage with partial failure isolation
      host.failUsageEnvironments.add(ubuntu);
      final usageMap = await connection.fetchUsageAcrossEnvironments(
        sinceDay: '2026-12-22',
        untilDay: '2026-12-28',
        timeZone: 'Asia/Shanghai',
      );
      expect(connection.environments!.active, windows);
      expect(host.operations, isNot(contains('POST /api/auth/environment')));
      expect(usageMap[windows]!.summary!.totalTokens, 24000);
      expect(usageMap[windows]!.error, isNull);
      expect(usageMap[ubuntu]!.summary, isNull);
      expect(usageMap[ubuntu]!.error, isNotNull);

      // 6. Triage command
      await connection.triageThread(targetThreadId: 't2', action: 'pin');
      expect(host.dispatchedCommands.last, {
        'type': 'thread.pin',
        'threadId': 't2',
      });

      // 7. Settings cache clear preserves drafts, while draft clear deletes drafts
      final dk = draftKeyForThread('t0');
      connection.updateDraft(
        dk,
        (d) => d.copyWith(text: '设置页测试保留草稿'),
        flushImmediately: true,
      );
      await connection.clearTemporaryCaches();
      expect(connection.draftFor(dk).text, '设置页测试保留草稿');
      await connection.clearAllDraftsForCurrentConnection();
      expect(connection.draftFor(dk).isEmpty, isTrue);
    });
  });
}
