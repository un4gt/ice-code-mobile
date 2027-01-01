import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/features/chat/chat_page.dart';
import 'package:ice_code_mobile/features/home/home_page.dart';
import 'package:ice_code_mobile/features/pairing/pairing_page.dart';
import 'package:ice_code_mobile/features/settings/settings_page.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';
import 'package:ice_code_mobile/widgets/markdown_body.dart';

import 'connection_test.dart' show MemoryVault;
import 'support/ice_server.dart';

Connection _seededConnection({required List<String> permissions}) {
  final conn = Connection(MemoryVault());
  final cred = Credential(
    '10000000-0000-4000-8000-000000000010',
    Uri.parse('https://workstation.ts.net:3774'),
    'ice_session_3774',
    '10000000-0000-4000-8000-000000000011',
    '10000000-0000-4000-8000-000000000012',
    DateTime.utc(2040),
  );
  conn.profiles.add(cred);
  conn.current = cred;
  conn.phase = Phase.ready;
  conn.grant = Grant.verify(cred, {
    'authenticated': true,
    'sessionMethod': 'browser-session-cookie',
    'sessionId': '10000000-0000-4000-8000-000000000012',
    'expiresAt': '2040-12-28T00:00:00Z',
    'permissions': permissions,
  });
  conn.environments = Environments({
    'activeEnvironmentId': windows,
    'environments': [
      {'id': windows, 'label': 'Windows', 'online': true},
      {'id': ubuntu, 'label': 'Ubuntu', 'online': true},
    ],
  });
  conn.workspace.applyShell(Shell(shellFixture('Windows', 8)['snapshot']));
  return conn;
}

