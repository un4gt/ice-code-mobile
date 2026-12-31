import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ice_code_mobile/connection/connection.dart';
import 'package:ice_code_mobile/features/chat/chat_page.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';

import 'connection_test.dart' show MemoryVault;
import 'support/ice_server.dart';

import 'thread_history_test.dart' show historyPage;

class _HistoryPreview extends Connection {
  _HistoryPreview() : super(MemoryVault()) {
    phase = Phase.ready;
    threadId = 't0';
    workspace.applyDetail(
      Transcript({
        ...detailFixture('Win', 't0', count: 16),
        'hasMoreHistory': true,
        'historyCursor': 'opaque',
      }),
    );
  }

  int pages = 0;
  int items = 0;

  @override
  Future<void> loadEarlierHistory() async {
    pages++;
    workspace.applyDetail(
      workspace.detail.value!.prependHistory(historyPage()),
    );
  }

  @override
  Future<Json> fetchTurnItem(RowId key) async {
    items++;
    return {'id': key.item, 'output': '完整命令输出'};
  }
}

void main() {
  testWidgets('点击前不预取，前插不移动已显示的消息，截断条目可独立查看', (tester) async {
    final preview = _HistoryPreview();
    addTearDown(preview.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(connection: preview, threadId: 't0'),
      ),
    );
    await tester.pumpAndSettle();
    final timeline = find.byKey(const ValueKey('timeline'));
    await tester.drag(timeline, const Offset(0, 2200));
    await tester.pumpAndSettle();
    final anchor = find.byKey(
      const ValueKey<RowId>((source: 't0', item: 'i0')),
    );
    final before = tester.getTopLeft(anchor);
    expect(preview.pages, 0);
    await tester.tap(find.byKey(const ValueKey('load-earlier-history')));
    await tester.pumpAndSettle();
    expect(preview.pages, 1);
    expect(tester.getTopLeft(anchor), before);
    expect(find.byKey(const ValueKey('load-earlier-history')), findsNothing);
    expect(preview.items, 0);
    await tester.drag(timeline, const Offset(0, 350));
    await tester.pumpAndSettle();
    final afterScroll = tester.getTopLeft(anchor);
    await tester.tap(find.byIcon(Icons.open_in_full));
    await tester.pumpAndSettle();
    expect(preview.items, 1);
    expect(find.text('完整命令输出'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(anchor), afterScroll);
  });
}
