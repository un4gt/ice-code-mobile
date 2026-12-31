import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../connection/io_support_io.dart'
    if (dart.library.js_interop) '../connection/io_support_web.dart';
import '../protocol/models.dart';
import '../protocol/session.dart';
import 'cipher.dart';

String draftKeyForThread(String threadId) =>
    'thread/${Uri.encodeComponent(threadId)}';

String draftKeyForNewTask(String projectId, [String draftUuid = 'default']) =>
    'new/${Uri.encodeComponent(projectId)}/${Uri.encodeComponent(draftUuid)}';

@immutable
class DraftAttachmentHandle {
  const DraftAttachmentHandle({
    required this.localId,
    required this.name,
    required this.mimeType,
    required this.type,
    required this.sizeBytes,
    this.localPath,
    this.bytes,
    this.uploadedRef,
    this.progress = 0,
    this.uploading = false,
    this.error,
  });

  final String localId;
  final String name;
  final String mimeType;
  final String type; // 'image' | 'file'
  final int sizeBytes;
  final String? localPath;
  final Uint8List? bytes;
  final AttachmentRef? uploadedRef;
  final double progress;
  final bool uploading;
  final String? error;

  bool get isImage => type == 'image' || mimeType.startsWith('image/');
  bool get isUploaded => uploadedRef != null && error == null;

  DraftAttachmentHandle copyWith({
    Uint8List? bytes,
    AttachmentRef? uploadedRef,
    bool clearUploadedRef = false,
    double? progress,
    bool? uploading,
    String? error,
    bool clearError = false,
  }) => DraftAttachmentHandle(
    localId: localId,
    name: name,
    mimeType: mimeType,
    type: type,
    sizeBytes: sizeBytes,
    localPath: localPath,
    bytes: bytes ?? this.bytes,
    uploadedRef: clearUploadedRef ? null : (uploadedRef ?? this.uploadedRef),
    progress: progress ?? this.progress,
    uploading: uploading ?? this.uploading,
    error: clearError ? null : (error ?? this.error),
  );

  Json toPersistJson() => {
    'localId': localId,
    'name': name,
    'mimeType': mimeType,
    'type': type,
    'sizeBytes': sizeBytes,
    if (localPath != null) 'localPath': localPath,
    if (uploadedRef != null) 'uploadedRef': uploadedRef!.toJson(),
  };

  factory DraftAttachmentHandle.fromPersistJson(Json json) =>
      DraftAttachmentHandle(
        localId: json['localId']?.toString() ?? generateUuidV4(),
        name: json['name']?.toString() ?? 'file',
        mimeType:
            json['mimeType']?.toString() ?? 'application/octet-stream',
        type: json['type']?.toString() ?? 'file',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        localPath: json['localPath'] as String?,
        uploadedRef: json['uploadedRef'] is Json
            ? AttachmentRef.fromJson(json['uploadedRef'] as Json)
            : null,
        progress: json['uploadedRef'] is Json ? 1.0 : 0.0,
      );
}

@immutable
class ComposerDraft {
  const ComposerDraft({
    required this.draftKey,
    this.revision = 0,
    this.text = '',
    this.modelSelection,
    this.runtimeMode = 'approval-required',
    this.interactionMode = 'default',
    this.attachments = const [],
    this.context,
    this.updatedAtMs = 0,
  });

  final String draftKey;
  final int revision;
  final String text;
  final ModelConfigInfo? modelSelection;
  final String runtimeMode;
  final String interactionMode;
  final List<DraftAttachmentHandle> attachments;
  final Object? context;
  final int updatedAtMs;

  bool get isEmpty => text.trim().isEmpty && attachments.isEmpty;

  ComposerDraft copyWith({
    int? revision,
    String? text,
    ModelConfigInfo? modelSelection,
    bool clearModelSelection = false,
    String? runtimeMode,
    String? interactionMode,
    List<DraftAttachmentHandle>? attachments,
    Object? context,
    bool clearContext = false,
    int? updatedAtMs,
  }) => ComposerDraft(
    draftKey: draftKey,
    revision: revision ?? this.revision,
    text: text ?? this.text,
    modelSelection: clearModelSelection
        ? null
        : (modelSelection ?? this.modelSelection),
    runtimeMode: runtimeMode ?? this.runtimeMode,
    interactionMode: interactionMode ?? this.interactionMode,
    attachments: attachments ?? this.attachments,
    context: clearContext ? null : (context ?? this.context),
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );

