import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

typedef ObjectMap = Map<String, dynamic>;

const windows = '10000000-0000-4000-8000-000000000001';
const ubuntu = '10000000-0000-4000-8000-000000000002';
const fixtureToken = '10000000-0000-4000-8000-000000000003';
const _cookie = '10000000-0000-4000-8000-000000000004';

/// Valid 1x1 transparent PNG for signed asset image widget tests.
final Uint8List onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

List<ObjectMap> defaultProvidersFixture() => [
  {
    'instanceId': 'codex',
    'driver': 'codex',
    'displayName': 'Codex',
    'enabled': true,
    'installed': true,
    'status': 'ready',
    'availability': 'available',
    'supportedRuntimeModes': ['approval-required', 'auto', 'full-access'],
    'capabilities': {
      'supportsImages': true,
      'fileAttachments': {
        'supported': true,
        'maxUploadBytes': 16 * 1024 * 1024,
      },
    },
    'models': [
      {
        'slug': 'gpt-5.4',
        'name': 'GPT-5.4',
        'isDefault': true,
        'capabilities': {
          'optionDescriptors': [
            {
              'id': 'reasoningEffort',
              'type': 'select',
              'label': '推理强度',
              'currentValue': 'medium',
              'options': [
                {'id': 'low', 'label': 'Low'},
                {'id': 'medium', 'label': 'Medium', 'isDefault': true},
                {'id': 'high', 'label': 'High'},
                {'id': 'xhigh', 'label': 'XHigh'},
              ],
            },
            {
              'id': 'fastMode',
              'type': 'boolean',
              'label': 'Fast',
              'currentValue': false,
            },
          ],
        },
      },
      {
        'slug': 'gpt-5.4-mini',
        'name': 'GPT-5.4 Mini',
        'isDefault': false,
        'capabilities': {'optionDescriptors': []},
      },
    ],
  },
  {
    'instanceId': 'claude',
    'driver': 'claude',
    'displayName': 'Claude Code',
    'enabled': true,
    'installed': true,
    'status': 'ready',
    'availability': 'available',
    'supportedRuntimeModes': ['approval-required', 'full-access'],
    'capabilities': {
      'supportsImages': true,
      'fileAttachments': {'supported': false},
    },
    'models': [
      {
        'slug': 'claude-sonnet-4-6',
        'name': 'Claude Sonnet 4.6',
        'isDefault': true,
        'capabilities': {
          'optionDescriptors': [
            {
              'id': 'reasoningEffort',
              'type': 'select',
              'label': 'Thinking',
              'options': [
                {'id': 'medium', 'label': 'Medium', 'isDefault': true},
                {'id': 'high', 'label': 'High'},
              ],
            },
          ],
        },
      },
    ],
  },
];

ObjectMap shellFixture(
  String label,
  int count, {
  int sequence = 1,
  String? latest,
}) {
  const titles = [
    '优化长会话的滚动体验',
    '检查 Windows 与 WSL 的切换',
    '修复项目列表刷新',
    '整理客户端接入说明',
    '处理网络超时',
    '准备发布说明',
  ];
  return {
    'kind': 'snapshot',
    'snapshot': {
      'schemaVersion': 1,
      'snapshotSequence': sequence,
      'projects': [
        for (var i = 0; i < 3; i++)
          {
            'id': 'p$i',
            'title': ['ICE Code Mobile', 'Ice Server', '设计文档'][i],
          },
      ],
      'threads': [
        for (var i = 0; i < count; i++)
          {
            'id': 't$i',
            'title': i == 0
                ? '$label · ${titles.first}'
                : titles[i % titles.length],
            'projectId': 'p${i % 3}',
            'status': i % 5 == 0
                ? 'running'
                : i % 5 == 2
                ? 'failed'
                : 'completed',
            'providerInstanceId': 'codex',
            'modelSelection': {
              'instanceId': 'codex',
              'model': 'gpt-5.4',
              'options': [],
            },
            'runtimeMode': 'approval-required',
            'interactionMode': 'default',
            'updatedAt': DateTime.utc(
              2026,
              12,
              28,
            ).subtract(Duration(minutes: i * 17)).toIso8601String(),
            if (i == 1)
              'pendingRuntimeRequest': {
                'id': '60000000-0000-4000-8000-000000000001',
                'kind': 'command',
              },
            if (i == 0) 'pinnedAt': '2026-12-28T00:00:00Z',
            'latestVisibleMessage': {
              'text':
                  latest ??
                  [
                    '正在检查长列表的帧耗时…',
                    '需要在电脑上确认一项操作',
                    '连接超时，请检查网络',
                    '已更新说明，保留原有配置。',
                  ][i % 4],
            },
          },
      ],
      'archivedThreads': [],
    },
  };
}

