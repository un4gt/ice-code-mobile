import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/asset_cache.dart';
import '../data/cipher.dart';
import '../data/diagnostics.dart';
import '../data/local_store.dart';
import '../data/model_catalog.dart';
import '../data/preferences.dart';
import '../data/workspace.dart';
import '../protocol/gateway.dart';
import '../protocol/rpc.dart';
import '../protocol/session.dart';
import '../protocol/snapshots.dart';
import 'io_support_io.dart' if (dart.library.js_interop) 'io_support_web.dart';
import 'vault.dart';

enum Phase {
  boot,
  pairing,
  connecting,
  syncing,
  ready,
  retrying,
  paused,
  stopped,
}

IceError _error(Object error) {
  if (error is IceError) return error;
  final classified = classifyPlatformNetworkError(error);
  if (classified != null) return classified;
  if (error is TimeoutException) {
    return const IceError('无法连接，请检查网络及电脑上的分享服务', retry: true, code: 'timeout');
  }
  return const IceError('无法读取连接信息，请检查服务器版本');
}

class Connection extends ChangeNotifier {
  Connection(
    this.vault, {
    this.createGateway = HttpGateway.new,
    this.retryDelay,
    this.stableAfter = const Duration(seconds: 30),
    this.backgroundGrace = const Duration(seconds: 120),
    this.maxIdle = const Duration(minutes: 5),
    this.probeTimeout = const Duration(seconds: 5),
    this.connectionTimeout = const Duration(seconds: 30),
    LocalStore? localStore,
    AppPreferences? preferences,
    DiagnosticsLog? diagnostics,
    AssetCache? assetCache,
  }) : _injectedStore = localStore,
       preferences = preferences ?? AppPreferences(),
       diagnostics = diagnostics ?? DiagnosticsLog(),
       assetCache = assetCache ?? AssetCache();

  final Vault vault;
  final Gateway Function() createGateway;
  final Duration Function(int)? retryDelay;
  final Duration stableAfter;
  final Duration backgroundGrace;
  final Duration maxIdle;
  final Duration probeTimeout;
  final Duration connectionTimeout;

  final LocalStore? _injectedStore;
  LocalStore _store = MemoryCipherLocalStore();
  bool _storeInitialized = false;

  final Workspace workspace = Workspace();
  final AppPreferences preferences;
  ModelCatalog get modelCatalog =>
      ModelCatalog(workspace.config.value, preferences, current?.id);
  final DiagnosticsLog diagnostics;
  final AssetCache assetCache;

  final profiles = <Credential>[];
  final drafts = <String, ComposerDraft>{};
  final pendingSends = <PendingSendRecord>[];

  Phase phase = Phase.boot;
  Credential? current;
  Grant? grant;
  Environments? environments;
  String? message;
  String? threadId;
  String? jumpToMessageId;
  String? _threadEnvironment;
  String? detailError;
  int _detailWindow = 0;
  bool loadingHistory = false;
  String? historyError;
  String? warning;

  final Set<String> respondingRequestIds = <String>{};
  final Set<String> stoppingRunIds = <String>{};
  final Set<String> _quotaQueries = {};

  Gateway? _gateway;
  Rpc? _rpc;
  Uint8List? _cipherKey;
  Timer? _retry, _expiry, _stable, _backgroundTimer;
  Timer? _idleTimer, _connectTimer, _resumeTimer;
  Completer<void>? _cancelAttempt;
  Stopwatch? _recovery;
  DateTime? _backgroundSince;
  int _lifecycle = 0;
  bool _viewLocked = false;
  bool _idleEvicted = false;
  bool _checkingLiveConnection = false;
  bool _detailSyncing = false;
  bool _shellSyncing = false;
  int _privacyRevision = 0;
  int _imageRevision = 0;
  Timer? _queueRefresh;
  Timer? _runStartTimeout;
  ({String messageId, DateTime since})? _pendingRunStart;
  final Map<String, Timer> _draftDebounce = {};
  String? _subscription;
  String? _shellSubscription;
  int _generation = 0;
  int _searchGeneration = 0;
  int _failures = 0;
  int _detailDrops = 0;
  int _directoryDrops = 0;
  bool get _background => _backgroundSince != null;
  bool get inBackground => _background;
  bool get viewLocked => current != null && _viewLocked;
  int get privacyRevision => _privacyRevision;
  int get imageRevision => _imageRevision;
  bool _switching = false;
  bool _mutating = false;
  bool _disposed = false;

  bool get busy => _switching || _mutating;
  int get subscriptions => _rpc?.subscriptions ?? 0;
  int get attempts => _failures;
  bool get ready =>
      phase == Phase.ready && !_background && !viewLocked && !_shellSyncing;
  bool get canOperate => ready && (grant?.canOperate ?? false);
  bool get threadReady =>
      ready &&
      !_detailSyncing &&
      threadId != null &&
      workspace.detail.value?.threadId == threadId;
  bool get canOperateThread => canOperate && threadReady;
  bool get canReadFiles => ready && (grant?.canReadFiles ?? false);
  bool get canReadDiagnostics =>
      current != null && (grant?.canReadDiagnostics ?? false);
  LocalStore get localStore => _store;
  int get generation => _generation;
  DateTime? get pendingRunSince => _pendingRunStart?.since;
  String? get pendingRunMessageId => _pendingRunStart?.messageId;
  bool isStoppingRun(ProjectedRun run) =>
      run.stopRequested || stoppingRunIds.contains(run.id);

  Gateway? get activeGateway => _gateway;
  Rpc? get activeRpc => _rpc;

  Future<void> _ensureStore() async {
    if (_storeInitialized) return;
    _storeInitialized = true;
    if (_injectedStore != null) {
      _store = _injectedStore;
    } else {
      _store = await SqliteLocalStore.openOrFallback();
    }
    await preferences.load();
  }

  void dismissWarning() {
    warning = null;
    notifyListeners();
  }

  void _set(Phase next, [String? reason]) {
    phase = next;
    message = reason;
    if (!_disposed) notifyListeners();
  }

  bool _active(int generation) => !_disposed && generation == _generation;

  void _record(String operation, String outcome, {int elapsedMs = 0}) {
    if (_disposed) return;
    diagnostics.record(
      generation: _generation,
      operation: operation,
      outcome: outcome,
      elapsedMs: elapsedMs,
      subscriptions: subscriptions,
      reconnects: _failures,
    );
  }

  String _failureReason(IceError failure) {
    if (failure.status == 401) return 'unauthorized';
    if (failure.status == 403) return 'forbidden';
    if (failure.code == 'timeout' || failure.code == 'heartbeat_timeout') {
      return 'timeout';
    }
    return failure.retry ? 'retryable' : 'failed';
  }

  Future<T> _stage<T>(String name, Future<T> Function() run) async {
    final generation = _generation;
    final watch = Stopwatch()..start();
    _record(name, 'started');
    try {
      final result = await run();
      if (_active(generation)) {
        _record(name, 'ok', elapsedMs: watch.elapsedMilliseconds);
      }
      return result;
    } catch (error) {
      if (_active(generation)) {
        _record(
          name,
          _failureReason(_error(error)),
          elapsedMs: watch.elapsedMilliseconds,
        );
      }
      rethrow;
    }
  }

  void _clearImages() {
    _imageRevision++;
    assetCache.clear();
  }

  void _reportRecovery() {
    final watch = _recovery;
    if (watch == null || !ready || (threadId != null && !threadReady)) return;
    _recovery = null;
    _record('recovery.completed', 'ok', elapsedMs: watch.elapsedMilliseconds);
  }

  /// Closes transport and invalidates generation. When [preserveWorkspace] is
  /// true (e.g. transient network reconnect within the same environment),
  /// keeps synchronized read-only snapshots visible while freezing writes.
  int _reset({bool preserveWorkspace = false}) {
    _generation++;
    _cancelAttempt?.complete();
    _cancelAttempt = null;
    _connectTimer?.cancel();
    _resumeTimer?.cancel();
    _checkingLiveConnection = false;
    _retry?.cancel();
    if (!preserveWorkspace) _expiry?.cancel();
    _stable?.cancel();
    _shellSyncing = false;
    _detailSyncing = false;
    _subscription = null;
    _clearPendingRun();
    _resetHistory();
    _shellSubscription = null;
    _rpc?.close();
    _rpc = null;
    _gateway?.close();
    _gateway = null;
    respondingRequestIds.clear();
    stoppingRunIds.clear();
    _quotaQueries.clear();
    if (preserveWorkspace) {
      assetCache.invalidateRequests();
      drafts.updateAll((_, draft) {
        if (!draft.attachments.any((file) => file.uploading)) return draft;
        return draft.copyWith(
          attachments: [
            for (final file in draft.attachments)
              if (file.uploading)
                file.copyWith(uploading: false, progress: 0)
              else
                file,
          ],
        );
      });
    } else {
      workspace.clear();
      _clearImages();
    }
    return _generation;
  }

  Future<void> start() async {
    final generation = _reset();
    _set(Phase.boot);
    await _ensureStore();
    if (!_active(generation)) return;
    try {
      final stored = await vault.load();
      if (!_active(generation)) return;
      profiles
        ..clear()
        ..addAll(stored);
      if (profiles.isEmpty) {
        _set(Phase.pairing);
        return;
      }
      if (profiles.length == 1) {
        await activate(profiles.single);
        return;
      }
      final lastId = await vault.loadLastActiveId();
      if (!_active(generation)) return;
      final match = lastId == null
          ? null
          : profiles.where((item) => item.id == lastId).firstOrNull;
      if (match != null) {
        await activate(match);
      } else {
        _set(Phase.pairing);
      }
    } catch (_) {
      if (_active(generation)) {
        _set(Phase.pairing, '安全存储不可用，请解锁设备后重试');
      }
    }
  }

  Future<void> pair(PairingLink link) async {
    if (busy || current != null || _background) return;
    _mutating = true;
    warning = null;
    await _ensureStore();
    final generation = _reset();
    _set(Phase.pairing);
    final gateway = _gateway = createGateway();
    final watch = Stopwatch()..start();
    try {
      final result = await gateway.pair(link);
      watch.stop();
      diagnostics.record(
        generation: generation,
        operation: 'auth.pair',
        outcome: 'ok',
        elapsedMs: watch.elapsedMilliseconds,
      );
      if (!_active(generation)) return;
      final key = result.credential;
      try {
        await vault.save(key);
        await vault.saveLastActiveId(key.id);
      } catch (_) {
        warning = '安全存储不可用，本次配对仅在内存中保留';
      }
      if (!_active(generation)) return;
      profiles.add(key);
      _mutating = false;
      await activate(key);
    } catch (error) {
      watch.stop();
      diagnostics.record(
        generation: generation,
        operation: 'auth.pair',
        outcome: 'failed',
        elapsedMs: watch.elapsedMilliseconds,
      );
      if (!_active(generation)) return;
      _mutating = false;
      gateway.close();
      _set(Phase.pairing, _error(error).message);
    }
  }

