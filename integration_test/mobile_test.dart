import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/connection/vault.dart';
import 'package:ice_code_mobile/data/preferences.dart';
import 'package:ice_code_mobile/main.dart';
import '../test/support/ice_server.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('模拟入口、真实安全存储、收件箱与项目树切换、环境切换、只读与撤销', (tester) async {
    final host = IceServer();
    await host.start();
    addTearDown(host.close);
    final vault = SecureVault.forIntegrationTest();
    final connection = Connection(vault);
    await tester.pumpWidget(IceApp(connection: connection));
    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (condition()) return;
      }
      fail('未完成同步，状态为 ${connection.phase}');
    }

    await waitFor(() => connection.phase != Phase.boot);
    if (connection.current != null) connection.disconnect();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), host.link);
    await tester.pumpAndSettle();
    await tester.tap(find.text('连接'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认连接'));
    await waitFor(() => connection.ready);
    final key = connection.current!;
    expect((await vault.load()).any((item) => item.id == key.id), true);

    final update = shellFixture('Windows', host.count, sequence: 2);
    final olderThread = update['snapshot']['threads'][3];
    olderThread['settledOverride'] = 'settled';
    olderThread['title'] = '已归整的测试会话';
    host.sockets.single.add(chunk(host.shellSubscription!, update));
    await waitFor(() => connection.workspace.directory.value?.sequence == 2);
    await tester.pumpAndSettle();

    // Switch to projectTree view to verify settled toggle & project collapse,
    // and back to Inbox V2 view.
    await connection.preferences.setHomeLayout(HomeLayoutMode.projectTree);
    await tester.pumpAndSettle();
    expect(find.text('已归整的测试会话'), findsNothing);
    await tester.tap(find.byIcon(Icons.history_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('已归整的测试会话'));
    await waitFor(() => connection.workspace.detail.value?.threadId == 't3');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('已归整的测试会话'), findsOneWidget);
    await tester.tap(find.text('ICE Code Mobile'));
    await tester.pumpAndSettle();
    expect(find.text('已归整的测试会话'), findsNothing);

    await connection.preferences.setHomeLayout(HomeLayoutMode.inbox);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('environments')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ubuntu'));
    await waitFor(
      () => connection.ready && connection.environments?.active == ubuntu,
    );
    await tester.pumpAndSettle();
    expect(connection.workspace.includeOlder, isFalse);
    expect(connection.workspace.collapsedProjects, isEmpty);
    await tester.tap(find.textContaining('Ubuntu · 优化').first);
    await waitFor(() => connection.workspace.detail.value != null);
    await tester.pumpAndSettle();
    expect(connection.subscriptions, 3);
    // In read-only mode, ChatPage does not display a message composer TextField
    expect(find.textContaining('只读'), findsWidgets);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(connection.subscriptions, 2);
    await connection.remove(key);
    await tester.pumpAndSettle();
    expect((await vault.load()).any((item) => item.id == key.id), false);
    expect(host.revoked, true);
    expect(host.tags.toSet(), {
      'subscribeServerConfig',
      'orchestration.subscribeShell',
      'orchestration.subscribeThread',
    });
    await tester.pumpWidget(const SizedBox());
  });
}
