import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'session.dart';
import 'snapshots.dart';
import 'ws_types_io.dart' if (dart.library.js_interop) 'ws_types_web.dart';

class LoadFailure extends IceError {
  const LoadFailure() : super('消息过大或更新过快，已暂停同步');
}

enum Topic {
  config('subscribeServerConfig'),
  shell('orchestration.subscribeShell'),
  thread('orchestration.subscribeThread');

  const Topic(this.tag);
  final String tag;
}

class _Subscription {
  _Subscription(
    this.topic,
    this.update,
    this.failed, {
    this.hasSnapshot = false,
  });
  final Topic topic;
  final void Function(Update) update;
  final void Function(IceError) failed;
  Timer? timeout;
  bool hasSnapshot;
  bool receivedFrame = false;
  final Stopwatch initialSync = Stopwatch()..start();
}

class _PendingQuery {
  _PendingQuery(this.tag, this.completer, this.bytesSent)
    : watch = Stopwatch()..start();
  final String tag;
  final Completer<Object?> completer;
  final int bytesSent;
  final Stopwatch watch;
}

typedef RpcMetricCallback =
    void Function({
      required String operation,
      required String outcome,
      required int elapsedMs,
      int bytesSent,
      int bytesReceived,
      int subscriptions,
      int peakQueue,
      int? waiting,
      int? bufferedUnits,
    });

class Rpc {
  Rpc(
    this._socket,
    this.onLost, {
    this.maxUnits = 16 * 1024 * 1024,
    this.maxWaiting = 8,
    this.queryTimeout = const Duration(seconds: 15),
    this.idle = const Duration(seconds: 25),
    this.pongTimeout = const Duration(seconds: 10),
    this.onMetric,
  }) {
    _listener = _socket.listen(
      _receive,
      onError: (Object error) => _lost(),
      onDone: _lost,
    );
    _schedulePing();
  }

  // Only match the envelope, never a nested approval's requestId. The server
  // may serialize Exit with the requestId after the (possibly huge) result.
  static final _requestIdPrefix = RegExp(
    r'^\s*\{\s*(?:"_tag"\s*:\s*"(?:Chunk|Exit)"\s*,\s*)?'
    r'"requestId"\s*:\s*"([sq][0-9]+)"',
  );
  static final _requestIdSuffix = RegExp(
    r',\s*"requestId"\s*:\s*"([sq][0-9]+)"\s*\}\s*$',
  );

  final PlatformWebSocket _socket;
  final void Function(IceError) onLost;
  final int maxUnits, maxWaiting;
  final Duration queryTimeout, idle, pongTimeout;
  final RpcMetricCallback? onMetric;

  late final StreamSubscription<dynamic> _listener;
  final _subscriptions = <String, _Subscription>{};
  final _queries = <String, _PendingQuery>{};
  final _queue = Queue<({String text, String? id})>();
  Timer? _ping, _pong;
  int _next = 0;
  int _units = 0;
  bool _draining = false;
  bool _closed = false;
  int peakWaiting = 0;

  int get subscriptions => _subscriptions.length;
  bool get isClosed => _closed;

  int _send(Json data) {
    if (_closed) throw const IceError('连接已关闭', retry: true);
    final text = jsonEncode(data);
    final utf8Len = utf8.encode(text).length;
    if (utf8Len > 256 * 1024) {
      throw const IceError('请求超过服务器 256 KiB 大小限制');
    }
    try {
      _socket.add(text);
    } on Object {
      scheduleMicrotask(_lost);
    }
    return utf8Len;
  }

  Future<Object?> request(
    String tag,
    Json payload, {
    Duration? timeout,
  }) async {
    final id = 'q${++_next}';
    final completer = Completer<Object?>();
    try {
      final sent = _send({
        '_tag': 'Request',
        'id': id,
        'tag': tag,
        'payload': payload,
      });
      _queries[id] = _PendingQuery(tag, completer, sent);
      return await completer.future.timeout(timeout ?? queryTimeout);
    } on TimeoutException {
      onMetric?.call(
        operation: tag,
        outcome: 'timeout',
        elapsedMs: (timeout ?? queryTimeout).inMilliseconds,
        subscriptions: subscriptions,
        peakQueue: peakWaiting,
      );
      rethrow;
    } finally {
      _queries.remove(id);
    }
  }

  Future<Object?> probe({Duration? timeout}) =>
      request('server.probe', const {}, timeout: timeout);

