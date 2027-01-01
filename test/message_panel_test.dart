import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/app/i18n.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/features/chat/chat_page.dart';
import 'package:ice_code_mobile/features/chat/work_log.dart';
import 'package:ice_code_mobile/features/inspect/turn_item_page.dart';
import 'package:ice_code_mobile/features/inspect/workspace_files_sheet.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';
import 'package:ice_code_mobile/widgets/markdown_body.dart';

import 'connection_test.dart' show MemoryVault;
import 'support/ice_server.dart';

Json approval(String id) => {
  'id': id,
  'requestId': id,
  'threadId': 't0',
  'runId': 'run',
  'type': 'approval_request',
  'status': 'waiting',
  'requestKind': 'command',
  'prompt': 'git status',
  'reason': '检查改动',
  'cwd': '/project',
  'options': [
    {'decision': 'accept'},
    {'decision': 'decline'},
  ],
};

Json request(String id) => {
  'id': id,
  'threadId': 't0',
  'runId': 'run',
  'kind': 'command',
  'status': 'pending',
  'responseCapability': {'type': 'live'},
};

Future<Connection> panel(
  WidgetTester tester,
  List<Json> items, {
  List<Json>? requests,
}) async {
  final connection = Connection(MemoryVault())..threadId = 't0';
  addTearDown(connection.dispose);
  connection.workspace.applyDetail(
    Transcript(
      detailFixture(
        'Win',
        't0',
        count: 0,
        extraItems: items,
        runtimeRequests: requests,
      ),
    ),
  );
  await tester.pumpWidget(
    IceLocaleScope(
      languageCode: 'zh',
      child: MaterialApp(
        home: ChatPage(connection: connection, threadId: 't0'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return connection;
}

void main() {
  test('审批按类型、来源、完整性和当前请求复核，缺失与未知信息不能放行', () {
    for (final (item, req) in [
      (approval('a')..remove('prompt'), request('a')),
      (approval('a')..['iceTruncated'] = true, request('a')),
      (
        approval('a')..['requestKind'] = 'new-kind',
        request('a')..['kind'] = 'new-kind',
      ),
      (approval('a')..['threadId'] = 'parent', request('a')),
      (approval('a'), request('a')..['runId'] = 'different'),
      (approval('a'), request('a')..['userOnly'] = true),
      (approval('a'), request('a')..remove('responseCapability')),
      (
        approval('a')
          ..['options'] = [
            {'decision': 'decline'},
          ],
        request('a'),
      ),
    ]) {
      final detail = Transcript(
        detailFixture(
          'Win',
          't0',
          count: 0,
          extraItems: [item],
          runtimeRequests: [req],
        ),
      );
      expect(
        detail.rows.values.single.allowsDecision('accept'),
        isFalse,
        reason: '$item / $req',
      );
    }
  });

  testWidgets('按正文边界折叠不同工具，展开后显示参数、退出码和内联变更', (tester) async {
    tester.view.physicalSize = const Size(700, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final conn = await panel(tester, [
      {
        'id': 'cmd',
        'type': 'command_execution',
        'input': 'dart test',
        'exitCode': 1,
        'output': 'test failed',
        'status': 'failed',
      },
      {
        'id': 'tool',
        'type': 'dynamic_tool',
        'toolName': 'read',
        'toolSource': {'name': 'contextya'},
        'input': {'path': 'abc.dart'},
        'readPaths': ['abc.dart', 'abc.dart'],
        'output': [
          {'value': 42},
        ],
      },
      {
        'id': 'file',
        'type': 'file_change',
        'fileName': 'abc.dart',
        'operation': 'edit',
        'additions': 2,
        'deletions': 1,
        'diffStr': '+changed',
      },
      {'id': 'msg', 'type': 'assistant_message', 'text': '正在检查结果'},
      {
        'id': 'cmd2',
        'type': 'command_execution',
        'input': 'dart analyze',
        'output': 'success',
      },
    ]);
    expect(find.byType(WorkSummary), findsNWidgets(2));
    expect(find.textContaining('使用了 contextya'), findsOneWidget);
    expect(find.textContaining('读取了 1 个文件'), findsOneWidget);
    expect(find.textContaining('1 项失败'), findsOneWidget);
    expect(find.byType(WorkActivityCard), findsNothing);
    await tester.tap(find.textContaining('使用了 contextya'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkActivityCard), findsNWidgets(3));
    expect(find.textContaining('退出码 1'), findsOneWidget);
    await tester.tap(find.textContaining('编辑 · abc.dart'));
    await tester.pumpAndSettle();
    expect(find.text('+changed', findRichText: true), findsWidgets);
    await tester.tap(find.textContaining('工具 · contextya'));
    await tester.pumpAndSettle();
    expect(find.text('[{"value":42}]', findRichText: true), findsWidgets);
    final original = tester.widget<IceMarkdownBody>(
      find.byType(IceMarkdownBody),
    );
    final result = conn.workspace.detail.value!.applyDelta(
      ThreadDelta(
        prevSequence: 1,
        sequence: 2,
        changes: [
          {
            'type': 'turn-item.text-appended',
            'field': 'output',
            'itemId': 'cmd2',
            'textDelta': '!',
          },
        ],
      ),
    );
    conn.workspace.applyDetail(result.transcript);
    await tester.pump();
    expect(
      tester.widget<IceMarkdownBody>(find.byType(IceMarkdownBody)),
      same(original),
    );
    await tester.tap(find.textContaining('使用了 contextya'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkActivityCard), findsNothing);
  });

  testWidgets('折叠预览落在加粗列表的行内代码中时保留格式，展开再收起不污染原文', (tester) async {
    tester.view.physicalSize = const Size(1024, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final title = 'perf(db): optimize ${'查询' * 40}';
    final markdown = '1. ${'a' * 1160}\n2. **`1564dfe` — `$title`**\n3. 完整尾部';
    await panel(tester, [
      {'id': 'msg', 'type': 'assistant_message', 'text': markdown},
    ]);

    TextSpan secondItem() => tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((widget) => widget.textSpan)
        .whereType<TextSpan>()
        .singleWhere((span) => span.toPlainText().contains('1564dfe'));

    final folded = secondItem();
    expect(folded.toPlainText(), startsWith('1564dfe — perf(db):'));
    expect(folded.toPlainText(), endsWith('…'));
    final strong = folded.children!.single as TextSpan;
    expect(strong.style?.fontWeight, FontWeight.w700);
    expect(strong.children!.last.style?.fontFamily, 'monospace');
    expect(find.text('完整尾部'), findsNothing);

    await tester.tap(find.text('展开更多'));
    await tester.pumpAndSettle();
    expect(secondItem().toPlainText(), '1564dfe — $title');
    expect(find.text('完整尾部'), findsOneWidget);
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(secondItem().toPlainText(), folded.toPlainText());
    expect(find.text('完整尾部'), findsNothing);
  });

  testWidgets('计划提案折叠在链接文字中时仍能打开完整地址', (tester) async {
    const url = 'https://example.com/docs/chapter#details';
    await panel(tester, [
      {
        'id': 'plan',
        'type': 'proposed_plan',
        'markdown': '${'a' * 1180}\n\n[说明${'文档' * 20}]($url)\n\n提案末尾',
      },
    ]);
    expect(find.text('提案末尾'), findsNothing);
    final link = find.textContaining('说明文档', findRichText: true);
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.textContaining(url), findsOneWidget);
  });

  testWidgets('长代码块从原文复制，保留 CRLF、反斜杠和末尾空格，服务端裁剪时禁止复制片段', (tester) async {
    String? clipboard;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = call.arguments['text'];
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final code = 'final path = r"C:\\test";  \r\n${'x' * 1700}';
    final markdown = '示例\r\n\r\n```dart\r\n$code\r\n```';
    final conn = await panel(tester, [
      {'id': 'msg', 'type': 'assistant_message', 'text': markdown},
    ]);
    final spans = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((widget) => widget.textSpan)
        .whereType<TextSpan>();
    expect(
      spans.any(
        (span) =>
            span.children?.any((part) => part.style?.color != null) == true,
      ),
      isTrue,
    );
    await tester.tap(find.text('复制'));
    await tester.pump();
    expect(clipboard, code);
    clipboard = null;
    conn.workspace.applyDetail(
      Transcript(
        detailFixture(
          'Win',
          't0',
          count: 0,
          extraItems: [
            {
              'id': 'msg',
              'type': 'assistant_message',
              'text': preview(markdown, 900),
              'iceTruncated': true,
            },
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('复制'));
    await tester.pump();
    expect(clipboard, isNull);
  });

  testWidgets('时间开关、提案和多请求面板独立切换，敏感请求不展示内容', (tester) async {
    final now = DateTime.now();
    final conn = await panel(
      tester,
      [
        {
          'id': 'plan',
          'type': 'proposed_plan',
          'markdown': '步骤一',
          'updatedAt': now.toIso8601String(),
        },
        approval('a'),
        approval('b')..['prompt'] = 'private-value',
      ],
      requests: [request('a'), request('b')..['userOnly'] = true],
    );
    final time = messageTime(tester.element(find.byType(ChatPage)), now);
    expect(find.text(time), findsOneWidget);
    expect(find.text('计划提案'), findsOneWidget);
    expect(find.text('步骤一'), findsOneWidget);
    expect(find.text('目录：/project'), findsOneWidget);
    await tester.tap(find.text('审批 2/2'));
    await tester.pumpAndSettle();
    expect(find.textContaining('private-value'), findsNothing);
    expect(find.textContaining('敏感请求'), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byTooltip('展开待处理请求'), findsOneWidget);
    expect(conn.workspace.detail.value!.pendingApprovals, hasLength(2));
    await conn.preferences.setShowMessageTimestamps(false);
    await tester.pump();
    expect(find.text(time), findsNothing);
    conn.workspace.applyDetail(
      conn.workspace.detail.value!
          .applyDelta(
            ThreadDelta(
              prevSequence: 1,
              sequence: 2,
              changes: [
                {'type': 'runtime-request.removed', 'requestId': 'b'},
              ],
            ),
          )
          .transcript,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('private-value', skipOffstage: false),
      findsNothing,
    );
    expect(conn.workspace.detail.value!.pendingApprovals, hasLength(1));
  });

  testWidgets('向前分页延续已展开的工具组，但隔离其他来源和轮次', (tester) async {
    final conn = await panel(tester, [
      {
        'id': 'recent',
        'runId': 'run',
        'type': 'command_execution',
        'input': 'dart test',
      },
    ]);
    await tester.tap(find.byType(WorkSummary));
    await tester.pumpAndSettle();
    final detail = conn.workspace.detail.value!;
    conn.workspace.applyDetail(
      detail.prependHistory({
        'items': [
          for (final (source, id, run) in [
            ('other', 'recent', 'run'),
            ('t0', 'other', 'old'),
            ('t0', 'prior', 'run'),
          ])
            {
              'sourceThreadId': source,
              'sourceItemId': id,
              'item': {
                'id': id,
                'type': 'dynamic_tool',
                'runId': run,
                'toolName': 'read',
                'output': {'a': 1},
              },
            },
        ],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.byType(WorkSummary), findsNWidgets(3));
    expect(find.byType(WorkActivityCard), findsNWidgets(2));
    expect(find.textContaining('dart test'), findsOneWidget);
  });

  testWidgets('审批与问答记录展示最终决定、选项原文、补充回答和回答附件', (tester) async {
    await panel(tester, [
      approval('a')
        ..['status'] = 'completed'
        ..['decision'] = 'accept',
      {
        'id': 'q',
        'type': 'user_input_request',
        'status': 'completed',
        'questions': [
          {
            'id': 'color',
            'question': '颜色',
            'options': [
              {'value': 'red', 'label': '红色'},
            ],
          },
        ],
        'questionAnswer': {
          'answers': {
            'color': {
              'answers': ['red'],
            },
            'more': {
              'answers': ['加大'],
            },
          },
          'questionTextById': {'more': '补充说明'},
          'attachmentsByQuestionId': {
            'more': [
              {'id': 'f', 'type': 'file', 'name': '备注.txt'},
            ],
          },
        },
      },
    ]);
    expect(find.textContaining('已批准一次'), findsOneWidget);
    await tester.tap(find.textContaining('提问记录'));
    await tester.pumpAndSettle();
    for (final text in ['回答：红色', '补充说明', '回答：加大', '备注.txt']) {
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('长命令输出默认折叠，展开显示尾部，全文分段不丢失字符', (tester) async {
    final text = '${'A' * 8191}😀\r\n${'b' * 8400}末尾';
    await panel(tester, [
      {
        'id': 'cmd',
        'type': 'command_execution',
        'input': 'dart test',
        'output': text,
      },
    ]);
    expect(find.text('查看完整内容'), findsNothing);
    await tester.tap(find.byType(WorkSummary));
    await tester.pumpAndSettle();
    expect(find.text('仅显示末尾输出'), findsOneWidget);
    expect(find.textContaining('末尾', findRichText: true), findsWidgets);
    await tester.tap(find.text('查看完整内容'));
    await tester.pumpAndSettle();
    expect(tester.widget<LongTextView>(find.byType(LongTextView)).text, text);
    final list = tester.widget<ListView>(
      find.descendant(
        of: find.byType(LongTextView),
        matching: find.byType(ListView),
      ),
    );
    final children = list.childrenDelegate as SliverChildBuilderDelegate;
    final context = tester.element(find.byType(LongTextView));
    final parts = [
      for (var i = 0; i < children.childCount!; i++)
        (children.builder(context, i) as SelectableText).data!,
    ];
    expect(parts.first, 'A' * 8191);
    expect(parts.join(), text);
  });

  testWidgets('搜索结果、压缩分隔线和成组子任务各自保留状态', (tester) async {
    tester.view.physicalSize = const Size(360, 1120);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await panel(tester, [
      {
        'id': 'f',
        'type': 'file_search',
        'pattern': 'target',
        'results': [
          {
            'fileName': 'lib/test.dart',
            'line': 32,
            'preview': 'return target;',
          },
        ],
      },
      {
        'id': 'w',
        'type': 'web_search',
        'patterns': ['flutter'],
        'results': [
          {
            'title': 'Flutter API',
            'url': 'https://api.flutter.dev/',
            'snippet': '文档',
          },
        ],
      },
      {'id': 'c', 'type': 'compaction', 'status': 'failed', 'summary': '整理中断'},
      for (final id in ['A', 'B'])
        {
          'id': 'row-$id',
          'type': 'subagent',
          'subagentId': id,
          'title': '任务$id',
          'status': 'running',
        },
    ]);
    expect(find.textContaining('上下文整理 · 失败'), findsOneWidget);
    expect(find.textContaining('2 个子任务，2 项进行中'), findsOneWidget);
    await tester.tap(find.textContaining('搜索文件 1 次'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('文件搜索 · target'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('网页搜索 · flutter'));
    await tester.pumpAndSettle();
    expect(find.text('lib/test.dart:32'), findsOneWidget);
    expect(find.text('Flutter API'), findsOneWidget);
    expect(find.byTooltip('复制来源网址'), findsOneWidget);
    await tester.tap(find.textContaining('2 个子任务'));
    await tester.pumpAndSettle();
    expect(find.textContaining('子任务 · 任务'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('表格中的文件链接保留行号，正文混排图片保留说明', (tester) async {
    String? path;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IceMarkdownBody(
            cacheKey: 'table',
            markdown:
                '前 ![示意图](https://example.com/a.png) 后\n\n|文件|\n|---|\n|[入口](lib/main.dart#L12)|',
            onOpenWorkspaceFile: (value) => path = value,
          ),
        ),
      ),
    );
    expect(find.textContaining('示意图'), findsOneWidget);
    await tester.tap(find.text('入口', findRichText: true));
    expect(path, 'lib/main.dart#L12');
    expect(workspaceTarget(path!, null), (path: 'lib/main.dart', line: 12));
    expect(workspaceTarget(r'E:\Demo\My File.dart:5', r'E:\Demo'), (
      path: 'My File.dart',
      line: 5,
    ));
    expect(workspaceTarget(r'E:\Demo2\hidden.txt', r'E:\Demo'), isNull);
    expect(workspaceTarget('../hidden.txt', null), isNull);
  });
}
