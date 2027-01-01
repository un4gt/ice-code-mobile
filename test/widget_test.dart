import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/connection/vault.dart';
import 'package:ice_code_mobile/features/home/project_list.dart';
import 'package:ice_code_mobile/features/chat/chat_page.dart';
import 'package:ice_code_mobile/main.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';
import 'package:ice_code_mobile/widgets/markdown_body.dart';
import 'support/ice_server.dart';

class _EmptyVault extends Vault {
  @override
  Future<List<Credential>> load() async => [];
  @override
  Future<void> save(Credential key) async {}
  @override
  Future<void> remove(String id) async {}
}

void main() {
  testWidgets('Android 重复隐藏事件只算一次，原生休眠时长触发五分钟回收', (tester) async {
    const clock = MethodChannel('dev.icecode.mobile/lifecycle');
    final messenger = tester.binding.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(clock, (call) async {
      expect(call.method, 'consumeBackgroundDuration');
      calls++;
      return 300000;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(clock, null));
    final conn = Connection(_EmptyVault());
    await tester.pumpWidget(IceApp(connection: conn));
    await tester.pumpAndSettle();
    conn.workspace.applyShell(Shell(shellFixture('Windows', 2)['snapshot']));
    final lifecycle = tester.binding.handleAppLifecycleStateChanged;
    lifecycle(AppLifecycleState.inactive);
    expect(conn.inBackground, isFalse);
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.paused);
    expect(conn.inBackground, isTrue);
    expect(conn.workspace.directory.value, isNotNull);
    lifecycle(AppLifecycleState.hidden);
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(conn.inBackground, isFalse);
    expect(conn.workspace.directory.value, isNull);
    expect(
      conn.diagnostics.records.where(
        (r) => r.operation == 'lifecycle.background',
      ),
      hasLength(1),
    );
    expect(
      conn.diagnostics.records
          .singleWhere((r) => r.operation == 'lifecycle.resume')
          .elapsedMs,
      300000,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('配对显式确认，取消不兑换，令牌不显示在确认框', (tester) async {
    await tester.pumpWidget(IceApp(connection: Connection(_EmptyVault())));
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
      'ICE Code Mobile',
    );
    expect(find.text('ICE Code Mobile'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      'http://192.168.1.100/pair#token=$fixtureToken',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('连接'));
    await tester.pumpAndSettle();
    expect(find.text('确认局域网连接'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining(fixtureToken),
      ),
      findsNothing,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('250 条目录与 2000 项时间线仅构建可见行，上翻后内容更新不抢位置', (tester) async {
    final connection = Connection(_EmptyVault());
    addTearDown(connection.dispose);
    connection.workspace.applyShell(
      Shell(shellFixture('Windows', 250)['snapshot']),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ProjectList(connection: connection)),
      ),
    );
    expect(find.byType(InkWell).evaluate().length, lessThan(25));
    connection.workspace.applyDetail(
      Transcript(detailFixture('Windows', 't0', count: 2000)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: connection, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byType(IceMarkdownBody).evaluate().length,
      inInclusiveRange(1, 14),
    );
    expect(find.byType(TextField), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 450));
    await tester.pumpAndSettle();
    expect(find.text('回到底部'), findsOneWidget);
    final offset = tester
        .widget<ListView>(find.byType(ListView))
        .controller!
        .offset;
    final transcript = connection.workspace.detail.value!;
    connection.workspace.clear();
    await tester.pump();
    connection.workspace.applyDetail(transcript);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ListView>(find.byType(ListView)).controller!.offset,
      closeTo(offset, 1),
      reason: '同一个聊天页面回收快照后重新同步，仍应回到之前的阅读位置',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: connection, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<ListView>(find.byType(ListView)).controller!.offset,
      offset,
    );
    connection.workspace.applyDetail(
      Transcript(
        detailFixture(
          'Windows',
          't0',
          count: 2000,
          text: '持续更新' * 100,
          sequence: 3,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('有新内容'), findsOneWidget);
    await tester.tap(find.text('有新内容'));
    await tester.pumpAndSettle();
    expect(find.text('有新内容'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('阅读位置最多保留十二条，回到底部清除偏移', () {
    final connection = Connection(_EmptyVault());
    addTearDown(connection.dispose);
    final workspace = connection.workspace;
    for (var i = 1; i <= 13; i++) {
      workspace.remember('t$i', i * 100);
    }
    expect(workspace.position('t1'), 0);
    expect(workspace.position('t2'), 200);
    workspace.remember('t2', 0);
    expect(workspace.position('t2'), 0);
  });
}