  Future<Configuration> getConfig() async {
    final res = await request('server.getConfig', const {});
    if (res is! Json || res['environment'] is! Json) {
      throw const IceError('主机配置不完整');
    }
    final providers = res['providers'];
    if (providers is! List) {
      throw const IceError('主机模型目录不完整');
    }
    final ids = <String>{};
    for (final item in providers) {
      if (item is! Json ||
          item['models'] is! List ||
          item['availability'] is! String ||
          item['instanceId'] is! String ||
          (item['instanceId'] as String).isEmpty ||
          !ids.add(item['instanceId'] as String)) {
        throw const IceError('主机模型目录不完整');
      }
    }
    return Configuration.fromConfigJson(res);
  }

  Future<Json> launchThread({
    required String projectId,
    required String threadId,
    required String title,
    required ModelConfigInfo modelSelection,
    required String messageId,
    required String text,
    List<AttachmentRef> attachments = const [],
    String runtimeMode = 'approval-required',
    String interactionMode = 'default',
    bool generateTitle = true,
  }) async {
    final res = await request(
      'orchestration.launchThread',
      {
        'projectId': projectId,
        'threadId': threadId,
        'title': title,
        'generateTitle': generateTitle,
        'modelSelection': modelSelection.toJson(),
        'runtimeMode': runtimeMode,
        'interactionMode': interactionMode,
        'workspaceStrategy': const {'type': 'root'},
        'initialMessage': {
          'messageId': messageId,
          'text': text,
          'attachments': [for (final a in attachments) a.toJson()],
        },
      },
      timeout: const Duration(seconds: 25),
    );
    return res is Json ? res : const {};
  }

  Future<int?> dispatchCommand(
    Json payload, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final res = await request(
      'orchestration.dispatchCommand',
      payload,
      timeout: timeout,
    );
    return res is Json ? (res['sequence'] as num?)?.toInt() : null;
  }

  Future<SignedAssetUrl> createAssetUrl(Json resource) async {
    final res = await request('assets.createUrl', {'resource': resource});
    if (res is! Json) throw const IceError('服务器未返回有效的资源地址');
    return SignedAssetUrl.fromJson(res);
  }

  Future<TurnDiffResult> getTurnDiff({
    required String threadId,
    required int fromTurnCount,
    required int toTurnCount,
    bool ignoreWhitespace = false,
  }) async {
    final res = await request('orchestration.getTurnDiff', {
      'threadId': threadId,
      'fromTurnCount': fromTurnCount,
      'toTurnCount': toTurnCount,
      'ignoreWhitespace': ignoreWhitespace,
    });
    if (res is! Json) throw const IceError('未能读取变更 Diff');
    return TurnDiffResult.fromJson(res);
  }

  Future<TurnDiffResult> getFullThreadDiff({
    required String threadId,
    required int toTurnCount,
    bool ignoreWhitespace = false,
  }) async {
    final res = await request('orchestration.getFullThreadDiff', {
      'threadId': threadId,
      'toTurnCount': toTurnCount,
      'ignoreWhitespace': ignoreWhitespace,
    });
    if (res is! Json) throw const IceError('未能读取完整会话 Diff');
    return TurnDiffResult.fromJson(res);
  }

  Future<List<WorkspaceDirEntry>> listWorkspaceDirectory({
    required String projectId,
    String? threadId,
    String path = '',
  }) async {
    final res = await request('workspace.listDirectory', {
      'projectId': projectId,
      'threadId': ?threadId,
      'path': path,
    });
    if (res is! List) return const [];
    return [
      for (final item in res)
        if (item is Json) WorkspaceDirEntry.fromJson(item),
    ];
  }

  Future<WorkspaceFilePreview> previewWorkspaceFile({
    required String projectId,
    String? threadId,
    required String path,
  }) async {
    final res = await request('workspace.previewFile', {
      'projectId': projectId,
      'threadId': ?threadId,
      'path': path,
    });
    if (res is! Json) throw const IceError('无法预览该文件');
    return WorkspaceFilePreview.fromJson(path, res);
  }

  Future<List<ThreadSearchMatch>> searchThreads({
    required String query,
    int limit = 25,
    List<String>? projectIds,
  }) async {
    final trimmed = query.trim();
    if (trimmed.runes.length < 2 || trimmed.runes.length > 200) {
      return const [];
    }
    final res = await request('orchestration.searchThreads', {
      'query': trimmed,
      'limit': limit.clamp(1, 50),
      if (projectIds != null && projectIds.isNotEmpty) 'projectIds': projectIds,
    });
    if (res is! Json) return const [];
    return [
      for (final item in res['matches'] as List? ?? const [])
        if (item is Json) ThreadSearchMatch.fromJson(item),
    ];
  }