  Json toPayloadJson() => {
    'text': text,
    if (modelSelection != null) 'modelSelection': modelSelection!.toJson(),
    'runtimeMode': runtimeMode,
    'interactionMode': interactionMode,
    'attachmentHandles': [for (final a in attachments) a.toPersistJson()],
    if (context != null) 'context': context,
  };

  factory ComposerDraft.fromPayloadJson({
    required String draftKey,
    required int revision,
    required int updatedAtMs,
    required Json json,
  }) => ComposerDraft(
    draftKey: draftKey,
    revision: revision,
    text: json['text']?.toString() ?? '',
    modelSelection: json['modelSelection'] is Json
        ? ModelConfigInfo.fromJson(json['modelSelection'])
        : null,
    runtimeMode: json['runtimeMode']?.toString() ?? 'approval-required',
    interactionMode: json['interactionMode']?.toString() ?? 'default',
    attachments: [
      for (final item in json['attachmentHandles'] as List? ?? const [])
        if (item is Json) DraftAttachmentHandle.fromPersistJson(item),
    ],
    context: json['context'],
    updatedAtMs: updatedAtMs,
  );
}

enum PendingSendPhase {
  prepared('prepared'),
  inFlight('in_flight'),
  uncertain('uncertain'),
  rejected('rejected');

  const PendingSendPhase(this.wire);
  final String wire;

  static PendingSendPhase fromWire(String raw) => switch (raw) {
    'prepared' => PendingSendPhase.prepared,
    'in_flight' => PendingSendPhase.inFlight,
    'rejected' => PendingSendPhase.rejected,
    _ => PendingSendPhase.uncertain,
  };
}

@immutable
class PendingSendRecord {
  const PendingSendRecord({
    required this.connectionId,
    required this.environmentId,
    required this.threadId,
    required this.messageId,
    required this.draftKey,
    required this.draftRevision,
    required this.phase,
    required this.text,
    this.attachments = const [],
    this.dispatchKind = 'start_immediately',
    this.errorHint,
    required this.updatedAtMs,
  });

  final String connectionId;
  final String environmentId;
  final String threadId;
  final String messageId;
  final String draftKey;
  final int draftRevision;
  final PendingSendPhase phase;
  final String text;
  final List<AttachmentRef> attachments;
  final String dispatchKind;
  final String? errorHint;
  final int updatedAtMs;

  PendingSendRecord copyWith({
    PendingSendPhase? phase,
    String? errorHint,
    bool clearErrorHint = false,
    int? updatedAtMs,
  }) => PendingSendRecord(
    connectionId: connectionId,
    environmentId: environmentId,
    threadId: threadId,
    messageId: messageId,
    draftKey: draftKey,
    draftRevision: draftRevision,
    phase: phase ?? this.phase,
    text: text,
    attachments: attachments,
    dispatchKind: dispatchKind,
    errorHint: clearErrorHint ? null : (errorHint ?? this.errorHint),
    updatedAtMs: updatedAtMs ?? this.updatedAtMs,
  );

  Json toPayloadJson() => {
    'text': text,
    'attachments': [for (final a in attachments) a.toJson()],
    'dispatchKind': dispatchKind,
    if (errorHint != null) 'errorHint': errorHint,
  };

  factory PendingSendRecord.fromPayloadJson({
    required String connectionId,
    required String environmentId,
    required String threadId,
    required String messageId,
    required String draftKey,
    required int draftRevision,
    required PendingSendPhase phase,
    required int updatedAtMs,
    required Json json,
  }) => PendingSendRecord(
    connectionId: connectionId,
    environmentId: environmentId,
    threadId: threadId,
    messageId: messageId,
    draftKey: draftKey,
    draftRevision: draftRevision,
    phase: phase,
    text: json['text']?.toString() ?? '',
    attachments: [
      for (final a in json['attachments'] as List? ?? const [])
        if (a is Json) AttachmentRef.fromJson(a),
    ],
    dispatchKind: json['dispatchKind']?.toString() ?? 'start_immediately',
    errorHint: json['errorHint'] as String?,
    updatedAtMs: updatedAtMs,
  );
}

