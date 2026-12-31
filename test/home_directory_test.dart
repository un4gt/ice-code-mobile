import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/data/home_directory.dart';
import 'package:ice_code_mobile/features/home/project_list.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';
import 'connection_test.dart' show MemoryVault;

const old = '2026-12-21T12:00:00Z';
const recent = '2026-12-28T11:00:00Z';
final now = DateTime.utc(2026, 12, 28, 12);

Json thread(String id, [Json fields = const {}]) => {
  'id': id,
  'title': id,
  'projectId': 'a',
  'status': 'completed',
  ...fields,
};

Json child(String id, String parent, {bool pending = false}) => thread(id, {
  'lineage': {'parentThreadId': parent, 'relationshipToParent': 'subagent'},
  if (pending) 'pendingRuntimeRequest': {'kind': 'command'},
  'latestVisibleMessage': {'text': '子任务的预览'},
});

Shell snapshot(List<Json> threads, {int sequence = 1, String? pinned}) =>
    Shell({
      'schemaVersion': 1,
      'snapshotSequence': sequence,
      'projects': [
        for (final id in ['a', 'b', 'empty'])
          {'id': id, 'title': '项目$id', if (pinned == id) 'pinnedAt': old},
      ],
      'threads': threads,
      'archivedThreads': [],
    });

List<String> visible(HomeDirectory home) =>
    home.entries.map((e) => e.thread ?? e.project.id).toList();

Widget page(Connection connection, {DateTime Function()? clock}) => MaterialApp(
  home: Scaffold(
    body: ProjectList(connection: connection, now: clock ?? () => now),
  ),
);

