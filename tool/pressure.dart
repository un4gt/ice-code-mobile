import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ice_code_mobile/protocol/gateway.dart';
import 'package:ice_code_mobile/protocol/rpc.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';
import '../test/support/ice_server.dart';

typedef Case = ({
  int count,
  int length,
  int repetitions,
  int intervalMs,
  bool thread,
});

const scenarios = <String, Case>{
  'shell-preview': (
    count: 4,
    length: 98304,
    repetitions: 1,
    intervalMs: 0,
    thread: false,
  ),
  'shell-live': (
    count: 40,
    length: 98304,
    repetitions: 20,
    intervalMs: 100,
    thread: false,
  ),
  'shell-burst': (
    count: 40,
    length: 98304,
    repetitions: 20,
    intervalMs: 5,
    thread: false,
  ),
  'shell-large': (
    count: 250,
    length: 98304,
    repetitions: 1,
    intervalMs: 0,
    thread: false,
  ),
  'thread-live': (
    count: 2000,
    length: 98304,
    repetitions: 20,
    intervalMs: 100,
    thread: true,
  ),
  'thread-large': (
    count: 2,
    length: 6 * 1024 * 1024,
    repetitions: 1,
    intervalMs: 0,
    thread: true,
  ),
};

String fixture(Case sample) {
  final body = 'a' * sample.length;
  final frame = sample.thread
      ? detailFixture('test', 't0', count: sample.count, text: body)
      : shellFixture('test', sample.count, latest: body);
  return chunk('s1', frame, initial: true);
}

// Run separately to avoid warming the client or inflating its RSS.
Future<void> timeDecoding() async {
  for (final name in ['shell-preview', 'shell-live', 'thread-live']) {
    final text = fixture(scenarios[name]!);
    await decodeLargeFrame(text);
    final times = <int>[];
    for (var i = 0; i < 20; i++) {
      final watch = Stopwatch()..start();
      final frame = await decodeLargeFrame(text);
      watch.stop();
      if (frame.updates.length != 2) throw StateError('Invalid replay');
      times.add(watch.elapsedMicroseconds);
    }
    times.sort();
    stdout.writeln(
      '$name bytes=${utf8.encode(text).length} p50us=${times[9]} p95us=${times[18]}',
    );
  }
}

// Generate frames in a separate process so they do not inflate client RSS.
Future<void> produce(Case sample) async {
  final text = fixture(sample);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  stdout.writeln('${server.port} ${utf8.encode(text).length}');
  final socket = await WebSocketTransformer.upgrade(
    await server.first,
    compression: CompressionOptions.compressionOff,
  );
  socket.listen((message) async {
    if (jsonDecode(message as String)['_tag'] != 'Request') return;
    for (var i = 0; i < sample.repetitions; i++) {
      if (socket.readyState != WebSocket.open) break;
      socket.add(text);
      if (sample.intervalMs > 0) {
        await Future<void>.delayed(Duration(milliseconds: sample.intervalMs));
      }
    }
  });
  await socket.done;
  await server.close(force: true);
}

Future<void> measure(String name, Case sample) async {
  final producer = await Process.start(Platform.resolvedExecutable, [
    Platform.script.toFilePath(),
    '--produce',
    name,
  ]);
  unawaited(producer.stderr.drain<void>());
  final info = await producer.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .first;
  final port = info.split(' ').first;
  final client = HttpClient();
  final socket = await WebSocket.connect(
    'ws://127.0.0.1:$port/ws',
    customClient: RedirectFreeUpgradeClient(client),
    compression: CompressionOptions.compressionOff,
  );
  final done = Completer<String>();
  final rpc = Rpc(socket, (e) {
    if (!done.isCompleted) {
      done.complete(e is LoadFailure ? 'load-limit' : 'lost');
    }
  });
  final baseline = ProcessInfo.currentRss;
  var peak = baseline;
  final timer = Timer.periodic(const Duration(milliseconds: 5), (_) {
    final rss = ProcessInfo.currentRss;
    if (rss > peak) peak = rss;
  });
  var count = 0;
  final watch = Stopwatch()..start();
  rpc.subscribe(
    sample.thread ? Topic.thread : Topic.shell,
    (update) {
      if (update is Synchronized) return;
      count++;
      if (count == sample.repetitions && !done.isCompleted) done.complete('ok');
    },
    (e) {
      if (!done.isCompleted) done.complete('timeout');
    },
    threadId: sample.thread ? 't0' : null,
  );
  final result = await done.future.timeout(const Duration(seconds: 30));
  watch.stop();
  timer.cancel();
  if (ProcessInfo.currentRss > peak) peak = ProcessInfo.currentRss;
  rpc.close();
  client.close(force: true);
  producer.kill();
  await producer.exitCode;
  await Future<void>.delayed(const Duration(seconds: 2));
  final rest = ProcessInfo.currentRss;
  stdout.writeln(
    '$name ${info.split(" ").last} $count ${watch.elapsedMilliseconds} ${rpc.peakWaiting} $baseline $peak $rest $result',
  );
}

Future<void> main(List<String> args) async {
  if (args.firstOrNull == '--decode') return timeDecoding();
  if (args.firstOrNull == '--produce') return produce(scenarios[args.last]!);
  if (args.isNotEmpty) return measure(args.first, scenarios[args.first]!);
  stdout.writeln(
    'scenario bytes applied elapsedMs peakWaiting startRss peakRss restRss result',
  );
  for (final name in scenarios.keys) {
    final child = await Process.run(Platform.resolvedExecutable, [
      Platform.script.toFilePath(),
      name,
    ]);
    if (child.exitCode != 0) throw StateError('$name: ${child.stderr}');
    stdout.write(child.stdout);
  }
}
