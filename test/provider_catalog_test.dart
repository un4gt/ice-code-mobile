import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/app/i18n.dart';
import 'package:ice_code_mobile/data/local_store.dart';
import 'package:ice_code_mobile/data/model_catalog.dart';
import 'package:ice_code_mobile/data/preferences.dart';
import 'package:ice_code_mobile/features/chat/chat_page.dart';
import 'package:ice_code_mobile/features/chat/queue_sheet.dart';
import 'package:ice_code_mobile/features/settings/subpages/agents_and_code_subpages.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_surface_test.dart' show SurfaceConnection;
import 'support/ice_server.dart';

Configuration _catalog({String environment = windows}) =>
    Configuration.fromConfigJson({
      'environment': {'environmentId': environment},
      'settings': {
        'providerModelPreferences': {
          'codex': {
            'modelOrder': ['mini', 'gpt-5.4'],
            'hiddenModels': ['mini', 'custom'],
          },
        },
      },
      'providers': [
        {
          ...defaultProvidersFixture().first,
          'usageLimits': {
            'checkedAt': '2026-12-31T22:43:00Z',
            'windows': [
              {'label': 'Weekly', 'usedPercent': 31},
              {'label': 'Unknown'},
            ],
          },
          'models': [
            {
              'name': 'GPT-5.4',
              'slug': 'gpt-5.4',
              'isDefault': true,
              'capabilities': {
                'optionDescriptors': [
                  {
                    'id': 'serviceTier',
                    'type': 'select',
                    'options': [
                      {'id': 'default', 'isDefault': true},
                      {'id': 'priority', 'label': 'Fast'},
                    ],
                  },
                ],
              },
            },
            {'name': 'Mini', 'slug': 'mini'},
            {'name': 'Custom', 'slug': 'custom', 'isCustom': true},
          ],
        },
        defaultProvidersFixture().last,
      ],
    });

Widget _app(Widget home) => IceLocaleScope(
  languageCode: 'zh',
  child: MaterialApp(home: home),
);