  Future<Transcript> getThreadProjection(String threadId) async {
    final res = await request('orchestration.getThreadProjection', {
      'threadId': threadId,
    });
    if (res is! Json) throw const IceError('无法读取子会话内容');
    return Transcript({'snapshotSequence': 0, 'projection': res});
  }

  Future<Json> getThreadHistory(String threadId, String cursor) async {
    final page = await request('orchestration.getThreadHistory', {
      'threadId': threadId,
      'cursor': cursor,
    });
    if (page is! Json ||
        page['items'] is! List ||
        page['snapshotSequence'] is! num ||
        page['hasMoreHistory'] is! bool) {
      throw const IceError('无法读取更早的会话记录');
    }
    return page;
  }

  Future<Json> getTurnItem(String threadId, String itemId) async {
    final result = await request('orchestration.getTurnItem', {
      'threadId': threadId,
      'itemId': itemId,
    });
    final item = result is Json ? result['item'] : null;
    if (item is! Json ||
        item['id'] != itemId ||
        (item['threadId'] != null && item['threadId'] != threadId)) {
      throw const IceError('无法读取完整内容');
    }
    return item;
  }

  Future<NativeSubagentThread> getSubagentThread({
    required String threadId,
    required List<String> path,
  }) async {
    final res = await request(
      'orchestration.getSubagentThread',
      {'threadId': threadId, 'path': path},
      timeout: const Duration(seconds: 25),
    );
    if (res is! Json) throw const IceError('无法读取子代理会话历史');
    return NativeSubagentThread.fromJson(res, parentPath: path);
  }

  Future<UsageSummaryResult> getUsageSummary({
    required String sinceDay,
    required String untilDay,
    required String timeZone,
    String? resolution,
    String? sinceTime,
    String? untilTime,
  }) async {
    final res = await request(
      'server.getUsageSummary',
      {
        'sinceDay': sinceDay,
        'untilDay': untilDay,
        'timeZone': timeZone,
        'resolution': ?resolution,
        'sinceTime': ?sinceTime,
        'untilTime': ?untilTime,
      },
      timeout: const Duration(seconds: 30),
    );
    if (res is! Json) throw const IceError('未能获取用量统计');
    return UsageSummaryResult.fromJson(res);
  }

  String subscribe(
    Topic topic,
    void Function(Update) update,
    void Function(IceError) failed, {
    String? threadId,
    bool acceptDelta = false,
    bool acceptTextDelta = false,
    bool acceptBoundedSnapshot = false,
    int? afterSequence,
    String? epoch,
    bool hasLocalBaseline = false,
  }) {
    final id = 's${++_next}';
    final sent = _send({
      '_tag': 'Request',
      'id': id,
      'tag': topic.tag,
      'payload': {
        'requestCompletionMarker': true,
        if (topic == Topic.thread) 'threadId': requiredId(threadId),
        if (acceptDelta) 'acceptDeltaV1': true,
        if (acceptTextDelta) 'acceptTextDeltaV1': true,
        if (acceptBoundedSnapshot && topic == Topic.thread) ...{
          'acceptBoundedSnapshot': true,
          'acceptCompactTurnItems': true,
        },
        'afterSequence': ?afterSequence,
        if (epoch != null && epoch.isNotEmpty) 'epoch': epoch,
      },
    });
    onMetric?.call(
      operation: 'sub.${topic.tag}',
      outcome: 'started',
      elapsedMs: 0,
      bytesSent: sent,
      subscriptions: _subscriptions.length + 1,
      peakQueue: peakWaiting,
    );
    final sub = _subscriptions[id] = _Subscription(
      topic,
      update,
      failed,
      hasSnapshot: hasLocalBaseline,
    );
    sub.timeout = Timer(queryTimeout, () {
      onMetric?.call(
        operation: topic.tag,
        outcome: 'timeout',
        elapsedMs: queryTimeout.inMilliseconds,
        subscriptions: subscriptions,
        peakQueue: peakWaiting,
      );
      cancel(id);
      failed(const IceError('等待初始快照超时', retry: true));
    });
    return id;
  }

  void cancel(String id) {
    final sub = _subscriptions.remove(id);
    if (sub == null) return;
    sub.timeout?.cancel();
    _discardQueued(id);
    if (!_closed) {
      _send({'_tag': 'Interrupt', 'requestId': id});
    }
  }

  void _schedulePing() {
    _ping?.cancel();
    if (_pong != null || _closed) return;
    _ping = Timer(idle, () {
      _send({'_tag': 'Ping'});
      _pong = Timer(pongTimeout, () {
        _lost(const IceError('心跳超时', retry: true, code: 'heartbeat_timeout'));
      });
    });
  }

