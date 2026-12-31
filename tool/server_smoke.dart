import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ice_code_mobile/protocol/gateway.dart';
import 'package:ice_code_mobile/protocol/rpc.dart';
import 'package:ice_code_mobile/protocol/session.dart';
import 'package:ice_code_mobile/protocol/snapshots.dart';

// Run the supplied Ice CLI in a fresh, loopback-only profile. The bootstrap
// link never leaves memory and no project, thread or provider is changed.
Future<void> main(List<String> args) async {
  final exe = File(args.single).absolute;
  final root = Directory('build').absolute..createSync(recursive: true);
  final temp = root.createTempSync('smoke-');
  final server = await Process.start(
    exe.path,
    [
      '--no-browser',
      '--base-dir',
      temp.path,
      '--port',
      '0',
      '--host',
      '127.0.0.1',
    ],
    workingDirectory: temp.path,
    environment: {
      for (final name in [
        'HOME',
        'USERPROFILE',
        'LOCALAPPDATA',
        'APPDATA',
        'XDG_CONFIG_HOME',
      ])
        name: temp.path,
    },
  );
  final gateway = HttpGateway();
  final link = Completer<PairingLink>();
  server.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          if (line.startsWith('pairingUrl: ') && !link.isCompleted) {
            link.complete(PairingLink.parse(line.substring(12)));
          }
        },
        onDone: () {
          if (!link.isCompleted) link.completeError(const IceError('启动失败'));
        },
      );
  unawaited(server.stderr.drain<void>());
  Rpc? rpc;
  try {
    final result = await gateway.pair(
      await link.future.timeout(const Duration(seconds: 20)),
    );
    final key = result.credential;
    final verified = await gateway.verify(key);
    if (!verified.canRead) throw const IceError('未获读取权限');
    final list = await gateway.environments(key);
    await gateway.describe(key, list.active);
    final done = Completer<void>();
    void failed(IceError error) {
      if (!done.isCompleted) done.completeError(error);
    }

    rpc = Rpc(await gateway.connect(key), failed);
    var markers = 0;
    void read(Update event) {
      if (event is Configuration) {
        checkEnvironment(event.environment, list.active);
      }
      if (event is Synchronized && ++markers == 2) done.complete();
    }

    rpc.subscribe(Topic.config, read, failed);
    rpc.subscribe(Topic.shell, read, failed);
    await done.future.timeout(const Duration(seconds: 20));
    await rpc.probe();
    await gateway.logout(key);
    try {
      await gateway.verify(key);
      throw const IceError('注销未生效');
    } on IceError catch (e) {
      if (e.status != 401) rethrow;
    }
    stdout.writeln(
      'PASS pairing, restore, environment, configuration, shell, probe, logout',
    );
  } catch (error) {
    stderr.writeln(error is IceError ? error.message : error.runtimeType);
    exitCode = 1;
  } finally {
    rpc?.close();
    gateway.close();
    server.kill();
    await server.exitCode;
    if (temp.parent.path == root.path &&
        temp.path.startsWith('${root.path}${Platform.pathSeparator}smoke-')) {
      temp.deleteSync(recursive: true);
    }
  }
}