void main() {
  test('本机覆盖按环境、实例和连接隔离，项目推理设置保留，Fast 使用实际档位', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences(enableDiskPersistence: true);
    final config = _catalog();
    final catalog = ModelCatalog(config, prefs, 'profile');
    final codex = config.providers.first;
    final model = codex.models.first;
    expect(catalog.models(codex).map((m) => m.slug), [
      'mini',
      'gpt-5.4',
      'custom',
    ]);
    expect(catalog.visibleModels(codex).map((m) => m.slug), [
      'gpt-5.4',
      'custom',
    ]);
    await catalog.setHidden('codex', model, true);
    await catalog.setFast('codex', model, true);
    final loaded = AppPreferences(enableDiskPersistence: true);
    await loaded.load();
    final restored = ModelCatalog(config, loaded, 'profile');
    expect(restored.isHidden('codex', model), isTrue);
    expect(restored.isFast('codex', model), isTrue);
    expect(restored.isHidden('second', model), isFalse);
    expect(
      ModelCatalog(config, loaded, 'other').isHidden('codex', model),
      isFalse,
    );
    expect(
      ModelCatalog(
        _catalog(environment: ubuntu),
        loaded,
        'profile',
      ).isFast('codex', model),
      isFalse,
    );
    const project = ModelConfigInfo(
      instanceId: 'codex',
      model: 'gpt-5.4',
      options: [
        ModelOptionValue(id: 'reasoningEffort', value: 'high'),
        ModelOptionValue(id: 'fastMode', value: false),
      ],
    );
    expect(restored.newThreadDefault([codex], project)?.model, 'custom');
    await restored.setHidden('codex', model, false);
    final fast = restored.newThreadDefault([codex], project)!;
    expect(fast.toJson()['options'], [
      {'id': 'reasoningEffort', 'value': 'high'},
      {'id': 'serviceTier', 'value': 'priority'},
    ]);
    await restored.setFast('codex', model, false);
    expect(restored.selection('codex', model).options.single.value, 'default');
    expect(fast.withOption('serviceTier', 'flex').isFast, isFalse);
    final boolean = ProviderCatalogInfo.fromJson(
      defaultProvidersFixture().first,
    );
    await restored.setFast('codex', boolean.models.first, true);
    expect(
      restored.selection('codex', boolean.models.first).options.single.toJson(),
      {'id': 'fastMode', 'value': true},
    );
    for (final model in boolean.models) {
      await restored.setHidden('codex', model, true);
    }
    expect(restored.newThreadDefault([boolean], project), isNull);
  });

  testWidgets('主机同步与单实例额度查询明确分开，普通连接不展示查询操作', (tester) async {
    final conn = SurfaceConnection(driver: 'antigravity');
    addTearDown(conn.dispose);
    conn.workspace.applyConfig(
      Configuration.fromConfigJson({
        'environment': {'environmentId': windows},
        'settings': {
          'providerInstances': {
            'work': {
              'config': {'authMethod': 'oauth-personal'},
            },
          },
        },
        'providers': [
          {
            ...defaultProvidersFixture().first,
            'displayName': 'Antigravity',
            'driver': 'antigravity',
            'instanceId': 'work',
            'usageLimits': {
              'checkedAt': '2027-01-01T00:43:00Z',
              'windows': [
                {'label': 'Gemini', 'usedPercent': 19},
              ],
            },
          },
        ],
      }),
    );
    await tester.pumpWidget(
      _app(Scaffold(body: ProvidersSubpage(connection: conn))),
    );
    await tester.pumpAndSettle();
    expect(find.text('同步主机数据'), findsOneWidget);
    expect(find.text('查询额度'), findsNothing);
    conn.grant = Grant(conn.current!, const [
      'orchestration:read',
      'providers:manage',
    ]);
    conn.dismissWarning();
    await tester.pumpAndSettle();
    expect(find.text('查询额度'), findsOneWidget);
    expect(find.byIcon(Icons.refresh_rounded), findsNothing);
    await tester.tap(find.text('查询额度'));
    await tester.pumpAndSettle();
    expect(find.text('Antigravity · 额度查询失败'), findsOneWidget);
    expect(find.text('已用 19%'), findsOneWidget);
    expect(find.text('可用'), findsOneWidget);
  });

  testWidgets('主机额度、模型管理和新建会话共用可见性和 Fast，搜索不会带回隐藏项', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final conn = SurfaceConnection(driver: 'codex');
    addTearDown(conn.dispose);
    conn.workspace.applyConfig(_catalog());
    conn.workspace.applyShell(Shell(shellFixture('Demo', 2)['snapshot']));
    await tester.pumpWidget(
      _app(Scaffold(body: ProvidersSubpage(connection: conn))),
    );
    await tester.pumpAndSettle();
    expect(find.text('同步主机数据'), findsOneWidget);
    expect(find.text('额度 · 主机最近上报'), findsOneWidget);
    expect(find.text('已用 31%'), findsOneWidget);
    expect(find.text('已用 0%'), findsNothing);
    expect(find.text('GPT-5.4'), findsNothing);
    expect(find.text('2 / 3'), findsOneWidget);
    await tester.tap(find.text('管理本机模型').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('显示 Mini'), findsOneWidget);
    expect(find.byTooltip('隐藏 Custom'), findsNothing);
    expect(find.text('Fast'), findsOneWidget);
    await tester.tap(find.byTooltip('显示 Mini'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('隐藏 Mini'));
    await tester.tap(find.text('Fast'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_app(NewTaskPage(connection: conn)));
    await tester.pumpAndSettle();
    expect(find.text('同步模型目录'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    await tester.tap(find.text('Codex · GPT-5.4'));
    await tester.pumpAndSettle();
    expect(find.text('Mini'), findsNothing);
    expect(find.text('Custom'), findsOneWidget);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'mini');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的模型'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'custom');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    final key = draftKeyForNewTask('p0', 'composer');
    expect(conn.draftFor(key).modelSelection?.model, 'custom');
    expect(conn.draftFor(key).modelSelection?.options, isEmpty);
  });

  testWidgets('手机横屏搜索模型时，键盘上方仍可选择结果，收起后保留搜索词', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    final conn = SurfaceConnection(driver: 'codex');
    addTearDown(conn.dispose);
    conn.workspace.applyConfig(_catalog());
    await tester.pumpWidget(_app(ChatPage(connection: conn, threadId: 't0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('thread-model-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Codex · GPT-5.4'));
    await tester.pumpAndSettle();
    final search = find.byType(TextField).last;
    await tester.tap(search);
    tester.view.viewInsets = const FakeViewPadding(bottom: 261);
    await tester.pumpAndSettle();
    await tester.enterText(search, 'custom');
    await tester.pumpAndSettle();
    final result = find.text('Codex · Custom');
    expect(result.hitTestable(), findsOneWidget);
    expect(tester.getBottomRight(result).dy, lessThan(150));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('custom'), findsOneWidget);
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    expect(find.text('Codex · Custom'), findsOneWidget);
  });

  testWidgets('续聊保留当前隐藏模型，切换 Fast 仅应用于下一条消息', (tester) async {
    final conn = SurfaceConnection(driver: 'codex');
    addTearDown(conn.dispose);
    final config = _catalog();
    conn.workspace.applyConfig(config);
    await conn.modelCatalog.setHidden(
      'codex',
      config.providers.first.models.first,
      true,
    );
    await tester.pumpWidget(_app(ChatPage(connection: conn, threadId: 't0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('thread-model-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Codex · GPT-5.4'), findsOneWidget);
    await tester.tap(find.text('Fast 模式'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('thread-composer-input')),
      '使用 Fast',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('send-message-btn')));
    await tester.pumpAndSettle();
    expect(conn.sent.single.$2?.options.single.toJson(), {
      'id': 'serviceTier',
      'value': 'priority',
    });
    expect(conn.workspace.detail.value!.modelSelection.isFast, isFalse);
  });
}