void main() {
  test('关闭独立进行中时按活跃排序键排列，增量只改排序键也能调整位置', () {
    final items = [
      thread('manual', {'createdAt': recent, 'activeOrderKey': 'z'}),
      thread('running', {
        'createdAt': old,
        'status': 'running',
        'activeOrderKey': 'b',
      }),
      thread('new', {'createdAt': recent}),
      thread('reactivated', {
        'createdAt': old,
        'unsettledAt': '2026-12-28T11:30:00Z',
      }),
    ];
    final shell = snapshot(items);
    InboxDirectoryLayout layout(Shell data) => buildInboxDirectory(
      data,
      now,
      autoSettle: false,
      showWorkingSection: false,
    );
    expect(layout(shell).workingRows, isEmpty);
    expect(layout(shell).activeRows.map((row) => row.thread.id), [
      'reactivated',
      'new',
      'running',
      'manual',
    ]);

    final updated = shell
        .applyDelta(
          ShellDelta(
            prevSequence: 1,
            sequence: 2,
            changes: [
              {
                'type': 'thread.updated',
                'thread': {...items.first, 'activeOrderKey': '0b'},
              },
            ],
          ),
        )
        .shell;
    expect(updated.threads['manual'], isNot(equals(shell.threads['manual'])));
    expect(layout(updated).activeRows.map((row) => row.thread.id), [
      'manual',
      'reactivated',
      'new',
      'running',
    ]);
  });

  test('独立进行中模式保留较新的手动位置，新一轮完成后按返回时间重排', () {
    List<String> order(String completed) {
      final shell = snapshot([
        thread('moved', {
          'createdAt': old,
          'latestRunCompletedAt': completed,
          'activeOrderKey': 'n',
          'activeOrderAt': '2026-12-28T11:20:00Z',
        }),
        thread('recent', {'createdAt': old, 'latestRunCompletedAt': recent}),
        thread('unread', {
          'createdAt': old,
          'latestRunCompletedAt': '2026-12-28T10:00:00Z',
          'lastVisitedAt': old,
          'activeOrderKey': '0b',
        }),
      ]);
      return buildInboxDirectory(
        shell,
        now,
      ).activeRows.map((row) => row.thread.id).toList();
    }

    expect(order('2026-12-28T11:15:00Z'), ['recent', 'unread', 'moved']);
    expect(order('2026-12-28T11:25:00Z'), ['moved', 'recent', 'unread']);
  });

  test('进行中看用户发送时间，已归整看归整时间，置顶键优先且同键按 ID 稳定排序', () {
    final shell = snapshot([
      thread('b', {'pinnedAt': recent, 'pinOrderKey': 'k'}),
      thread('unknown', {'pinnedAt': recent, 'createdAt': recent}),
      thread('a', {'pinnedAt': old, 'pinOrderKey': 'k'}),
      thread('sent', {
        'status': 'running',
        'createdAt': old,
        'latestRunRequestedAt': old,
        'latestUserAuthoredMessageAt': recent,
      }),
      thread('queued', {
        'status': 'running',
        'createdAt': old,
        'latestRunRequestedAt': '2026-12-28T10:00:00Z',
        'latestRunStartedAt': recent,
      }),
      thread('automatic', {
        'status': 'running',
        'createdAt': old,
        'latestRunRequestedAt': recent,
        'latestUserAuthoredMessageAt': null,
      }),
      thread('settled-last', {
        'settledAt': recent,
        'latestRunCompletedAt': old,
      }),
      thread('settled-first', {
        'settledAt': old,
        'latestRunCompletedAt': recent,
      }),
    ]);
    final layout = buildInboxDirectory(shell, now);
    expect(layout.pinnedRows.map((r) => r.thread.id), ['a', 'b', 'unknown']);
    expect(layout.workingRows.map((r) => r.thread.id), [
      'sent',
      'queued',
      'automatic',
    ]);
    expect(layout.settledRows.map((r) => r.thread.id), [
      'settled-last',
      'settled-first',
    ]);
  });

  test('空项目和仅有侧聊的项目不展示，分叉和无关系字段的旧记录可以独立显示', () {
    final shell = snapshot([
      thread('root', {'updatedAt': old}),
      thread('fork', {
        'lineage': {'parentThreadId': 'root', 'relationshipToParent': 'fork'},
        'createdBy': 'agent',
        'updatedAt': old,
      }),
      child('worker', 'fork'),
      child('nested', 'worker', pending: true),
      thread('side', {
        'lineage': {'sideChat': true, 'relationshipToParent': 'fork'},
        'projectId': 'empty',
      }),
      thread('legacy', {'projectId': 'b', 'updatedAt': recent}),
      thread('archived', {'archivedAt': recent}),
    ]);
    final home = homeDirectory(shell, now);
    expect(visible(home), ['b', 'legacy', 'a', 'fork']);
    expect(home.entries.last.childPending, isTrue);
    expect(home.older, 1);
    expect(home.unmatchedRequest, isFalse);
    expect(shell.threads.length, 6);
    expect(shell.threads['nested']?.hint, '待审批');
    expect(shell.threads['nested']?.preview, '子任务的预览');
    expect(shell.threads['fork']?.hint, isNull);
    expect(shell.threads['root']?.hint, isNull);
    expect(shell.projects.length, 3);
    final expanded = homeDirectory(shell, now, includeOlder: true);
    expect(visible(expanded), ['b', 'legacy', 'a', 'fork', 'root']);
    expect(expanded.entries.last.childPending, isFalse);
  });

  test('归整使用末轮最大时间、激活及到期提醒，保留运行、置顶和待处理', () {
    final shell = snapshot([
      thread('old', {'latestRunCompletedAt': old, 'updatedAt': recent}),
      thread('settled', {'settledOverride': 'settled', 'updatedAt': recent}),
      thread('later', {'snoozedUntil': '2026-12-29T00:00:00Z'}),
      thread('busy', {'status': 'running', 'updatedAt': old}),
      thread('in-flight', {'activeRunId': 'run', 'settledAt': old}),
      thread('request', {
        'pendingRuntimeRequest': {'kind': 'user_input'},
        'updatedAt': old,
      }),
      thread('pin', {'updatedAt': old, 'pinnedAt': old}),
      thread('wake', {'updatedAt': old, 'snoozedUntil': recent}),
      thread('active', {
        'updatedAt': old,
        'unsettledAt': recent,
        'settledOverride': 'active',
        'settledAt': old,
      }),
      thread('new', {
        'latestRunStartedAt': old,
        'latestRunCompletedAt': recent,
        'latestRunRequestedAt': '2026-12-22T03:00:00Z',
      }),
      thread('created', {
        'updatedAt': 'invalid',
        'createdAt': '2026-12-21T12:00:01Z',
      }),
    ]);
    final home = homeDirectory(shell, now);
    expect(home.older, 3);
    expect(home.nextChange, now.add(const Duration(seconds: 1)));
    expect(visible(home), [
      'a',
      'pin',
      'active',
      'new',
      'wake',
      'created',
      'busy',
      'request',
      'in-flight',
    ]);
    final all = homeDirectory(shell, now, includeOlder: true);
    expect(
      all.entries.where((e) => e.older).map((e) => e.thread),
      unorderedEquals(['old', 'settled', 'later']),
    );
    expect(all.entries.first.count, 11);
  });

  test('项目、会话各自置顶优先，项目按可见会话的最新活动排列', () {
    final threads = [
      thread('pin', {'pinnedAt': old}),
      thread('a1', {'updatedAt': '2026-12-28T07:00:00Z'}),
      thread('a2', {'updatedAt': '2026-12-28T05:00:00Z'}),
      thread('b1', {'projectId': 'b', 'updatedAt': recent}),
      thread('hidden', {
        'updatedAt': '2026-12-28T11:59:00Z',
        'settledAt': recent,
      }),
    ];
    expect(visible(homeDirectory(snapshot(threads), now)), [
      'b',
      'b1',
      'a',
      'pin',
      'a1',
      'a2',
    ]);
    final pinned = snapshot(threads.reversed.toList(), pinned: 'a');
    expect(visible(homeDirectory(pinned, now)), [
      'a',
      'pin',
      'a1',
      'a2',
      'b',
      'b1',
    ]);
  });

  test('孤立、循环、超过 16 层的待办都不冒认父会话', () {
    for (final threads in [
      [child('sub', 'missing', pending: true)],
      [child('sub', 'second', pending: true), child('second', 'sub')],
      [
        for (var i = 0; i < 17; i++) child('c$i', 'c${i + 1}', pending: i == 0),
        thread('c17'),
      ],
    ]) {
      final home = homeDirectory(snapshot(threads), now, includeOlder: true);
      expect(home.entries.any((entry) => entry.childPending), isFalse);
      expect(home.unmatchedRequest, isTrue);
      expect(home.older, 0);
    }
  });

  testWidgets('父子提示分离，折叠保留待办，展开历史和阅读位置在返回后保留', (tester) async {
    final connection = Connection(MemoryVault());
    addTearDown(connection.dispose);
    final workspace = connection.workspace;
    Shell update(int sequence) => snapshot([
      thread('主会话', {
        if (sequence == 1) 'pendingRuntimeRequest': {'kind': 'user_input'},
      }),
      child('助手任务', '主会话', pending: sequence < 3),
      thread('已归整', {'settledAt': old, 'projectId': 'b'}),
    ], sequence: sequence);
    workspace.applyShell(update(1));
    workspace.remember('助手任务', 320);
    workspace.remember('已归整', 420);
    await tester.pumpWidget(page(connection));
    expect(find.text('待回复 · 子会话待处理'), findsOneWidget);
    expect(find.text('助手任务'), findsNothing);
    expect(find.textContaining('子任务的预览', findRichText: true), findsNothing);
    expect(find.text('项目b'), findsNothing);
    workspace.applyShell(update(2));
    await tester.pump();
    expect(find.text('子会话待处理，请在电脑查看'), findsOneWidget);
    await tester.tap(find.text('显示其余 1 条会话'));
    await tester.pumpAndSettle();
    expect(find.text('已归整'), findsOneWidget);
    await tester.tap(find.text('项目a'));
    await tester.pumpAndSettle();
    expect(find.text('待处理 · 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(connection));
    expect(find.text('主会话'), findsNothing);
    expect(find.text('已归整'), findsOneWidget);
    workspace.applyShell(update(3));
    await tester.pumpAndSettle();
    expect(find.textContaining('待处理'), findsNothing);
    await tester.tap(find.text('只看近期会话'));
    await tester.pumpAndSettle();
    expect(find.text('已归整'), findsNothing);
    expect(workspace.position('助手任务'), 320);
    expect(workspace.position('已归整'), 420);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('首页静置时按时归整和唤醒，离开后释放定时器', (tester) async {
    final connection = Connection(MemoryVault());
    addTearDown(connection.dispose);
    final start = tester.binding.clock.now().toUtc();
    connection.workspace.applyShell(
      snapshot([
        thread('临界会话', {
          'updatedAt': start
              .subtract(const Duration(days: 7))
              .add(const Duration(seconds: 1))
              .toIso8601String(),
        }),
        thread('已提醒', {
          'snoozedUntil': start
              .add(const Duration(seconds: 2))
              .toIso8601String(),
        }),
      ]),
    );
    await tester.pumpWidget(page(connection, clock: tester.binding.clock.now));
    expect(find.text('临界会话'), findsOneWidget);
    expect(find.text('已提醒'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('临界会话'), findsNothing);
    expect(find.text('显示其余 2 条会话'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('已提醒'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('正文更新仅重建对应会话行，旧快照不能更改首页', (tester) async {
    final connection = Connection(MemoryVault());
    addTearDown(connection.dispose);
    final space = connection.workspace;
    Shell update(String preview, int sequence) => snapshot([
      thread('第一条', {
        'latestVisibleMessage': {'text': preview},
      }),
      thread('第二条'),
    ], sequence: sequence);
    space.applyShell(update('变更前', 4));
    await tester.pumpWidget(page(connection));
    final previous = tester.widget<Text>(find.text('第二条'));
    space.applyShell(update('变更后', 4));
    await tester.pump();
    expect(tester.widget<Text>(find.text('第二条')), same(previous));
    expect(find.textContaining('变更后', findRichText: true), findsOneWidget);
    space.applyShell(update('过期内容', 1));
    await tester.pump();
    expect(find.textContaining('过期内容', findRichText: true), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