abstract interface class LocalStore {
  bool get isDegradedMemoryOnly;

  Future<void> upsertConnection({
    required String connectionId,
    required String origin,
    required String credentialRef,
    required int expiresAtMs,
    String? lastEnvironmentId,
  });

  Future<String?> getLastEnvironmentId(String connectionId);

  Future<void> syncAuthorizedEnvironments({
    required String connectionId,
    required List<String> environmentIds,
    required String activeEnvironmentId,
  });

  Future<void> deleteConnection(String connectionId);

  Future<ComposerDraft?> loadDraft({
    required String connectionId,
    required String environmentId,
    required String draftKey,
    required Uint8List cipherKey,
  });

  Future<List<ComposerDraft>> loadAllDrafts({
    required String connectionId,
    required String environmentId,
    required Uint8List cipherKey,
  });

  Future<void> saveDraft({
    required String connectionId,
    required String environmentId,
    required ComposerDraft draft,
    required Uint8List cipherKey,
  });

  Future<void> deleteDraft({
    required String connectionId,
    required String environmentId,
    required String draftKey,
  });

  Future<void> deleteAllDrafts({String? connectionId});

  Future<void> savePendingSend({
    required PendingSendRecord record,
    required Uint8List cipherKey,
  });

  Future<List<PendingSendRecord>> loadPendingSends({
    required String connectionId,
    required String environmentId,
    required Uint8List cipherKey,
    bool markInFlightUncertainOnRecovery = false,
  });

  Future<void> deletePendingSend({
    required String connectionId,
    required String environmentId,
    required String threadId,
    required String messageId,
  });

  Future<void> markInFlightAsUncertain({
    required String connectionId,
    required String environmentId,
    required Uint8List cipherKey,
  });

  Future<void> close();
}

/// Real SQLite implementation matching `docs/ice-code-mobile-design.md` §6.2.
class SqliteLocalStore implements LocalStore {
  SqliteLocalStore._(this._db);

  static const int schemaVersion = 1;
  static const List<String> ddlStatements = [
    '''
CREATE TABLE IF NOT EXISTS connections (
  connection_id TEXT PRIMARY KEY NOT NULL,
  origin TEXT NOT NULL,
  credential_ref TEXT NOT NULL UNIQUE,
  expires_at_ms INTEGER NOT NULL,
  last_environment_id TEXT
)
''',
    '''
CREATE TABLE IF NOT EXISTS environments (
  connection_id TEXT NOT NULL REFERENCES connections(connection_id) ON DELETE CASCADE,
  environment_id TEXT NOT NULL,
  PRIMARY KEY (connection_id, environment_id)
)
''',
    '''
CREATE TABLE IF NOT EXISTS drafts (
  connection_id TEXT NOT NULL,
  environment_id TEXT NOT NULL,
  draft_key TEXT NOT NULL,
  revision INTEGER NOT NULL CHECK (revision >= 0),
  payload_ciphertext BLOB NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  PRIMARY KEY (connection_id, environment_id, draft_key),
  FOREIGN KEY (connection_id, environment_id)
    REFERENCES environments(connection_id, environment_id) ON DELETE CASCADE
)
''',
    '''
CREATE TABLE IF NOT EXISTS pending_sends (
  connection_id TEXT NOT NULL,
  environment_id TEXT NOT NULL,
  thread_id TEXT NOT NULL,
  message_id TEXT NOT NULL,
  draft_key TEXT NOT NULL,
  draft_revision INTEGER NOT NULL,
  phase TEXT NOT NULL CHECK (phase IN ('prepared','in_flight','uncertain','rejected')),
  payload_ciphertext BLOB NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  PRIMARY KEY (connection_id, environment_id, thread_id, message_id),
  FOREIGN KEY (connection_id, environment_id)
    REFERENCES environments(connection_id, environment_id) ON DELETE CASCADE
)
''',
  ];