void main() {
  testWidgets('配对输入框默认明文可读并支持系统分享链接预填与协议核对提示', (tester) async {
    final connection = Connection(MemoryVault());
    addTearDown(connection.dispose);
    const sharedUrl = 'http://100.88.1.9:3774/pair#token=$fixtureToken';
    var consumed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: PairingPage(
          connection: connection,
          initialSharedLink: sharedUrl,
          onConsumedSharedLink: () => consumed = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(consumed, isTrue);
    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.obscureText, isFalse);
    expect(find.textContaining('http://100.88.1.9:3774'), findsWidgets);
  });

  testWidgets('审批与问答卡片 UI：缺少说明隐藏批准按钮、完整说明显示允许一次、高权限会话提醒 (P0-11 / P0-12 / P0-19)', (
    tester,
  ) async {
    final connection = _seededConnection(
      permissions: const ['orchestration:read', 'orchestration:operate'],
    );
    addTearDown(connection.dispose);

    // 1. First pending approval lacks prompt & reason -> hides '允许一次', shows safety warning!
    connection.openThread('t1');
    connection.workspace.applyDetail(
      Transcript(
        detailFixture(
          'Windows',
          't1',
          count: 2,
          sequence: 1,
          runtimeMode: 'full-access',
          runtimeRequests: [
            {
              'id': '60000000-0000-4000-8000-000000000002',
              'kind': 'command',
              'status': 'pending',
              'responseCapability': {'type': 'live', 'providerSessionId': 's1'},
            },
            {
              'id': '60000000-0000-4000-8000-000000000003',
              'kind': 'user_input',
              'status': 'pending',
              'responseCapability': {'type': 'live', 'providerSessionId': 's1'},
            },
          ],
          extraItems: [
            {
              'id': '60000000-0000-4000-8000-000000000002',
              'requestId': '60000000-0000-4000-8000-000000000002',
              'threadId': 't1',
              'type': 'approval_request',
              'requestKind': 'command',
              'status': 'waiting',
              'prompt': '',
              'options': [
                {'decision': 'accept', 'label': 'Allow once'},
                {'decision': 'decline', 'label': 'Decline'},
              ],
            },
            {
              'id': '60000000-0000-4000-8000-000000000003',
              'requestId': '60000000-0000-4000-8000-000000000003',
              'threadId': 't1',
              'type': 'user_input_request',
              'status': 'waiting',
              'questions': [
                {
                  'id': 'target_env',
                  'header': '部署环境',
                  'question': '请选择要发布的目标环境？',
                  'options': [
                    {'label': 'Ubuntu', 'description': 'WSL 环境'},
                    {'label': 'Windows', 'description': '本机环境'},
                  ],
                },
              ],
            },
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: ChatPage(connection: connection, threadId: 't1')),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('full-access'), findsWidgets);
    expect(find.textContaining('缺少命令或影响范围说明'), findsOneWidget);
    expect(find.text('仅批准一次'), findsNothing);
    expect(find.text('拒绝'), findsOneWidget);

    // 2. When approval includes command prompt, '允许一次' appears cleanly!
    connection.workspace.applyDetail(
      Transcript(
        detailFixture(
          'Windows',
          't1',
          count: 2,
          sequence: 2,
          runtimeRequests: [
            {
              'id': '60000000-0000-4000-8000-000000000001',
              'kind': 'command',
              'status': 'pending',
              'responseCapability': {'type': 'live', 'providerSessionId': 's1'},
            },
          ],
          extraItems: [
            {
              'id': '60000000-0000-4000-8000-000000000001',
              'requestId': '60000000-0000-4000-8000-000000000001',
              'threadId': 't1',
              'type': 'approval_request',
              'requestKind': 'command',
              'status': 'waiting',
              'prompt': 'cargo test --workspace',
              'reason': '运行完整测试套件',
              'options': [
                {'decision': 'accept', 'label': 'Allow once'},
                {'decision': 'decline', 'label': 'Decline'},
              ],
            },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('仅批准一次'), findsOneWidget);
    expect(find.text('拒绝'), findsOneWidget);
  });

  testWidgets('Markdown 代码块复制、表格渲染、文件内联链接与窄屏推栈 / 宽屏分栏自适应布局', (tester) async {
    String? tappedPath;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: IceMarkdownBody(
              cacheKey: 'md-test-1',
              onOpenWorkspaceFile: (path) => tappedPath = path,
              markdown: '''
### 检查报告

| 模块 | 状态 |
| --- | --- |
| 协议层 | 通过 |

`lib/protocol/rpc.dart`

```dart
void main() {
  print("hello ice");
}
```
''',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('检查报告'), findsOneWidget);
    expect(find.text('协议层'), findsOneWidget);
    expect(find.text('复制'), findsOneWidget);
    await tester.tap(find.text('lib/protocol/rpc.dart', findRichText: true));
    expect(tappedPath, 'lib/protocol/rpc.dart');

    final connection = _seededConnection(
      permissions: const ['orchestration:read', 'orchestration:operate'],
    );
    addTearDown(connection.dispose);

    // 1. Phone portrait (< 600 dp): renders Bottom 3-Tab Bar (Chats / Usage / Settings) & pushes route
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(home: HomePage(connection: connection)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('workspace-bottom-tabs')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-tab-chats')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-tab-usage')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-tab-settings')), findsOneWidget);
    expect(find.byKey(const ValueKey('section-header-active')), findsOneWidget);

    // The current environment is shown on demand, separate from thread titles.
    expect(find.text('Windows'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('environments')));
    await tester.pumpAndSettle();
    expect(find.text('Windows'), findsOneWidget);
    expect(find.text('Ubuntu'), findsOneWidget);
    await tester.tap(find.text('Windows'));
    await tester.pumpAndSettle();
    expect(find.text('Windows'), findsNothing);

    // Switch across Usage -> Settings -> Chats tabs on portrait
    await tester.tap(find.byKey(const ValueKey('nav-tab-usage')));
    await tester.pumpAndSettle();
    final metricDy = tester
        .getTopLeft(find.byKey(const ValueKey('usage-metric-toggle')))
        .dy;
    final rangeDy = tester
        .getTopLeft(find.byKey(const ValueKey('usage-range-toggle')))
        .dy;
    expect(metricDy, closeTo(rangeDy, 0.5));
    // Switch across 24h / 7d / 90d / 30d on portrait phone without any overflow
    for (final rangeLabel in const ['24h', '7d', '90d', '30d']) {
      await tester.tap(find.text(rangeLabel));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const ValueKey('nav-tab-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-tab-chats')));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Windows · 优化').first);
    await tester.pump();
    connection.workspace.applyDetail(
      Transcript(detailFixture('Windows', 't0', count: 4)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('ICE Code Mobile  ·  进行中'), findsOneWidget);
    expect(find.textContaining('Windows  ·  ICE Code Mobile'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(connection.threadId, isNull);

    // 1b. Phone landscape (844 x 390): switches to Left Navigation Rail + single-pane sheet
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpWidget(
      MaterialApp(home: HomePage(connection: connection)),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('workspace-navigation-rail')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('workspace-bottom-tabs')), findsNothing);

    // 2. Tablet wide screen (>= 760 dp): Left Navigation Rail + split-pane side-by-side
    tester.view.physicalSize = const Size(1100, 800);
    await tester.pumpWidget(
      MaterialApp(home: HomePage(connection: connection)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('从左侧选择一个会话'), findsOneWidget);
    expect(find.text('Windows'), findsNothing);
    expect(find.byTooltip('Windows'), findsNothing);
    await tester.tap(find.textContaining('Windows · 优化').first);
    await tester.pump();
    connection.workspace.applyDetail(
      Transcript(detailFixture('Windows', 't0', count: 4)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('timeline')), findsOneWidget);

    // The tablet keyboard leaves less height than the navigation rail needs.
    tester.view.viewInsets = const FakeViewPadding(bottom: 460);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final environments = find.byIcon(Icons.computer_rounded).first;
    await tester.ensureVisible(environments);
    await tester.pumpAndSettle();
    expect(environments.hitTestable(), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    // Dragging the split-pane resize handle adjusts & persists thread list width
    final listPaneFinder = find.byKey(const ValueKey('chats-split-list-pane'));
    final resizeHandleFinder = find.byKey(
      const ValueKey('chats-split-resize-handle'),
    );
    expect(resizeHandleFinder, findsOneWidget);
    final initialListWidth = tester.getSize(listPaneFinder).width;
    await tester.drag(resizeHandleFinder, const Offset(110, 0));
    await tester.pumpAndSettle();
    final widenedListWidth = tester.getSize(listPaneFinder).width;
    expect(widenedListWidth, greaterThan(initialListWidth + 80));
    expect(
      connection.preferences.splitListPaneWidth,
      closeTo(widenedListWidth, 1.0),
    );
    await tester.drag(resizeHandleFinder, const Offset(-180, 0));
    await tester.pumpAndSettle();
    final narrowedListWidth = tester.getSize(listPaneFinder).width;
    expect(narrowedListWidth, lessThan(widenedListWidth - 120));

    // 3. SettingsPage directory tree + all 5 groups' second-level sub-pages
    connection.workspace.applyConfig(
      Configuration.fromConfigJson({
        'cwd': r'E:\IceCode',
        'environment': {
          'environmentId':
              connection.environments?.active ??
              '10000000-0000-4000-8000-000000000001',
          'label': 'Windows',
          'serverVersion': '0.2.0',
          'orchestrationProtocolVersion': 2,
          'platform': {'os': 'windows', 'arch': 'x64', 'machine': 'desktop'},
          'capabilities': {'worktreeLaunch': true},
        },
        'settings': {
          'defaultProjectsDirectory': r'E:\IceCode',
          'mcpServers': {
            'ice-code': {'name': 'ice-code', 'enabled': true},
          },
        },
        'providers': const [
          {
            'instanceId': 'codex',
            'driver': 'codex',
            'displayName': 'Codex',
            'enabled': true,
            'installed': true,
            'status': 'ready',
            'availability': 'available',
            'supportedRuntimeModes': ['approval-required', 'full-access'],
            'models': [
              {'slug': 'gpt-6.3-astra', 'name': 'GPT-6.3-Astra'},
            ],
          },
        ],
      }),
    );

    // Wide tablet (`1100 x 800`): Master-detail split (left directory tree + right General sub-page)
    await tester.pumpWidget(
      MaterialApp(home: SettingsPage(connection: connection)),
    );
    await tester.pumpAndSettle();
    expect(find.text('连接'), findsOneWidget);
    expect(find.text('运行环境'), findsOneWidget);
    expect(find.text('通知'), findsOneWidget);
    expect(find.text('界面语言'), findsOneWidget);
    expect(find.text('共享与访问'), findsNothing);
    expect(find.text('导航栏'), findsNothing);
    expect(find.text('键盘'), findsNothing);

    // Switch right sub-page across Agents (Provider), Code (项目), and Maintenance (维护 -> 脱敏诊断日志)
    await tester.tap(find.byKey(const ValueKey('settings-node-providers')));
    await tester.pumpAndSettle();
    expect(find.text('Codex'), findsOneWidget);
    expect(find.textContaining('GPT-6.3-Astra'), findsNothing);
    await tester.tap(find.text('管理本机模型'));
    await tester.pumpAndSettle();
    expect(find.textContaining('GPT-6.3-Astra'), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();

    final treeScrollable = find.descendant(
      of: find.byKey(const ValueKey('settings-directory-tree')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-node-projects')),
      180,
      scrollable: treeScrollable,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-node-projects')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-node-projects')));
    await tester.pumpAndSettle();
    expect(find.text('默认项目存放目录'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-node-maintenance')),
      180,
      scrollable: treeScrollable,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings-node-maintenance')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-node-maintenance')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-diagnostics-row')));
    await tester.pumpAndSettle();
    expect(find.text('脱敏诊断报告预览'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    // Portrait (`390 x 844`): Directory tree root -> drill down into sub-page -> back arrow returns to root
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      MaterialApp(home: SettingsPage(connection: connection)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-subpage-back')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-node-notifications')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-subpage-back')), findsOneWidget);
    expect(find.text('待审批与提问提醒'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-subpage-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-subpage-back')), findsNothing);

    // Bilingual search filters by child setting keywords
    await tester.tap(find.byKey(const ValueKey('settings-search-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('settings-search-input')),
      '脱敏',
    );
    await tester.pumpAndSettle();
    expect(find.text('维护'), findsOneWidget);
    expect(find.text('脱敏诊断日志'), findsOneWidget);
    expect(find.text('通用'), findsNothing);
  });

  testWidgets('Chats 列表分组：Active / Working / Settled 展示、耗时标记与折叠展开', (
    tester,
  ) async {
    final connection = _seededConnection(
      permissions: const ['orchestration:read', 'orchestration:operate'],
    );
    addTearDown(connection.dispose);
    final now = DateTime.now().toUtc();
    connection.workspace.applyShell(
      Shell({
        'schemaVersion': 1,
        'snapshotSequence': 2,
        'projects': const [
          {'id': 'p-im', 'title': 'ice-code-mobile'},
          {'id': 'p-en', 'title': 'embedding-next'},
          {'id': 'p-zw', 'title': 'zed-web'},
        ],
        'threads': [
          {
            'id': 't-active-1',
            'title': '待审批任务留在 Active',
            'projectId': 'p-im',
            'status': 'waiting',
            'pendingRuntimeRequest': {'id': 'req-1', 'kind': 'command'},
            'updatedAt': now.subtract(const Duration(minutes: 5)).toIso8601String(),
          },
          {
            'id': 't-work-1',
            'title': '后台自主运行任务进入 Working',
            'projectId': 'p-en',
            'status': 'running',
            'activeRunId': 'run-1',
            'latestRunStartedAt': now
                .subtract(const Duration(minutes: 10))
                .toIso8601String(),
            'updatedAt': now.subtract(const Duration(minutes: 10)).toIso8601String(),
          },
          {
            'id': 't-settled-1',
            'title': '已归整历史任务进入 Settled',
            'projectId': 'p-zw',
            'status': 'completed',
            'settledOverride': 'settled',
            'updatedAt': now.subtract(const Duration(days: 14)).toIso8601String(),
          },
        ],
        'archivedThreads': const [],
      }),
    );

    await tester.pumpWidget(
      MaterialApp(home: HomePage(connection: connection)),
    );
    await tester.pumpAndSettle();

    // Default locale ('zh'): Active & Working expanded; Settled collapsed
    expect(find.byKey(const ValueKey('section-header-active')), findsOneWidget);
    expect(find.byKey(const ValueKey('section-header-working')), findsOneWidget);
    expect(find.byKey(const ValueKey('section-header-settled')), findsOneWidget);
    expect(find.text('活跃'), findsOneWidget);
    expect(find.text('进行中'), findsOneWidget);
    expect(find.text('已归置'), findsOneWidget);
    expect(find.text('待审批任务留在 Active'), findsOneWidget);
    expect(find.text('后台自主运行任务进入 Working'), findsOneWidget);
    expect(find.textContaining('进行中 10m'), findsOneWidget);
    expect(find.text('已归整历史任务进入 Settled'), findsNothing);

    // Switch live to English ('en') -> updates sections, elapsed tags & tabs cleanly
    await connection.preferences.setLanguageCode('en');
    await tester.pumpAndSettle();
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('Settled'), findsOneWidget);
    expect(find.textContaining('Working 10m'), findsOneWidget);

    // Collapse Working -> renders compact "1 working…" summary pill
    await tester.tap(find.byKey(const ValueKey('section-header-working')));
    await tester.pumpAndSettle();
    expect(find.text('后台自主运行任务进入 Working'), findsNothing);
    expect(find.byKey(const ValueKey('working-summary-pill')), findsOneWidget);
    expect(find.text('1 working…'), findsOneWidget);

    // Tap compact summary pill -> expands Working again
    await tester.tap(find.byKey(const ValueKey('working-summary-pill')));
    await tester.pumpAndSettle();
    expect(find.text('后台自主运行任务进入 Working'), findsOneWidget);

    // Tap Settled -> expands Settled rows
    await tester.tap(find.byKey(const ValueKey('section-header-settled')));
    await tester.pumpAndSettle();
    expect(find.text('已归整历史任务进入 Settled'), findsOneWidget);

    // Switch to Usage tab on wide tablet and open styled T3 Usage filter popover
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-tab-usage')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('usage-filter-button')));
    await tester.pumpAndSettle();
    expect(find.text('Filter usage'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-filter-env-all')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('usage-filter-provider-all')),
      findsOneWidget,
    );
  });
}