  String? _peekRequestId(String text) {
    final head = text.length > 160 ? text.substring(0, 160) : text;
    final prefix = _requestIdPrefix.firstMatch(head);
    if (prefix != null) return prefix.group(1);
    final tail = text.length > 160 ? text.substring(text.length - 160) : text;
    return _requestIdSuffix.firstMatch(tail)?.group(1);
  }

  void _discardQueued(String id) {
    _queue.removeWhere((entry) {
      if (entry.id != id) return false;
      _units -= entry.text.length;
      return true;
    });
  }

  bool _isRetired(String? id) {
    if (id == null ||
        id.isEmpty ||
        _subscriptions.containsKey(id) ||
        _queries.containsKey(id)) {
      return false;
    }
    // Request numbers are never reused on this socket. A late response to a
    // cancelled subscription must not consume the new subscription's budget.
    final number = int.tryParse(id.substring(1));
    return number != null && number > 0 && number <= _next;
  }

  void _rejectFrame(
    String? id,
    int length,
    String reason,
    IceError error, {
    int elapsedMs = 0,
  }) {
    if (_closed || _isRetired(id)) return;
    final sub = _subscriptions[id];
    final query = _queries[id];
    onMetric?.call(
      operation: sub?.topic.tag ?? query?.tag ?? 'rpc.receive',
      outcome: reason,
      elapsedMs: elapsedMs,
      bytesReceived: length,
      subscriptions: subscriptions,
      peakQueue: peakWaiting,
      waiting: _queue.length,
      bufferedUnits: _units,
    );
    final detailError = switch (reason) {
      'frame_too_large' => const IceError('此会话详情过大，暂时无法加载。目录仍在同步。'),
      'queue_full' ||
      'buffer_full' => const IceError('此会话更新过快，请稍后重新加载。目录仍在同步。'),
      _ => error,
    };
    if (id != null && sub != null && sub.topic == Topic.thread) {
      cancel(id);
      sub.failed(detailError);
      return;
    }
    if (query != null &&
        (query.tag == 'orchestration.getThreadProjection' ||
            query.tag == 'orchestration.getThreadHistory' ||
            query.tag == 'orchestration.getTurnItem' ||
            query.tag == 'orchestration.getSubagentThread')) {
      _queries.remove(id);
      query.completer.completeError(detailError);
      return;
    }
    _lost(error);
  }

  String? _capacityFailure(int length) {
    if (_queue.length >= maxWaiting) return 'queue_full';
    if (length + _units > maxUnits) return 'buffer_full';
    return null;
  }

  void _receive(dynamic incoming) {
    if (_closed) return;
    if (incoming is! String) {
      _lost(const IceError('收到无法识别的二进制消息'));
      return;
    }
    final id = _peekRequestId(incoming);
    if (_isRetired(id)) return;
    if (incoming.length > maxUnits) {
      _rejectFrame(id, incoming.length, 'frame_too_large', const LoadFailure());
      return;
    }
    var failure = _capacityFailure(incoming.length);
    if (failure != null && _subscriptions[id]?.topic != Topic.thread) {
      // A burst of detail updates can fill the queue just before a directory
      // update arrives. Cancel the entire detail stream, never individual deltas.
      final detail = _queue
          .where((entry) => _subscriptions[entry.id]?.topic == Topic.thread)
          .firstOrNull;
      if (detail != null) {
        _rejectFrame(
          detail.id,
          detail.text.length,
          failure,
          const LoadFailure(),
        );
        failure = _capacityFailure(incoming.length);
      }
    }
    if (failure != null) {
      _rejectFrame(id, incoming.length, failure, const LoadFailure());
      return;
    }
    _units += incoming.length;
    _queue.add((text: incoming, id: id));
    if (_queue.length > peakWaiting) peakWaiting = _queue.length;
    if (!_draining) unawaited(_drain());
  }

  Future<void> _drain() async {
    _draining = true;
    try {
      while (_queue.isNotEmpty && !_closed) {
        final (:text, :id) = _queue.removeFirst();
        final topicTag = _subscriptions[id]?.topic.tag;
        final watch = Stopwatch()..start();
        Frame? frame;
        try {
          frame = text.length >= 128 * 1024
              ? await decodeLargeFrame(text, topicTag: topicTag)
              : Frame.decode(text, topicTag: topicTag);
          watch.stop();
          if (!_closed) _route(frame, text.length, watch.elapsedMilliseconds);
        } catch (error) {
          _rejectFrame(
            frame?.id ?? id,
            text.length,
            frame == null ? 'decode_error' : 'invalid_update',
            error is IceError ? error : const IceError('服务器数据格式不兼容，请检查版本'),
            elapsedMs: watch.elapsedMilliseconds,
          );
        } finally {
          _units -= text.length;
        }
      }
    } finally {
      _draining = false;
    }
  }

