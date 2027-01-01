import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/app/theme.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/features/chat/chat_page.dart';
import 'package:ice_code_mobile/features/chat/work_log.dart';
import 'package:ice_code_mobile/features/home/home_page.dart';
import 'package:ice_code_mobile/features/inspect/workspace_files_sheet.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';
import 'package:ice_code_mobile/widgets/markdown_body.dart';
import 'package:ice_code_mobile/widgets/signed_image.dart';

import 'connection_test.dart' show MemoryVault;
import 'support/ice_server.dart';

class SurfaceConnection extends Connection {
  SurfaceConnection({
    String driver = 'claude',
    String? message,
    List<Json>? runs,
  }) : super(MemoryVault()) {
    current = Credential(
      'demo',
      Uri.parse('http://localhost'),
      'demo',
      fixtureToken,
      windows,
      DateTime.utc(2100),
    );
    grant = Grant(current!, const [
      'orchestration:read',
      'orchestration:operate',
      'filesystem:read',
    ]);
    environments = Environments({
      'activeEnvironmentId': windows,
      'environments': [
        {'id': windows, 'label': 'Demo', 'online': true},
      ],
    });
    phase = Phase.ready;
    threadId = 't0';
    final data = detailFixture(
      'Demo',
      't0',
      count: 2,
      text: message,
      runs: runs,
    );
    final thread = data['projection']['thread'] as Json;
    thread['worktreePath'] = r'E:\Demo';
    thread['modelSelection'] = {
      'instanceId': driver,
      'model': driver == 'claude' ? 'Sonnet' : 'gpt-5.4',
    };
    thread['providerInstanceId'] = driver;
    workspace.applyDetail(Transcript(data));
  }

  final sent = <(String, ModelConfigInfo?)>[];
  @override
  DateTime? pendingRunSince;

  @override
  String? get pendingRunMessageId => pendingRunSince == null ? null : 'local';

  void jumpTo(String messageId) {
    jumpToMessageId = messageId;
    notifyListeners();
  }

  @override
  Future<void> sendMessage({
    required String targetThreadId,
    required String draftKey,
    String followUpMode = 'auto',
    ModelConfigInfo? modelOverride,
  }) async {
    sent.add((followUpMode, modelOverride));
    if (followUpMode == 'auto') {
      pendingRunSince = DateTime.now();
      notifyListeners();
    }
  }
}