  Future<void> activate(Credential key) async {
    if (busy || !profiles.contains(key)) return;
    _clearSelection();
    current = key;
    await _connect();
  }

  void disconnect() {
    if (busy) return;
    unawaited(_flushAllDraftsNow());
    warning = null;
    _reset();
    _clearSelection();
    unawaited(vault.saveLastActiveId(null));
    _set(Phase.pairing);
  }

  void _clearSelection() {
    _recovery = null;
    if (current != null) _privacyRevision++;
    _viewLocked = false;
    for (final timer in _draftDebounce.values) {
      timer.cancel();
    }
    _draftDebounce.clear();
    drafts.clear();
    pendingSends.clear();
    _cipherKey = null;
    workspace.forgetViewState();
    _clearImages();
    current = null;
    grant = null;
    environments = null;
    _clearThread();
    _failures = 0;
    _directoryDrops = 0;
  }

  Future<void> remove(Credential key, {bool expired = false}) async {
    if (busy) return;
    _mutating = true;
    final generation = _reset();
    _clearSelection();
    _set(Phase.boot);
    String? notice;
    if (!expired) {
      final gateway = createGateway();
      try {
        await gateway.logout(key);
      } catch (error) {
        if (_error(error).status != 401) {
          notice = '仅移除了本机记录，请在电脑上撤销授权';
        }
      } finally {
        gateway.close();
      }
    } else {
      notice = '配对已失效，请在电脑上生成新的分享链接';
    }
    try {
      await _store.deleteConnection(key.id);
      await vault.remove(key.id);
      await vault.saveLastActiveId(null);
      profiles.removeWhere((item) => item.id == key.id);
    } catch (_) {
      notice = '安全存储清理失败，请解锁后重试移除';
    }
    if (!_active(generation)) return;
    _mutating = false;
    _set(Phase.pairing, notice);
  }

  Future<void> switchEnvironment(String id) async {
    if (busy ||
        current == null ||
        _background ||
        environments?.choices.any((item) => item.id == id) != true) {
      return;
    }
    final generation = _generation;
    await _flushAllDraftsNow();
    if (!_active(generation) || _background || busy) return;
    _switching = true;
    warning = null;
    _forgetProtectedView();
    drafts.clear();
    pendingSends.clear();
    _directoryDrops = 0;
    _failures = 0;
    await _connect(target: id);
  }

  Future<void> retry() async {
    if (busy ||
        _background ||
        _checkingLiveConnection ||
        phase == Phase.connecting ||
        phase == Phase.syncing) {
      return;
    }
    _directoryDrops = 0;
    _failures = 0;
    if (current == null) return start();
    await _connect(preserveCurrentView: environments != null);
  }

  Future<void> _hydrateEnvironmentLocalState(
    String connectionId,
    String environmentId,
    int generation,
  ) async {
    final cipherKey = _cipherKey;
    if (cipherKey == null) return;
    try {
      final loadedDrafts = await _store.loadAllDrafts(
        connectionId: connectionId,
        environmentId: environmentId,
        cipherKey: cipherKey,
      );
      final loadedPending = await _store.loadPendingSends(
        connectionId: connectionId,
        environmentId: environmentId,
        cipherKey: cipherKey,
        markInFlightUncertainOnRecovery: true,
      );
      if (!_active(generation)) return;
      // A draft edited while reconnecting may still be awaiting its debounce.
      for (final draft in loadedDrafts) {
        drafts.putIfAbsent(draft.draftKey, () => draft);
      }
      pendingSends
        ..clear()
        ..addAll(loadedPending);
    } catch (_) {}
  }

  void _forgetProtectedView() {
    _privacyRevision++;
    _clearThread();
    workspace.clear();
    workspace.forgetViewState();
    _clearImages();
  }

