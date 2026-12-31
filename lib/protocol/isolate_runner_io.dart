import 'dart:async';
import 'dart:isolate';

/// Persistent single-worker background Isolate for JSON / RPC frame decoding.
///
/// Avoids cold-spawning and tearing down a Dart Isolate on every large frame
/// (which costs 60–130 ms per frame on mid-range mobile SoCs) while preserving
/// strict FIFO execution order and keeping zero open [ReceivePort]s or [Timer]s
/// on the main isolate whenever no job is in flight.
class _PersistentBackgroundWorker {
  Isolate? _isolate;
  SendPort? _workerPort;
  Future<SendPort>? _spawning;

  ReceivePort? _replyPort;
  ReceivePort? _exitPort;
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  int _nextId = 0;

  Future<SendPort> _ensureWorker() {
    final existing = _workerPort;
    if (existing != null) return Future<SendPort>.value(existing);
    return _spawning ??= _spawn();
  }

  Future<SendPort> _spawn() async {
    final handshake = ReceivePort();
    try {
      final isolate = await Isolate.spawn<SendPort>(
        _workerMain,
        handshake.sendPort,
        debugName: 'ice-rpc-decoder',
        errorsAreFatal: false,
      );
      final port = await handshake.first as SendPort;
      _isolate = isolate;
      _workerPort = port;
      return port;
    } finally {
      handshake.close();
      _spawning = null;
    }
  }

  void _openPortsIfNeeded() {
    if (_replyPort != null) return;
    final reply = _replyPort = ReceivePort();
    final exit = _exitPort = ReceivePort();
    _isolate?.addOnExitListener(exit.sendPort);
    reply.listen(_onReply);
    exit.listen(_onWorkerExit);
  }

  void _closePortsIfIdle() {
    if (_pending.isNotEmpty) return;
    final exit = _exitPort;
    if (exit != null) {
      _isolate?.removeOnExitListener(exit.sendPort);
      exit.close();
      _exitPort = null;
    }
    _replyPort?.close();
    _replyPort = null;
  }

  void _onReply(dynamic message) {
    if (message is! List || message.length < 3) return;
    final id = message[0] as int;
    final ok = message[1] as bool;
    final completer = _pending.remove(id);
    _closePortsIfIdle();
    if (completer == null || completer.isCompleted) return;
    if (ok) {
      completer.complete(message[2]);
    } else {
      final error = message[2] ?? StateError('Background isolate task failed');
      final stackText = message.length > 3 ? message[3] as String? : null;
      completer.completeError(
        error,
        stackText != null && stackText.isNotEmpty
            ? StackTrace.fromString(stackText)
            : StackTrace.current,
      );
    }
  }

  void _onWorkerExit(dynamic _) {
    _workerPort = null;
    _isolate = null;
    final failed = Map<int, Completer<Object?>>.of(_pending);
    _pending.clear();
    _closePortsIfIdle();
    for (final completer in failed.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          StateError('Background decoder isolate exited unexpectedly'),
        );
      }
    }
  }

  Future<R> run<R>(R Function() computation) async {
    final port = await _ensureWorker();
    final id = ++_nextId;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _openPortsIfNeeded();
    Object? wrapped() => computation();
    port.send(<Object?>[id, _replyPort!.sendPort, wrapped]);
    return (await completer.future) as R;
  }
}

void _workerMain(SendPort handshakePort) {
  final commands = ReceivePort();
  handshakePort.send(commands.sendPort);
  commands.listen((dynamic raw) {
    if (raw is! List || raw.length != 3) return;
    final id = raw[0] as int;
    final replyPort = raw[1] as SendPort;
    final job = raw[2] as Object? Function();
    try {
      final result = job();
      replyPort.send(<Object?>[id, true, result]);
    } catch (error, stack) {
      replyPort.send(<Object?>[id, false, error, stack.toString()]);
    }
  });
}

final _PersistentBackgroundWorker _decoderWorker =
    _PersistentBackgroundWorker();

Future<R> runOffMainThread<R>(R Function() computation) =>
    _decoderWorker.run<R>(computation);
