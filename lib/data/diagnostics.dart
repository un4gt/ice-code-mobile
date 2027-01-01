import 'package:flutter/foundation.dart';

import '../app/branding.dart';

@immutable
class DiagnosticRecord {
  const DiagnosticRecord({
    required this.timestamp,
    required this.generation,
    required this.operation,
    required this.outcome,
    required this.elapsedMs,
    this.bytesSent = 0,
    this.bytesReceived = 0,
    this.subscriptions = 0,
    this.reconnects = 0,
    this.peakQueue = 0,
    this.waiting,
    this.bufferedUnits,
  });

  final DateTime timestamp;
  final int generation;
  final String operation;
  final String outcome;
  final int elapsedMs;
  final int bytesSent;
  final int bytesReceived;
  final int subscriptions;
  final int reconnects;
  final int peakQueue;
  final int? waiting;
  final int? bufferedUnits;

  String formatLine() {
    final ts = timestamp.toUtc().toIso8601String();
    return '$ts  gen=$generation  op=$operation  res=$outcome  '
        'ms=$elapsedMs  tx=$bytesSent  rx=$bytesReceived  '
        'subs=$subscriptions  retry=$reconnects  q=$peakQueue'
        '${waiting == null ? '' : '  waiting=$waiting'}'
        '${bufferedUnits == null ? '' : '  bufferedUnits=$bufferedUnits'}';
  }
}

/// Strictly sanitized in-memory diagnostics buffer.
/// Never stores URLs, tokens, cookies, prompts, message bodies, commands,
/// answers, file names, or absolute paths.
class DiagnosticsLog extends ChangeNotifier {
  DiagnosticsLog({this.capacity = 250});

  static const clientBuild = appBuild;
  static const protocolVersion = 2;

  final int capacity;
  final _records = <DiagnosticRecord>[];

  List<DiagnosticRecord> get records => List.unmodifiable(_records);

  void record({
    required int generation,
    required String operation,
    required String outcome,
    required int elapsedMs,
    int bytesSent = 0,
    int bytesReceived = 0,
    int subscriptions = 0,
    int reconnects = 0,
    int peakQueue = 0,
    int? waiting,
    int? bufferedUnits,
  }) {
    if (_records.length >= capacity) {
      _records.removeAt(0);
    }
    _records.add(
      DiagnosticRecord(
        timestamp: DateTime.now().toUtc(),
        generation: generation,
        operation: _sanitizeOperation(operation),
        outcome: _sanitizeOutcome(outcome),
        elapsedMs: elapsedMs,
        bytesSent: bytesSent,
        bytesReceived: bytesReceived,
        subscriptions: subscriptions,
        reconnects: reconnects,
        peakQueue: peakQueue,
        waiting: waiting,
        bufferedUnits: bufferedUnits,
      ),
    );
    notifyListeners();
  }

  void clear() {
    _records.clear();
    notifyListeners();
  }

  String exportReport({
    required String phase,
    required int activeSubscriptions,
    required int reconnectAttempts,
    required int imageCacheBytes,
  }) {
    final buffer = StringBuffer()
      ..writeln('# $appDisplayName Diagnostics (Sanitized)')
      ..writeln('build: $clientBuild')
      ..writeln('orchestrationProtocol: $protocolVersion')
      ..writeln('exportedAt: ${DateTime.now().toUtc().toIso8601String()}')
      ..writeln('phase: ${_sanitizePhase(phase)}')
      ..writeln('activeSubscriptions: $activeSubscriptions')
      ..writeln('reconnectAttempts: $reconnectAttempts')
      ..writeln('imageCacheBytes: $imageCacheBytes')
      ..writeln('records: ${_records.length}')
      ..writeln(
        'tx: UTF-8 bytes, rx and bufferedUnits: UTF-16 code units, q: peak waiting frames',
      )
      ..writeln('---');
    for (final entry in _records) {
      buffer.writeln(entry.formatLine());
    }
    return buffer.toString();
  }

  static final _validOperationTag = RegExp(r'^[a-zA-Z][a-zA-Z0-9._-]{0,47}$');
  static const _allowedOutcomes = <String>{
    'ok',
    'failed',
    'timeout',
    'cancelled',
    'offline',
    'rejected',
    'unauthorized',
    'forbidden',
    'not_found',
    'started',
    'decoded',
    'frame_too_large',
    'buffer_full',
    'queue_full',
    'decode_error',
    'invalid_update',
    'invalid_cursor',
    'rpc_error',
    'snapshot_required',
    'sequence_gap',
    'queue_transition',
    'hit',
    'miss',
    'changed',
    'expired',
    'suppressed',
    'retryable',
    'snapshot',
    'delta',
  };

  static String _sanitizeOperation(String raw) {
    final firstToken = raw.trim().split(RegExp(r'\s+')).first;
    if (_validOperationTag.hasMatch(firstToken)) return firstToken;
    return 'redacted_op';
  }

  static String _sanitizeOutcome(String raw) {
    final lower = raw.trim().toLowerCase();
    if (_allowedOutcomes.contains(lower)) return lower;
    if (lower.startsWith('fail')) return 'failed';
    if (lower.startsWith('time')) return 'timeout';
    return 'other';
  }

  static String _sanitizePhase(String raw) {
    final clean = raw.replaceAll(RegExp(r'[^a-zA-Z_]'), '');
    return clean.isEmpty
        ? 'unknown'
        : (clean.length > 24 ? clean.substring(0, 24) : clean);
  }
}