  void _acceptGrant(Grant verified) {
    final remaining = verified.credential.expiresAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      throw const IceError('配对已过期', status: 401);
    }
    final previous = grant;
    if (!verified.canRead ||
        (previous != null &&
            previous.permissions.any(
              (p) => !verified.permissions.contains(p),
            ))) {
      _forgetProtectedView();
      _record('auth.permissions', 'changed');
    }
    grant = verified;
    _expiry?.cancel();
    // A retained workspace may outlive its socket, never its grant.
    _expiry = Timer(remaining, () {
      if (!_disposed && identical(grant, verified)) {
        _expired(verified.credential);
      }
    });
  }

  Future<void> _connect({
    String? target,
    bool preserveCurrentView = false,
  }) async {
    final key = current;
    if (key == null || _background || _disposed) return;
    final previousActiveEnv = environments?.active;
    final generation = _reset(
      preserveWorkspace: preserveCurrentView && target == null,
    );
    // A gateway or storage future can outlive the attempt. Release its caller
    // as soon as a timeout, background release or newer attempt supersedes it.
    final cancelled = _cancelAttempt = Completer<void>();
    await Future.any([
      _establish(
        key,
        generation,
        previousActiveEnv,
        target,
        preserveCurrentView,
      ),
      cancelled.future,
    ]);
    if (_active(generation)) _cancelAttempt = null;
  }

  Future<void> _establish(
    Credential key,
    int generation,
    String? previousActiveEnv,
    String? target,
    bool preserveCurrentView,
  ) async {
    final lifecycle = _lifecycle;
    final gateway = _gateway = createGateway();
    _record('connection.attempt', 'started');
    _connectTimer = Timer(connectionTimeout, () {
      if (!_active(generation)) return;
      _switching = false;
      _record(
        'connection.deadline',
        'timeout',
        elapsedMs: connectionTimeout.inMilliseconds,
      );
      _failed(const IceError('连接同步超时', retry: true, code: 'timeout'));
    });
    _set(Phase.connecting);
    var atEntrance = true;
    try {
      final verified = await _stage('auth.verify', () => gateway.verify(key));
      if (!_active(generation)) return;
      _acceptGrant(verified);
      if (!verified.canRead) {
        throw const IceError('此配对没有会话读取权限', status: 403);
      }
      await _ensureStore();
      if (!_active(generation)) return;
      if (_cipherKey == null) {
        try {
          final cipherKey = await vault.loadOrCreateCipherKey(key.id);
          if (!_active(generation)) return;
          _cipherKey = cipherKey;
          await vault.saveLastActiveId(key.id);
          await _store.upsertConnection(
            connectionId: key.id,
            origin: key.origin.origin,
            credentialRef: key.id,
            expiresAtMs: key.expiresAt.millisecondsSinceEpoch,
            lastEnvironmentId: key.lastEnvironmentId,
          );
        } catch (_) {
          if (!_active(generation)) return;
          _cipherKey = PayloadCipher.generateKeyBytes();
          warning ??= '本地加密存储不可用，草稿仅在本次运行保留于内存';
        }
      }
      if (!_active(generation)) return;
      if (target != null) {
        try {
          await gateway.select(key, target);
        } catch (_) {
          // A lost response can still mean the selection succeeded.
        }
        if (!_active(generation)) return;
      }
      final list = await _stage(
        'environment.list',
        () => gateway.environments(key),
      );
      if (!_active(generation)) return;
      _switching = false;
      final envChanged =
          previousActiveEnv != null && previousActiveEnv != list.active;
      if (envChanged) {
        if (target == null) _forgetProtectedView();
        _record('environment.active', 'changed');
        drafts.clear();
        pendingSends.clear();
      }
      environments = list;
      try {
        await _store.syncAuthorizedEnvironments(
          connectionId: key.id,
          environmentIds: [for (final c in list.choices) c.id],
          activeEnvironmentId: list.active,
        );
      } catch (_) {}
      if (!_active(generation)) return;
      await _hydrateEnvironmentLocalState(key.id, list.active, generation);
      if (!_active(generation)) return;

      if (target != null && target != list.active) {
        warning = '切换未生效，当前环境为 ${list.selectedDisplayLabel}';
      }
      if (_threadEnvironment != null && _threadEnvironment != list.active) {
        _clearThread();
      }
      if (!list.selected.online) {
        throw const IceError('所选环境离线，可切换其他环境', retry: true);
      }
      atEntrance = false;
      await _stage(
        'environment.verify',
        () => gateway.describe(key, list.active),
      );
      if (!_active(generation)) return;
      if (lifecycle == _lifecycle && !_background && _viewLocked) {
        _viewLocked = false;
        _record(
          'cache.workspace',
          workspace.directory.value == null ? 'miss' : 'hit',
        );
        notifyListeners();
      }
      final socket = await _stage('ws.handshake', () => gateway.connect(key));
      if (!_active(generation)) {
        await socket.close();
        return;
      }
      _set(Phase.syncing);
      void failed(IceError error) {
        if (_active(generation)) _failed(error);
      }

      final allowIncrementalResume =
          preserveCurrentView && target == null && !envChanged;
      final rpc = _rpc = Rpc(
        socket,
        failed,
        maxWaiting: 256,
        onMetric:
            ({
              required operation,
              required outcome,
              required elapsedMs,
              bytesSent = 0,
              bytesReceived = 0,
              subscriptions = 0,
              peakQueue = 0,
              waiting,
              bufferedUnits,
            }) {
              if (!_active(generation)) return;
              diagnostics.record(
                generation: generation,
                operation: operation,
                outcome: outcome,
                elapsedMs: elapsedMs,
                bytesSent: bytesSent,
                bytesReceived: bytesReceived,
                subscriptions: subscriptions,
                reconnects: _failures,
                peakQueue: peakQueue,
                waiting: waiting,
                bufferedUnits: bufferedUnits,
              );
            },
      );
      var configReady = false;
      var shellReady = false;
      void complete() {
        if (!configReady || !shellReady || !_active(generation)) return;
        if (phase == Phase.ready && !_shellSyncing) return;
        _shellSyncing = false;
        _connectTimer?.cancel();
        _stable?.cancel();
        final openDetail =
            threadId != null && detailError == null && _subscription == null;
        if (openDetail) _detailSyncing = true;
        _set(Phase.ready);
        if (!_active(generation)) return;
        if (_viewLocked && !_background) _checkLiveConnection();
        _record('connection.ready', 'ok');
        _stable = Timer(stableAfter, () {
          if (!_active(generation)) return;
          _failures = 0;
          _directoryDrops = 0;
          _detailDrops = 0;
        });
        if (threadId != null && detailError == null && _subscription == null) {
          _subscribeThread(allowResume: allowIncrementalResume);
        }
        _reportRecovery();
      }

      rpc.subscribe(Topic.config, (event) {
        if (!_active(generation)) return;
        if (event is Configuration) {
          checkEnvironment(event.environment, list.active);
          workspace.applyConfig(event);
        } else if (event is ProviderStatusesUpdate) {
          workspace.applyProviderStatuses(event.providers);
        }
        if (event is Synchronized) {
          configReady = true;
          complete();
        }
      }, failed);

      void checkActiveThreadStillInDirectory() {
        final dir = workspace.directory.value;
        if (threadId != null &&
            dir != null &&
            !dir.threads.containsKey(threadId)) {
          final archived = dir.archivedIds.contains(threadId);
          warning = archived ? '会话已归档' : '会话已从目录移除';
          leaveThread();
        }
      }

      void subscribeShell({required bool allowResume}) {
        shellReady = false;
        _shellSyncing = true;
        final existingShell = allowResume ? workspace.directory.value : null;
        final resumeEpoch = existingShell?.epoch;
        final canResume =
            existingShell != null &&
            resumeEpoch != null &&
            resumeEpoch.isNotEmpty;
        _record('shell.baseline', canResume ? 'delta' : 'snapshot');
        var needsSnapshot = !canResume;
        late final String shellSub;
        void resync(String reason) {
          _record('shell.resync', reason);
          if (needsSnapshot) {
            throw const IceError('缺少目录快照，请重新连接');
          }
          rpc.cancel(shellSub);
          _shellSubscription = null;
          subscribeShell(allowResume: false);
          notifyListeners();
        }

        shellSub = rpc.subscribe(
          Topic.shell,
          (event) {
            if (!_active(generation) || _shellSubscription != shellSub) return;
            if (event is SnapshotRequired) {
              resync('snapshot_required');
              return;
            }
            if (event is Shell) {
              workspace.applyShell(event, replaceBaseline: needsSnapshot);
              needsSnapshot = false;
              checkActiveThreadStillInDirectory();
            } else if (event is ShellDelta) {
              final outcome = needsSnapshot
                  ? DeltaOutcome.resyncRequired
                  : workspace.applyShellDelta(event);
              if (outcome == DeltaOutcome.resyncRequired) {
                resync('sequence_gap');
                return;
              }
              if (outcome == DeltaOutcome.applied) {
                checkActiveThreadStillInDirectory();
              }
            }
            if (event is Synchronized) {
              shellReady = true;
              complete();
            }
          },
          failed,
          acceptDelta: true,
          afterSequence: canResume ? existingShell.sequence : null,
          epoch: canResume ? resumeEpoch : null,
          hasLocalBaseline: canResume,
        );
        _shellSubscription = shellSub;
      }

      subscribeShell(allowResume: allowIncrementalResume);
    } catch (error) {
      if (!_active(generation)) return;
      _switching = false;
      final failure = _error(error);
      if (failure.status == 401) {
        if (atEntrance) {
          _expired(key);
        } else {
          _forgetProtectedView();
          try {
            await gateway.verify(key);
          } catch (check) {
            if (!_active(generation)) return;
            if (_error(check).status == 401) {
              _expired(key);
              return;
            }
          }
          if (_active(generation)) {
            _failed(const IceError('目标环境授权不可用，请重新选择环境'));
          }
        }
      } else {
        _failed(failure);
      }
    }
  }

  void _expired(Credential key) {
    _record('auth.expired', 'expired');
    _switching = false;
    unawaited(remove(key, expired: true));
  }

  void _failed(IceError error) {
    _record('connection.failed', _failureReason(error));
    if (_background && error.retry) {
      _record('retry.background_suppressed', 'suppressed');
      _releaseBackgroundConnection();
      return;
    }
    _markInterruptedSends();
    if (error.retry &&
        (_checkingLiveConnection || _resumeTimer?.isActive == true)) {
      // Android can deliver a frozen socket's close while we are probing it.
      // The replacement is a normal attempt and uses the regular retry policy.
      _record('recovery.transport_lost', 'offline');
      unawaited(_connect(preserveCurrentView: true));
      return;
    }
    _handleConnectionFailure(error);
  }

  void _markInterruptedSends() {
    if (pendingSends.isEmpty) return;
    final connId = current?.id;
    final envId = environments?.active;
    final cipherKey = _cipherKey;
    if (connId != null && envId != null && cipherKey != null) {
      for (var i = 0; i < pendingSends.length; i++) {
        final item = pendingSends[i];
        if (item.phase == PendingSendPhase.prepared ||
            item.phase == PendingSendPhase.inFlight) {
          pendingSends[i] = item.copyWith(phase: PendingSendPhase.uncertain);
        }
      }
      unawaited(
        _store.markInFlightAsUncertain(
          connectionId: connId,
          environmentId: envId,
          cipherKey: cipherKey,
        ),
      );
    }
  }

  void _handleConnectionFailure(IceError error) {
    final withDetail = _subscription != null;
    final keepView =
        error.retry &&
        error is! LoadFailure &&
        !(withDetail && _detailDrops + 1 >= 2) &&
        _directoryDrops + 1 < 5;
    _reset(preserveWorkspace: keepView);
    if (withDetail) {
      _detailDrops++;
    } else {
      _directoryDrops++;
    }
    if (withDetail &&
        (error is LoadFailure || (error.retry && _detailDrops >= 2))) {
      warning = error is LoadFailure ? error.message : '打开此会话后多次断开，已暂停恢复详情';
      _clearThread();
      _schedule('正在恢复项目目录', preserveView: true);
      return;
    }
    if (!error.retry || _directoryDrops >= 5) {
      _forgetProtectedView();
      if (error.status == 403 ||
          error.status == 401 ||
          grant?.canRead == false) {
        drafts.clear();
        pendingSends.clear();
      }
      _recovery = null;
      _viewLocked = false;
      _set(Phase.stopped, error.message);
      return;
    }
    _schedule(error.message, preserveView: keepView);
  }

  void _schedule(String reason, {bool preserveView = false}) {
    if (_background) {
      _record('retry.background_suppressed', 'suppressed');
      _releaseBackgroundConnection();
      return;
    }
    final delay =
        retryDelay?.call(_failures) ??
        Duration(
          milliseconds:
              min(30, 1 << min(_failures, 5)) * 1000 + Random().nextInt(400),
        );
    _failures++;
    _record('retry.scheduled', 'started', elapsedMs: delay.inMilliseconds);
    final generation = _generation;
    _retry = Timer(delay, () {
      if (_active(generation) && !_background) {
        unawaited(_connect(preserveCurrentView: preserveView));
      }
    });
    _set(Phase.retrying, reason);
  }

  void openThread(String id, {String? targetMessageId}) {
    final dir = workspace.directory.value;
    if (dir == null || !dir.threads.containsKey(id)) return;
    if (threadId == id && _subscription != null && detailError == null) {
      if (targetMessageId != null) {
        jumpToMessageId = targetMessageId;
        notifyListeners();
      }
      return;
    }
    _clearThread();
    threadId = id;
    jumpToMessageId = targetMessageId;
    _threadEnvironment = environments?.active;
    if (ready && _rpc != null) {
      try {
        _subscribeThread();
      } on IceError catch (error) {
        detailError = error.message;
      }
    }
    notifyListeners();
  }

  void clearJumpTarget() {
    jumpToMessageId = null;
  }

  // A fresh snapshot may reuse the same thread, sequence and cursor. Only
  // deltas and history pages belong to the existing window.
  void _resetHistory() {
    _queueRefresh?.cancel();
    _queueRefresh = null;
    _detailWindow++;
    loadingHistory = false;
    historyError = null;
  }

  bool _applyDetailSnapshot(
    Transcript snapshot, {
    bool replaceBaseline = false,
  }) {
    workspace.applyDetail(snapshot, replaceBaseline: replaceBaseline);
    if (!identical(workspace.detail.value, snapshot)) return false;
    _resetHistory();
    return true;
  }

  void _resubscribeThread(String reason) {
    final sub = _subscription;
    if (sub == null || _rpc == null) return;
    diagnostics.record(
      generation: _generation,
      operation: 'thread.resync',
      outcome: reason,
      elapsedMs: 0,
    );
    _rpc!.cancel(sub);
    _subscription = null;
    _resetHistory();
    loadingHistory = workspace.detail.value != null;
    _subscribeThread();
    notifyListeners();
  }

  Future<void> loadEarlierHistory() async {
    final rpc = _rpc;
    final detail = workspace.detail.value;
    if (!threadReady ||
        rpc == null ||
        _subscription == null ||
        loadingHistory ||
        detail == null ||
        detail.threadId != threadId ||
        !detail.hasMoreHistory) {
      return;
    }
    final cursor = detail.historyCursor;
    if (cursor == null || cursor.isEmpty) {
      historyError = '更早的消息加载失败';
      notifyListeners();
      return;
    }
    final window = _detailWindow;
    Transcript? currentWindow() {
      final current = workspace.detail.value;
      if (window != _detailWindow ||
          threadId != detail.threadId ||
          current?.threadId != detail.threadId ||
          current?.historyCursor != cursor) {
        return null;
      }
      return current;
    }

    loadingHistory = true;
    historyError = null;
    notifyListeners();
    try {
      final page = await rpc.getThreadHistory(detail.threadId, cursor);
      final current = currentWindow();
      if (current == null) return;
      workspace.applyDetail(current.prependHistory(page));
    } catch (error) {
      if (currentWindow() == null) return;
      if (error is IceError && error.code == 'invalid_cursor') {
        _resubscribeThread('invalid_cursor');
        return;
      }
      historyError = '更早的消息加载失败';
    } finally {
      if (window == _detailWindow) {
        loadingHistory = false;
        notifyListeners();
      }
    }
  }

  Future<Json> fetchTurnItem(RowId key) async {
    final rpc = _rpc;
    final detail = workspace.detail.value;
    final row = detail?.rows[key];
    if (!ready ||
        rpc == null ||
        detail == null ||
        detail.threadId != threadId ||
        row == null ||
        !row.iceTruncated ||
        row.desktopOnly ||
        isPrivateRequest(detail.threadId, row)) {
      throw const IceError('当前条目已不可用');
    }
    final window = _detailWindow;
    final item = await rpc.getTurnItem(key.source, key.item);
    final currentRow = workspace.detail.value?.rows[key];
    if (window != _detailWindow ||
        currentRow == null ||
        currentRow.desktopOnly ||
        item['userOnly'] == true ||
        isPrivateRequest(detail.threadId, currentRow)) {
      throw const IceError('会话已更新，请重新打开条目');
    }
    return item;
  }

  void _subscribeThread({bool allowResume = false}) {
    final id = threadId!;
    final generation = _generation;
    final rpc = _rpc!;
    final existingDetail = allowResume ? workspace.detail.value : null;
    final resumeEpoch = existingDetail?.epoch;
    final canResume =
        existingDetail != null &&
        existingDetail.threadId == id &&
        existingDetail.projectId ==
            workspace.directory.value?.threads[id]?.projectId &&
        resumeEpoch != null &&
        resumeEpoch.isNotEmpty;
    _detailSyncing = true;
    var needsSnapshot = !canResume;
    _record('thread.baseline', canResume ? 'delta' : 'snapshot');
    late final String sub;
    bool valid() =>
        _active(generation) && _subscription == sub && threadId == id;

    void applyActiveTranscript(Transcript transcript, Transcript? previous) {
      stoppingRunIds.removeWhere((runId) => transcript.activeRun?.id != runId);
      respondingRequestIds.removeWhere(
        (reqId) => transcript.runtimeRequests[reqId]?.isPending != true,
      );
      unawaited(_reconcilePendingSendsWithTranscript(transcript));

      // Delivery belongs to the server. A run update and the now-visible
      // prompt can arrive separately. Only re-read this subscription once
      // if the transition still looks incomplete after the follow-up events.
      if (previous == null ||
          previous.threadId != id ||
          identical(previous.layoutIdentity, transcript.layoutIdentity)) {
        return;
      }
      final ended = previous.activeRun != null && transcript.activeRun == null;
      final started = transcript.activeRun;
      final fromQueue =
          started != null &&
          previous.queuedRuns.any((run) => run.id == started.id);
      bool needsRefresh(Transcript current) {
        if (ended &&
            current.activeRun == null &&
            !current.queueHeld &&
            current.queuedRuns.isNotEmpty) {
          return true;
        }
        return fromQueue &&
            current.activeRun?.id == started.id &&
            !current.rows.values.any(
              (row) =>
                  row.key.source == id &&
                  row.type == 'user_message' &&
                  (row.runId == started.id ||
                      row.messageId == started.userMessageId),
            );
      }

      if ((ended || fromQueue) && needsRefresh(transcript)) {
        _queueRefresh?.cancel();
        _queueRefresh = Timer(const Duration(milliseconds: 750), () {
          if (!valid()) return;
          final current = workspace.detail.value;
          if (current != null &&
              current.threadId == id &&
              needsRefresh(current)) {
            _resubscribeThread('queue_transition');
          }
        });
      }
    }

    sub = rpc.subscribe(
      Topic.thread,
      (event) {
        if (!valid()) return;
        if (event is Synchronized) {
          _detailSyncing = false;
          final detail = workspace.detail.value;
          if (canResume && detail != null && pendingSends.isNotEmpty) {
            unawaited(_reconcilePendingSendsWithTranscript(detail));
          }
          _reportRecovery();
          notifyListeners();
          return;
        }
        if (event is SnapshotRequired) {
          if (needsSnapshot) throw const IceError('缺少会话快照，请重新加载');
          _resubscribeThread('snapshot_required');
          return;
        }
        if (event is Transcript) {
          if (event.threadId != id ||
              workspace.directory.value?.threads[id]?.projectId !=
                  event.projectId) {
            throw const IceError('会话身份不一致，请返回目录');
          }
          final previous = workspace.detail.value;
          if (_applyDetailSnapshot(event, replaceBaseline: needsSnapshot)) {
            needsSnapshot = false;
            applyActiveTranscript(event, previous);
          }
          return;
        }
        if (event is ThreadDelta) {
          if (needsSnapshot) throw const IceError('缺少会话快照，请重新加载');
          final previous = workspace.detail.value;
          final outcome = workspace.applyDetailDelta(event);
          if (outcome == DeltaOutcome.resyncRequired) {
            _resubscribeThread('sequence_gap');
            return;
          }
          if (outcome == DeltaOutcome.applied) {
            final updated = workspace.detail.value;
            if (updated == null) return;
            if (updated.isDeleted) {
              warning = '会话已从目录移除';
              leaveThread();
              return;
            }
            applyActiveTranscript(updated, previous);
          }
        }
      },
      (error) {
        if (!valid()) return;
        _detailSyncing = false;
        _subscription = null;
        _clearPendingRun();
        _resetHistory();
        detailError = error.message;
        workspace.detail.value = null;
        if (_recovery != null) {
          _record('recovery.detail', 'failed');
          _recovery = null;
        }
        notifyListeners();
      },
      threadId: id,
      acceptDelta: true,
      acceptTextDelta: true,
      acceptBoundedSnapshot:
          workspace.config.value?.threadSnapshotPagination == true,
      afterSequence: canResume ? existingDetail.sequence : null,
      epoch: canResume ? resumeEpoch : null,
      hasLocalBaseline: canResume,
    );
    _subscription = sub;
  }

  void _clearThread() {
    _detailSyncing = false;
    if (_subscription != null) _rpc?.cancel(_subscription!);
    _clearPendingRun();
    _resetHistory();
    _subscription = null;
    _threadEnvironment = null;
    threadId = null;
    jumpToMessageId = null;
    detailError = null;
    _detailDrops = 0;
    workspace.detail.value = null;
  }

  void leaveThread() {
    unawaited(_flushAllDraftsNow());
    _clearThread();
    notifyListeners();
  }

  /// Short focus loss (file picker, camera scanner, system permission modal):
  /// flush drafts immediately without tearing down WebSocket or workspace.
  void onAppInactive() {
    _record('lifecycle.inactive', 'ok');
    unawaited(_flushAllDraftsNow());
  }

  /// Both deadlines start on the first transition out of view. Only the live
  /// transport gets a grace period. Background reconnects are never scheduled.
  void scheduleBackgroundPause() {
    if (_disposed || _background) return;
    _backgroundSince = DateTime.now();
    _lifecycle++;
    _recovery = null;
    _viewLocked = true;
    _idleEvicted = false;
    _checkingLiveConnection = false;
    _resumeTimer?.cancel();
    _record('lifecycle.background', 'started');
    unawaited(_flushAllDraftsNow());
    if (_retry?.isActive == true) {
      _retry?.cancel();
      _record('retry.background_suppressed', 'cancelled');
    }
    _backgroundTimer = Timer(backgroundGrace, _backgroundDeadline);
    _idleTimer = Timer(maxIdle, _evictIdleWorkspace);
    if (phase == Phase.retrying) _releaseBackgroundConnection();
    if (backgroundGrace <= Duration.zero) _backgroundDeadline();
    notifyListeners();
  }

  /// Explicit suspension (e.g. when transport must be released immediately).
  void pause() {
    scheduleBackgroundPause();
    _releaseBackgroundConnection();
  }

  void _backgroundDeadline() {
    if (!_background || current == null || phase == Phase.paused) return;
    if (_rpc != null || _gateway != null) {
      _record(
        'ws.background_deadline',
        'ok',
        elapsedMs: backgroundGrace.inMilliseconds,
      );
    }
    _releaseBackgroundConnection();
  }

  void _releaseBackgroundConnection() {
    _backgroundTimer?.cancel();
    if (current == null || phase == Phase.paused) return;
    _switching = false;
    _markInterruptedSends();
    _reset(preserveWorkspace: true);
    _set(Phase.paused);
  }

  void _evictIdleWorkspace() {
    if (!_background || _idleEvicted || _disposed) return;
    _releaseBackgroundConnection();
    _idleEvicted = true;
    _clearImages();
    workspace.clear();
    _record('cache.expired', 'expired', elapsedMs: maxIdle.inMilliseconds);
    notifyListeners();
  }

  void onMemoryPressure() {
    if (_disposed) return;
    final hadImages = assetCache.entryCount > 0;
    _clearImages();
    _record('cache.memory_pressure', 'ok');
    if (_background && !hadImages && !_idleEvicted) {
      // Never discard a baseline while its stream can still deliver deltas.
      _releaseBackgroundConnection();
      workspace.clear();
      _idleEvicted = true;
      _record('cache.workspace_reclaimed', 'ok');
    }
    notifyListeners();
  }

  /// Android supplies elapsed time including deep sleep. Timers may not have
  /// fired at all when the system freezes a cached process.
  void resume({Duration? elapsed}) {
    final since = _backgroundSince;
    if (_disposed || since == null) return;
    final away = elapsed ?? DateTime.now().difference(since);
    _backgroundTimer?.cancel();
    _idleTimer?.cancel();
    if (away >= backgroundGrace) _backgroundDeadline();
    if (away >= maxIdle) _evictIdleWorkspace();
    _backgroundSince = null;
    _record('lifecycle.resume', 'ok', elapsedMs: away.inMilliseconds);
    final key = current;
    if (key == null) {
      _viewLocked = false;
      return;
    }
    final expiresAt = grant?.credential.expiresAt;
    if (expiresAt != null && !expiresAt.isAfter(DateTime.now())) {
      _expired(key);
      return;
    }
    _recovery = Stopwatch()..start();
    _record('recovery.started', 'started');
    if (phase == Phase.ready && _rpc?.isClosed == false) {
      _checkLiveConnection();
    } else if (phase == Phase.connecting || phase == Phase.syncing) {
      // Give a still-progressing attempt a short chance to finish. A single
      // replacement gets the normal connection deadline and retry policy.
      final generation = _generation;
      _resumeTimer = Timer(probeTimeout, () {
        if (!_active(generation) || _background || phase == Phase.ready) return;
        _record('recovery.stalled', 'timeout');
        unawaited(_connect(preserveCurrentView: true));
      });
    } else {
      unawaited(_connect(preserveCurrentView: !_idleEvicted));
    }
  }

  void _checkLiveConnection() {
    final rpc = _rpc;
    final key = current;
    final gateway = _gateway;
    if (_checkingLiveConnection ||
        rpc == null ||
        gateway == null ||
        key == null) {
      return;
    }
    _checkingLiveConnection = true;
    _resumeTimer?.cancel();
    final generation = _generation;
    final lifecycle = _lifecycle;
    bool valid() =>
        _active(generation) && lifecycle == _lifecycle && !_background;

    var stage = 'auth.verify';
    Future<void> check() async {
      final verified = await _stage('auth.verify', () => gateway.verify(key));
      if (!valid()) return;
      final previousRevision = _privacyRevision;
      _acceptGrant(verified);
      if (!verified.canRead || previousRevision != _privacyRevision) {
        throw const IceError('权限已变化，请重新同步');
      }
      stage = 'environment.list';
      final list = await _stage(stage, () => gateway.environments(key));
      if (!valid()) return;
      if (list.active != environments?.active) {
        _record('environment.active', 'changed');
        _forgetProtectedView();
        throw const IceError('活动环境已变化');
      }
      if (!list.selected.online) throw const IceError('所选环境已离线');
      stage = 'environment.verify';
      await _stage(stage, () => gateway.describe(key, list.active));
      if (!valid()) return;
      stage = 'ws.probe';
      await rpc.probe(timeout: probeTimeout);
      if (!valid()) return;
      environments = list;
      _checkingLiveConnection = false;
      _viewLocked = false;
      _record('cache.workspace', 'hit');
      if (threadId != null &&
          _subscription == null &&
          detailError == null &&
          ready) {
        _subscribeThread(allowResume: true);
      }
      _reportRecovery();
      notifyListeners();
    }

    unawaited(
      check().timeout(probeTimeout).catchError((Object error) {
        if (!valid()) return;
        final failure = _error(error);
        if (stage == 'ws.probe' || error is TimeoutException) {
          _record('${stage}_failed', _failureReason(failure));
        }
        if (failure.status == 401 &&
            (stage == 'auth.verify' || stage == 'environment.list')) {
          _expired(key);
          return;
        }
        if (failure.status == 401 || failure.status == 403) {
          _forgetProtectedView();
        }
        unawaited(_connect(preserveCurrentView: true));
      }),
    );
  }

  // ---------------------------------------------------------------------------
  // Draft Management (Debounced encrypted persistence + immediate flush)
  // ---------------------------------------------------------------------------

  ComposerDraft draftFor(String draftKey) =>
      drafts[draftKey] ?? ComposerDraft(draftKey: draftKey);

  void updateDraft(
    String draftKey,
    ComposerDraft Function(ComposerDraft current) transform, {
    bool flushImmediately = false,
  }) {
    final connId = current?.id;
    final envId = environments?.active;
    if (connId == null || envId == null) return;
    final prev = draftFor(draftKey);
    final next = transform(prev).copyWith(
      revision: prev.revision + 1,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    drafts[draftKey] = next;
    notifyListeners();

    _draftDebounce.remove(draftKey)?.cancel();
    if (flushImmediately) {
      unawaited(_persistDraft(connId, envId, next));
    } else {
      _draftDebounce[draftKey] = Timer(const Duration(milliseconds: 350), () {
        _draftDebounce.remove(draftKey);
        if (current?.id == connId && environments?.active == envId) {
          unawaited(_persistDraft(connId, envId, next));
        }
      });
    }
  }

  Future<void> _persistDraft(
    String connId,
    String envId,
    ComposerDraft draft,
  ) async {
    final cipherKey = _cipherKey;
    if (cipherKey == null) return;
    try {
      if (draft.isEmpty) {
        await _store.deleteDraft(
          connectionId: connId,
          environmentId: envId,
          draftKey: draft.draftKey,
        );
      } else {
        await _store.saveDraft(
          connectionId: connId,
          environmentId: envId,
          draft: draft,
          cipherKey: cipherKey,
        );
      }
    } catch (_) {}
  }

  Future<void> _flushAllDraftsNow() async {
    for (final timer in _draftDebounce.values) {
      timer.cancel();
    }
    _draftDebounce.clear();
    final connId = current?.id;
    final envId = environments?.active;
    if (connId == null || envId == null) return;
    for (final draft in drafts.values.toList()) {
      await _persistDraft(connId, envId, draft);
    }
  }

  Future<void> clearTemporaryCaches() async {
    _clearImages();
    notifyListeners();
  }

  Future<void> clearAllDraftsForCurrentConnection() async {
    final connId = current?.id;
    drafts.clear();
    await _store.deleteAllDrafts(connectionId: connId);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Attachment Upload
  // ---------------------------------------------------------------------------

  static const int maxAttachmentsPerMessage = 8;
  static const int maxImageBytes = 10 * 1024 * 1024;
  static const Set<String> allowedImageMimes = {
    'image/png',
    'image/jpeg',
    'image/webp',
    'image/gif',
  };

  int get maxFileUploadBytes =>
      workspace.config.value?.environmentInfo.maxUploadBytes ??
      16 * 1024 * 1024;

  static String sanitizeBasename(String rawName) {
    final normalized = rawName.replaceAll('\\', '/');
    final base = normalized.split('/').last.replaceAll(':', '_').trim();
    return base.isEmpty ? 'attachment' : base;
  }

  Future<void> addDraftAttachment({
    required String draftKey,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
    String? localPath,
  }) async {
    final existing = draftFor(draftKey).attachments;
    if (existing.length >= maxAttachmentsPerMessage) {
      throw const IceError('每条消息最多只能添加 8 个附件');
    }
    if (bytes.isEmpty) {
      throw const IceError('所选文件为空（0 字节），无法上传');
    }
    final cleanName = sanitizeBasename(fileName);
    final isImage = mimeType.startsWith('image/');
    if (isImage && !allowedImageMimes.contains(mimeType.toLowerCase())) {
      throw const IceError('图片仅支持 PNG、JPEG、WebP 或 GIF 格式');
    }
    final limit = isImage ? maxImageBytes : maxFileUploadBytes;
    if (bytes.length > limit) {
      final mib = (limit / (1024 * 1024)).toStringAsFixed(0);
      throw IceError('${isImage ? '图片' : '文件'}大小超过 $mib MiB 限制');
    }

    final handle = DraftAttachmentHandle(
      localId: generateUuidV4(),
      name: cleanName,
      mimeType: mimeType,
      type: isImage ? 'image' : 'file',
      sizeBytes: bytes.length,
      localPath: localPath,
      bytes: bytes,
    );
    updateDraft(
      draftKey,
      (curr) => curr.copyWith(attachments: [...curr.attachments, handle]),
    );
    if (canOperate) {
      await uploadDraftAttachment(draftKey: draftKey, localId: handle.localId);
    }
  }

  void removeDraftAttachment({
    required String draftKey,
    required String localId,
  }) {
    updateDraft(
      draftKey,
      (curr) => curr.copyWith(
        attachments: [
          for (final a in curr.attachments)
            if (a.localId != localId) a,
        ],
      ),
      flushImmediately: true,
    );
  }

  Future<AttachmentRef> uploadDraftAttachment({
    required String draftKey,
    required String localId,
  }) async {
    final key = current;
    final envId = environments?.active;
    final gateway = _gateway;
    final gen = _generation;
    if (!canOperate || key == null || envId == null || gateway == null) {
      throw const IceError('当前连接不可写，无法上传附件');
    }
    final draft = draftFor(draftKey);
    final item = draft.attachments
        .where((a) => a.localId == localId)
        .firstOrNull;
    if (item == null) throw const IceError('附件已从草稿移除');
    if (item.uploadedRef != null) return item.uploadedRef!;

    Uint8List? bytes = item.bytes;
    if (bytes == null && item.localPath != null) {
      bytes = await readLocalFileBytesIfExists(item.localPath!);
    }
    if (bytes == null || bytes.isEmpty) {
      throw const IceError('无法读取本地附件内容，请重新选择文件');
    }
    if (!_active(gen) || !canOperate) {
      throw const IceError('连接已变化，请重新确认上传');
    }

    void patchItem(
      DraftAttachmentHandle Function(DraftAttachmentHandle) updater,
    ) {
      if (!_active(gen) ||
          current?.id != key.id ||
          environments?.active != envId) {
        return;
      }
      final curr = draftFor(draftKey);
      final updatedList = [
        for (final a in curr.attachments)
          if (a.localId == localId) updater(a) else a,
      ];
      drafts[draftKey] = curr.copyWith(attachments: updatedList);
      notifyListeners();
    }

    patchItem(
      (a) => a.copyWith(uploading: true, progress: 0.05, clearError: true),
    );
    try {
      final uploaded = await gateway.uploadAttachment(
        key,
        name: item.name,
        mimeType: item.mimeType,
        type: item.type,
        bytes: bytes,
        onProgress: (sent, total) {
          patchItem(
            (a) => a.copyWith(
              uploading: true,
              progress: total > 0 ? (sent / total).clamp(0.05, 0.98) : 0.5,
            ),
          );
        },
      );
      if (!_active(gen) ||
          current?.id != key.id ||
          environments?.active != envId) {
        throw const IceError('连接或环境已变更，请重新确认上传');
      }
      patchItem(
        (a) => a.copyWith(
          uploadedRef: uploaded,
          uploading: false,
          progress: 1.0,
          clearError: true,
        ),
      );
      await _persistDraft(key.id, envId, draftFor(draftKey));
      return uploaded;
    } catch (error) {
      final msg = _error(error).message;
      patchItem((a) => a.copyWith(uploading: false, error: msg));
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Pending Send Outbox & Message Dispatch / New Thread Launch
  // ---------------------------------------------------------------------------

  // The RPC acknowledgement and the prompt can both precede the run. Track
  // this gap only for the open thread, independently of durable delivery.
  void _expectRun(String targetThreadId, String messageId) {
    if (targetThreadId != threadId || !ready || detailError != null) return;
    _clearPendingRun();
    _pendingRunStart = (messageId: messageId, since: DateTime.now());
    workspace.detail.addListener(_checkPendingRun);
    _checkPendingRun();
    if (_pendingRunStart == null) return;
    _runStartTimeout = Timer(const Duration(seconds: 30), () {
      _clearPendingRun();
      notifyListeners();
    });
  }

  void _checkPendingRun() {
    final pending = _pendingRunStart;
    final detail = workspace.detail.value;
    if (pending == null || detail == null || detail.threadId != threadId) {
      return;
    }
    if (detail.activeRun != null ||
        detail.runs.any(
          (run) =>
              run.userMessageId == pending.messageId &&
              (run.isFinished || run.isQueued),
        )) {
      _clearPendingRun();
    }
  }

  void _clearPendingRun() {
    if (_pendingRunStart == null) return;
    workspace.detail.removeListener(_checkPendingRun);
    _runStartTimeout?.cancel();
    _runStartTimeout = null;
    _pendingRunStart = null;
  }

  List<PendingSendRecord> pendingSendsForThread(String targetThreadId) => [
    for (final item in pendingSends)
      if (item.threadId == targetThreadId) item,
  ];

  Future<void> _reconcilePendingSendsWithTranscript(
    Transcript transcript,
  ) async {
    final generation = _generation;
    final connId = current?.id;
    final envId = environments?.active;
    if (connId == null || envId == null) return;
    final deliveredIds = <String>{
      ...transcript.messages.keys,
      for (final r in transcript.runs)
        if (r.userMessageId.isNotEmpty) r.userMessageId,
    };
    var changed = false;
    for (final record in pendingSends.toList()) {
      if (record.threadId != transcript.threadId) continue;
      if (deliveredIds.contains(record.messageId)) {
        pendingSends.removeWhere(
          (r) =>
              r.threadId == record.threadId && r.messageId == record.messageId,
        );
        await _store.deletePendingSend(
          connectionId: connId,
          environmentId: envId,
          threadId: record.threadId,
          messageId: record.messageId,
        );
        if (!_active(generation)) return;
        final currentDraft = drafts[record.draftKey];
        if (currentDraft != null &&
            currentDraft.revision <= record.draftRevision) {
          drafts.remove(record.draftKey);
          await _store.deleteDraft(
            connectionId: connId,
            environmentId: envId,
            draftKey: record.draftKey,
          );
          if (!_active(generation)) return;
        }
        changed = true;
      }
    }
    if (changed && !_disposed) notifyListeners();
  }

  Future<void> sendMessage({
    required String targetThreadId,
    required String draftKey,
    String followUpMode = 'auto', // 'auto' | 'queue' | 'steer'
    ModelConfigInfo? modelOverride,
  }) async {
    final messageId = generateUuidV4();
    try {
      await _dispatchMessage(
        messageId: messageId,
        targetThreadId: targetThreadId,
        draftKey: draftKey,
        followUpMode: followUpMode,
        modelOverride: modelOverride,
      );
    } catch (_) {
      if (_pendingRunStart?.messageId == messageId) {
        _clearPendingRun();
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> _dispatchMessage({
    required String messageId,
    required String targetThreadId,
    required String draftKey,
    required String followUpMode,
    required ModelConfigInfo? modelOverride,
  }) async {
    final key = current;
    final envId = environments?.active;
    final rpc = _rpc;
    final cipherKey = _cipherKey;
    final gen = _generation;
    if (!canOperateThread ||
        key == null ||
        envId == null ||
        rpc == null ||
        cipherKey == null) {
      throw const IceError('当前处于只读或离线状态，无法发送消息');
    }
    final detail = workspace.detail.value;
    if (detail == null ||
        detail.threadId != targetThreadId ||
        threadId != targetThreadId) {
      throw const IceError('会话快照尚未同步完成，请稍候再试');
    }

    final snapshotDraft = draftFor(draftKey);
    final text = snapshotDraft.text;
    if (text.trim().isEmpty && snapshotDraft.attachments.isEmpty) {
      throw const IceError('请输入消息内容或添加附件');
    }

    if (detail.activeRun == null && followUpMode == 'auto') {
      _expectRun(targetThreadId, messageId);
    }

    // Ensure all draft attachments are uploaded first
    final uploadedRefs = <AttachmentRef>[];
    for (final att in snapshotDraft.attachments) {
      if (att.uploadedRef != null && att.error == null) {
        uploadedRefs.add(att.uploadedRef!);
      } else {
        uploadedRefs.add(
          await uploadDraftAttachment(draftKey: draftKey, localId: att.localId),
        );
      }
    }
    if (!_active(gen) || !canOperateThread) {
      throw const IceError('会话已变化，取消发送');
    }

    final latest = workspace.detail.value;
    if (threadId != targetThreadId ||
        latest == null ||
        latest.threadId != targetThreadId) {
      throw const IceError('会话已切换，消息保留在原会话草稿中');
    }
    final activeRun = latest.activeRun;
    final Json dispatchMode;
    final String dispatchKind;
    if (followUpMode == 'steer') {
      if (activeRun == null ||
          activeRun.id != detail.activeRun?.id ||
          !latest.supportsActiveSteering) {
        throw const IceError('当前轮已变化，请重新选择发送方式');
      }
      dispatchMode = {'type': 'steer_active', 'targetRunId': activeRun.id};
      dispatchKind = 'steer_active';
    } else if (activeRun != null) {
      dispatchMode = const {'type': 'queue_after_active'};
      dispatchKind = 'queue_after_active';
    } else {
      dispatchMode = const {'type': 'start_immediately'};
      dispatchKind = 'start_immediately';
    }

    var record = PendingSendRecord(
      connectionId: key.id,
      environmentId: envId,
      threadId: targetThreadId,
      messageId: messageId,
      draftKey: draftKey,
      draftRevision: snapshotDraft.revision,
      phase: PendingSendPhase.prepared,
      text: text,
      attachments: uploadedRefs,
      dispatchKind: dispatchKind,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (dispatchKind == 'start_immediately' &&
        _pendingRunStart?.messageId != messageId) {
      _expectRun(targetThreadId, messageId);
    }
    pendingSends.add(record);
    notifyListeners();
    // Local storage can yield to a pause, a different thread or a new turn.
    // A command that never reached the wire must not be reported as uncertain.
    Future<void> cancelBeforeDispatch() async {
      if (current?.id == key.id && environments?.active == envId) {
        pendingSends.removeWhere((r) => r.messageId == messageId);
        if (!_disposed) notifyListeners();
      }
      await _store.deletePendingSend(
        connectionId: key.id,
        environmentId: envId,
        threadId: targetThreadId,
        messageId: messageId,
      );
      throw const IceError('会话已变化，消息保留在原会话草稿中');
    }

    bool canDispatch() =>
        _active(gen) &&
        canOperateThread &&
        threadId == targetThreadId &&
        workspace.detail.value?.activeRun?.id == activeRun?.id;

    await _store.savePendingSend(record: record, cipherKey: cipherKey);
    if (!canDispatch()) return cancelBeforeDispatch();

    // Move to in_flight right before writing to network
    record = record.copyWith(
      phase: PendingSendPhase.inFlight,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _replacePendingRecord(record);
    await _store.savePendingSend(record: record, cipherKey: cipherKey);
    if (!canDispatch()) return cancelBeforeDispatch();

    try {
      await rpc.dispatchCommand({
        'type': 'message.dispatch',
        'threadId': targetThreadId,
        'messageId': messageId,
        'text': text,
        'attachments': [for (final a in uploadedRefs) a.toJson()],
        'dispatchMode': dispatchMode,
        if (modelOverride != null) 'modelSelection': modelOverride.toJson(),
      });
      if (!_active(gen)) return;
      // Clear draft immediately if unchanged; keep pending record until
      // projection confirms or clean it up if already projected.
      final currDraft = drafts[draftKey];
      if (currDraft != null && currDraft.revision <= record.draftRevision) {
        drafts.remove(draftKey);
        await _store.deleteDraft(
          connectionId: key.id,
          environmentId: envId,
          draftKey: draftKey,
        );
      }
      if (!_active(gen)) return;
      final latestDetail = workspace.detail.value;
      if (latestDetail != null && latestDetail.threadId == targetThreadId) {
        await _reconcilePendingSendsWithTranscript(latestDetail);
        if (!_active(gen)) return;
      }
      // Remove in_flight record once RPC explicitly succeeded
      pendingSends.removeWhere(
        (r) => r.threadId == targetThreadId && r.messageId == messageId,
      );
      await _store.deletePendingSend(
        connectionId: key.id,
        environmentId: envId,
        threadId: targetThreadId,
        messageId: messageId,
      );
      if (_active(gen)) notifyListeners();
    } on TimeoutException {
      if (!_active(gen)) rethrow;
      await _markRecordPhase(
        record,
        PendingSendPhase.uncertain,
        '发送超时，尚未确认服务器是否已接收',
      );
      rethrow;
    } on IceError catch (error) {
      if (!_active(gen)) rethrow;
      if (error.retry) {
        await _markRecordPhase(
          record,
          PendingSendPhase.uncertain,
          '连接中断，请核对服务器是否已收到此消息',
        );
      } else {
        await _markRecordPhase(
          record,
          PendingSendPhase.rejected,
          error.message,
        );
      }
      rethrow;
    }
  }

  void _replacePendingRecord(PendingSendRecord updated) {
    final idx = pendingSends.indexWhere(
      (r) => r.threadId == updated.threadId && r.messageId == updated.messageId,
    );
    if (idx >= 0) {
      pendingSends[idx] = updated;
    } else {
      pendingSends.add(updated);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _markRecordPhase(
    PendingSendRecord record,
    PendingSendPhase phase,
    String hint,
  ) async {
    final cipherKey = _cipherKey;
    final updated = record.copyWith(
      phase: phase,
      errorHint: hint,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _replacePendingRecord(updated);
    if (cipherKey != null) {
      await _store.savePendingSend(record: updated, cipherKey: cipherKey);
    }
  }

  /// Re-checks an uncertain send against the latest HTTP/WS thread snapshot
  /// without re-sending the message.
  Future<bool> recheckUncertainSend(PendingSendRecord record) async {
    final key = current;
    final gateway = _gateway;
    final gen = _generation;
    if (key == null ||
        gateway == null ||
        key.id != record.connectionId ||
        environments?.active != record.environmentId) {
      throw const IceError('请先恢复连接至原环境后再核对');
    }
    final snapshot = await gateway.fetchThreadSnapshot(key, record.threadId);
    if (!_active(gen)) return false;
    if (threadId == record.threadId) {
      _applyDetailSnapshot(snapshot);
    }
    await _reconcilePendingSendsWithTranscript(snapshot);
    final stillPending = pendingSends.any(
      (r) => r.threadId == record.threadId && r.messageId == record.messageId,
    );
    return !stillPending;
  }

  /// Restores an uncertain or rejected send back into the composer draft
  /// (assigning a new messageId on the next send).
  Future<void> recoverPendingSendToDraft(PendingSendRecord record) async {
    final generation = _generation;
    final connId = current?.id;
    final envId = environments?.active;
    if (connId == null ||
        envId == null ||
        connId != record.connectionId ||
        envId != record.environmentId) {
      return;
    }
    pendingSends.removeWhere(
      (r) => r.threadId == record.threadId && r.messageId == record.messageId,
    );
    await _store.deletePendingSend(
      connectionId: connId,
      environmentId: envId,
      threadId: record.threadId,
      messageId: record.messageId,
    );
    if (!_active(generation)) return;
    final existing = draftFor(record.draftKey);
    if (existing.text.trim().isEmpty) {
      updateDraft(
        record.draftKey,
        (curr) => curr.copyWith(
          text: record.text,
          attachments: [
            ...curr.attachments,
            for (final ref in record.attachments)
              DraftAttachmentHandle(
                localId: generateUuidV4(),
                name: ref.name,
                mimeType: ref.mimeType,
                type: ref.type,
                sizeBytes: ref.sizeBytes,
                uploadedRef: ref,
                progress: 1.0,
              ),
          ],
        ),
        flushImmediately: true,
      );
    } else {
      notifyListeners();
    }
  }

  Future<String> createNewThread({
    required String projectId,
    required String draftKey,
    required ModelConfigInfo modelSelection,
  }) async {
    final key = current;
    final envId = environments?.active;
    final rpc = _rpc;
    final gen = _generation;
    if (!canOperate || key == null || envId == null || rpc == null) {
      throw const IceError('当前连接没有创建会话权限');
    }
    final providers = workspace.config.value?.providers ?? const [];
    final provider = providers
        .where((p) => p.instanceId == modelSelection.instanceId)
        .firstOrNull;
    if (provider != null && !provider.supportsApprovalRequired) {
      throw IceError(
        '${provider.displayName} 不支持需审批模式（approval-required），请切换实例或在电脑上创建',
      );
    }

    final draft = draftFor(draftKey);
    final text = draft.text.trim();
    if (text.isEmpty && draft.attachments.isEmpty) {
      throw const IceError('请输入首条消息或添加附件');
    }

    final uploadedRefs = <AttachmentRef>[];
    for (final att in draft.attachments) {
      if (att.uploadedRef != null && att.error == null) {
        uploadedRefs.add(att.uploadedRef!);
      } else {
        uploadedRefs.add(
          await uploadDraftAttachment(draftKey: draftKey, localId: att.localId),
        );
      }
    }
    if (!_active(gen) || !canOperate) {
      throw const IceError('环境已切换，取消创建');
    }

    final newThreadId = generateUuidV4();
    final initialMsgId = generateUuidV4();
    final firstLine = text.split('\n').first.trim();
    final fallbackTitle = firstLine.isEmpty ? '新会话' : preview(firstLine, 48);

    try {
      final res = await rpc.launchThread(
        projectId: projectId,
        threadId: newThreadId,
        title: fallbackTitle,
        modelSelection: modelSelection,
        messageId: initialMsgId,
        text: draft.text,
        attachments: uploadedRefs,
        runtimeMode: 'approval-required',
        interactionMode: 'default',
      );
      if (!_active(gen)) return newThreadId;
      final createdId = (res['threadId'] as String?) ?? newThreadId;
      drafts.remove(draftKey);
      await _store.deleteDraft(
        connectionId: key.id,
        environmentId: envId,
        draftKey: draftKey,
      );
      if (!_active(gen)) return createdId;
      // Ensure directory knows about the thread or apply returned projection
      if (res['projection'] is Json) {
        final shell = workspace.directory.value;
        if (shell != null && !shell.threads.containsKey(createdId)) {
          try {
            final refreshedShell = await _gateway!.fetchShellSnapshot(key);
            if (_active(gen)) workspace.applyShell(refreshedShell);
          } catch (_) {}
        }
        if (!_active(gen)) return createdId;
        _clearThread();
        threadId = createdId;
        _threadEnvironment = envId;
        _applyDetailSnapshot(
          Transcript({
            'snapshotSequence': (res['sequence'] as num?)?.toInt() ?? 1,
            'projection': res['projection'],
          }),
        );
        if (ready) _subscribeThread();
      } else {
        openThread(createdId);
      }
      _expectRun(createdId, initialMsgId);
      notifyListeners();
      return createdId;
    } on TimeoutException {
      if (!_active(gen)) rethrow;
      // Verify via Shell HTTP snapshot before reporting failure so we never
      // duplicate the thread or initial message!
      try {
        final shell = await _gateway!.fetchShellSnapshot(key);
        if (_active(gen)) {
          workspace.applyShell(shell);
          if (shell.threads.containsKey(newThreadId)) {
            drafts.remove(draftKey);
            await _store.deleteDraft(
              connectionId: key.id,
              environmentId: envId,
              draftKey: draftKey,
            );
            if (!_active(gen)) return newThreadId;
            openThread(newThreadId);
            _expectRun(newThreadId, initialMsgId);
            notifyListeners();
            return newThreadId;
          }
        }
      } catch (_) {}
      throw const IceError('创建会话响应超时，已核对目录尚未出现，请检查后重试');
    }
  }

  // ---------------------------------------------------------------------------
  // Approvals, Questions, Stop, Queue & Triage Commands
  // ---------------------------------------------------------------------------

  bool isPrivateRequest(String id, TimelineRow row) {
    if (row.userOnly) return true;
    if (row.requestId == null) return false;
    final summary = workspace.directory.value?.threads[id];
    return workspace.detail.value?.runtimeRequests[row.requestId]?.userOnly ==
            true ||
        (summary?.pendingUserOnly == true &&
            (summary?.pendingRequestId == null ||
                summary?.pendingRequestId == row.requestId));
  }

  TimelineRow _pendingRequest(String target, String requestId) {
    final detail = workspace.detail.value;
    if (detail == null || threadId != target || detail.threadId != target) {
      throw const IceError('会话已切换，请重新核对请求');
    }
    final request = detail.runtimeRequests[requestId];
    if (request == null || !request.isPending) {
      throw const IceError('请求已结束', code: 'request_resolved');
    }
    final matches = [
      ...detail.pendingApprovals,
      ...detail.pendingQuestions,
    ].where((row) => row.requestId == requestId);
    if (matches.length != 1 ||
        !matches.single.canAnswer(request, target) ||
        isPrivateRequest(target, matches.single)) {
      throw const IceError('无法确认请求归属或响应权限，请在电脑处理');
    }
    return matches.single;
  }

  Future<void> respondToApproval({
    required String targetThreadId,
    required String requestId,
    required String decision, // 'accept' | 'decline'
  }) async {
    if (!const {'accept', 'decline'}.contains(decision)) {
      throw const IceError('不支持的审批选项');
    }
    final rpc = _rpc;
    final gen = _generation;
    if (!canOperateThread || rpc == null) {
      throw const IceError('当前连接为只读或离线，无法提交审批');
    }
    if (respondingRequestIds.contains(requestId)) return;
    respondingRequestIds.add(requestId);
    notifyListeners();
    try {
      final row = _pendingRequest(targetThreadId, requestId);
      if (!row.allowsDecision(decision)) {
        throw const IceError('当前请求不允许此操作，请核对完整内容');
      }
      await rpc.dispatchCommand({
        'type': 'runtime-request.respond',
        'threadId': targetThreadId,
        'requestId': requestId,
        'decision': decision,
      });
    } on IceError catch (error) {
      if (error.code == 'request_resolved') {
        warning = '该审批已在其他设备处理';
        await reconcileCurrentThreadViaHttp();
        return;
      }
      rethrow;
    } finally {
      if (_active(gen)) {
        respondingRequestIds.remove(requestId);
        notifyListeners();
      }
    }
  }

  Future<void> respondToUserInput({
    required String targetThreadId,
    required String requestId,
    required Map<String, List<String>> answersByQuestionId,
  }) async {
    final rpc = _rpc;
    final gen = _generation;
    if (!canOperateThread || rpc == null) {
      throw const IceError('当前连接为只读或离线，无法提交回答');
    }
    if (respondingRequestIds.contains(requestId)) return;
    respondingRequestIds.add(requestId);
    notifyListeners();
    try {
      final row = _pendingRequest(targetThreadId, requestId);
      if (row.type != 'user_input_request' ||
          answersByQuestionId.keys.any(
            (id) => !row.questions.any((q) => q.id == id),
          )) {
        throw const IceError('问题已更新，请重新核对');
      }
      for (final question in row.questions) {
        final values = answersByQuestionId[question.id] ?? const [];
        if ((!question.optional && values.isEmpty) ||
            (!question.multiSelect && values.length > 1) ||
            values.any(
              (text) =>
                  text.trim().isEmpty ||
                  (!question.allowCustom &&
                      !question.options.any((opt) => opt.value == text)),
            )) {
          throw const IceError('请核对必填项和可选答案');
        }
      }
      await rpc.dispatchCommand({
        'type': 'runtime-request.respond',
        'threadId': targetThreadId,
        'requestId': requestId,
        'answers': {
          for (final entry in answersByQuestionId.entries)
            entry.key: {'answers': entry.value},
        },
      });
    } on IceError catch (error) {
      if (error.code == 'request_resolved') {
        warning = '该提问已在其他设备处理或结束';
        await reconcileCurrentThreadViaHttp();
        return;
      }
      rethrow;
    } finally {
      if (_active(gen)) {
        respondingRequestIds.remove(requestId);
        notifyListeners();
      }
    }
  }

  Future<void> dismissAsyncQuestion({
    required String targetThreadId,
    required String requestId,
  }) => respondToApproval(
    targetThreadId: targetThreadId,
    requestId: requestId,
    decision: 'decline',
  );

  Future<void> interruptRun({
    required String targetThreadId,
    required String runId,
  }) async {
    final rpc = _rpc;
    final gen = _generation;
    if (!canOperateThread || threadId != targetThreadId || rpc == null) {
      throw const IceError('当前连接无停止会话权限');
    }
    if (stoppingRunIds.contains(runId)) return;
    stoppingRunIds.add(runId);
    notifyListeners();
    try {
      await rpc.dispatchCommand({
        'type': 'run.interrupt',
        'threadId': targetThreadId,
        'runId': runId,
      });
    } catch (_) {
      if (_active(gen)) {
        stoppingRunIds.remove(runId);
        notifyListeners();
      }
      rethrow;
    }
  }

  Transcript _requireQueuedRun(String targetThreadId, String runId) {
    final detail = workspace.detail.value;
    if (threadId != targetThreadId ||
        detail == null ||
        detail.threadId != targetThreadId ||
        _threadEnvironment != environments?.active ||
        !detail.queuedRuns.any((run) => run.id == runId)) {
      throw const IceError('会话或队列已变化，请重新打开队列');
    }
    return detail;
  }

  Future<void> cancelQueuedRun({
    required String targetThreadId,
    required String runId,
  }) async {
    if (!canOperateThread || threadId != targetThreadId || _rpc == null) {
      throw const IceError('当前连接无权限操作队列');
    }
    _requireQueuedRun(targetThreadId, runId);
    await _rpc!.dispatchCommand({
      'type': 'queued-run.cancel',
      'threadId': targetThreadId,
      'runId': runId,
    });
  }

  Future<void> startQueuedRun({
    required String targetThreadId,
    required String runId,
  }) async {
    if (!canOperateThread || threadId != targetThreadId || _rpc == null) {
      throw const IceError('当前连接无权限启动队列');
    }
    if (_requireQueuedRun(targetThreadId, runId).activeRun != null) {
      throw const IceError('当前已有运行中的轮次');
    }
    await _rpc!.dispatchCommand({
      'type': 'queued-run.start',
      'threadId': targetThreadId,
      'runId': runId,
    });
  }

  Future<void> editQueuedRun({
    required String targetThreadId,
    required String runId,
    required String text,
    List<AttachmentRef>? attachments,
    Object? context,
  }) async {
    if (!canOperateThread || threadId != targetThreadId || _rpc == null) {
      throw const IceError('当前连接无权限编辑排队消息');
    }
    final detail = _requireQueuedRun(targetThreadId, runId);
    final run = detail.runsById[runId]!;
    if (detail.messages[run.userMessageId]?.isEditableUserQueueMessage !=
        true) {
      throw const IceError('该排队消息不可编辑');
    }
    await _rpc!.dispatchCommand({
      'type': 'queued-run.edit',
      'threadId': targetThreadId,
      'runId': runId,
      'text': text,
      'context': ?context,
      if (attachments != null)
        'attachments': [for (final a in attachments) a.toJson()],
    });
  }

  Future<void> promoteQueuedToSteer({
    required String targetThreadId,
    required String queuedRunId,
    required String targetRunId,
  }) async {
    if (!canOperateThread || threadId != targetThreadId || _rpc == null) {
      throw const IceError('当前连接无权限插入当前轮');
    }
    final detail = _requireQueuedRun(targetThreadId, queuedRunId);
    if (!detail.canPromoteToSteer(detail.runsById[queuedRunId]!, targetRunId)) {
      throw const IceError('目标轮次已变化或不支持插入，请重新打开队列');
    }
    await _rpc!.dispatchCommand({
      'type': 'queued-message.promote-to-steer',
      'threadId': targetThreadId,
      'queuedRunId': queuedRunId,
      'targetRunId': targetRunId,
    });
  }

  Future<void> retryUnsentRun({
    required String targetThreadId,
    required String runId,
  }) async {
    if (!canOperateThread || threadId != targetThreadId || _rpc == null) {
      throw const IceError('当前连接无权限重试发送');
    }
    await _rpc!.dispatchCommand({
      'type': 'message.retry-unsent',
      'threadId': targetThreadId,
      'runId': runId,
    });
  }

  Future<void> triageThread({
    required String targetThreadId,
    required String
    action, // 'pin' | 'unpin' | 'settle' | 'unsettle' | 'unsnooze'
    DateTime? snoozeUntil,
  }) async {
    if (!canOperate || _rpc == null) {
      throw const IceError('只读连接不能修改会话状态');
    }
    final payload = switch (action) {
      'pin' => {'type': 'thread.pin', 'threadId': targetThreadId},
      'unpin' => {'type': 'thread.unpin', 'threadId': targetThreadId},
      'settle' => {'type': 'thread.settle', 'threadId': targetThreadId},
      'unsettle' => {'type': 'thread.unsettle', 'threadId': targetThreadId},
      'snooze' => {
        'type': 'thread.snooze',
        'threadId': targetThreadId,
        'snoozedUntil': snoozeUntil!.toUtc().toIso8601String(),
      },
      'unsnooze' => {'type': 'thread.unsnooze', 'threadId': targetThreadId},
      _ => throw const IceError('未知的整理操作'),
    };
    await _rpc!.dispatchCommand(payload);
  }

  // ---------------------------------------------------------------------------
  // M0 HTTP Reconciliation & M2 Read Queries (All generation-isolated)
  // ---------------------------------------------------------------------------

  Future<void> reconcileCurrentThreadViaHttp() async {
    final key = current;
    final gateway = _gateway;
    final id = threadId;
    final gen = _generation;
    if (key == null || gateway == null || id == null) return;
    try {
      final snapshot = await gateway.fetchThreadSnapshot(key, id);
      if (_active(gen) && threadId == id) {
        _applyDetailSnapshot(snapshot);
      }
    } catch (_) {}
  }

  // server.refreshProviders re-probes every provider and mutates the shared
  // catalog, even with fresh=false. Mobile only reads the host's last report.
  Future<void> syncProviderCatalog() async {
    final rpc = _rpc;
    final gen = _generation;
    final environmentId = environments?.active;
    final before = workspace.config.value;
    if (!ready || rpc == null || environmentId == null || before == null) {
      throw const IceError('尚未连接到服务器');
    }
    final config = await rpc.getConfig();
    // A newer subscription snapshot always wins over an in-flight query.
    if (!_active(gen) || !identical(before, workspace.config.value)) return;
    checkEnvironment(config.environment, environmentId);
    if (config.providers.isEmpty && before.providers.isNotEmpty) {
      throw const IceError('主机未返回模型目录');
    }
    workspace.applyProviderStatuses(config.providers);
  }

  bool canQueryQuota(String instanceId) {
    if (!ready || grant?.permissions.contains('providers:manage') != true) {
      return false;
    }
    final config = workspace.config.value;
    final provider = config?.providers
        .where((item) => item.instanceId == instanceId)
        .firstOrNull;
    if (provider == null ||
        provider.driver != 'antigravity' ||
        !provider.enabled) {
      return false;
    }
    final instances = config?.settings['providerInstances'];
    final instance = instances is Json ? instances[instanceId] : null;
    final settings = instance is Json ? instance['config'] : null;
    return settings is Json && settings['authMethod'] == 'oauth-personal';
  }

  bool queryingQuota(String instanceId) => _quotaQueries.contains(instanceId);

  Future<bool> queryAntigravityQuota(String instanceId) async {
    final rpc = _rpc;
    if (rpc == null || !canQueryQuota(instanceId)) {
      throw const IceError('当前连接无法查询此实例的额度');
    }
    if (!_quotaQueries.add(instanceId)) throw const IceError('正在查询额度');
    final gen = _generation;
    final config = workspace.config;
    DateTime? checkedAt() => config.value?.providers
        .where((item) => item.instanceId == instanceId)
        .firstOrNull
        ?.usageCheckedAt;
    final before = checkedAt();
    final updated = Completer<bool>();
    void observe() {
      if (updated.isCompleted) return;
      if (!_active(gen)) {
        updated.complete(false);
        return;
      }
      final current = checkedAt();
      if (current != null && current != before) updated.complete(true);
    }

    // The RPC acknowledges the action. The quota itself arrives separately
    // on subscribeServerConfig, possibly before the acknowledgement.
    config.addListener(observe);
    notifyListeners();
    try {
      await rpc.request('server.antigravityAction', {
        'instanceId': instanceId,
        'action': {'operation': 'refreshQuota'},
      }, timeout: const Duration(seconds: 45));
      if (!_active(gen)) return false;
      return await updated.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );
    } finally {
      config.removeListener(observe);
      if (_active(gen)) {
        _quotaQueries.remove(instanceId);
        notifyListeners();
      }
    }
  }

  Future<List<ThreadSearchMatch>> searchRemoteThreads(
    String query, {
    List<String>? projectIds,
  }) async {
    final rpc = _rpc;
    final gen = _generation;
    final searchGen = ++_searchGeneration;
    if (!ready || rpc == null) return const [];
    final results = await rpc.searchThreads(
      query: query,
      limit: 25,
      projectIds: projectIds,
    );
    if (!_active(gen) || searchGen != _searchGeneration) return const [];
    return results;
  }

  Future<TurnDiffResult> fetchTurnDiff({
    required String targetThreadId,
    required int turnCount,
    bool fullThread = false,
  }) async {
    final rpc = _rpc;
    final gen = _generation;
    if (!ready || rpc == null) throw const IceError('连接未就绪，无法读取 Diff');
    final result = fullThread
        ? await rpc.getFullThreadDiff(
            threadId: targetThreadId,
            toTurnCount: turnCount,
          )
        : await rpc.getTurnDiff(
            threadId: targetThreadId,
            fromTurnCount: max(0, turnCount - 1),
            toTurnCount: turnCount,
          );
    if (!_active(gen)) throw const IceError('环境已切换，已丢弃旧 Diff 结果');
    return result;
  }

  Future<List<WorkspaceDirEntry>> listWorkspaceDirectory({
    required String projectId,
    String? targetThreadId,
    String path = '',
  }) async {
    if (!canReadFiles || _rpc == null) {
      throw const IceError('当前分享链接未授予工作区文件读取权限（filesystem:read）');
    }
    final gen = _generation;
    final entries = await _rpc!.listWorkspaceDirectory(
      projectId: projectId,
      threadId: targetThreadId,
      path: path,
    );
    if (!_active(gen)) return const [];
    return entries;
  }

  Future<WorkspaceFilePreview> previewWorkspaceFile({
    required String projectId,
    String? targetThreadId,
    required String path,
  }) async {
    if (!canReadFiles || _rpc == null) {
      throw const IceError('当前分享链接未授予工作区文件读取权限（filesystem:read）');
    }
    final gen = _generation;
    final preview = await _rpc!.previewWorkspaceFile(
      projectId: projectId,
      threadId: targetThreadId,
      path: path,
    );
    if (!_active(gen)) throw const IceError('环境已切换，已丢弃旧文件结果');
    return preview;
  }

  Future<Transcript> fetchChildSubagentTranscript(String childThreadId) async {
    final rpc = _rpc;
    final gen = _generation;
    if (!ready || rpc == null) throw const IceError('连接未就绪');
    final res = await rpc.getThreadProjection(childThreadId);
    if (!_active(gen)) throw const IceError('环境已切换');
    return res;
  }

  Future<NativeSubagentThread> fetchNativeSubagentHistory({
    required String parentThreadId,
    required List<String> path,
  }) async {
    final rpc = _rpc;
    final gen = _generation;
    if (!ready || rpc == null) throw const IceError('连接未就绪');
    final res = await rpc.getSubagentThread(
      threadId: parentThreadId,
      path: path,
    );
    if (!_active(gen)) throw const IceError('环境已切换');
    return res;
  }

  /// Fetches the full archived threads snapshot (`orchestration.getArchivedShellSnapshot`),
  /// falling back to `Shell.archivedThreads` when offline or cached.
  Future<List<ArchivedThreadSummary>> fetchArchivedThreads() async {
    final cached =
        workspace.directory.value?.archivedThreads.values.toList() ??
        const <ArchivedThreadSummary>[];
    final rpc = _rpc;
    final gen = _generation;
    if (!ready || rpc == null) return cached;
    try {
      final res = await rpc.request(
        'orchestration.getArchivedShellSnapshot',
        const {},
      );
      if (!_active(gen)) return cached;
      if (res is Json && res['threads'] is List) {
        final list = <ArchivedThreadSummary>[
          for (final item in res['threads'] as List)
            if (item is Json) ArchivedThreadSummary.fromJson(item),
        ];
        list.sort((a, b) {
          final ta = a.archivedAt ?? a.updatedAt;
          final tb = b.archivedAt ?? b.updatedAt;
          if (ta == null && tb == null) return a.id.compareTo(b.id);
          if (ta == null) return 1;
          if (tb == null) return -1;
          return tb.compareTo(ta);
        });
        return list;
      }
    } catch (_) {}
    return cached;
  }

  /// Restores an archived thread back to the active workspace (`thread.unarchive`).
  Future<void> unarchiveThread(String targetThreadId) async {
    final rpc = _rpc;
    final gen = _generation;
    if (!canOperate || rpc == null) {
      throw const IceError('当前连接没有会话操作权限（orchestration:operate）');
    }
    await rpc.dispatchCommand({
      'type': 'thread.unarchive',
      'threadId': targetThreadId,
    });
    if (!_active(gen)) return;
    final dir = workspace.directory.value;
    if (dir != null) {
      dir.archivedIds.remove(targetThreadId);
      dir.archivedThreads.remove(targetThreadId);
      if (!_disposed) notifyListeners();
    }
  }

  /// Queries usage across all authorized environments without switching the
  /// active session environment (`POST /api/auth/environments/{id}/usage`,
  /// plus `server.getUsageSummary` on the active WS when ready).
  /// Never treats a failed/offline environment as 0!
  Future<Map<String, ({UsageSummaryResult? summary, String? error})>>
  fetchUsageAcrossEnvironments({
    required String sinceDay,
    required String untilDay,
    required String timeZone,
    String? resolution,
    String? sinceTime,
    String? untilTime,
  }) async {
    final key = current;
    final envs = environments;
    final gateway = _gateway;
    final gen = _generation;
    if (key == null || envs == null || gateway == null) {
      throw const IceError('尚未连接到入口');
    }
    if (!canReadDiagnostics) {
      throw const IceError('当前分享链接未授予用量与诊断权限（diagnostics:read）');
    }
    final results = <String, ({UsageSummaryResult? summary, String? error})>{};
    await Future.wait([
      for (final env in envs.choices)
        () async {
          if (!env.online) {
            results[env.id] = (summary: null, error: '环境当前离线');
            return;
          }
          try {
            final summary = (env.id == envs.active && ready && _rpc != null)
                ? await _rpc!.getUsageSummary(
                    sinceDay: sinceDay,
                    untilDay: untilDay,
                    timeZone: timeZone,
                    resolution: resolution,
                    sinceTime: sinceTime,
                    untilTime: untilTime,
                  )
                : await gateway.fetchEnvironmentUsage(
                    key,
                    env.id,
                    sinceDay: sinceDay,
                    untilDay: untilDay,
                    timeZone: timeZone,
                    resolution: resolution,
                    sinceTime: sinceTime,
                    untilTime: untilTime,
                  );
            results[env.id] = (summary: summary, error: null);
          } catch (error) {
            results[env.id] = (summary: null, error: _error(error).message);
          }
        }(),
    ]);
    if (!_active(gen)) {
      throw const IceError('配对状态已变化，已丢弃旧用量结果');
    }
    return results;
  }

  @override
  void dispose() {
    _disposed = true;
    _backgroundTimer?.cancel();
    _idleTimer?.cancel();
    for (final timer in _draftDebounce.values) {
      timer.cancel();
    }
    _draftDebounce.clear();
    _reset();
    unawaited(_store.close());
    workspace.dispose();
    preferences.dispose();
    diagnostics.dispose();
    super.dispose();
  }
}