  void _route(Frame frame, int charLen, int decodeMs) {
    if (frame.kind == FrameKind.pong) {
      _pong?.cancel();
      _pong = null;
    }
    _schedulePing();
    final id = frame.id;
    final sub = _subscriptions[id];
    if (frame.kind == FrameKind.success || frame.kind == FrameKind.failure) {
      final pending = _queries.remove(id);
      if (pending != null) {
        pending.watch.stop();
        final ok = frame.kind == FrameKind.success;
        onMetric?.call(
          operation: pending.tag,
          outcome: ok ? 'ok' : 'rpc_error',
          elapsedMs: pending.watch.elapsedMilliseconds,
          bytesSent: pending.bytesSent,
          bytesReceived: charLen,
          subscriptions: subscriptions,
          peakQueue: peakWaiting,
        );
        if (ok) {
          pending.completer.complete(frame.value);
        } else {
          pending.completer.completeError(frame.failure);
        }
      }
      if (sub != null) {
        _subscriptions.remove(id);
        sub.timeout?.cancel();
        _discardQueued(id);
        final isInterrupt =
            frame.causes.length == 1 && frame.causes.single.isInterrupt;
        onMetric?.call(
          operation: sub.topic.tag,
          outcome: isInterrupt ? 'cancelled' : 'rpc_error',
          elapsedMs: decodeMs,
          bytesReceived: charLen,
          subscriptions: subscriptions,
          peakQueue: peakWaiting,
        );
        // Local cancellation already removed the subscription. An Exit for a
        // still-active detail must end its loading state, even on Interrupt.
        if (!isInterrupt || sub.topic == Topic.thread) {
          sub.failed(frame.failure);
        }
      }
      return;
    }
    if (sub == null || frame.kind != FrameKind.chunk) return;
    // Streaming updates can arrive many times per second. Keep first-frame
    // timing without pushing recovery events out of the diagnostics buffer.
    if (!sub.receivedFrame) {
      sub.receivedFrame = true;
      onMetric?.call(
        operation: 'chunk.${sub.topic.tag}',
        outcome: 'decoded',
        elapsedMs: decodeMs,
        bytesReceived: charLen,
        subscriptions: subscriptions,
        peakQueue: peakWaiting,
      );
    }
    for (final update in frame.updates) {
      if (_subscriptions[id] != sub) break;
      if (update is Synchronized) {
        if (!sub.hasSnapshot) throw const IceError('服务器未提供初始快照');
        sub.timeout?.cancel();
        if (sub.initialSync.isRunning) {
          sub.initialSync.stop();
          onMetric?.call(
            operation: 'sync.${sub.topic.tag}',
            outcome: 'ok',
            elapsedMs: sub.initialSync.elapsedMilliseconds,
            subscriptions: subscriptions,
          );
        }
      } else if (update is SnapshotRequired) {
        sub.timeout?.cancel();
      } else {
        final valid = switch (sub.topic) {
          Topic.config =>
            update is Configuration || update is ProviderStatusesUpdate,
          Topic.shell => update is Shell || update is ShellDelta,
          Topic.thread => update is Transcript || update is ThreadDelta,
        };
        if (!valid) throw const IceError('订阅与响应类型不一致');
        if (update is Configuration ||
            update is Shell ||
            update is Transcript) {
          sub.hasSnapshot = true;
        }
      }
      sub.update(update);
    }
  }

  void _lost([IceError error = const IceError('连接中断', retry: true)]) {
    if (_closed) return;
    onMetric?.call(
      operation: switch (error.code) {
        'heartbeat_timeout' => 'ws.heartbeat_timeout',
        _ when error.retry => 'ws.transport_closed',
        _ => 'ws.protocol_failure',
      },
      outcome: switch (error.code) {
        'heartbeat_timeout' => 'timeout',
        _ when error.retry => 'offline',
        _ => 'failed',
      },
      elapsedMs: 0,
      subscriptions: subscriptions,
    );
    close();
    onLost(error);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _ping?.cancel();
    _pong?.cancel();
    _queue.clear();
    for (final sub in _subscriptions.values) {
      sub.timeout?.cancel();
    }
    _subscriptions.clear();
    for (final pending in _queries.values) {
      pending.completer.completeError(const IceError('连接已关闭', retry: true));
    }
    _queries.clear();
    unawaited(_listener.cancel());
    unawaited(_socket.close().catchError((_) => null));
  }
}
