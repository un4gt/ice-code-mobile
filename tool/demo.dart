import 'dart:async';
import 'dart:io';
import '../test/support/ice_server.dart';

Future<void> main(List<String> args) async {
  final sizes = args.where((arg) => arg != '--live').toList();
  final server = IceServer()
    ..count = sizes.isEmpty ? 12 : int.parse(sizes[0])
    ..rows = sizes.length < 2 ? 6 : int.parse(sizes[1]);
  await server.start(38774);
  if (args.contains('--live')) {
    var sequence = 1;
    Timer.periodic(const Duration(seconds: 1), (_) {
      final id = server.threadSubscription;
      final socket = server.threadSocket;
      if (id == null || socket == null || socket.readyState != WebSocket.open) {
        return;
      }
      sequence++;
      final snapshot = detailFixture(
        server.label,
        server.selectedThread!,
        count: server.rows,
        sequence: sequence,
        text: '已同步第 $sequence 份会话快照。',
      );
      socket.add(chunk(id, snapshot));
    });
  }
  stdout.writeln('仅含合成数据。通过 adb reverse tcp:38774 tcp:38774 连接模拟器');
  stdout.writeln(server.link);
}