  final Database _db;
  final _cipher = PayloadCipher();

  @override
  bool get isDegradedMemoryOnly => false;

  static Future<LocalStore> openOrFallback({
    String? dbName,
    bool forceSqlite = false,
  }) async {
    if (!forceSqlite && !isNativeMobileRuntime) {
      return MemoryCipherLocalStore(degraded: false);
    }
    try {
      final dir = await getDatabasesPath();
      final fullPath = p.join(dir, dbName ?? 'ice_code_mobile.db');
      final db = await openDatabase(
        fullPath,
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await db.transaction((txn) async {
            for (final sql in ddlStatements) {
              await txn.execute(sql);
            }
          });
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          // Stepwise transactional migration; throws & rolls back on error
          // instead of dropping user data.
          await db.transaction((txn) async {
            if (oldVersion < 1) {
              for (final sql in ddlStatements) {
                await txn.execute(sql);
              }
            }
          });
        },
      );
      return SqliteLocalStore._(db);
    } catch (_) {
      return MemoryCipherLocalStore(degraded: true);
    }
  }

  @override
  Future<void> upsertConnection({
    required String connectionId,
    required String origin,
    required String credentialRef,
    required int expiresAtMs,
    String? lastEnvironmentId,
  }) async {
    await _db.transaction((txn) async {
      final existing = await txn.query(
        'connections',
        columns: ['last_environment_id'],
        where: 'connection_id = ?',
        whereArgs: [connectionId],
      );
      final preservedEnv =
          lastEnvironmentId ??
          (existing.isNotEmpty
              ? existing.first['last_environment_id'] as String?
              : null);
      await txn.insert('connections', {
        'connection_id': connectionId,
        'origin': origin,
        'credential_ref': credentialRef,
        'expires_at_ms': expiresAtMs,
        'last_environment_id': preservedEnv,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  @override
  Future<String?> getLastEnvironmentId(String connectionId) async {
    final rows = await _db.query(
      'connections',
      columns: ['last_environment_id'],
      where: 'connection_id = ?',
      whereArgs: [connectionId],
    );
    if (rows.isEmpty) return null;
    return rows.first['last_environment_id'] as String?;
  }

  @override
  Future<void> syncAuthorizedEnvironments({
    required String connectionId,
    required List<String> environmentIds,
    required String activeEnvironmentId,
  }) async {
    await _db.transaction((txn) async {
      for (final envId in environmentIds) {
        await txn.insert('environments', {
          'connection_id': connectionId,
          'environment_id': envId,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      if (environmentIds.isNotEmpty) {
        final placeholders = List.filled(environmentIds.length, '?').join(',');
        await txn.delete(
          'environments',
          where:
              'connection_id = ? AND environment_id NOT IN ($placeholders)',
          whereArgs: [connectionId, ...environmentIds],
        );
      }
      await txn.update(
        'connections',
        {'last_environment_id': activeEnvironmentId},
        where: 'connection_id = ?',
        whereArgs: [connectionId],
      );
    });
  }

  @override
  Future<void> deleteConnection(String connectionId) async {
    await _db.delete(
      'connections',
      where: 'connection_id = ?',
      whereArgs: [connectionId],
    );
  }

  Future<void> _ensureEnvironmentRow(
    Transaction txn,
    String connectionId,
    String environmentId,
  ) async {
    await txn.insert('environments', {
      'connection_id': connectionId,
      'environment_id': environmentId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  @override
  Future<ComposerDraft?> loadDraft({
    required String connectionId,
    required String environmentId,
    required String draftKey,
    required Uint8List cipherKey,
  }) async {
    final rows = await _db.query(
      'drafts',
      where: 'connection_id = ? AND environment_id = ? AND draft_key = ?',
      whereArgs: [connectionId, environmentId, draftKey],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final revision = (row['revision'] as num).toInt();
    final updatedAtMs = (row['updated_at_ms'] as num).toInt();
    final blob = row['payload_ciphertext'] as Uint8List;
    final aad = PayloadCipher.buildAad(
      connectionId: connectionId,
      environmentId: environmentId,
      scope: 'drafts',
      recordKey: draftKey,
      revision: revision,
    );
    final json = await _cipher.decryptJson(
      keyBytes: cipherKey,
      aad: aad,
      envelope: blob,
    );
    return ComposerDraft.fromPayloadJson(
      draftKey: draftKey,
      revision: revision,
      updatedAtMs: updatedAtMs,
      json: json,
    );
  }

  @override
  Future<List<ComposerDraft>> loadAllDrafts({
    required String connectionId,
    required String environmentId,
    required Uint8List cipherKey,
  }) async {
    final rows = await _db.query(
      'drafts',
      where: 'connection_id = ? AND environment_id = ?',
      whereArgs: [connectionId, environmentId],
    );
    final out = <ComposerDraft>[];
    for (final row in rows) {
      final draftKey = row['draft_key'] as String;
      final revision = (row['revision'] as num).toInt();
      final updatedAtMs = (row['updated_at_ms'] as num).toInt();
      final blob = row['payload_ciphertext'] as Uint8List;
      final aad = PayloadCipher.buildAad(
        connectionId: connectionId,
        environmentId: environmentId,
        scope: 'drafts',
        recordKey: draftKey,
        revision: revision,
      );
      try {
        final json = await _cipher.decryptJson(
          keyBytes: cipherKey,
          aad: aad,
          envelope: blob,
        );
        out.add(
          ComposerDraft.fromPayloadJson(
            draftKey: draftKey,
            revision: revision,
            updatedAtMs: updatedAtMs,
            json: json,
          ),
        );
      } catch (_) {}
    }
    return out;
  }

  @override
  Future<void> saveDraft({
    required String connectionId,
    required String environmentId,
    required ComposerDraft draft,
    required Uint8List cipherKey,
  }) async {
    final aad = PayloadCipher.buildAad(
      connectionId: connectionId,
      environmentId: environmentId,
      scope: 'drafts',
      recordKey: draft.draftKey,
      revision: draft.revision,
    );
    final cipherText = await _cipher.encryptJson(
      keyBytes: cipherKey,
      aad: aad,
      payload: draft.toPayloadJson(),
    );
    final nowMs = draft.updatedAtMs > 0
        ? draft.updatedAtMs
        : DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await _ensureEnvironmentRow(txn, connectionId, environmentId);
      await txn.insert('drafts', {
        'connection_id': connectionId,
        'environment_id': environmentId,
        'draft_key': draft.draftKey,
        'revision': draft.revision,
        'payload_ciphertext': cipherText,
        'updated_at_ms': nowMs,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  @override
  Future<void> deleteDraft({
    required String connectionId,
    required String environmentId,
    required String draftKey,
  }) async {
    await _db.delete(
      'drafts',
      where: 'connection_id = ? AND environment_id = ? AND draft_key = ?',
      whereArgs: [connectionId, environmentId, draftKey],
    );
  }

  @override
  Future<void> deleteAllDrafts({String? connectionId}) async {
    if (connectionId == null) {
      await _db.delete('drafts');
    } else {
      await _db.delete(
        'drafts',
        where: 'connection_id = ?',
        whereArgs: [connectionId],
      );
    }
  }

  @override
  Future<void> savePendingSend({
    required PendingSendRecord record,
    required Uint8List cipherKey,
  }) async {
    final aad = PayloadCipher.buildAad(
      connectionId: record.connectionId,
      environmentId: record.environmentId,
      scope: 'pending_sends',
      recordKey: '${record.threadId}/${record.messageId}',
      revision: record.draftRevision,
    );
    final cipherText = await _cipher.encryptJson(
      keyBytes: cipherKey,
      aad: aad,
      payload: record.toPayloadJson(),
    );
    await _db.transaction((txn) async {
      await _ensureEnvironmentRow(
        txn,
        record.connectionId,
        record.environmentId,
      );
      await txn.insert('pending_sends', {
        'connection_id': record.connectionId,
        'environment_id': record.environmentId,
        'thread_id': record.threadId,
        'message_id': record.messageId,
        'draft_key': record.draftKey,
        'draft_revision': record.draftRevision,
        'phase': record.phase.wire,
        'payload_ciphertext': cipherText,
        'updated_at_ms': record.updatedAtMs,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  @override
  Future<List<PendingSendRecord>> loadPendingSends({
    required String connectionId,
    required String environmentId,
    required Uint8List cipherKey,
    bool markInFlightUncertainOnRecovery = false,
  }) async {
    final rows = await _db.query(
      'pending_sends',
      where: 'connection_id = ? AND environment_id = ?',
      whereArgs: [connectionId, environmentId],
      orderBy: 'updated_at_ms ASC',
    );
    final out = <PendingSendRecord>[];
    for (final row in rows) {
      final threadId = row['thread_id'] as String;
      final messageId = row['message_id'] as String;
      final draftKey = row['draft_key'] as String;
      final draftRevision = (row['draft_revision'] as num).toInt();
      var phase = PendingSendPhase.fromWire(row['phase'] as String);
      final updatedAtMs = (row['updated_at_ms'] as num).toInt();
      final blob = row['payload_ciphertext'] as Uint8List;
      final aad = PayloadCipher.buildAad(
        connectionId: connectionId,
        environmentId: environmentId,
        scope: 'pending_sends',
        recordKey: '$threadId/$messageId',
        revision: draftRevision,
      );
      final json = await _cipher.decryptJson(
        keyBytes: cipherKey,
        aad: aad,
        envelope: blob,
      );
      if (markInFlightUncertainOnRecovery &&
          (phase == PendingSendPhase.prepared ||
              phase == PendingSendPhase.inFlight)) {
        phase = PendingSendPhase.uncertain;
        await _db.update(
          'pending_sends',
          {'phase': phase.wire},
          where:
              'connection_id = ? AND environment_id = ? AND thread_id = ? AND message_id = ?',
          whereArgs: [connectionId, environmentId, threadId, messageId],
        );
      }
      out.add(
        PendingSendRecord.fromPayloadJson(
          connectionId: connectionId,
          environmentId: environmentId,
          threadId: threadId,
          messageId: messageId,
          draftKey: draftKey,
          draftRevision: draftRevision,
          phase: phase,
          updatedAtMs: updatedAtMs,
          json: json,
        ),
      );
    }
    return out;
  }

  @override
  Future<void> deletePendingSend({
    required String connectionId,
    required String environmentId,
    required String threadId,
    required String messageId,
  }) async {
    await _db.delete(
      'pending_sends',
      where:
          'connection_id = ? AND environment_id = ? AND thread_id = ? AND message_id = ?',
      whereArgs: [connectionId, environmentId, threadId, messageId],
    );
  }

  @override
  Future<void> markInFlightAsUncertain({
    required String connectionId,
    required String environmentId,
    required Uint8List cipherKey,
  }) async {
    await _db.update(
      'pending_sends',
      {'phase': PendingSendPhase.uncertain.wire},
      where:
          "connection_id = ? AND environment_id = ? AND phase IN ('prepared', 'in_flight')",
      whereArgs: [connectionId, environmentId],
    );
  }

  @override
  Future<void> close() => _db.close();
}

/// Encrypted in-memory store with identical AEAD ciphertext & foreign-key
/// cascade semantics. Used in headless VM tests or when device SQLite/Keystore
/// is unavailable (degraded mode — never writes plaintext to disk).
class MemoryCipherLocalStore implements LocalStore {
  MemoryCipherLocalStore({this.degraded = false});

  final bool degraded;
  final _cipher = PayloadCipher();

  final _connections = <String, ({String origin, String ref, int expiresAtMs, String? lastEnv})>{};
  final _environments = <String, Set<String>>{};
  final _draftBlobs =
      <(String, String, String), ({int revision, Uint8List blob, int updatedAtMs})>{};
  final _pendingBlobs =
      <(String, String, String, String), ({String draftKey, int draftRevision, String phase, Uint8List blob, int updatedAtMs})>{};

  @override
  bool get isDegradedMemoryOnly => degraded;

  /// Expose raw ciphertext for unit tests verifying zero-plaintext storage.
  Uint8List? debugRawDraftCiphertext(
    String connectionId,
    String environmentId,
    String draftKey,
  ) => _draftBlobs[(connectionId, environmentId, draftKey)]?.blob;

  @override
  Future<void> upsertConnection({
    required String connectionId,
    required String origin,
    required String credentialRef,
    required int expiresAtMs,
    String? lastEnvironmentId,
  }) async {
    final prev = _connections[connectionId];
    _connections[connectionId] = (
      origin: origin,
      ref: credentialRef,
      expiresAtMs: expiresAtMs,
      lastEnv: lastEnvironmentId ?? prev?.lastEnv,
    );
    _environments.putIfAbsent(connectionId, () => <String>{});
  }

  @override
  Future<String?> getLastEnvironmentId(String connectionId) async =>
      _connections[connectionId]?.lastEnv;

  @override
  Future<void> syncAuthorizedEnvironments({
    required String connectionId,
    required List<String> environmentIds,
    required String activeEnvironmentId,
  }) async {
    final allowed = environmentIds.toSet();
    _environments[connectionId] = allowed;
    _draftBlobs.removeWhere(
      (k, _) => k.$1 == connectionId && !allowed.contains(k.$2),
    );
    _pendingBlobs.removeWhere(
      (k, _) => k.$1 == connectionId && !allowed.contains(k.$2),
    );
    final prev = _connections[connectionId];
    if (prev != null) {
      _connections[connectionId] = (
        origin: prev.origin,
        ref: prev.ref,
        expiresAtMs: prev.expiresAtMs,
        lastEnv: activeEnvironmentId,
      );
    }
  }

  @override
  Future<void> deleteConnection(String connectionId) async {
    _connections.remove(connectionId);
    _environments.remove(connectionId);
    _draftBlobs.removeWhere((k, _) => k.$1 == connectionId);
    _pendingBlobs.removeWhere((k, _) => k.$1 == connectionId);
  }

  @override
  Future<ComposerDraft?> loadDraft({
    required String connectionId,
    required String environmentId,
    required String draftKey,
    required Uint8List cipherKey,
  }) async {
    final row = _draftBlobs[(connectionId, environmentId, draftKey)];
    if (row == null) return null;
    final aad = PayloadCipher.buildAad(
      connectionId: connectionId,
      environmentId: environmentId,
      scope: 'drafts',
      recordKey: draftKey,
      revision: row.revision,
    );
    final json = await _cipher.decryptJson(
      keyBytes: cipherKey,
      aad: aad,
      envelope: row.blob,
    );
    return ComposerDraft.fromPayloadJson(
      draftKey: draftKey,
      revision: row.revision,
      updatedAtMs: row.updatedAtMs,
      json: json,
    );
  }

  @override
  Future<List<ComposerDraft>> loadAllDrafts({
    required String connectionId,
    required String environmentId,
    required Uint8List cipherKey,
  }) async {
    final out = <ComposerDraft>[];
    for (final entry in _draftBlobs.entries) {
      if (entry.key.$1 != connectionId || entry.key.$2 != environmentId) {
        continue;
      }
      final loaded = await loadDraft(
        connectionId: connectionId,
        environmentId: environmentId,
        draftKey: entry.key.$3,
        cipherKey: cipherKey,
      );
      if (loaded != null) out.add(loaded);
    }
    return out;
  }

  @override
  Future<void> saveDraft({
    required String connectionId,
    required String environmentId,
    required ComposerDraft draft,
    required Uint8List cipherKey,
  }) async {
    (_environments[connectionId] ??= <String>{}).add(environmentId);
    final aad = PayloadCipher.buildAad(
      connectionId: connectionId,
      environmentId: environmentId,
      scope: 'drafts',
      recordKey: draft.draftKey,
      revision: draft.revision,
    );
    final blob = await _cipher.encryptJson(
      keyBytes: cipherKey,
      aad: aad,
      payload: draft.toPayloadJson(),
    );
    _draftBlobs[(connectionId, environmentId, draft.draftKey)] = (
      revision: draft.revision,
      blob: blob,
      updatedAtMs: draft.updatedAtMs > 0
          ? draft.updatedAtMs
          : DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<void> deleteDraft({
    required String connectionId,
    required String environmentId,
    required String draftKey,
  }) async {
    _draftBlobs.remove((connectionId, environmentId, draftKey));
  }

  @override
  Future<void> deleteAllDrafts({String? connectionId}) async {
    if (connectionId == null) {
      _draftBlobs.clear();
    } else {
      _draftBlobs.removeWhere((k, _) => k.$1 == connectionId);
    }
  }

  @override
  Future<void> savePendingSend({
    required PendingSendRecord record,
    required Uint8List cipherKey,
  }) async {
    (_environments[record.connectionId] ??= <String>{}).add(
      record.environmentId,
    );
    final aad = PayloadCipher.buildAad(
      connectionId: record.connectionId,
      environmentId: record.environmentId,
      scope: 'pending_sends',
      recordKey: '${record.threadId}/${record.messageId}',
      revision: record.draftRevision,
    );
    final blob = await _cipher.encryptJson(
      keyBytes: cipherKey,
      aad: aad,
      payload: record.toPayloadJson(),
    );
    _pendingBlobs[(
      record.connectionId,
      record.environmentId,
      record.threadId,
      record.messageId,
    )] = (
      draftKey: record.draftKey,
      draftRevision: record.draftRevision,
      phase: record.phase.wire,
      blob: blob,
      updatedAtMs: record.updatedAtMs,
    );
  }

  @override
  Future<List<PendingSendRecord>> loadPendingSends({
    required String connectionId,
    required String environmentId,
    required Uint8List cipherKey,
    bool markInFlightUncertainOnRecovery = false,
  }) async {
    final out = <PendingSendRecord>[];
    final keys = _pendingBlobs.keys
        .where((k) => k.$1 == connectionId && k.$2 == environmentId)
        .toList();
    for (final key in keys) {
      final row = _pendingBlobs[key]!;
      var phase = PendingSendPhase.fromWire(row.phase);
      if (markInFlightUncertainOnRecovery &&
          (phase == PendingSendPhase.prepared ||
              phase == PendingSendPhase.inFlight)) {
        phase = PendingSendPhase.uncertain;
        _pendingBlobs[key] = (
          draftKey: row.draftKey,
          draftRevision: row.draftRevision,
          phase: phase.wire,
          blob: row.blob,
          updatedAtMs: row.updatedAtMs,
        );
      }
      final aad = PayloadCipher.buildAad(
        connectionId: connectionId,
        environmentId: environmentId,
        scope: 'pending_sends',
        recordKey: '${key.$3}/${key.$4}',
        revision: row.draftRevision,
      );
      final json = await _cipher.decryptJson(
        keyBytes: cipherKey,
        aad: aad,
        envelope: row.blob,
      );
      out.add(
        PendingSendRecord.fromPayloadJson(
          connectionId: connectionId,
          environmentId: environmentId,
          threadId: key.$3,
          messageId: key.$4,
          draftKey: row.draftKey,
          draftRevision: row.draftRevision,
          phase: phase,
          updatedAtMs: row.updatedAtMs,
          json: json,
        ),
      );
    }
    out.sort((a, b) => a.updatedAtMs.compareTo(b.updatedAtMs));
    return out;
  }

  @override
  Future<void> deletePendingSend({
    required String connectionId,
    required String environmentId,
    required String threadId,
    required String messageId,
  }) async {
    _pendingBlobs.remove((connectionId, environmentId, threadId, messageId));
  }

  @override
  Future<void> markInFlightAsUncertain({
    required String connectionId,
    required String environmentId,
    required Uint8List cipherKey,
  }) async {
    final keys = _pendingBlobs.keys
        .where((k) => k.$1 == connectionId && k.$2 == environmentId)
        .toList();
    for (final key in keys) {
      final row = _pendingBlobs[key]!;
      if (row.phase == 'prepared' || row.phase == 'in_flight') {
        _pendingBlobs[key] = (
          draftKey: row.draftKey,
          draftRevision: row.draftRevision,
          phase: PendingSendPhase.uncertain.wire,
          blob: row.blob,
          updatedAtMs: row.updatedAtMs,
        );
      }
    }
  }

  @override
  Future<void> close() async {}
}