void main() {
  testWidgets('用户图片在气泡上方并保留画廊，文件和引用仍在下方', (tester) async {
    final conn = SurfaceConnection();
    addTearDown(conn.dispose);
    conn.workspace.applyDetail(
      Transcript(
        detailFixture(
          'Demo',
          't0',
          count: 0,
          extraItems: [
            {
              'id': 'question',
              'type': 'user_message',
              'text': '对比两张图',
              'attachments': [
                {'id': 'a', 'name': 'a.png', 'type': 'image'},
                {'id': 'file', 'name': 'note.txt', 'type': 'file'},
                {'id': 'b', 'name': 'b.jpg', 'mimeType': 'image/jpeg'},
              ],
              'context': {
                'records': [
                  {'label': '引用片段'},
                ],
              },
            },
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    final question = tester.getRect(find.text('对比两张图'));
    final images = find.byType(SignedImageTile);
    expect(images, findsNWidgets(2));
    for (final image in [images.first, images.last]) {
      expect(tester.getBottomLeft(image).dy, lessThan(question.top));
      expect(tester.widget<SignedImageTile>(image).gallery, ['a', 'b']);
    }
    expect(
      tester.getTopLeft(find.text('note.txt')).dy,
      greaterThan(question.bottom),
    );
    expect(
      tester.getTopLeft(find.text('引用片段')).dy,
      greaterThan(question.bottom),
    );
  });

  testWidgets('插入消息不跟随运行中 Diff，结束后的 Diff 独立靠左并留在原轮次', (tester) async {
    final conn = SurfaceConnection();
    addTearDown(conn.dispose);
    void update(String status) {
      conn.workspace.applyDetail(
        Transcript(
          detailFixture(
            'Demo',
            't0',
            count: 0,
            runs: [
              {
                'id': 'old',
                'threadId': 't0',
                'status': status,
                'iceDiffTurnCount': 2,
              },
              if (status == 'completed')
                {
                  'id': 'new',
                  'threadId': 't0',
                  'status': 'running',
                  'iceDiffTurnCount': 3,
                },
            ],
            extraItems: [
              {
                'id': 'progress',
                'type': 'assistant_message',
                'runId': 'old',
                'text': '进度',
              },
              {
                'id': 'steer',
                'type': 'user_message',
                'runId': 'old',
                'text': '插入补充',
                'inputIntent': 'promoted_queued_to_steer',
              },
              if (status == 'completed')
                {
                  'id': 'question',
                  'type': 'user_message',
                  'runId': 'new',
                  'text': '下一轮',
                },
            ],
          ),
        ),
      );
    }

    update('running');
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('本轮 Diff'), findsNothing);
    expect(find.byTooltip('查看代码变更 Diff'), findsNothing);
    update('completed');
    await tester.pumpAndSettle();
    expect(conn.workspace.detail.value!.latestDiffTurnCount, 2);
    expect(find.byTooltip('查看代码变更 Diff'), findsOneWidget);
    final diff = find.text('查看本轮 Diff (#2)');
    expect(diff, findsOneWidget);
    expect(find.text('查看本轮 Diff (#3)'), findsNothing);
    final icon = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('timeline')),
        matching: find.byIcon(Icons.difference_outlined),
      ),
    );
    final chat = tester.getRect(find.byKey(const ValueKey('timeline')));
    expect(icon.left, lessThan(chat.left + 40));
    expect(
      tester.getCenter(diff).dy,
      inExclusiveRange(
        tester.getBottomLeft(find.text('插入补充')).dy,
        tester.getTopLeft(find.text('下一轮')).dy,
      ),
    );
  });

  testWidgets('发送后即显示 Working，等首帧和执行中只显示一行，暂停队列不显示', (tester) async {
    final conn = SurfaceConnection();
    addTearDown(conn.dispose);
    void update(List<Json> runs) {
      conn.workspace.applyDetail(
        Transcript(detailFixture('Demo', 't0', count: 0, runs: runs)),
      );
    }

    update([]);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('此会话暂无消息'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('thread-composer-input')),
      '发起任务',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send-message-btn')));
    await tester.pump();
    final working = find.textContaining('Working ');
    expect(working, findsOneWidget);
    expect(find.text('此会话暂无消息'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Working 5s'), findsOneWidget);

    conn.pendingRunSince = null;
    for (final status in ['starting', 'running', 'compacting']) {
      update([
        {
          'id': 'run',
          'threadId': 't0',
          'status': status,
          'userMessageId': 'local',
          if (status == 'running')
            'startedAt': DateTime.now().toIso8601String(),
        },
      ]);
      await tester.pump();
      expect(find.text('Working 5s'), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Working 6s'), findsOneWidget);
    update([
      {'id': 'run', 'threadId': 't0', 'status': 'completed'},
      {'id': 'next', 'threadId': 't0', 'status': 'queued', 'queueHeld': true},
    ]);
    await tester.pumpAndSettle();
    expect(working, findsNothing);
    expect(find.text('队列已暂停 (1)'), findsOneWidget);
  });

  testWidgets('Working 容忍轮次时间和消息关联晚到，换轮或其他来源的消息独立计时', (tester) async {
    final conn = SurfaceConnection()..pendingRunSince = DateTime.now();
    addTearDown(conn.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Working 5s'), findsOneWidget);

    Future<void> update(String id, {String? messageId}) async {
      conn.workspace.applyDetail(
        Transcript(
          detailFixture(
            'Demo',
            't0',
            count: 0,
            runs: [
              {
                'id': id,
                'threadId': 't0',
                'status': messageId == null ? 'starting' : 'running',
                'userMessageId': ?messageId,
                if (messageId != null)
                  'startedAt': DateTime.now().toIso8601String(),
              },
            ],
          ),
        ),
      );
      await tester.pump();
    }

    conn.pendingRunSince = null;
    await update('a');
    expect(find.text('Working 5s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await update('a', messageId: 'local');
    expect(find.text('Working 7s'), findsOneWidget);
    await update('b');
    expect(find.text('Working 0s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await update('b', messageId: 'other');
    expect(find.text('Working 1s'), findsOneWidget);

    conn.pendingRunSince = DateTime.now();
    conn.workspace.applyDetail(
      Transcript(detailFixture('Demo', 't0', count: 0)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Working 3s'), findsOneWidget);
    conn.pendingRunSince = null;
    await update('c');
    expect(find.text('Working 3s'), findsOneWidget);
    await update('c', messageId: 'remote');
    expect(find.text('Working 0s'), findsOneWidget);
  });

  testWidgets('分栏中上下文整理完成仍在工作，轮次结束增量才显示本轮和顶部 Diff', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final conn = SurfaceConnection();
    addTearDown(conn.dispose);
    conn.workspace.applyShell(Shell(shellFixture('Demo', 2)['snapshot']));
    const run = {
      'id': 'run83',
      'threadId': 't0',
      'status': 'running',
      'iceDiffTurnCount': 83,
    };
    conn.workspace.applyDetail(
      Transcript(
        detailFixture(
          'Demo',
          't0',
          count: 0,
          runs: [run],
          extraItems: [
            {
              'id': 'progress',
              'type': 'assistant_message',
              'runId': 'run83',
              'text': '仍在执行',
            },
            {
              'id': 'compact',
              'type': 'compaction',
              'runId': 'run83',
              'status': 'completed',
            },
          ],
        ),
      ),
    );
    await tester.pumpWidget(MaterialApp(home: HomePage(connection: conn)));
    await tester.pumpAndSettle();
    final progress = find.byKey(const ValueKey('turn-progress'));
    expect(find.text('上下文整理 · 已完成'), findsOneWidget);
    expect(find.byKey(const ValueKey('stop-run-btn')), findsOneWidget);
    expect(find.byIcon(Icons.difference_outlined), findsNothing);
    expect(conn.workspace.detail.value!.latestDiffTurnCount, isNull);
    expect(
      find.descendant(of: progress, matching: find.textContaining('进行中 ')),
      findsOneWidget,
    );
    final input = find.byKey(const ValueKey('thread-composer-input'));
    expect(
      tester.getBottomLeft(progress).dy,
      lessThan(tester.getTopLeft(input).dy),
    );
    await tester.enterText(input, '下一条草稿');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stop-run-btn')), findsNothing);
    expect(progress, findsOneWidget);

    void updateRun(Json fields) {
      final sequence = conn.workspace.detail.value!.sequence;
      conn.workspace.applyDetailDelta(
        ThreadDelta(
          sequence: sequence + 1,
          prevSequence: sequence,
          threadId: 't0',
          changes: [
            {
              'type': 'run.updated',
              'payload': {...run, ...fields},
            },
          ],
        ),
      );
    }

    updateRun({'iceStopRequested': true});
    await tester.pumpAndSettle();
    expect(find.textContaining('停止中 '), findsOneWidget);
    expect(find.byIcon(Icons.difference_outlined), findsNothing);
    updateRun({'status': 'interrupted'});
    await tester.pumpAndSettle();
    expect(progress, findsNothing);
    expect(find.text('查看本轮 Diff (#83)'), findsOneWidget);
    expect(find.byIcon(Icons.difference_outlined), findsNWidgets(2));
  });

  testWidgets('打开队列后切轮不允许改投新轮，切会话不显示另一条队列', (tester) async {
    final conn = SurfaceConnection();
    addTearDown(conn.dispose);
    void update(String id, String active) {
      conn.threadId = id;
      final data = detailFixture(
        'Demo',
        id,
        count: 0,
        runs: [
          {'id': active, 'threadId': id, 'status': 'running'},
          {
            'id': 'queued',
            'threadId': id,
            'status': 'queued',
            'userMessageId': 'm',
          },
        ],
      );
      data['projection']['messages'] = [
        {
          'id': 'm',
          'threadId': id,
          'runId': 'queued',
          'role': 'user',
          'createdBy': 'agent',
          'creationSource': 'cli',
          'text': '排队消息 $id',
        },
      ];
      conn.workspace.applyDetail(Transcript(data));
    }

    update('t0', 'first');
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('排队中 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('排队消息 t0'), findsOneWidget);
    expect(find.text('插入当前轮'), findsOneWidget);
    expect(find.text('编辑'), findsNothing);
    update('t0', 'second');
    await tester.pumpAndSettle();
    expect(find.text('插入当前轮'), findsNothing);
    update('t1', 'other');
    await tester.pumpAndSettle();
    expect(find.text('排队消息 t1'), findsNothing);
    expect(find.text('排队消息 t0'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('用户操作靠右、助手操作靠左，均在正文下方，复制和引用保留原文', (tester) async {
    const reply = '**完成**\n继续检查。';
    final conn = SurfaceConnection(message: reply);
    addTearDown(conn.dispose);
    String? clipboard;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = call.arguments['text'];
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    final copies = find.byIcon(Icons.copy_rounded);
    final quote = find.byIcon(Icons.format_quote_rounded);
    expect(copies, findsNWidgets(2));
    final timeline = tester.getRect(find.byKey(const ValueKey('timeline')));
    final question = tester.getRect(find.textContaining('请检查 Demo'));
    final answer = tester.getRect(find.byType(IceMarkdownBody));
    final userCopy = find.descendant(
      of: find.byKey(const ValueKey<RowId>((source: 't0', item: 'i0'))),
      matching: copies,
    );
    final assistantCopy = find.descendant(
      of: find.byKey(const ValueKey<RowId>((source: 't0', item: 'i1'))),
      matching: copies,
    );
    expect(question.right, greaterThan(timeline.right - 40));
    expect(question.width, lessThan(timeline.width * 0.85));
    expect(tester.getCenter(userCopy).dx, closeTo(question.right, 10));
    expect(
      tester.getCenter(userCopy).dy,
      inExclusiveRange(question.bottom, answer.top),
    );
    expect(tester.getCenter(assistantCopy).dx, closeTo(answer.left, 20));
    expect(tester.getCenter(assistantCopy).dy, greaterThan(answer.bottom));
    expect(quote, findsNothing);
    await tester.tap(userCopy);
    await tester.pump();
    expect(clipboard, contains('请检查 Demo'));
    await tester.tap(assistantCopy);
    await tester.pump();
    expect(clipboard, reply);
    final input = find.byKey(const ValueKey('thread-composer-input'));
    await tester.enterText(input, '保留草稿');
    await tester.longPress(assistantCopy);
    await tester.pumpAndSettle();
    expect(quote, findsOneWidget);
    await tester.tap(quote);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(input).controller!.text,
      '保留草稿\n\n> **完成**\n> 继续检查。\n\n',
    );
    expect(conn.sent, isEmpty);
  });

  testWidgets('仅已结束轮次的末条回复显示操作，后续工具结果不影响定位', (tester) async {
    final conn = SurfaceConnection();
    addTearDown(conn.dispose);
    void update({
      String status = 'completed',
      bool truncated = false,
      bool streaming = false,
    }) {
      conn.workspace.applyDetail(
        Transcript(
          detailFixture(
            'Demo',
            't0',
            count: 0,
            runs: [
              {'id': 'r', 'threadId': 't0', 'status': status, 'ordinal': 1},
            ],
            extraItems: [
              {
                'id': 'first',
                'type': 'assistant_message',
                'runId': 'r',
                'text': '进度',
              },
              {
                'id': 'last',
                'type': 'assistant_message',
                'runId': 'r',
                'text': '最终回复',
                'iceTruncated': truncated,
                'streaming': streaming,
              },
              {
                'id': 'tool',
                'type': 'command_execution',
                'runId': 'r',
                'status': 'completed',
              },
            ],
          ),
        ),
      );
    }

    update(status: 'running');
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    final copies = find.byIcon(Icons.copy_rounded);
    final quote = find.byIcon(Icons.format_quote_rounded);
    expect(copies, findsNothing);
    expect(quote, findsNothing);
    expect(find.text('进度'), findsOneWidget);
    update(streaming: true);
    await tester.pump();
    expect(copies, findsNothing);
    expect(quote, findsNothing);
    expect(find.text('进度'), findsOneWidget);
    update(status: 'failed');
    await tester.pump();
    expect(find.text('进度'), findsOneWidget);
    expect(find.byType(RunWorkHeader), findsNothing);
    update(truncated: true);
    await tester.pump();
    expect(copies, findsNothing);
    expect(quote, findsNothing);
    update();
    await tester.pumpAndSettle();
    expect(copies, findsOneWidget);
    expect(quote, findsNothing);
    expect(find.text('进度'), findsNothing);
    expect(
      tester.getCenter(copies).dy,
      greaterThan(tester.getBottomLeft(find.text('最终回复')).dy),
    );
    await tester.longPress(copies);
    await tester.pumpAndSettle();
    expect(quote, findsOneWidget);
  });

  testWidgets('完成后将交错的工具和过程消息收成一个耗时行，保留最终答复和手动折叠', (tester) async {
    final conn = SurfaceConnection();
    addTearDown(conn.dispose);
    final start = DateTime.now();
    final end = start.add(const Duration(minutes: 2));
    final data = detailFixture(
      'Demo',
      't0',
      count: 0,
      runs: [
        {
          'id': 'run',
          'threadId': 't0',
          'status': 'completed',
          'startedAt': start.toIso8601String(),
          'completedAt': end.toIso8601String(),
        },
      ],
      extraItems: [
        {
          'id': 'p',
          'runId': 'run',
          'type': 'user_message',
          'text': '检查一下',
          'createdAt': start.toIso8601String(),
        },
        {
          'id': 'a',
          'runId': 'run',
          'type': 'assistant_message',
          'phase': 'final_answer',
          'text': '先前答复',
        },
        {'id': 't1', 'runId': 'run', 'type': 'reasoning', 'text': '检查配置'},
        {
          'id': 'b',
          'messageId': 'progress',
          'runId': 'run',
          'type': 'assistant_message',
          'text': '正在运行测试',
        },
        {
          'id': 't2',
          'runId': 'run',
          'type': 'command_execution',
          'input': 'flutter test',
        },
        {
          'id': 'c',
          'runId': 'run',
          'type': 'assistant_message',
          'text': '测试通过',
          'updatedAt': end.toIso8601String(),
        },
      ],
    );
    conn.workspace.applyDetail(Transcript(data));
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    final header = find.byType(RunWorkHeader);
    expect(header, findsOneWidget);
    expect(
      tester.widget<RunWorkHeader>(header).duration,
      const Duration(minutes: 2),
    );
    expect(find.byType(WorkSummary), findsNothing);
    expect(find.text('正在运行测试'), findsNothing);
    expect(find.text('先前答复'), findsOneWidget);
    expect(find.text('测试通过'), findsOneWidget);
    expect(find.textContaining('已完成 ·'), findsNothing);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.text('正在运行测试'), findsOneWidget);
    expect(find.byType(WorkActivityCard), findsNWidgets(2));
    expect(find.text('测试通过'), findsOneWidget);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.text('正在运行测试'), findsNothing);
    final promptCopy = find.descendant(
      of: find.byKey(const ValueKey<RowId>((source: 't0', item: 'p'))),
      matching: find.byIcon(Icons.copy_rounded),
    );
    await tester.longPress(promptCopy);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.unfold_less));
    await tester.pumpAndSettle();
    expect(find.text('测试通过'), findsNothing);
    await tester.tap(find.byIcon(Icons.unfold_more));
    await tester.pumpAndSettle();
    expect(find.text('测试通过'), findsOneWidget);
    conn.jumpTo('progress');
    await tester.pumpAndSettle();
    expect(find.text('正在运行测试'), findsOneWidget);
    expect(conn.jumpToMessageId, isNull);
  });

  testWidgets('浅色和深色独立聊天页有实色底板，单行和展开态共用编辑器', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(344, 740);
    addTearDown(tester.view.reset);
    final conn = SurfaceConnection();
    addTearDown(conn.dispose);
    final input = find.byKey(const ValueKey('thread-composer-input'));
    final surface = find.byKey(const ValueKey('thread-composer-surface'));
    final send = find.byKey(const ValueKey('send-message-btn'));
    for (final brightness in Brightness.values) {
      final theme = iceTheme(brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: ChatPage(connection: conn, threadId: 't0'),
        ),
      );
      await tester.pumpAndSettle();
      final sheet = find.ancestor(
        of: find.byKey(const ValueKey('timeline')),
        matching: find.byType(ScreenSheetCard),
      );
      expect(sheet, findsOneWidget);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor?.a,
        1,
      );
      expect(tester.getRect(surface).left, 12);
      expect(tester.getRect(surface).right, 332);
      expect(tester.getRect(surface).height, 46);
      expect(tester.getCenter(input).dy, closeTo(tester.getCenter(send).dy, 1));
    }
    await tester.tap(send);
    expect(conn.sent, isEmpty);
    await tester.tap(input);
    await tester.enterText(input, '一\n二');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '一\n二');
    expect(
      tester.getBottomLeft(input).dy,
      lessThan(tester.getTopLeft(send).dy),
    );
    await tester.enterText(input, '这是一个足以让短输入框自动展开的长句子，输入法应保持焦点。');
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(input).dy,
      lessThan(tester.getTopLeft(send).dy),
    );
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).last)
          .focusNode
          .hasFocus,
      isTrue,
    );
    await tester.enterText(input, '问');
    await tester.pumpAndSettle();
    expect(tester.getCenter(input).dy, closeTo(tester.getCenter(send).dy, 1));
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(conn.sent, [('auto', null)]);
  });

  testWidgets('附件面板在手机全宽、平板限宽居中，取消后保留草稿及主机上限', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final conn = SurfaceConnection();
    addTearDown(conn.dispose);
    conn.workspace.applyConfig(
      Configuration({
        'capabilities': {
          'fileAttachments': {'maxUploadBytes': 8 * 1024 * 1024},
        },
      }),
    );
    for (final (size, sheetWidth) in const [
      (Size(360, 800), 360.0),
      (Size(800, 360), 800.0),
      (Size(600, 960), 568.0),
      (Size(960, 600), 568.0),
      (Size(800, 1280), 640.0),
      (Size(1280, 800), 640.0),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: iceTheme(Brightness.light),
          home: ChatPage(connection: conn, threadId: 't0'),
        ),
      );
      final input = find.byKey(const ValueKey('thread-composer-input'));
      await tester.enterText(input, '保留这条草稿');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('thread-add-attachment')));
      await tester.pumpAndSettle();
      final surface = find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Material),
          )
          .first;
      final bounds = tester.getRect(surface);
      expect(bounds.width, sheetWidth);
      expect(bounds.center.dx, size.width / 2);
      expect(bounds.bottom, size.height);
      expect(find.text('≤ 10 MiB'), findsOneWidget);
      expect(find.text('≤ 8 MiB'), findsOneWidget);
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, '保留这条草稿');
    }
  });

  testWidgets('运行中空草稿显示停止，长按可选插入，修改模型参数后只排队', (tester) async {
    final conn = SurfaceConnection(
      driver: 'codex',
      runs: [
        {'id': 'run', 'threadId': 't0', 'status': 'running', 'ordinal': 1},
      ],
    );
    addTearDown(conn.dispose);
    conn.workspace.applyConfig(
      Configuration(
        {},
        providers: [
          ProviderCatalogInfo.fromJson({
            ...defaultProvidersFixture().first,
            'availability': 'available',
          }),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stop-run-btn')), findsOneWidget);
    final send = find.byKey(const ValueKey('send-message-btn'));
    await tester.enterText(
      find.byKey(const ValueKey('thread-composer-input')),
      '补充问题',
    );
    await tester.pumpAndSettle();
    await tester.longPress(send);
    await tester.pumpAndSettle();
    await tester.tap(find.text('插入当前轮（Steer）'));
    await tester.pumpAndSettle();
    expect(conn.sent, [('steer', null)]);
    await tester.tap(find.byKey(const ValueKey('thread-model-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reasoning'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('High'));
    await tester.pumpAndSettle();
    expect(find.text('Reset'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(conn.sent, hasLength(1));
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(conn.sent.last.$1, 'queue');
    expect(conn.sent.last.$2?.reasoningEffort, 'high');
  });

  testWidgets('工作区 PNG 链接和内嵌图片用同一工作树加载，拒绝越界', (tester) async {
    final conn = SurfaceConnection(
      message:
          '![预览](build/a%20b.PNG)\n\n[打开图片](build/a%20b.PNG)\n\n![非法](%2E%2E/secret.png)',
    );
    addTearDown(conn.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: conn, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    final image = find.byType(SignedImageTile);
    expect(image, findsOneWidget);
    expect(
      tester.widget<SignedImageTile>(image).workspacePath,
      'E:/Demo/build/a b.PNG',
    );
    expect(conn.workspace.mediaPath('t0', r'E:\Other\a.jpg'), isNull);
    await tester.tap(find.text('打开图片', findRichText: true).first);
    await tester.pumpAndSettle();
    expect(find.byType(WorkspaceFilesPage), findsOneWidget);
    final zoom = tester.widget<SignedImageTile>(image);
    expect(zoom.fullscreen, isTrue);
    expect(zoom.workspacePath, 'E:/Demo/build/a b.PNG');
    expect(zoom.threadId, 't0');
  });
}