ObjectMap detailFixture(
  String label,
  String id, {
  int count = 6,
  int sequence = 1,
  String? text,
  String runtimeMode = 'approval-required',
  List<ObjectMap>? runs,
  List<ObjectMap>? runtimeRequests,
  List<ObjectMap>? extraItems,
  List<ObjectMap>? subagents,
  List<ObjectMap>? iceSubagents,
  bool supportsActiveSteering = true,
}) {
  final numeric = int.tryParse(id.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  final project = 'p${numeric % 3}';
  final messages = <ObjectMap>[
    for (var i = 0; i < count; i++)
      <String, dynamic>{
        'id': 'm$i',
        'threadId': id,
        'role': i.isEven ? 'user' : 'assistant',
        'createdBy': i.isEven ? 'user' : 'agent',
        'creationSource': i.isEven ? 'mobile' : 'provider',
        'text': i == count - 1 && text != null
            ? text
            : i.isEven
            ? '请检查 $label 的连接恢复流程，确认切换环境时不会显示旧内容。'
            : '已核对 $label 中的会话记录。当前目录已同步，旧连接返回的数据会被忽略。\n\n接下来会检查网络恢复后的订阅数量。',
        'attachments': <ObjectMap>[],
      },
  ];
  final items = <ObjectMap>[
    for (var i = 0; i < count; i++)
      <String, dynamic>{
        'id': 'i$i',
        'threadId': id,
        'messageId': 'm$i',
        'text': messages[i]['text'],
        'type': i.isEven ? 'user_message' : 'assistant_message',
        'status': 'completed',
      },
    ...?extraItems,
  ];
  return <String, dynamic>{
    'kind': 'snapshot',
    'snapshotSequence': sequence,
    'projection': <String, dynamic>{
      'thread': <String, dynamic>{
        'id': id,
        'projectId': project,
        'title': '$label · $id',
        'providerInstanceId': 'codex',
        'modelSelection': <String, dynamic>{
          'instanceId': 'codex',
          'model': 'gpt-5.4',
          'options': <ObjectMap>[],
        },
        'runtimeMode': runtimeMode,
        'interactionMode': 'default',
      },
      'runs': runs ?? <ObjectMap>[],
      'turnItems': items,
      'messages': messages,
      'visibleTurnItems': <ObjectMap>[
        for (var i = 0; i < items.length; i++)
          <String, dynamic>{
            'position': i,
            'sourceThreadId': items[i]['threadId'] ?? id,
            'sourceItemId': items[i]['id'],
            'item': items[i],
          },
      ],
      'runtimeRequests': runtimeRequests ?? <ObjectMap>[],
      'subagents': subagents ?? <ObjectMap>[],
      'iceSubagents': iceSubagents ?? <ObjectMap>[],
      'providerSessions': [
        {
          'id': 'session:$id',
          'driver': 'codex',
          'providerInstanceId': 'codex',
          'status': 'running',
          'capabilities': {
            'turns': {'supportsActiveSteering': supportsActiveSteering},
          },
        },
      ],
    },
  };
}

String chunk(String id, ObjectMap event, {bool initial = false}) => jsonEncode({
  '_tag': 'Chunk',
  'requestId': id,
  'values': [
    event,
    if (initial) {'kind': 'synchronized'},
  ],
});

ObjectMap failCause(String message, {String? code}) => {
  '_tag': 'Fail',
  'error': {'message': message, 'code': ?code},
};

class IceServer {
  late final HttpServer _server;
  final sockets = <WebSocket>{};
  final operations = <String>[];
  final tags = <String>[];
  String active = windows;
  String get label => active == windows ? 'Windows' : 'Ubuntu';
  String get link =>
      'http://127.0.0.1:${_server.port}/pair#token=$fixtureToken';
  String? threadSubscription, shellSubscription, configSubscription;
  WebSocket? threadSocket;
  String? selectedThread;
  bool revoked = false;
  bool loseSelection = false;
  bool wrongEnvironment = false;
  bool wrongConfig = false;
  bool dropDetail = false;
  bool dropDirectory = false;
  bool allowRead = true;
  bool allowOperate = false;
  bool allowManageProviders = false;
  bool allowReadFiles = false;
  bool allowReadDiagnostics = false;
  bool ubuntuOnly = false;
  bool ubuntuOnline = true;
  bool ignoreProbe = false;
  bool ignoreShell = false;
  bool deferThreadSync = false;
  ObjectMap? shellSubscriptionPayload;
  int count = 12;
  int rows = 6;
  int historyBytes = 0;
  bool threadSnapshotPagination = false;
  ObjectMap? threadSubscriptionPayload;
  final historyRequests = <ObjectMap>[];
  final itemRequests = <ObjectMap>[];
  final historyPages = <String, FutureOr<ObjectMap>>{};
  FutureOr<Object> historyFailureCause = failCause(
    '请重新打开记录',
    code: 'invalid_cursor',
  );
  final fullItems = <String, ObjectMap>{};
  int connects = 0;
  int interrupts = 0;

  // Extended M1 / M2 test controls
  List<ObjectMap>? customEnvironments;
  List<ObjectMap>? customProviders;
  bool failGetConfig = false;
  FutureOr<ObjectMap>? getConfigResponse;
  ObjectMap settings = {};
  final antigravityActions = <ObjectMap>[];
  List<ObjectMap>? quotaUpdate;
  bool quotaReplyFirst = false;
  ObjectMap? customShellEvent;
  final customThreads = <String, ObjectMap>{};
  final dispatchedCommands = <ObjectMap>[];
  final launchedThreads = <ObjectMap>[];
  final uploadedAttachments = <ObjectMap>[];
  final assetPayloads = <String, Uint8List>{};
  final validAssetTokens = <String, String>{}; // token -> attachmentId/path
  final failUsageEnvironments = <String>{};
  final searchDelays = <String, Duration>{};
  List<ObjectMap> Function(String query)? customSearchHandler;
  bool dropAfterCommitDispatch = false;
  bool dropBeforeCommitDispatch = false;
  bool timeoutNextLaunch = false;
  String? failNextCommandCode;
  String? failNextCommandMessage;
  int _seq = 1;
  int _attSeq = 0;
  int _tokenSeq = 0;

  ObjectMap get descriptor => {
    'environmentId': wrongEnvironment ? ubuntu : active,
    'orchestrationProtocolVersion': 2,
    'label': label,
    'serverVersion': 'fixture',
    'capabilities': {'maxUploadBytes': 16 * 1024 * 1024},
  };

  List<String> get _grantedPermissions => [
    if (allowRead) 'orchestration:read',
    if (allowOperate) 'orchestration:operate',
    if (allowManageProviders) 'providers:manage',
    if (allowReadFiles) 'filesystem:read',
    if (allowReadDiagnostics) 'diagnostics:read',
  ];

  Future<void> start([int port = 0]) async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server.listen(_handle);
  }

  Future<void> disconnect() async {
    await Future.wait([for (final ws in sockets.toList()) ws.close()]);
  }

  Future<void> close() async {
    await disconnect();
    await _server.close(force: true);
  }

  ObjectMap _currentShellEvent() =>
      customShellEvent ?? shellFixture(label, count, sequence: _seq);

  ObjectMap _currentThreadEvent(String threadId) {
    final custom = customThreads[threadId];
    if (custom != null) return custom;
    final detail = detailFixture(label, threadId, count: rows);
    if (historyBytes > 0) {
      final index = int.parse(threadId.substring(1));
      final length =
          historyBytes ~/ count + (index < historyBytes % count ? 1 : 0);
      final body = 'x' * length;
      final projection = detail['projection'];
      projection['messages'][0]['text'] = body;
      projection['turnItems'][0]['text'] = body;
    }
    return detail;
  }

  void _trySend(WebSocket ws, String frame) {
    if (ws.readyState != WebSocket.open) return;
    try {
      ws.add(frame);
    } catch (_) {}
  }

  void pushThreadUpdate(String threadId, ObjectMap event) {
    final evSeq = (event['snapshotSequence'] as num?)?.toInt() ?? 0;
    if (evSeq > _seq) _seq = evSeq;
    customThreads[threadId] = event;
    final sub = threadSubscription;
    final ws = threadSocket;
    if (sub != null &&
        ws != null &&
        ws.readyState == WebSocket.open &&
        selectedThread == threadId) {
      _trySend(ws, chunk(sub, event));
    }
  }

  void pushShellUpdate(ObjectMap event) {
    final snap = event['snapshot'] as ObjectMap?;
    final evSeq = (snap?['snapshotSequence'] as num?)?.toInt() ?? 0;
    if (evSeq > _seq) _seq = evSeq;
    customShellEvent = event;
    final sub = shellSubscription;
    for (final ws in sockets) {
      if (sub != null && ws.readyState == WebSocket.open) {
        _trySend(ws, chunk(sub, event));
      }
    }
  }

  Future<void> _handle(HttpRequest r) async {
    final path = r.uri.path;
    operations.add('${r.method} $path');
    final auth =
        r.headers.value('cookie') == 'ice_session_3774=$_cookie' && !revoked;
    final grant = {
      'sessionMethod': 'browser-session-cookie',
      'authenticated': true,
      'sessionId': '10000000-0000-4000-8000-000000000005',
      'permissions': _grantedPermissions,
      'expiresAt': '2040-12-28T00:00:00Z',
    };
    final res = r.response;
    void send(ObjectMap data) {
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(data));
      res.close();
    }

    if (path == '/api/auth/session') {
      send({
        'authenticated': false,
        if (auth) ...grant,
        'auth': {'sessionCookieName': 'ice_session_3774'},
      });
    } else if (path == '/api/auth/browser-session') {
      final data = jsonDecode(await utf8.decoder.bind(r).join());
      if (data['credential'] != fixtureToken) {
        res.statusCode = 401;
        send({});
        return;
      }
      revoked = false;
      res.cookies.add(Cookie('ice_session_3774', _cookie)..path = '/');
      send(grant);
    } else if (!auth) {
      res.statusCode = 401;
      send({});
    } else if (path == '/api/auth/environments') {
      send({
        'activeEnvironmentId': active,
        'environments':
            customEnvironments ??
            [
              if (!ubuntuOnly)
                {'id': windows, 'label': 'Windows', 'online': true},
              {'id': ubuntu, 'label': 'Ubuntu', 'online': ubuntuOnline},
            ],
      });
    } else if (path == '/api/auth/environment') {
      active = jsonDecode(await utf8.decoder.bind(r).join())['environmentId'];
      if (loseSelection) {
        final socket = await res.detachSocket(writeHeaders: false);
        socket.destroy();
      } else {
        send({'activeEnvironmentId': active});
      }
    } else if (path.startsWith('/api/auth/environments/') &&
        path.endsWith('/usage') &&
        r.method == 'POST') {
      if (!allowReadDiagnostics) {
        res.statusCode = 403;
        send({});
        return;
      }
      final parts = path.split('/');
      final envId = parts[4];
      final body =
          jsonDecode(await utf8.decoder.bind(r).join()) as ObjectMap;
      if (failUsageEnvironments.contains(envId)) {
        res.statusCode = 503;
        send({});
        return;
      }
      send(_usageSummaryFor(envId, body));
    } else if (path == '/.well-known/t3/environment') {
      send(descriptor);
    } else if (path == '/api/orchestration/shell' && r.method == 'GET') {
      if (r.headers.value('x-t3-orchestration-protocol') != '2') {
        res.statusCode = 400;
        send({});
        return;
      }
      send(_currentShellEvent()['snapshot'] as ObjectMap);
    } else if (path.startsWith('/api/orchestration/threads/') &&
        r.method == 'GET') {
      if (r.headers.value('x-t3-orchestration-protocol') != '2') {
        res.statusCode = 400;
        send({});
        return;
      }
      final threadId = Uri.decodeComponent(
        path.substring('/api/orchestration/threads/'.length),
      );
      send(_currentThreadEvent(threadId));
    } else if (path == '/api/orchestration/attachments' &&
        r.method == 'POST') {
      if (!allowOperate) {
        res.statusCode = 403;
        send({});
        return;
      }
      final builder = BytesBuilder(copy: false);
      await for (final b in r) {
        builder.add(b);
      }
      final bytes = builder.takeBytes();
      final name = r.uri.queryParameters['name'] ?? 'file.bin';
      final mimeType =
          r.uri.queryParameters['mimeType'] ?? 'application/octet-stream';
      final type = r.uri.queryParameters['type'] ?? 'file';
      final attId =
          '70000000-0000-4000-8000-${(++_attSeq).toString().padLeft(12, '0')}';
      assetPayloads[attId] = bytes;
      final ref = {
        'id': attId,
        'type': type,
        'name': name,
        'mimeType': mimeType,
        'sizeBytes': bytes.length,
      };
      uploadedAttachments.add(ref);
      send(ref);
    } else if (path.startsWith('/api/assets/') && r.method == 'GET') {
      final rest = path.substring('/api/assets/'.length).split('/');
      final token = rest.first;
      final assetKey = validAssetTokens[token];
      if (assetKey == null) {
        res.statusCode = 404;
        await res.close();
        return;
      }
      final payload = assetPayloads[assetKey] ?? onePixelPng;
      res.statusCode = 200;
      res.headers.contentType = ContentType('image', 'png');
      res.add(payload);
      await res.close();
    } else if (path == '/api/auth/logout') {
      revoked = true;
      send({'revoked': true});
    } else if (path == '/ws') {
      final ws = await WebSocketTransformer.upgrade(r);
      connects++;
      sockets.add(ws);
      void removeSocket() {
        sockets.remove(ws);
        if (threadSocket == ws) {
          threadSocket = null;
          threadSubscription = null;
          selectedThread = null;
        }
      }

      ws.listen(
        (raw) => _reply(ws, jsonDecode(raw as String) as ObjectMap),
        onDone: removeSocket,
        onError: (_) => removeSocket(),
      );
    } else {
      res.statusCode = 404;
      send({});
    }
  }

  ObjectMap _usageSummaryFor(String envId, ObjectMap query) {
    final isWin = envId == windows;
    return {
      'sinceDay': query['sinceDay'] ?? '2026-12-22',
      'untilDay': query['untilDay'] ?? '2026-12-28',
      'timeZone': query['timeZone'] ?? 'UTC',
      'pricing': {'status': 'ready'},
      'scanDurationMs': 12,
      'buckets': [
        {
          'day': '2026-12-28',
          'provider': 'codex',
          'model': 'gpt-5.4',
          'totals': {
            'uncachedInputTokens': isWin ? 12000 : 5000,
            'cachedInputTokens': isWin ? 8000 : 3000,
            'cacheCreationTokens': 0,
            'outputTokens': isWin ? 4000 : 2000,
            'reasoningTokens': 1000,
          },
          'costUsd': isWin ? 0.42 : 0.19,
          'cacheSavingsUsd': isWin ? 0.12 : 0.05,
          'records': 4,
          'sessions': 2,
        },
      ],
    };
  }

  void _sendSuccess(WebSocket ws, String id, Object? value) {
    _trySend(
      ws,
      jsonEncode({
        '_tag': 'Exit',
        'requestId': id,
        'exit': {'_tag': 'Success', 'value': value},
      }),
    );
  }

  void _sendFailure(WebSocket ws, String id, String message, {String? code}) =>
      _sendFailureCause(ws, id, [failCause(message, code: code)]);

  void _sendFailureCause(WebSocket ws, String id, Object cause) {
    _trySend(
      ws,
      jsonEncode({
        '_tag': 'Exit',
        'requestId': id,
        'exit': {'_tag': 'Failure', 'cause': cause},
      }),
    );
  }

  Future<void> _reply(WebSocket ws, ObjectMap request) async {
    if (request['_tag'] == 'Ping') {
      _trySend(ws, '{"_tag":"Pong"}');
      return;
    }
    if (request['_tag'] == 'Interrupt') {
      if (threadSocket == ws && request['requestId'] == threadSubscription) {
        threadSubscription = null;
        threadSocket = null;
        selectedThread = null;
      }
      interrupts++;
      _trySend(
        ws,
        jsonEncode({
          '_tag': 'Exit',
          'requestId': request['requestId'],
          'exit': {
            '_tag': 'Failure',
            'cause': [
              {'_tag': 'Interrupt'},
            ],
          },
        }),
      );
      return;
    }
    final id = request['id'] as String;
    final tag = request['tag'] as String;
    tags.add(tag);
    final payload = (request['payload'] as ObjectMap?) ?? const {};
    switch (tag) {
      case 'subscribeServerConfig':
        configSubscription = id;
        _trySend(
          ws,
          chunk(id, {
            'version': 1,
            'type': 'snapshot',
            if (threadSnapshotPagination) 'threadSnapshotPagination': true,
            'config': {
              'environment': {
                ...descriptor,
                if (wrongConfig) 'environmentId': ubuntu,
              },
              'providers': customProviders ?? defaultProvidersFixture(),
              'settings': settings,
            },
          }, initial: true),
        );
      case 'orchestration.subscribeShell':
        shellSubscriptionPayload = payload;
        if (ignoreShell) return;
        shellSubscription = id;
        if (dropDirectory) {
          await ws.close();
          return;
        }
        _trySend(ws, chunk(id, _currentShellEvent(), initial: true));
      case 'orchestration.subscribeThread':
        threadSubscriptionPayload = payload;
        threadSocket = ws;
        threadSubscription = id;
        selectedThread = payload['threadId'] as String;
        if (dropDetail) {
          await ws.close();
          return;
        }
        _trySend(
          ws,
          chunk(
            id,
            _currentThreadEvent(selectedThread!),
            initial: !deferThreadSync,
          ),
        );
      case 'server.probe':
        if (ignoreProbe) return;
        _sendSuccess(ws, id, {});
      case 'server.getConfig':
        if (failGetConfig) {
          _sendFailure(ws, id, '无法读取主机配置', code: 'unavailable');
          return;
        }
        _sendSuccess(
          ws,
          id,
          await getConfigResponse ?? {
            'environment': descriptor,
            'providers': customProviders ?? defaultProvidersFixture(),
            'settings': settings,
          },
        );
      case 'server.antigravityAction':
        antigravityActions.add(payload);
        final providers = quotaUpdate;
        if (!allowManageProviders || providers == null) {
          _sendFailure(ws, id, 'Quota unavailable');
          return;
        }
        if (quotaReplyFirst) _sendSuccess(ws, id, null);
        customProviders = providers;
        _trySend(
          ws,
          chunk(configSubscription!, {
            'version': 1,
            'type': 'providerStatuses',
            'payload': {'providers': providers},
          }),
        );
        if (!quotaReplyFirst) _sendSuccess(ws, id, null);
      case 'server.refreshProviders':
        _sendFailure(ws, id, 'Unexpected global provider scan');
      case 'orchestration.launchThread':
        if (!allowOperate) {
          _sendFailure(ws, id, '权限不足', code: 'permission_denied');
          return;
        }
        launchedThreads.add(payload);
        final newId = payload['threadId'] as String;
        final projId = payload['projectId'] as String;
        final title = payload['title'] as String? ?? '新会话';
        final initMsg = payload['initialMessage'] as ObjectMap? ?? const {};
        final msgId = initMsg['messageId'] as String? ?? 'm-init';
        final text = initMsg['text'] as String? ?? '';
        final seq = ++_seq;
        final shellEv = jsonDecode(jsonEncode(_currentShellEvent())) as ObjectMap;
        final shellSnap = shellEv['snapshot'] as ObjectMap;
        shellSnap['snapshotSequence'] = seq;
        (shellSnap['threads'] as List).insert(0, {
          'id': newId,
          'title': title,
          'projectId': projId,
          'status': 'running',
          'providerInstanceId':
              (payload['modelSelection'] as ObjectMap?)?['instanceId'] ?? 'codex',
          'modelSelection': payload['modelSelection'],
          'runtimeMode': payload['runtimeMode'] ?? 'approval-required',
          'interactionMode': payload['interactionMode'] ?? 'default',
          'updatedAt': DateTime.utc(2026, 12, 28, 12).toIso8601String(),
          'latestVisibleMessage': {'text': text},
        });
        customShellEvent = shellEv;
        final newDetail = detailFixture(label, newId, count: 0, sequence: seq);
        final proj = newDetail['projection'] as ObjectMap;
        (proj['thread'] as ObjectMap)['projectId'] = projId;
        (proj['thread'] as ObjectMap)['title'] = title;
        final msgObj = {
          'id': msgId,
          'threadId': newId,
          'role': 'user',
          'createdBy': 'user',
          'creationSource': 'mobile',
          'text': text,
          'attachments': initMsg['attachments'] ?? [],
        };
        final itemObj = {
          'id': 'message:$msgId',
          'threadId': newId,
          'messageId': msgId,
          'type': 'user_message',
          'status': 'completed',
          'text': text,
          'attachments': initMsg['attachments'] ?? [],
        };
        (proj['messages'] as List).add(msgObj);
        (proj['turnItems'] as List).add(itemObj);
        (proj['visibleTurnItems'] as List).add({
          'position': 0,
          'sourceThreadId': newId,
          'sourceItemId': 'message:$msgId',
          'item': itemObj,
        });
        customThreads[newId] = newDetail;
        if (timeoutNextLaunch) {
          timeoutNextLaunch = false;
          return;
        }
        pushShellUpdate(shellEv);
        _sendSuccess(ws, id, {
          'threadId': newId,
          'sequence': seq,
          'projection': proj,
          'resumed': false,
        });
      case 'orchestration.dispatchCommand':
        if (!allowOperate) {
          _sendFailure(ws, id, '权限不足', code: 'permission_denied');
          return;
        }
        if (failNextCommandMessage != null) {
          final msg = failNextCommandMessage!;
          final code = failNextCommandCode;
          failNextCommandMessage = null;
          failNextCommandCode = null;
          _sendFailure(ws, id, msg, code: code);
          return;
        }
        if (dropBeforeCommitDispatch) {
          dropBeforeCommitDispatch = false;
          await ws.close();
          return;
        }
        dispatchedCommands.add(payload);
        final seq = ++_seq;
        _applyDispatchedCommand(payload, seq);
        if (dropAfterCommitDispatch) {
          dropAfterCommitDispatch = false;
          await ws.close();
          return;
        }
        final targetThreadId = payload['threadId'] as String?;
        if (targetThreadId != null && customThreads.containsKey(targetThreadId)) {
          pushThreadUpdate(targetThreadId, customThreads[targetThreadId]!);
        }
        if (customShellEvent != null) {
          pushShellUpdate(customShellEvent!);
        }
        _sendSuccess(ws, id, {'sequence': seq});
      case 'assets.createUrl':
        final resource = payload['resource'] as ObjectMap? ?? const {};
        final resTag = resource['_tag'] as String? ?? 'attachment';
        if (resTag != 'attachment' && !allowReadFiles) {
          _sendFailure(ws, id, '权限不足', code: 'permission_denied');
          return;
        }
        final assetKey =
            (resource['attachmentId'] ?? resource['path'] ?? 'default')
                .toString();
        final tok = 'tok-${++_tokenSeq}';
        validAssetTokens[tok] = assetKey;
        final expiresAt =
            DateTime.now().millisecondsSinceEpoch + 10 * 60 * 1000;
        _sendSuccess(ws, id, {
          'relativeUrl': '/api/assets/$tok/preview.png',
          'expiresAt': expiresAt,
          'imageDimensions': {'width': 1, 'height': 1},
        });
      case 'orchestration.getTurnDiff':
      case 'orchestration.getFullThreadDiff':
        final tId = payload['threadId'] as String? ?? 't0';
        final fromTurn = (payload['fromTurnCount'] as num?)?.toInt() ?? 0;
        final toTurn = (payload['toTurnCount'] as num?)?.toInt() ?? 1;
        _sendSuccess(ws, id, {
          'threadId': tId,
          'fromTurnCount': fromTurn,
          'toTurnCount': toTurn,
          'diff':
              'diff --git a/lib/main.dart b/lib/main.dart\n'
              '--- a/lib/main.dart\n'
              '+++ b/lib/main.dart\n'
              '@@ -1,2 +1,3 @@\n'
              ' void main() {\n'
              '+  print("turn $fromTurn..$toTurn");\n'
              ' }',
        });
      case 'workspace.listDirectory':
        if (!allowReadFiles) {
          _sendFailure(ws, id, '权限不足', code: 'permission_denied');
          return;
        }
        _sendSuccess(ws, id, [
          {'path': 'lib', 'kind': 'directory'},
          {'path': 'README.md', 'kind': 'file'},
        ]);
      case 'workspace.previewFile':
        if (!allowReadFiles) {
          _sendFailure(ws, id, '权限不足', code: 'permission_denied');
          return;
        }
        final filePath = payload['path'] as String? ?? '';
        final threadCtx = payload['threadId'] as String? ?? 'root';
        if (filePath.endsWith('.bin')) {
          _sendSuccess(ws, id, {
            'text': null,
            'byteLen': 512,
            'truncated': false,
          });
        } else {
          _sendSuccess(ws, id, {
            'text': '// worktree=$threadCtx\nvoid main() {}\n',
            'byteLen': 42,
            'truncated': filePath.contains('large'),
          });
        }
      case 'orchestration.searchThreads':
        final q = payload['query'] as String? ?? '';
        final delay = searchDelays[q];
        if (delay != null) await Future<void>.delayed(delay);
        final matches = customSearchHandler != null
            ? customSearchHandler!(q)
            : [
                {
                  'threadId': 't2',
                  'projectId': 'p2',
                  'source': 'assistant',
                  'snippet': '远端搜索命中：$q（来自 $label）',
                  'messageId': 'm3',
                  'messageCreatedAt': '2026-12-28T09:00:00Z',
                  'hits': 1,
                },
              ];
        _sendSuccess(ws, id, {'matches': matches});
      case 'orchestration.getThreadProjection':
        final childId = payload['threadId'] as String;
        final ev = _currentThreadEvent(childId);
        _sendSuccess(ws, id, ev['projection']);
      case 'orchestration.getThreadHistory':
        historyRequests.add(payload);
        final page = historyPages[payload['cursor']];
        if (page == null) {
          _sendFailureCause(ws, id, await historyFailureCause);
        } else {
          _sendSuccess(ws, id, await page);
        }
      case 'orchestration.getTurnItem':
        itemRequests.add(payload);
        final item = fullItems[payload['itemId']];
        if (item == null) {
          _sendFailure(ws, id, '条目不存在', code: 'not_found');
        } else {
          _sendSuccess(ws, id, {'item': item});
        }
      case 'orchestration.getSubagentThread':
        final path = (payload['path'] as List? ?? const []).join('/');
        _sendSuccess(ws, id, {
          'id': path,
          'title': '原生子代理 $path',
          'model': {'instanceId': 'codex', 'model': 'gpt-5.4-mini'},
          'runs': [
            {
              'id': 'sub-run-1',
              'prompt': '请检索并核对模块调用链',
              'status': 'completed',
              'activities': [
                {
                  'kind': 'file_search',
                  'title': '检索 crates/server/src/rpc.rs',
                  'status': 'completed',
                },
              ],
              'replies': [
                {'text': '已完成子代理分析，路径 `$path` 无越界写入。'},
              ],
            },
          ],
          'subagents': [],
        });
      case 'server.getUsageSummary':
        if (!allowReadDiagnostics) {
          _sendFailure(ws, id, '权限不足', code: 'permission_denied');
          return;
        }
        _sendSuccess(ws, id, _usageSummaryFor(active, payload));
    }
  }

  void _applyDispatchedCommand(ObjectMap cmd, int seq) {
    final type = cmd['type'] as String? ?? '';
    final tId = cmd['threadId'] as String?;
    if (tId == null) return;

    if (type.startsWith('thread.')) {
      final shellEv =
          jsonDecode(jsonEncode(_currentShellEvent())) as ObjectMap;
      final snap = shellEv['snapshot'] as ObjectMap;
      snap['snapshotSequence'] = seq;
      for (final item in snap['threads'] as List) {
        final t = item as ObjectMap;
        if (t['id'] != tId) continue;
        switch (type) {
          case 'thread.pin':
            t['pinnedAt'] = '2026-12-28T12:00:00Z';
          case 'thread.unpin':
            t.remove('pinnedAt');
          case 'thread.settle':
            t['settledOverride'] = 'settled';
          case 'thread.unsettle':
            t['settledOverride'] = 'active';
          case 'thread.snooze':
            t['snoozedUntil'] = cmd['snoozedUntil'];
          case 'thread.unsnooze':
            t.remove('snoozedUntil');
        }
      }
      customShellEvent = shellEv;
      return;
    }

    final ev =
        jsonDecode(jsonEncode(_currentThreadEvent(tId))) as ObjectMap;
    ev['snapshotSequence'] = seq;
    final proj = ev['projection'] as ObjectMap;
    final messages = proj['messages'] as List;
    final turnItems = proj['turnItems'] as List;
    final visible = proj['visibleTurnItems'] as List;
    final runs = proj['runs'] as List;
    final reqs = proj['runtimeRequests'] as List;

    switch (type) {
      case 'message.dispatch':
        final msgId = cmd['messageId'] as String;
        final text = cmd['text'] as String? ?? '';
        final atts = cmd['attachments'] as List? ?? [];
        final mode = (cmd['dispatchMode'] as ObjectMap?)?['type'] ??
            'start_immediately';
        messages.add({
          'id': msgId,
          'threadId': tId,
          'role': 'user',
          'createdBy': 'user',
          'creationSource': 'mobile',
          'text': text,
          'attachments': atts,
        });
        if (mode == 'queue_after_active') {
          final qPos =
              runs.where((r) => (r as ObjectMap)['status'] == 'queued').length +
              1;
          runs.add({
            'id':
                '80000000-0000-4000-8000-${seq.toString().padLeft(12, '0')}',
            'threadId': tId,
            'ordinal': runs.length + 1,
            'userMessageId': msgId,
            'status': 'queued',
            'queuePosition': qPos,
            'queueHeld': false,
            'iceEditablePrompt': true,
          });
        } else {
          final itemObj = {
            'id': 'message:$msgId',
            'threadId': tId,
            'messageId': msgId,
            'type': 'user_message',
            'status': 'completed',
            'text': text,
            'attachments': atts,
          };
          turnItems.add(itemObj);
          visible.add({
            'position': visible.length,
            'sourceThreadId': tId,
            'sourceItemId': 'message:$msgId',
            'item': itemObj,
          });
        }
      case 'runtime-request.respond':
        final reqId = cmd['requestId'] as String;
        for (final r in reqs) {
          final rm = r as ObjectMap;
          if (rm['id'] == reqId) {
            rm['status'] = 'resolved';
            rm['resolvedAt'] = '2026-12-28T12:00:00Z';
          }
        }
        for (final ti in turnItems) {
          final tim = ti as ObjectMap;
          if (tim['requestId'] == reqId || tim['id'] == reqId) {
            tim['status'] = 'completed';
          }
        }
        for (final vi in visible) {
          final vim = (vi as ObjectMap)['item'] as ObjectMap;
          if (vim['requestId'] == reqId || vim['id'] == reqId) {
            vim['status'] = 'completed';
          }
        }
      case 'run.interrupt':
        final runId = cmd['runId'] as String;
        for (final r in runs) {
          final rm = r as ObjectMap;
          if (rm['id'] == runId) {
            rm['status'] = 'interrupted';
          }
        }
      case 'queued-run.cancel':
        final runId = cmd['runId'] as String;
        runs.removeWhere((r) => (r as ObjectMap)['id'] == runId);
      case 'queued-run.start':
        final runId = cmd['runId'] as String;
        for (final r in runs) {
          final rm = r as ObjectMap;
          if (rm['id'] == runId) {
            rm['status'] = 'running';
            rm['queuePosition'] = null;
            rm['queueHeld'] = false;
          }
        }
      case 'queued-run.edit':
        final runId = cmd['runId'] as String;
        for (final r in runs) {
          final rm = r as ObjectMap;
          if (rm['id'] == runId) {
            final msgId = rm['userMessageId'];
            for (final m in messages) {
              final mm = m as ObjectMap;
              if (mm['id'] == msgId) {
                mm['text'] = cmd['text'];
                if (cmd['attachments'] != null) {
                  mm['attachments'] = cmd['attachments'];
                }
              }
            }
          }
        }
      case 'queued-message.promote-to-steer':
        final qId = cmd['queuedRunId'] as String;
        runs.removeWhere((r) => (r as ObjectMap)['id'] == qId);
      case 'message.retry-unsent':
        final runId = cmd['runId'] as String;
        for (final r in runs) {
          final rm = r as ObjectMap;
          if (rm['id'] == runId) {
            rm['status'] = 'running';
            rm['iceCanRetryUnsent'] = false;
          }
        }
    }
    customThreads[tId] = ev;
  }
}
