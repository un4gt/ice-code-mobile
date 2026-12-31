import 'dart:convert';
import 'isolate_runner_io.dart'
    if (dart.library.js_interop) 'isolate_runner_web.dart';
import 'models.dart';
import 'session.dart';

export 'models.dart';

class Project {
  const Project({
    required this.id,
    required this.title,
    required this.pinned,
    this.workspaceRoot = '',
    this.defaultModelSelection,
  });

  final String id;
  final String title;
  final bool pinned;
  final String workspaceRoot;
  final ModelConfigInfo? defaultModelSelection;

  @override
  bool operator ==(Object other) =>
      other is Project &&
      other.id == id &&
      other.title == title &&
      other.pinned == pinned &&
      other.workspaceRoot == workspaceRoot &&
      other.defaultModelSelection == defaultModelSelection;

  @override
  int get hashCode =>
      Object.hash(id, title, pinned, workspaceRoot, defaultModelSelection);
}

class ThreadSummary {
  const ThreadSummary({
    required this.id,
    required this.projectId,
    required this.title,
    required this.preview,
    required this.status,
    required this.hint,
    required this.pinned,
    required this.nested,
    required this.parentId,
    required this.settled,
    required this.running,
    required this.lastActivity,
    required this.snoozedUntil,
    this.providerInstanceId = 'codex',
    this.modelSelection = const ModelConfigInfo(instanceId: 'codex', model: ''),
    this.runtimeMode = 'approval-required',
    this.interactionMode = 'default',
    this.branch,
    this.worktreePath,
    this.activeRunId,
    this.latestRunId,
    this.stopRequested = false,
    this.lastError,
    this.lastErrorClass,
    this.providerFailure,
    this.pendingRequestId,
    this.pendingKind,
    this.pendingBlocking = true,
    this.pendingUserOnly = false,
    this.lastVisitedAt,
    this.latestRunRequestedAt,
    this.latestRunStartedAt,
    this.latestRunCompletedAt,
    this.wokeAt,
    this.pinOrderKey,
    this.activeOrderKey,
    this.activeOrderAt,
    this.unsettledAt,
    this.settledAt,
    this.lastUserSendAt,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String projectId;
  final String title;
  final String preview;
  final String status;
  final String? hint;
  final bool pinned;
  final bool nested;
  final String? parentId;
  final bool settled;
  final bool running;
  final DateTime? lastActivity;
  final DateTime? snoozedUntil;

  final String providerInstanceId;
  final ModelConfigInfo modelSelection;
  final String runtimeMode;
  final String interactionMode;
  final String? branch;
  final String? worktreePath;
  final String? activeRunId;
  final String? latestRunId;
  final bool stopRequested;
  final String? lastError;
  final String? lastErrorClass;
  final ProviderFailureInfo? providerFailure;
  final String? pendingRequestId;
  final String? pendingKind;
  final bool pendingBlocking;
  final bool pendingUserOnly;
  final DateTime? lastVisitedAt;
  final DateTime? latestRunRequestedAt;
  final DateTime? latestRunStartedAt;
  final DateTime? latestRunCompletedAt;
  final DateTime? wokeAt;

  /// Best-effort timestamp for when the currently active run began.
  DateTime? get workingStartCandidate =>
      latestRunStartedAt ?? latestRunRequestedAt ?? lastActivity;
  final String? pinOrderKey;
  final String? activeOrderKey;
  final DateTime? activeOrderAt;
  final DateTime? unsettledAt;
  final DateTime? settledAt;
  final DateTime? lastUserSendAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get hasUnseenCompletion {
    if (latestRunCompletedAt == null ||
        status == 'cancelled' ||
        status == 'interrupted' ||
        running) {
      return false;
    }
    if (lastVisitedAt == null) return false;
    return latestRunCompletedAt!.isAfter(lastVisitedAt!);
  }

  bool isSnoozedAt(DateTime now) =>
      snoozedUntil != null && snoozedUntil!.isAfter(now);

  bool hasUnseenWakeAt(DateTime now) {
    if (settled || snoozedUntil == null || snoozedUntil!.isAfter(now)) {
      return false;
    }
    if (lastVisitedAt == null) return false;
    return snoozedUntil!.isAfter(lastVisitedAt!);
  }

  @override
  bool operator ==(Object other) =>
      other is ThreadSummary &&
      other.id == id &&
      other.projectId == projectId &&
      other.title == title &&
      other.preview == preview &&
      other.status == status &&
      other.hint == hint &&
      other.pinned == pinned &&
      other.nested == nested &&
      other.parentId == parentId &&
      other.settled == settled &&
      other.running == running &&
      other.lastActivity == lastActivity &&
      other.snoozedUntil == snoozedUntil &&
      other.modelSelection == modelSelection &&
      other.runtimeMode == runtimeMode &&
      other.activeRunId == activeRunId &&
      other.stopRequested == stopRequested &&
      other.lastError == lastError &&
      other.lastErrorClass == lastErrorClass &&
      other.pendingRequestId == pendingRequestId &&
      other.pendingBlocking == pendingBlocking &&
      other.pendingUserOnly == pendingUserOnly &&
      other.latestRunRequestedAt == latestRunRequestedAt &&
      other.latestRunStartedAt == latestRunStartedAt &&
      other.latestRunCompletedAt == latestRunCompletedAt &&
      other.lastUserSendAt == lastUserSendAt &&
      other.pinOrderKey == pinOrderKey &&
      other.activeOrderKey == activeOrderKey &&
      other.activeOrderAt == activeOrderAt &&
      other.unsettledAt == unsettledAt &&
      other.settledAt == settledAt &&
      other.createdAt == createdAt &&
      other.lastVisitedAt == lastVisitedAt;

  @override
  int get hashCode => Object.hash(
    id,
    projectId,
    title,
    preview,
    status,
    hint,
    pinned,
    settled,
    running,
    lastActivity,
    snoozedUntil,
    pendingRequestId,
    lastVisitedAt,
  );
}

DateTime? _lastActivity(Json thread) {
  DateTime? latest;
  for (final field in const [
    'latestRunRequestedAt',
    'latestRunStartedAt',
    'latestRunCompletedAt',
  ]) {
    final time = parseInstant(thread[field]);
    if (time != null && (latest == null || time.isAfter(latest))) latest = time;
  }
  latest ??=
      parseInstant(thread['updatedAt']) ?? parseInstant(thread['createdAt']);
  final activated = parseInstant(thread['unsettledAt']);
  if (activated != null && (latest == null || activated.isAfter(latest))) {
    return activated;
  }
  return latest;
}

typedef RowId = ({String source, String item});

// Inputs and results can be structured JSON. Keep strings verbatim, including
// whitespace in command output, and never cast a tool payload to String.
String? itemFieldText(Object? field) {
  if (field == null || field is String) return field as String?;
  return jsonEncode(field);
}

class TimelineRow {
  const TimelineRow({
    required this.key,
    required this.type,
    required this.text,
    required this.status,
    required this.pending,
    this.rawBodyText,
    this.iceTruncated = false,
    this.runId,
    this.messageId,
    this.isFinalAnswer = false,
    this.streaming = false,
    this.inputIntent = '',
    this.createdBy = 'user',
    this.attachments = const [],
    this.context,
    this.title,
    this.commandInput,
    this.output,
    this.fileName,
    this.detail,
    this.readPaths = const [],
    this.toolName,
    this.integrationName,
    this.patterns = const [],
    this.requestId,
    this.requestKind,
    this.prompt,
    this.reason,
    this.approvalOptions = const [],
    this.questions = const [],
    this.responseMode,
    this.respondable = false,
    this.secretLabel,
    this.linkUrl,
    this.linkHint,
    this.subagent,
    this.updatedAt,
    this.startedAt,
    this.exitCode,
    this.operation,
    this.additions,
    this.deletions,
    this.results = const [],
    this.workingDirectory,
    this.itemThreadId,
    this.userOnly = false,
    this.decision,
    this.answers,
    this.answerQuestions,
    this.answerAttachments,
    this.outputIndicatesFailure = false,
  });

  final RowId key;
  final String type;
  final String text;
  final String? rawBodyText;
  final bool iceTruncated;
  final String status;
  final bool pending;

  final String? runId;
  final String? messageId;
  final bool isFinalAnswer;
  final bool streaming;
  final String inputIntent;
  final String createdBy;
  final List<AttachmentRef> attachments;
  final Object? context;

  final String? title;
  final String? commandInput;
  final String? output;
  final String? fileName;
  final String? detail;
  final List<String> readPaths;
  final String? toolName;
  final String? integrationName;
  final List<String> patterns;

  final String? requestId;
  final String? requestKind;
  final String? prompt;
  final String? reason;
  final List<ApprovalOption> approvalOptions;
  final List<UserInputQuestion> questions;
  final String? responseMode;
  final bool respondable;

  final String? secretLabel;
  final String? linkUrl;
  final String? linkHint;
  final SubagentInfo? subagent;
  final String? updatedAt;
  final DateTime? startedAt;
  final int? exitCode;
  final String? operation;
  final int? additions;
  final int? deletions;
  final List<Json> results;
  final String? workingDirectory;
  final String? itemThreadId;
  final bool userOnly;
  final String? decision;
  final Json? answers;
  final Json? answerQuestions;
  final Json? answerAttachments;
  final bool outputIndicatesFailure;

  bool get failed =>
      status == 'failed' ||
      type == 'error' ||
      outputIndicatesFailure ||
      (exitCode ?? 0) != 0;

  bool get desktopOnly => const {
    'secret_request',
    'link_request',
    'handoff_request',
    'feedback_request',
  }.contains(type);

  bool get hasApprovalContext =>
      !iceTruncated && prompt?.trim().isNotEmpty == true;

  bool allowsDecision(String decision) {
    if (!respondable || !pending) return false;
    if (type == 'user_input_request') {
      return responseMode == 'message' && decision == 'decline';
    }
    return type == 'approval_request' &&
        (decision == 'decline' ||
            (decision == 'accept' && hasApprovalContext)) &&
        approvalOptions.any((option) => option.decision == decision);
  }

  bool canAnswer(RuntimeRequestInfo req, String threadId) {
    if (req.id != requestId ||
        !req.isRespondable ||
        userOnly ||
        key.source != threadId ||
        (itemThreadId != null && itemThreadId != threadId) ||
        (req.threadId != null && req.threadId != threadId) ||
        (req.runId != null && req.runId != runId) ||
        const {
          'completed',
          'cancelled',
          'failed',
          'interrupted',
          'resolved',
          'declined',
        }.contains(status)) {
      return false;
    }
    if (type == 'user_input_request') {
      return req.kind == 'user_input' &&
          !iceTruncated &&
          questions.isNotEmpty &&
          questions.map((q) => q.id).toSet().length == questions.length;
    }
    return type == 'approval_request' &&
        const {
          'command',
          'file-change',
          'mcp-elicitation',
        }.contains(req.kind) &&
        (requestKind == null || requestKind == req.kind);
  }

  bool get isActivity => const {
    'reasoning',
    'command_execution',
    'file_change',
    'web_search',
    'file_search',
    'dynamic_tool',
  }.contains(type);

  String? get expandableDetail {
    final body = output?.trim().isNotEmpty == true ? output : detail;
    if (type == 'reasoning') {
      return text.trim().isNotEmpty ? text : null;
    }
    if (body != null && body.trim().isNotEmpty) return body;
    return null;
  }

  TimelineRow copyWith({
    String? text,
    String? rawBodyText,
    String? status,
    bool? pending,
    bool? streaming,
    List<AttachmentRef>? attachments,
    Object? context,
    String? output,
    String? detail,
    bool? respondable,
    SubagentInfo? subagent,
    String? updatedAt,
    String? decision,
    Json? answers,
    String? workingDirectory,
    bool? userOnly,
    String? requestKind,
  }) => TimelineRow(
    key: key,
    type: type,
    text: text ?? this.text,
    rawBodyText: rawBodyText ?? this.rawBodyText,
    iceTruncated: iceTruncated,
    status: status ?? this.status,
    pending: pending ?? this.pending,
    runId: runId,
    messageId: messageId,
    isFinalAnswer: isFinalAnswer,
    streaming: streaming ?? this.streaming,
    inputIntent: inputIntent,
    createdBy: createdBy,
    attachments: attachments ?? this.attachments,
    context: context ?? this.context,
    title: title,
    commandInput: commandInput,
    output: output ?? this.output,
    fileName: fileName,
    detail: detail ?? this.detail,
    readPaths: readPaths,
    toolName: toolName,
    integrationName: integrationName,
    patterns: patterns,
    requestId: requestId,
    requestKind: requestKind ?? this.requestKind,
    prompt: prompt,
    reason: reason,
    approvalOptions: approvalOptions,
    questions: questions,
    responseMode: responseMode,
    respondable: respondable ?? this.respondable,
    secretLabel: secretLabel,
    linkUrl: linkUrl,
    linkHint: linkHint,
    subagent: subagent ?? this.subagent,
    updatedAt: updatedAt ?? this.updatedAt,
    startedAt: startedAt,
    exitCode: exitCode,
    operation: operation,
    additions: additions,
    deletions: deletions,
    results: results,
    workingDirectory: workingDirectory ?? this.workingDirectory,
    itemThreadId: itemThreadId,
    userOnly: userOnly ?? this.userOnly,
    decision: decision ?? this.decision,
    answers: answers ?? this.answers,
    answerQuestions: answerQuestions,
    answerAttachments: answerAttachments,
    outputIndicatesFailure: outputIndicatesFailure,
  );

  @override
  bool operator ==(Object other) =>
      other is TimelineRow &&
      other.key == key &&
      other.type == type &&
      other.text == text &&
      other.runId == runId &&
      other.startedAt == startedAt &&
      other.updatedAt == updatedAt &&
      other.createdBy == createdBy &&
      other.inputIntent == inputIntent &&
      other.context == context &&
      other.commandInput == commandInput &&
      other.exitCode == exitCode &&
      other.operation == operation &&
      other.additions == additions &&
      other.deletions == deletions &&
      sameList(other.results, results) &&
      sameList(other.readPaths, readPaths) &&
      other.workingDirectory == workingDirectory &&
      other.requestId == requestId &&
      other.requestKind == requestKind &&
      other.responseMode == responseMode &&
      other.decision == decision &&
      other.answers == answers &&
      other.answerQuestions == answerQuestions &&
      other.answerAttachments == answerAttachments &&
      other.outputIndicatesFailure == outputIndicatesFailure &&
      other.userOnly == userOnly &&
      other.iceTruncated == iceTruncated &&
      other.status == status &&
      other.pending == pending &&
      other.isFinalAnswer == isFinalAnswer &&
      other.streaming == streaming &&
      other.output == output &&
      other.detail == detail &&
      other.prompt == prompt &&
      other.reason == reason &&
      other.respondable == respondable &&
      other.subagent == subagent &&
      sameList(other.attachments, attachments) &&
      sameList(other.approvalOptions, approvalOptions) &&
      sameList(other.questions, questions);

  @override
  int get hashCode => Object.hash(
    key,
    type,
    text,
    status,
    pending,
    iceTruncated,
    isFinalAnswer,
    streaming,
    output,
    detail,
    prompt,
    respondable,
    subagent,
  );
}

String preview(String text, [int limit = 100]) {
  if (text.length <= limit) return text;
  final last = text.codeUnitAt(limit - 1);
  final end = last >= 0xd800 && last <= 0xdbff ? limit - 1 : limit;
  return '${text.substring(0, end)}…';
}

class ArchivedThreadSummary {
  const ArchivedThreadSummary({
    required this.id,
    this.projectId = '',
    this.title = '',
    this.providerInstanceId = 'codex',
    this.model = '',
    this.archivedAt,
    this.updatedAt,
  });

  final String id;
  final String projectId;
  final String title;
  final String providerInstanceId;
  final String model;
  final DateTime? archivedAt;
  final DateTime? updatedAt;

  factory ArchivedThreadSummary.fromJson(Json raw) {
    final id = requiredId(raw['id']);
    final ms = raw['modelSelection'];
    final modelStr = ms is Json ? (ms['model']?.toString() ?? '') : '';
    return ArchivedThreadSummary(
      id: id,
      projectId: raw['projectId']?.toString() ?? '',
      title: preview(raw['title']?.toString() ?? '', 180),
      providerInstanceId: raw['providerInstanceId']?.toString() ?? 'codex',
      model: modelStr,
      archivedAt: parseInstant(raw['archivedAt']),
      updatedAt: parseInstant(raw['updatedAt']),
    );
  }
}

enum DeltaOutcome { applied, ignoredDuplicate, resyncRequired }

sealed class Update {
  const Update();
}

class Synchronized extends Update {}

class SnapshotRequired extends Update {
  const SnapshotRequired();
}

class Configuration extends Update {
  Configuration(
    this.environment, {
    List<ProviderCatalogInfo>? providers,
    ServerEnvironmentInfo? environmentInfo,
    this.settings = const {},
    this.cwd = '',
    this.workspaceEpoch,
    this.supportsShellDelta = false,
    this.supportsThreadDelta = false,
    this.supportsThreadTextDelta = false,
    this.threadSnapshotPagination = false,
  }) : providers = providers ?? const [],
       environmentInfo =
           environmentInfo ?? ServerEnvironmentInfo.fromJson(environment);

  factory Configuration.fromConfigJson(Json config) {
    final env = config['environment'] as Json;
    final rawProviders = config['providers'];
    final rawSettings = config['settings'];
    final caps = config['capabilities'];
    final envCaps = env['capabilities'];
    bool readCap(String key) =>
        (caps is Json && caps[key] == true) ||
        (envCaps is Json && envCaps[key] == true);
    final rawEpoch = (config['workspaceEpoch'] ?? env['workspaceEpoch'])
        ?.toString()
        .trim();
    return Configuration(
      env,
      environmentInfo: ServerEnvironmentInfo.fromJson(env),
      settings: rawSettings is Json ? rawSettings : const {},
      cwd: config['cwd']?.toString() ?? '',
      workspaceEpoch: rawEpoch != null && rawEpoch.isNotEmpty ? rawEpoch : null,
      supportsShellDelta: readCap('shellDeltaV1'),
      supportsThreadDelta: readCap('threadDeltaV1'),
      supportsThreadTextDelta: readCap('threadTextDeltaV1'),
      threadSnapshotPagination: config['threadSnapshotPagination'] == true,
      providers: [
        if (rawProviders is List)
          for (final item in rawProviders)
            if (item is Json) ProviderCatalogInfo.fromJson(item),
      ],
    );
  }

  final Json environment;
  final ServerEnvironmentInfo environmentInfo;
  final List<ProviderCatalogInfo> providers;
  final Json settings;
  final String cwd;
  final String? workspaceEpoch;
  final bool supportsShellDelta;
  final bool supportsThreadDelta;
  final bool supportsThreadTextDelta;
  final bool threadSnapshotPagination;

  Configuration withProviders(List<ProviderCatalogInfo> nextProviders) =>
      Configuration(
        environment,
        environmentInfo: environmentInfo,
        providers: nextProviders,
        settings: settings,
        cwd: cwd,
        workspaceEpoch: workspaceEpoch,
        supportsShellDelta: supportsShellDelta,
        supportsThreadDelta: supportsThreadDelta,
        supportsThreadTextDelta: supportsThreadTextDelta,
        threadSnapshotPagination: threadSnapshotPagination,
      );
}

class ProviderStatusesUpdate extends Update {
  ProviderStatusesUpdate(this.providers);
  final List<ProviderCatalogInfo> providers;

  factory ProviderStatusesUpdate.fromJson(Json payload) =>
      ProviderStatusesUpdate([
        for (final item in payload['providers'] as List? ?? const [])
          if (item is Json) ProviderCatalogInfo.fromJson(item),
      ]);
}

class ShellDelta extends Update {
  ShellDelta({
    required this.sequence,
    this.prevSequence,
    this.epoch,
    required this.changes,
  });

  factory ShellDelta.fromJson(Json event) {
    final seq = (event['sequence'] as num?)?.toInt();
    if (seq == null || seq < 0) {
      throw const IceError('增量目录缺少有效序号');
    }
    final rawEpoch = event['epoch']?.toString().trim();
    return ShellDelta(
      sequence: seq,
      prevSequence: (event['prevSequence'] as num?)?.toInt(),
      epoch: rawEpoch != null && rawEpoch.isNotEmpty ? rawEpoch : null,
      changes: [
        for (final item in event['changes'] as List? ?? const [])
          if (item is Json) item,
      ],
    );
  }

  factory ShellDelta.fromSingleEvent(Json event) {
    final seq = (event['sequence'] as num?)?.toInt();
    if (seq == null || seq < 0) {
      throw const IceError('目录事件缺少有效序号');
    }
    final rawEpoch = event['epoch']?.toString().trim();
    return ShellDelta(
      sequence: seq,
      prevSequence: (event['prevSequence'] as num?)?.toInt(),
      epoch: rawEpoch != null && rawEpoch.isNotEmpty ? rawEpoch : null,
      changes: [event],
    );
  }

  final int? prevSequence;
  final int sequence;
  final String? epoch;
  final List<Json> changes;
}

class Shell extends Update {
  Shell(Json data, {String? epoch})
    : sequence = data['snapshotSequence'] as int,
      epoch = _normalizeEpoch(epoch ?? data['epoch']) {
    if (data['schemaVersion'] != 1 || sequence < 0) {
      throw const IceError('不支持此目录版本，请更新客户端或服务器');
    }
    for (final rawProject in data['projects'] as List) {
      final project = parseProject(rawProject as Json);
      if (project != null) {
        projects[project.id] = project;
      }
    }
    for (final thread in (data['threads'] as List).cast<Json>()) {
      final summary = parseThreadSummary(thread, projects);
      if (summary != null) {
        threads[summary.id] = summary;
      }
    }
    for (final archived in data['archivedThreads'] as List) {
      final raw = archived as Json;
      final item = ArchivedThreadSummary.fromJson(raw);
      archivedIds.add(item.id);
      archivedThreads[item.id] = item;
    }
  }

  Shell._fromParts({
    required this.sequence,
    required this.epoch,
    required Map<String, Project> nextProjects,
    required Map<String, ThreadSummary> nextThreads,
    required Set<String> nextArchivedIds,
    required Map<String, ArchivedThreadSummary> nextArchivedThreads,
  }) {
    projects.addAll(nextProjects);
    threads.addAll(nextThreads);
    archivedIds.addAll(nextArchivedIds);
    archivedThreads.addAll(nextArchivedThreads);
  }

  static String? _normalizeEpoch(Object? raw) {
    final s = raw?.toString().trim();
    return s != null && s.isNotEmpty ? s : null;
  }

  static Project? parseProject(Json project) {
    if (project['archivedAt'] != null) return null;
    final id = requiredId(project['id']);
    return Project(
      id: id,
      title: preview(project['title']?.toString() ?? '', 180),
      pinned: project['pinnedAt'] != null || project['pinned'] == true,
      workspaceRoot: project['workspaceRoot']?.toString() ?? '',
      defaultModelSelection: project['defaultModelSelection'] is Json
          ? ModelConfigInfo.fromJson(project['defaultModelSelection'])
          : null,
    );
  }

  static ThreadSummary? parseThreadSummary(
    Json thread,
    Map<String, Project> knownProjects,
  ) {
    final projectId = requiredId(thread['projectId']);
    if (!knownProjects.containsKey(projectId) ||
        thread['archivedAt'] != null ||
        thread['deletedAt'] != null) {
      return null;
    }
    final id = requiredId(thread['id']);
    final lineage = thread['lineage'];
    final parentId = lineage is Json ? lineage['parentThreadId'] : null;
    final nested =
        lineage is Json &&
        (lineage['sideChat'] == true ||
            lineage['relationshipToParent'] == 'subagent');
    final status = thread['status'] as String;
    final pending = thread['pendingRuntimeRequest'];
    final pendingUserOnly = pending is Json && pending['userOnly'] == true;
    final pendingBlocking = pending is! Json || pending['blocking'] != false;
    final pendingKind = pending is Json ? pending['kind']?.toString() : null;
    final pendingId = pending is Json ? pending['id']?.toString() : null;
    final hint = switch (pending) {
      null => null,
      {'userOnly': true} => '请在电脑处理',
      {'kind': 'user_input'} => '待回复',
      {'kind': 'command' || 'file-change' || 'mcp-elicitation'} => '待审批',
      _ => '待处理',
    };
    final latest = thread['latestVisibleMessage']?['text'] as String? ?? '';
    final isRunning =
        thread['activeRunId'] != null ||
        const {
          'running',
          'starting',
          'queued',
          'compacting',
          'waiting',
        }.contains(status);
    return ThreadSummary(
      id: id,
      projectId: projectId,
      title: preview(thread['title'] as String, 180),
      preview: preview(latest).replaceAll(RegExp(r'\s+'), ' ').trim(),
      status: status,
      hint: hint,
      pinned: thread['pinnedAt'] != null,
      nested: nested,
      parentId: parentId is String ? parentId : null,
      settled: switch (thread['settledOverride']) {
        'active' => false,
        'settled' => true,
        _ => thread['settledAt'] != null,
      },
      running: isRunning,
      lastActivity: _lastActivity(thread),
      snoozedUntil: parseInstant(thread['snoozedUntil']),
      providerInstanceId: thread['providerInstanceId']?.toString() ?? 'codex',
      modelSelection: ModelConfigInfo.fromJson(thread['modelSelection']),
      runtimeMode: thread['runtimeMode']?.toString() ?? 'approval-required',
      interactionMode: thread['interactionMode']?.toString() ?? 'default',
      branch: thread['branch'] as String?,
      worktreePath: thread['worktreePath'] as String?,
      activeRunId: thread['activeRunId'] as String?,
      latestRunId: thread['latestRunId'] as String?,
      stopRequested: thread['latestRunStopRequested'] == true,
      lastError: thread['lastError'] as String?,
      lastErrorClass: thread['lastErrorClass'] as String?,
      providerFailure: thread['iceLastProviderFailure'] is Json
          ? ProviderFailureInfo.fromJson(
              thread['iceLastProviderFailure'] as Json,
            )
          : null,
      pendingRequestId: pendingId,
      pendingKind: pendingKind,
      pendingBlocking: pendingBlocking,
      pendingUserOnly: pendingUserOnly,
      lastVisitedAt: parseInstant(thread['lastVisitedAt']),
      latestRunRequestedAt: parseInstant(thread['latestRunRequestedAt']),
      latestRunStartedAt: parseInstant(thread['latestRunStartedAt']),
      latestRunCompletedAt: parseInstant(thread['latestRunCompletedAt']),
      wokeAt: parseInstant(thread['snoozedUntil']),
      pinOrderKey: thread['pinOrderKey'] as String?,
      activeOrderKey: thread['activeOrderKey'] as String?,
      activeOrderAt: parseInstant(thread['activeOrderAt']),
      unsettledAt: parseInstant(thread['unsettledAt']),
      settledAt: parseInstant(thread['settledAt']),
      // Older shells omit the authored timestamp. An explicit null means
      // no message from the user, even if an agent started a new run.
      lastUserSendAt: parseInstant(
        thread.containsKey('latestUserAuthoredMessageAt')
            ? thread['latestUserAuthoredMessageAt']
            : thread['latestRunRequestedAt'],
      ),
      createdAt: parseInstant(thread['createdAt']),
      updatedAt: parseInstant(thread['updatedAt']),
    );
  }

  ({DeltaOutcome outcome, Shell shell}) applyDelta(ShellDelta delta) {
    if (epoch != null && delta.epoch != null && epoch != delta.epoch) {
      return (outcome: DeltaOutcome.resyncRequired, shell: this);
    }
    if (delta.sequence <= sequence) {
      return (outcome: DeltaOutcome.ignoredDuplicate, shell: this);
    }
    if (delta.prevSequence != null && delta.prevSequence != sequence) {
      return (outcome: DeltaOutcome.resyncRequired, shell: this);
    }

    final nextProjects = Map<String, Project>.of(projects);
    final nextThreads = Map<String, ThreadSummary>.of(threads);
    final nextArchivedIds = Set<String>.of(archivedIds);
    final nextArchivedThreads = Map<String, ArchivedThreadSummary>.of(
      archivedThreads,
    );
    final deferredThreads = <Json>[];

    for (final change in delta.changes) {
      final kind = (change['kind'] ?? change['type'])?.toString() ?? '';
      switch (kind) {
        case 'project.updated':
          final raw = (change['project'] ?? change['payload']) as Json?;
          if (raw == null) continue;
          final id = requiredId(raw['id']);
          final parsed = parseProject(raw);
          if (parsed == null) {
            nextProjects.remove(id);
            nextThreads.removeWhere((_, t) => t.projectId == id);
          } else {
            nextProjects[id] = parsed;
          }
        case 'project.removed':
          final payload = change['payload'];
          final pid =
              (change['projectId'] ??
                      (payload is Json ? payload['projectId'] : null))
                  ?.toString();
          if (pid != null && pid.isNotEmpty) {
            nextProjects.remove(pid);
            nextThreads.removeWhere((_, t) => t.projectId == pid);
          }
        case 'thread.updated':
          final raw = (change['thread'] ?? change['payload']) as Json?;
          if (raw == null) continue;
          final id = requiredId(raw['id']);
          final location =
              change['location']?.toString() ??
              (raw['archivedAt'] != null ? 'archive' : 'active');
          if (location == 'archive' || raw['archivedAt'] != null) {
            nextThreads.remove(id);
            final archived = ArchivedThreadSummary.fromJson(raw);
            nextArchivedIds.add(id);
            nextArchivedThreads[id] = archived;
          } else if (raw['deletedAt'] != null) {
            nextThreads.remove(id);
            nextArchivedIds.remove(id);
            nextArchivedThreads.remove(id);
          } else {
            nextArchivedIds.remove(id);
            nextArchivedThreads.remove(id);
            final pid = requiredId(raw['projectId']);
            if (!nextProjects.containsKey(pid)) {
              deferredThreads.add(raw);
            } else {
              final summary = parseThreadSummary(raw, nextProjects);
              if (summary != null) {
                nextThreads[id] = summary;
              } else {
                nextThreads.remove(id);
              }
            }
          }
        case 'thread.removed':
          final payload = change['payload'];
          final tid =
              (change['threadId'] ??
                      (payload is Json ? payload['threadId'] : null))
                  ?.toString();
          final location = change['location']?.toString();
          if (tid != null && tid.isNotEmpty) {
            if (location == 'active') {
              nextThreads.remove(tid);
            } else if (location == 'archive') {
              nextArchivedIds.remove(tid);
              nextArchivedThreads.remove(tid);
            } else {
              nextThreads.remove(tid);
              nextArchivedIds.remove(tid);
              nextArchivedThreads.remove(tid);
            }
          }
      }
    }

    for (final raw in deferredThreads) {
      final id = requiredId(raw['id']);
      final summary = parseThreadSummary(raw, nextProjects);
      if (summary != null) {
        nextThreads[id] = summary;
      } else {
        nextThreads.remove(id);
      }
    }

    return (
      outcome: DeltaOutcome.applied,
      shell: Shell._fromParts(
        sequence: delta.sequence,
        epoch: delta.epoch ?? epoch,
        nextProjects: nextProjects,
        nextThreads: nextThreads,
        nextArchivedIds: nextArchivedIds,
        nextArchivedThreads: nextArchivedThreads,
      ),
    );
  }

  final int sequence;
  final String? epoch;
  final projects = <String, Project>{};
  final threads = <String, ThreadSummary>{};
  final archivedIds = <String>{};
  final archivedThreads = <String, ArchivedThreadSummary>{};
}

class ThreadDelta extends Update {
  ThreadDelta({
    required this.sequence,
    this.prevSequence,
    this.threadId,
    this.epoch,
    required this.changes,
  });

  factory ThreadDelta.fromJson(Json event) {
    final seq = (event['sequence'] as num?)?.toInt();
    if (seq == null || seq < 0) {
      throw const IceError('增量会话缺少有效序号');
    }
    final rawEpoch = event['epoch']?.toString().trim();
    final tid = event['threadId']?.toString().trim();
    return ThreadDelta(
      sequence: seq,
      prevSequence: (event['prevSequence'] as num?)?.toInt(),
      threadId: tid != null && tid.isNotEmpty ? tid : null,
      epoch: rawEpoch != null && rawEpoch.isNotEmpty ? rawEpoch : null,
      changes: [
        for (final item in event['changes'] as List? ?? const [])
          if (item is Json) item,
      ],
    );
  }

  factory ThreadDelta.fromSingleEvent(Json wrapper) {
    final seq = (wrapper['sequence'] as num?)?.toInt();
    final ev = wrapper['event'];
    if (seq == null || seq < 0 || ev is! Json) {
      throw const IceError('会话增量事件缺少有效序号');
    }
    final rawEpoch = wrapper['epoch']?.toString().trim();
    final tid = (wrapper['threadId'] ?? ev['threadId'])?.toString().trim();
    return ThreadDelta(
      sequence: seq,
      prevSequence: (wrapper['prevSequence'] as num?)?.toInt(),
      threadId: tid != null && tid.isNotEmpty ? tid : null,
      epoch: rawEpoch != null && rawEpoch.isNotEmpty ? rawEpoch : null,
      changes: [ev],
    );
  }

  final String? threadId;
  final int? prevSequence;
  final int sequence;
  final String? epoch;
  final List<Json> changes;
}

class Transcript extends Update {
  Transcript(Json event)
    : sequence = (event['snapshotSequence'] as num?)?.toInt() ?? 0,
      epoch = Shell._normalizeEpoch(event['epoch']),
      historyCursor = event['historyCursor'] as String?,
      hasMoreHistory = event['hasMoreHistory'] == true,
      latestLocalTurnOrdinal = (event['latestLocalTurnOrdinal'] as num?)
          ?.toInt(),
      isDeleted = false,
      threadId = requiredId(event['projection']['thread']['id']),
      projectId = requiredId(event['projection']['thread']['projectId']) {
    final data = event['projection'] as Json;
    final header = data['thread'] as Json;
    title = header['title']?.toString() ?? '';
    providerInstanceId = header['providerInstanceId']?.toString() ?? 'codex';
    modelSelection = ModelConfigInfo.fromJson(header['modelSelection']);
    runtimeMode = header['runtimeMode']?.toString() ?? 'approval-required';
    interactionMode = header['interactionMode']?.toString() ?? 'default';
    branch = header['branch'] as String?;
    worktreePath = header['worktreePath'] as String?;

    for (final rawRequest in data['runtimeRequests'] as List? ?? const []) {
      if (rawRequest is! Json) continue;
      final req = RuntimeRequestInfo.fromJson(rawRequest);
      if (req.id.isNotEmpty) runtimeRequests[req.id] = req;
    }

    for (final rawMessage in data['messages'] as List? ?? const []) {
      if (rawMessage is! Json) continue;
      final msg = ProjectedMessage.fromJson(rawMessage);
      if (msg.id.isNotEmpty) {
        messages[msg.id] = msg;
        _messageRevisions[msg.id] =
            (rawMessage['revision'] as num?)?.toInt() ?? 0;
      }
    }

    for (final rawRun in data['runs'] as List? ?? const []) {
      if (rawRun is! Json) continue;
      runs.add(ProjectedRun.fromJson(rawRun));
    }
    _recomputeRunDerivedState();

    for (final pt in data['providerThreads'] as List? ?? const []) {
      if (pt is Json) {
        final id = pt['id']?.toString() ?? '${_providerThreads.length}';
        _providerThreads[id] = pt;
      }
    }
    for (final ps in data['providerSessions'] as List? ?? const []) {
      if (ps is Json) {
        final id = ps['id']?.toString() ?? '${_providerSessions.length}';
        _providerSessions[id] = ps;
      }
    }
    _recomputeProviderDerivedState();

    for (final rawSub in data['subagents'] as List? ?? const []) {
      if (rawSub is! Json) continue;
      final id = rawSub['id']?.toString() ?? '';
      if (id.isNotEmpty) _appSubagents[id] = rawSub;
    }
    _nativeIceSubagents.addAll(
      (data['iceSubagents'] as List? ?? const []).whereType<Json>(),
    );
    _recomputeSubagents();

    // Compact snapshots omit duplicates from turnItems, not the visible rows.
    _readVisibleRows(data['visibleTurnItems'] as List? ?? const []);
    _recomputePendingRequestRows();
  }

  void _readVisibleRows(List entries) {
    final sorted = List<Json>.from(entries);
    if (sorted.every((entry) => entry['position'] is num)) {
      sorted.sort(
        (a, b) => (a['position'] as num).compareTo(b['position'] as num),
      );
    }
    for (final entry in sorted) {
      final key = (
        source: requiredId(entry['sourceThreadId']),
        item: requiredId(entry['sourceItemId']),
      );
      final item = entry['item'] as Json;
      _itemRevisions[key] = (item['revision'] as num?)?.toInt() ?? 0;
      _rowPositions[key] = (entry['position'] as num?)?.toInt() ?? rows.length;
      rows[key] = _buildTimelineRow(
        key: key,
        item: item,
        runtimeRequests: runtimeRequests,
        messages: messages,
      );
    }
  }

  Transcript._fromParts({
    required this.sequence,
    required this.epoch,
    required this.historyCursor,
    required this.hasMoreHistory,
    required this.latestLocalTurnOrdinal,
    required this.isDeleted,
    required this.threadId,
    required this.projectId,
    required this.title,
    required this.providerInstanceId,
    required this.modelSelection,
    required this.runtimeMode,
    required this.interactionMode,
    required this.branch,
    required this.worktreePath,
    required Map<RowId, TimelineRow> nextRows,
    required Map<RowId, int> nextRowPositions,
    required List<ProjectedRun> nextRuns,
    required Map<String, ProjectedMessage> nextMessages,
    required Map<String, RuntimeRequestInfo> nextRequests,
    required Map<String, Json> nextProviderThreads,
    required Map<String, Json> nextProviderSessions,
    required Map<String, Json> nextAppSubagents,
    required List<Json> nextNativeIceSubagents,
    required Map<String, int> nextMessageRevisions,
    required Map<RowId, int> nextItemRevisions,
    List? earlierItems,
    Transcript? textBase,
  }) {
    runs.addAll(nextRuns);
    messages.addAll(nextMessages);
    runtimeRequests.addAll(nextRequests);
    if (earlierItems != null) {
      _readVisibleRows(earlierItems);
      // A page may overlap the live window. Keep the latest version and the
      // original position of each live row, including concurrent deltas.
      rows.removeWhere((key, _) => nextRows.containsKey(key));
      final firstPosition = nextRowPositions[nextRows.keys.firstOrNull];
      if (firstPosition != null &&
          rows.isNotEmpty &&
          _rowPositions[rows.keys.last]! >= firstPosition) {
        // Page-relative positions overlap. Keep live positions unchanged.
        var position = firstPosition - rows.length;
        for (final key in rows.keys) {
          _rowPositions[key] = position++;
        }
      }
    }
    rows.addAll(nextRows);
    _rowPositions.addAll(nextRowPositions);
    _providerThreads.addAll(nextProviderThreads);
    _providerSessions.addAll(nextProviderSessions);
    _appSubagents.addAll(nextAppSubagents);
    _nativeIceSubagents.addAll(nextNativeIceSubagents);
    _messageRevisions.addAll(nextMessageRevisions);
    _itemRevisions.addAll(nextItemRevisions);
    // Appending text cannot change run membership, provider capabilities or
    // subagent records. Keep their indexes and skip the full request scan.
    if (textBase != null) {
      layoutIdentity = textBase.layoutIdentity;
      _runsById = textBase.runsById;
      activeRun = textBase.activeRun;
      retryableRun = textBase.retryableRun;
      latestDiffTurnCount = textBase.latestDiffTurnCount;
      queueHeld = textBase.queueHeld;
      queuedRuns.addAll(textBase.queuedRuns);
      contextUsage = textBase.contextUsage;
      supportsActiveSteering = textBase.supportsActiveSteering;
      subagents.addAll(textBase.subagents);
      pendingApprovals.addAll(textBase.pendingApprovals);
      pendingQuestions.addAll(textBase.pendingQuestions);
      return;
    }
    _recomputeRunDerivedState();
    _recomputeProviderDerivedState();
    _recomputeSubagents();
    _recomputePendingRequestRows();
  }

  Transcript prependHistory(Json page) {
    final nextCursor = page['nextCursor'] as String?;
    final hasMore = page['hasMoreHistory'] == true;
    if (hasMore &&
        (nextCursor == null ||
            nextCursor.isEmpty ||
            nextCursor == historyCursor)) {
      throw const IceError('历史分页响应缺少有效的下一页游标');
    }
    final earlierRuns = <String, ProjectedRun>{};
    final currentRunIds = runs.map((run) => run.id).toSet();
    for (final raw in (page['runs'] as List? ?? const []).cast<Json>()) {
      final id = requiredId(raw['id']);
      if (!currentRunIds.contains(id)) {
        earlierRuns[id] = ProjectedRun.fromJson(raw);
      }
    }
    final mergedMessages = Map.of(messages);
    final revisions = Map.of(_messageRevisions);
    for (final raw in (page['messages'] as List? ?? const []).cast<Json>()) {
      final id = requiredId(raw['id']);
      if (mergedMessages.containsKey(id)) continue;
      mergedMessages[id] = ProjectedMessage.fromJson(raw);
      revisions[id] = (raw['revision'] as num?)?.toInt() ?? 0;
    }
    final mergedSubagents = Map.of(_appSubagents);
    for (final raw in (page['subagents'] as List? ?? const []).cast<Json>()) {
      mergedSubagents.putIfAbsent(requiredId(raw['id']), () => raw);
    }
    // A page is a read, not a subscription event. Its snapshotSequence must
    // never advance (or rewind) the cursor used to validate the next delta.
    return Transcript._fromParts(
      sequence: sequence,
      epoch: epoch,
      historyCursor: nextCursor,
      hasMoreHistory: hasMore,
      latestLocalTurnOrdinal: latestLocalTurnOrdinal,
      isDeleted: isDeleted,
      threadId: threadId,
      projectId: projectId,
      title: title,
      providerInstanceId: providerInstanceId,
      modelSelection: modelSelection,
      runtimeMode: runtimeMode,
      interactionMode: interactionMode,
      branch: branch,
      worktreePath: worktreePath,
      earlierItems: page['items'] as List,
      nextRows: rows,
      nextRowPositions: _rowPositions,
      nextRuns: [...earlierRuns.values, ...runs],
      nextMessages: mergedMessages,
      nextRequests: runtimeRequests,
      nextProviderThreads: _providerThreads,
      nextProviderSessions: _providerSessions,
      nextAppSubagents: mergedSubagents,
      nextNativeIceSubagents: _nativeIceSubagents,
      nextMessageRevisions: revisions,
      nextItemRevisions: _itemRevisions,
    );
  }

  static TimelineRow _buildTimelineRow({
    required RowId key,
    required Json item,
    required Map<String, RuntimeRequestInfo> runtimeRequests,
    required Map<String, ProjectedMessage> messages,
  }) {
    final type = item['type'] as String? ?? 'unknown';
    final reqId = item['requestId'] as String?;
    final reqInfo = reqId != null ? runtimeRequests[reqId] : null;
    final pending = reqInfo != null && reqInfo.isPending;
    final msgId = item['messageId'] as String?;
    final linkedMsg = msgId != null ? messages[msgId] : null;

    final attachments = <AttachmentRef>[
      for (final a in (item['attachments'] as List?) ?? const [])
        if (a is Json) AttachmentRef.fromJson(a),
    ];
    final effectiveAttachments = attachments.isNotEmpty
        ? attachments
        : (linkedMsg?.attachments ?? const <AttachmentRef>[]);

    final approvalOptions = <ApprovalOption>[
      for (final opt in item['options'] as List? ?? const [])
        if (opt is Json) ApprovalOption.fromJson(opt),
    ];

    final rawQuestions = item['questions'] as List? ?? const [];
    final questions = <UserInputQuestion>[
      for (var i = 0; i < rawQuestions.length; i++)
        if (rawQuestions[i] is Json)
          UserInputQuestion.fromJson(rawQuestions[i] as Json, i + 1),
    ];

    final commandInput = itemFieldText(item['input']);
    final answer = item['questionAnswer'];
    final answers = answer is Json ? answer['answers'] : item['answers'];
    final answerQuestions = answer is Json ? answer['questionTextById'] : null;
    final answerAttachments = answer is Json
        ? answer['attachmentsByQuestionId']
        : null;
    final failure = item['failure'];
    final results = item['results'] ?? item['changes'];
    final rawDetail = item['iceDetail'] ?? item['summary'];
    final diff =
        item['diffStr'] ??
        (item['oldStr'] != null || item['newStr'] != null
            ? [
                '--- 修改前',
                item['oldStr'] ?? '',
                '+++ 修改后',
                item['newStr'] ?? '',
              ].join('\n')
            : null);
    final fileName = item['fileName'] as String?;
    final toolName = item['toolName'] as String?;
    final toolSource = item['toolSource'];
    final integrationName = toolSource is Json
        ? toolSource['name'] as String?
        : null;
    final readPaths = <String>{
      for (final p in item['readPaths'] as List? ?? const [])
        if (p is String && p.isNotEmpty) p,
    }.toList();
    final patterns = <String>[
      if (item['pattern'] is String) item['pattern'] as String,
      for (final p in item['patterns'] as List? ?? const []) p.toString(),
    ];
    final subagent = type == 'subagent'
        ? SubagentInfo.fromProjectedRecord(item)
        : null;
    final rawBodyText = itemFieldText(
      type == 'proposed_plan' ? item['markdown'] : item['text'],
    );

    final text = switch (type) {
      'user_message' ||
      'assistant_message' => rawBodyText ?? linkedMsg?.text ?? '',
      'proposed_plan' => rawBodyText ?? '',
      'system_notice' || 'notification' =>
        item['message']?.toString() ?? item['title']?.toString() ?? '通知',
      'error' =>
        failure is Json ? failure['message']?.toString() ?? '执行失败' : '执行失败',
      'approval_request' => [
        if ((item['prompt'] as String?)?.trim().isNotEmpty == true)
          (item['prompt'] as String).trim(),
        if ((item['reason'] as String?)?.trim().isNotEmpty == true)
          (item['reason'] as String).trim(),
        if ((item['prompt'] as String?)?.trim().isNotEmpty != true &&
            (item['reason'] as String?)?.trim().isNotEmpty != true)
          pending ? '待审批请求' : '审批已结束',
      ].join(' · '),
      'user_input_request' =>
        questions.isNotEmpty
            ? questions.map((q) => q.question).join(' / ')
            : (pending ? '待回复提问' : '提问已结束'),
      'feedback_request' => '反馈可能包含会话内容，请在电脑核对后处理',
      'handoff_request' => '请在电脑确认会话迁移请求',
      'secret_request' => '需要输入密钥（${item['label'] ?? 'Secret'}），请在电脑上安全处理',
      'link_request' => '需要环境连接授权，请在电脑上查看此请求',
      'reasoning' =>
        rawBodyText?.trim().isNotEmpty == true
            ? rawBodyText!.trim()
            : item['title'] as String? ?? '思考中',
      'command_execution' =>
        commandInput?.trim().isNotEmpty == true
            ? commandInput!.trim()
            : item['title'] as String? ?? '执行命令',
      'file_change' =>
        fileName?.trim().isNotEmpty == true
            ? fileName!.trim()
            : item['title'] as String? ?? '文件变更',
      'subagent' => subagent?.displayTitle ?? '子任务',
      'web_search' || 'file_search' =>
        patterns.isNotEmpty
            ? patterns.join(', ')
            : item['title'] as String? ?? '搜索',
      'dynamic_tool' => [
        ?integrationName,
        if (toolName != null) toolName else (item['title'] as String? ?? '工具'),
        if (readPaths.isNotEmpty) readPaths.first,
      ].where((s) => s.trim().isNotEmpty).join(' · '),
      'compaction' => item['title'] as String? ?? '整理会话上下文',
      _ => '未知条目（$type），其余内容请在电脑上查看',
    };

    return TimelineRow(
      key: key,
      type: type,
      text: text,
      rawBodyText: rawBodyText,
      iceTruncated: item['iceTruncated'] == true,
      status: item['status'] as String? ?? '',
      pending: pending,
      runId: item['runId'] as String?,
      messageId: msgId,
      isFinalAnswer: item['phase'] == 'final_answer',
      streaming: item['streaming'] == true || linkedMsg?.streaming == true,
      inputIntent: item['inputIntent']?.toString() ?? '',
      createdBy:
          item['createdBy']?.toString() ?? linkedMsg?.createdBy ?? 'user',
      attachments: effectiveAttachments,
      context: item['context'] ?? linkedMsg?.context,
      title: item['title'] as String?,
      commandInput: commandInput,
      output: itemFieldText(item['output']),
      exitCode: (item['exitCode'] as num?)?.toInt(),
      operation: item['operation']?.toString(),
      additions: (item['additions'] as num?)?.toInt(),
      deletions: (item['deletions'] as num?)?.toInt(),
      results: results is List ? results.whereType<Json>().toList() : const [],
      startedAt:
          parseInstant(item['startedAt'] ?? item['createdAt']) ??
          linkedMsg?.createdAt,
      workingDirectory: (item['cwd'] ?? item['directory'])?.toString(),
      itemThreadId: item['threadId']?.toString(),
      userOnly: item['userOnly'] == true || reqInfo?.userOnly == true,
      decision: item['decision']?.toString() ?? reqInfo?.decision,
      answers: answers is Json ? answers : reqInfo?.answers,
      answerQuestions: answerQuestions is Json ? answerQuestions : null,
      answerAttachments: answerAttachments is Json ? answerAttachments : null,
      outputIndicatesFailure: item['outputIndicatesFailure'] == true,
      fileName: fileName,
      detail: itemFieldText(diff ?? rawDetail),
      readPaths: readPaths,
      toolName: toolName,
      integrationName: integrationName,
      patterns: patterns,
      requestId: reqId,
      requestKind: item['requestKind'] as String? ?? reqInfo?.kind,
      prompt: item['prompt'] as String?,
      reason: item['reason'] as String?,
      approvalOptions: approvalOptions,
      questions: questions,
      responseMode: item['responseMode'] as String?,
      secretLabel: item['label'] as String?,
      linkUrl: item['url'] as String?,
      linkHint: item['hint'] as String?,
      subagent: subagent,
      updatedAt:
          item['updatedAt'] as String? ??
          linkedMsg?.updatedAt?.toIso8601String(),
    );
  }

  void _recomputeRunDerivedState() {
    queuedRuns.clear();
    activeRun = null;
    retryableRun = null;
    latestDiffTurnCount = null;
    queueHeld = false;
    for (final run in runs) {
      if (run.threadId.isNotEmpty && run.threadId != threadId) continue;
      if (run.isQueued) {
        if (run.queueHeld) queueHeld = true;
        final msg = messages[run.userMessageId];
        if (msg == null ||
            (msg.isQueuePrompt &&
                (msg.threadId.isEmpty || msg.threadId == threadId) &&
                (msg.runId.isEmpty || msg.runId == run.id))) {
          queuedRuns.add(run);
        }
      } else if (run.isActive) {
        activeRun = run;
      }
      final diff = run.finishedDiffTurnCount;
      if (diff != null && diff > (latestDiffTurnCount ?? 0)) {
        latestDiffTurnCount = diff;
      }
    }
    queuedRuns.sort(
      (a, b) => (a.queuePosition ?? 999).compareTo(b.queuePosition ?? 999),
    );
    if (runs.isNotEmpty) {
      final lastFinished = runs.lastWhere(
        (r) => !r.isQueued,
        orElse: () => runs.last,
      );
      if (lastFinished.status == 'failed' && lastFinished.canRetryUnsent) {
        retryableRun = lastFinished;
      }
    }
  }

  bool canPromoteToSteer(ProjectedRun queued, String targetRunId) {
    final active = activeRun;
    return active != null &&
        active.id == targetRunId &&
        supportsActiveSteering &&
        queuedRuns.contains(queued) &&
        !queued.freshContext &&
        (queued.steerWhenReadyRunId == null ||
            queued.steerWhenReadyRunId == targetRunId) &&
        queued.providerInstanceId == active.providerInstanceId &&
        queued.modelSelection.model == active.modelSelection.model;
  }

  void _recomputeProviderDerivedState() {
    contextUsage = null;
    for (final pt in _providerThreads.values) {
      if (pt['contextUsage'] is Json) {
        contextUsage = ContextUsageInfo.fromJson(pt['contextUsage'] as Json);
        break;
      }
    }
    contextUsage ??= activeRun?.contextUsage;

    supportsActiveSteering = false;
    for (final s in _providerSessions.values) {
      final caps = s['capabilities'];
      final turns = caps is Json ? caps['turns'] : null;
      if (turns is Json && turns['supportsActiveSteering'] == true) {
        supportsActiveSteering = true;
        break;
      }
    }
  }

  void _recomputeSubagents() {
    subagents.clear();
    final seenSubagents = <String>{};
    for (final rawSub in _appSubagents.values) {
      final info = SubagentInfo.fromProjectedRecord(rawSub);
      if (info.id.isNotEmpty && seenSubagents.add(info.id)) {
        subagents.add(info);
      }
    }
    if (_nativeIceSubagents.isNotEmpty) {
      final byId = <String, Json>{
        for (final item in _nativeIceSubagents)
          if ((item['id']?.toString() ?? '').isNotEmpty)
            item['id'].toString(): item,
      };
      List<String> buildNativePath(String id) {
        final chain = <String>[];
        var current = id;
        final visited = <String>{};
        while (current.isNotEmpty &&
            visited.add(current) &&
            chain.length < 16) {
          chain.add(current);
          final parent = byId[current]?['parent']?.toString();
          if (parent == null || !byId.containsKey(parent)) break;
          current = parent;
        }
        return chain.reversed.toList();
      }

      for (final rawNative in _nativeIceSubagents) {
        final id = rawNative['id']?.toString() ?? '';
        if (id.isEmpty || id == threadId || rawNative['path'] == '/root') {
          continue;
        }
        if (seenSubagents.add(id)) {
          subagents.add(
            SubagentInfo.fromNativeIceSubagent(
              rawNative,
              computedPath: buildNativePath(id),
            ),
          );
        }
      }
    }
  }

  void _recomputePendingRequestRows() {
    pendingApprovals.clear();
    pendingQuestions.clear();
    for (var row in rows.values) {
      if (row.type != 'approval_request' && row.type != 'user_input_request') {
        continue;
      }
      final request = runtimeRequests[row.requestId];
      if (request == null) continue;
      final respondable = row.canAnswer(request, threadId);
      final session = _providerSessions[request.providerSessionId];
      final directory = row.workingDirectory ?? session?['cwd']?.toString();
      if (respondable != row.respondable ||
          directory != row.workingDirectory ||
          row.requestKind == null ||
          (request.userOnly && !row.userOnly)) {
        row = row.copyWith(
          respondable: respondable,
          workingDirectory: directory,
          requestKind: row.requestKind ?? request.kind,
          userOnly: row.userOnly || request.userOnly,
        );
        rows[row.key] = row;
      }
      if (!row.pending || row.key.source != threadId) continue;
      if (row.type == 'approval_request') {
        pendingApprovals.add(row);
      } else {
        pendingQuestions.add(row);
      }
    }
  }

  ({DeltaOutcome outcome, Transcript transcript}) applyDelta(
    ThreadDelta delta,
  ) {
    if (delta.threadId != null &&
        delta.threadId!.isNotEmpty &&
        delta.threadId != threadId) {
      return (outcome: DeltaOutcome.resyncRequired, transcript: this);
    }
    if (epoch != null && delta.epoch != null && epoch != delta.epoch) {
      return (outcome: DeltaOutcome.resyncRequired, transcript: this);
    }
    if (delta.sequence <= sequence) {
      return (outcome: DeltaOutcome.ignoredDuplicate, transcript: this);
    }
    if (delta.prevSequence != null && delta.prevSequence != sequence) {
      return (outcome: DeltaOutcome.resyncRequired, transcript: this);
    }

    var nextDeleted = isDeleted;
    var nextTitle = title;
    var nextProviderInstanceId = providerInstanceId;
    var nextModelSelection = modelSelection;
    var nextRuntimeMode = runtimeMode;
    var nextInteractionMode = interactionMode;
    var nextBranch = branch;
    var nextWorktreePath = worktreePath;
    var textOnly = true;

    final nextRows = Map<RowId, TimelineRow>.of(rows);
    final queuedPrompts = <RowId>{};
    final nextRowPositions = Map<RowId, int>.of(_rowPositions);
    var rowPositionsDirty = false;
    final nextRuns = List<ProjectedRun>.of(runs);
    final nextMessages = Map<String, ProjectedMessage>.of(messages);
    final nextRequests = Map<String, RuntimeRequestInfo>.of(runtimeRequests);
    final nextProviderThreads = Map<String, Json>.of(_providerThreads);
    final nextProviderSessions = Map<String, Json>.of(_providerSessions);
    final nextAppSubagents = Map<String, Json>.of(_appSubagents);
    final nextNativeIceSubagents = List<Json>.of(_nativeIceSubagents);
    final nextMessageRevisions = Map<String, int>.of(_messageRevisions);
    final nextItemRevisions = Map<RowId, int>.of(_itemRevisions);

    for (final change in delta.changes) {
      final type = (change['type'] ?? change['kind'])?.toString() ?? '';
      final payload = change['payload'];

      if (type != 'message.text-appended' &&
          type != 'turn-item.text-appended') {
        textOnly = false;
      }
      if (type == 'thread.deleted') {
        nextDeleted = true;
        continue;
      }

      if (type.startsWith('thread.')) {
        final header = payload is Json
            ? payload
            : (change['thread'] is Json ? change['thread'] as Json : null);
        if (header != null) {
          if (header['title'] is String) {
            nextTitle = header['title'] as String;
          }
          if (header['providerInstanceId'] is String) {
            nextProviderInstanceId = header['providerInstanceId'] as String;
          }
          if (header['modelSelection'] is Json) {
            nextModelSelection = ModelConfigInfo.fromJson(
              header['modelSelection'],
            );
          }
          if (header['runtimeMode'] is String) {
            nextRuntimeMode = header['runtimeMode'] as String;
          }
          if (header['interactionMode'] is String) {
            nextInteractionMode = header['interactionMode'] as String;
          }
          if (header.containsKey('branch')) {
            nextBranch = header['branch'] as String?;
          }
          if (header.containsKey('worktreePath')) {
            nextWorktreePath = header['worktreePath'] as String?;
          }
        }
        continue;
      }

      switch (type) {
        case 'run.created' || 'run.updated':
          final rawRun = (payload is Json ? payload : change['run']) as Json?;
          if (rawRun == null) continue;
          final parsed = ProjectedRun.fromJson(rawRun);
          if (parsed.id.isEmpty) continue;
          final idx = nextRuns.indexWhere((r) => r.id == parsed.id);
          if (idx >= 0) {
            nextRuns[idx] = parsed;
          } else {
            nextRuns.add(parsed);
          }

        case 'run.removed':
          final rid =
              (change['runId'] ??
                      (payload is Json
                          ? payload['runId'] ?? payload['id']
                          : null))
                  ?.toString();
          if (rid != null && rid.isNotEmpty) {
            nextRuns.removeWhere((r) => r.id == rid);
          }

        case 'message.created' || 'message.updated':
          final rawMsg =
              (payload is Json ? payload : change['message']) as Json?;
          if (rawMsg == null) continue;
          final parsed = ProjectedMessage.fromJson(rawMsg);
          if (parsed.id.isEmpty) continue;
          final resetRev = (rawMsg['revision'] as num?)?.toInt() ?? 0;
          nextMessages[parsed.id] = parsed;
          nextMessageRevisions[parsed.id] = resetRev;
          final directKey = (source: threadId, item: 'message:${parsed.id}');
          nextItemRevisions[directKey] = resetRev;
          if (nextRows.containsKey(directKey)) {
            final row = nextRows[directKey]!;
            nextRows[directKey] = row.copyWith(
              text: parsed.text,
              rawBodyText: parsed.text,
              streaming: parsed.streaming,
              status: parsed.streaming ? 'running' : 'completed',
              attachments: parsed.attachments.isNotEmpty
                  ? parsed.attachments
                  : row.attachments,
              context: parsed.context ?? row.context,
            );
          } else {
            for (final entry in nextRows.entries.toList()) {
              if (entry.value.messageId == parsed.id) {
                nextRows[entry.key] = entry.value.copyWith(
                  text: parsed.text,
                  rawBodyText: parsed.text,
                  streaming: parsed.streaming,
                  status: parsed.streaming ? 'running' : 'completed',
                  attachments: parsed.attachments.isNotEmpty
                      ? parsed.attachments
                      : entry.value.attachments,
                  context: parsed.context ?? entry.value.context,
                );
              }
            }
          }

        case 'message.removed':
          final mid =
              (change['messageId'] ??
                      (payload is Json
                          ? payload['messageId'] ?? payload['id']
                          : null))
                  ?.toString();
          if (mid != null && mid.isNotEmpty) {
            nextMessages.remove(mid);
            nextMessageRevisions.remove(mid);
            nextItemRevisions.removeWhere(
              (k, _) =>
                  k.item == 'message:$mid' || nextRows[k]?.messageId == mid,
            );
            nextRowPositions.removeWhere(
              (k, _) =>
                  k.item == 'message:$mid' || nextRows[k]?.messageId == mid,
            );
            nextRows.removeWhere(
              (k, row) => k.item == 'message:$mid' || row.messageId == mid,
            );
          }

        case 'message.text-appended':
          final map = payload is Json ? payload : change;
          final mid =
              (change['messageId'] ?? map['messageId'])?.toString() ?? '';
          final existingMsg = nextMessages[mid];
          if (mid.isEmpty || existingMsg == null) {
            return (outcome: DeltaOutcome.resyncRequired, transcript: this);
          }
          final baseRev =
              ((change['baseRevision'] ?? map['baseRevision']) as num?)
                  ?.toInt();
          final rev = ((change['revision'] ?? map['revision']) as num?)
              ?.toInt();
          final trackedRev = nextMessageRevisions[mid] ?? 0;
          if (baseRev != null && trackedRev != baseRev) {
            return (outcome: DeltaOutcome.resyncRequired, transcript: this);
          }
          nextMessageRevisions[mid] = rev ?? (trackedRev + 1);
          final deltaText =
              (change['textDelta'] ?? map['textDelta'])?.toString() ?? '';
          final streaming =
              (change['streaming'] ?? map['streaming']) as bool? ?? true;
          final updatedAtStr = (change['updatedAt'] ?? map['updatedAt'])
              ?.toString();
          final updatedMsg = existingMsg.copyWith(
            text: existingMsg.text + deltaText,
            streaming: streaming,
            updatedAt: parseInstant(updatedAtStr) ?? existingMsg.updatedAt,
          );
          nextMessages[mid] = updatedMsg;

          final itemId =
              (change['itemId'] ?? map['itemId'])?.toString() ?? 'message:$mid';
          final srcThread =
              (change['sourceThreadId'] ??
                      map['sourceThreadId'] ??
                      change['threadId'] ??
                      map['threadId'] ??
                      threadId)
                  .toString();
          final targetKey = (source: srcThread, item: itemId);
          if (nextRows.containsKey(targetKey)) {
            final row = nextRows[targetKey]!;
            nextRows[targetKey] = row.copyWith(
              text: updatedMsg.text,
              rawBodyText: updatedMsg.text,
              streaming: streaming,
              status: streaming ? 'running' : 'completed',
              updatedAt: updatedAtStr ?? row.updatedAt,
            );
          } else {
            for (final entry in nextRows.entries.toList()) {
              if (entry.value.messageId == mid) {
                nextRows[entry.key] = entry.value.copyWith(
                  text: updatedMsg.text,
                  rawBodyText: updatedMsg.text,
                  streaming: streaming,
                  status: streaming ? 'running' : 'completed',
                  updatedAt: updatedAtStr ?? entry.value.updatedAt,
                );
                break;
              }
            }
          }

        case 'turn-item.created' || 'turn-item.updated':
          final rawItem = (payload is Json ? payload : change['item']) as Json?;
          if (rawItem == null) continue;
          final itemId = requiredId(rawItem['id']);
          final srcThread =
              (change['sourceThreadId'] ?? rawItem['threadId'] ?? threadId)
                  .toString();
          final key = (source: srcThread, item: itemId);
          final resetRev = (rawItem['revision'] as num?)?.toInt() ?? 0;
          nextItemRevisions[key] = resetRev;
          if (rawItem['messageId'] is String) {
            nextMessageRevisions[rawItem['messageId'] as String] = resetRev;
          } else if (itemId.startsWith('message:')) {
            nextMessageRevisions[itemId.substring('message:'.length)] =
                resetRev;
          }
          final explicitVisible = change['visible'] as bool?;
          // A queued prompt may precede run.updated in the same delta. Only
          // infer visibility from the final run state when the server omits it.
          if (explicitVisible == null &&
              srcThread == threadId &&
              rawItem['type'] == 'user_message' &&
              rawItem['inputIntent'] == 'queued_turn') {
            queuedPrompts.add(key);
          } else {
            queuedPrompts.remove(key);
          }
          if (explicitVisible == false) {
            nextRows.remove(key);
            nextRowPositions.remove(key);
          } else {
            final explicitPos =
                (change['position'] as num?)?.toInt() ??
                (rawItem['ordinal'] as num?)?.toInt();
            if (explicitPos != null) {
              final prevPos = nextRowPositions[key];
              nextRowPositions[key] = explicitPos;
              if (prevPos != explicitPos) {
                rowPositionsDirty = true;
              }
            } else if (!nextRowPositions.containsKey(key)) {
              final maxPos = nextRowPositions.values.fold<int>(
                -1,
                (a, b) => a > b ? a : b,
              );
              nextRowPositions[key] = maxPos + 1;
            }
            final updated = _buildTimelineRow(
              key: key,
              item: rawItem,
              runtimeRequests: nextRequests,
              messages: nextMessages,
            );
            final previous = nextRows[key];
            nextRows[key] =
                previous?.userOnly == true &&
                    previous?.requestId == updated.requestId
                ? updated.copyWith(userOnly: true)
                : updated;
          }

        case 'turn-item.removed':
          final map = payload is Json ? payload : change;
          final itemId = (change['itemId'] ?? map['itemId'] ?? map['id'])
              ?.toString();
          final srcThread =
              (change['sourceThreadId'] ?? map['sourceThreadId'] ?? threadId)
                  .toString();
          if (itemId != null && itemId.isNotEmpty) {
            final key = (source: srcThread, item: itemId);
            nextRows.remove(key);
            nextRowPositions.remove(key);
            nextItemRevisions.remove(key);
            if (itemId.startsWith('message:')) {
              nextMessageRevisions.remove(itemId.substring('message:'.length));
            }
          }

        case 'turn-item.text-appended':
          final map = payload is Json ? payload : change;
          final itemId = (change['itemId'] ?? map['itemId'])?.toString() ?? '';
          final srcThread =
              (change['sourceThreadId'] ??
                      map['sourceThreadId'] ??
                      change['threadId'] ??
                      map['threadId'] ??
                      threadId)
                  .toString();
          final key = (source: srcThread, item: itemId);
          final existingRow = nextRows[key];
          if (itemId.isEmpty || existingRow == null) {
            return (outcome: DeltaOutcome.resyncRequired, transcript: this);
          }
          final baseRev =
              ((change['baseRevision'] ?? map['baseRevision']) as num?)
                  ?.toInt();
          final rev = ((change['revision'] ?? map['revision']) as num?)
              ?.toInt();
          final trackedRev = nextItemRevisions[key] ?? 0;
          if (baseRev != null && trackedRev != baseRev) {
            return (outcome: DeltaOutcome.resyncRequired, transcript: this);
          }
          nextItemRevisions[key] = rev ?? (trackedRev + 1);
          final field = (change['field'] ?? map['field'])?.toString() ?? 'text';
          final deltaText =
              (change['textDelta'] ?? map['textDelta'])?.toString() ?? '';
          final nextStreaming =
              (change['streaming'] ?? map['streaming']) as bool? ??
              existingRow.streaming;
          final nextStatus =
              (change['status'] ?? map['status'])?.toString() ??
              existingRow.status;
          if (existingRow.requestId != null ||
              nextStatus != existingRow.status) {
            textOnly = false;
          }
          final nextUpdatedAt =
              (change['updatedAt'] ?? map['updatedAt'])?.toString() ??
              existingRow.updatedAt;
          if (field == 'output') {
            nextRows[key] = existingRow.copyWith(
              output: (existingRow.output ?? '') + deltaText,
              streaming: nextStreaming,
              status: nextStatus,
              updatedAt: nextUpdatedAt,
            );
          } else if (field == 'iceDetail' ||
              field == 'detail' ||
              field == 'summary') {
            nextRows[key] = existingRow.copyWith(
              detail: (existingRow.detail ?? '') + deltaText,
              streaming: nextStreaming,
              status: nextStatus,
              updatedAt: nextUpdatedAt,
            );
          } else {
            final baseRaw =
                existingRow.rawBodyText ??
                (existingRow.type == 'reasoning' ? '' : existingRow.text);
            final combinedRaw = baseRaw + deltaText;
            final display = existingRow.type == 'reasoning'
                ? (combinedRaw.trim().isNotEmpty
                      ? combinedRaw.trim()
                      : existingRow.title ?? '思考中')
                : combinedRaw;
            nextRows[key] = existingRow.copyWith(
              text: display,
              rawBodyText: combinedRaw,
              streaming: nextStreaming,
              status: nextStatus,
              updatedAt: nextUpdatedAt,
            );
          }

        case 'runtime-request.updated' || 'runtime-request.created':
          final rawReq =
              (payload is Json ? payload : change['request']) as Json?;
          if (rawReq == null) continue;
          final req = RuntimeRequestInfo.fromJson(rawReq);
          if (req.id.isEmpty) continue;
          nextRequests[req.id] = req;
          for (final entry in nextRows.entries.toList()) {
            if (entry.value.requestId == req.id) {
              final r = entry.value;
              var nextText = r.text;
              if (r.type == 'approval_request' &&
                  (r.prompt?.trim().isNotEmpty != true) &&
                  (r.reason?.trim().isNotEmpty != true)) {
                nextText = req.isPending ? '待审批请求' : '审批已结束';
              } else if (r.type == 'user_input_request' &&
                  r.questions.isEmpty) {
                nextText = req.isPending ? '待回复提问' : '提问已结束';
              }
              nextRows[entry.key] = r.copyWith(
                text: nextText,
                pending: req.isPending,
                userOnly: r.userOnly || req.userOnly,
                decision: req.decision,
                answers: req.answers,
              );
            }
          }

        case 'runtime-request.removed':
          final map = payload is Json ? payload : change;
          final reqId = (change['requestId'] ?? map['requestId'] ?? map['id'])
              ?.toString();
          if (reqId != null && reqId.isNotEmpty) {
            nextRequests.remove(reqId);
            for (final entry in nextRows.entries.toList()) {
              if (entry.value.requestId == reqId) {
                nextRows[entry.key] = entry.value.copyWith(
                  pending: false,
                  respondable: false,
                );
              }
            }
          }

        case 'subagent.updated':
          final rawSub =
              (payload is Json ? payload : change['subagent']) as Json?;
          if (rawSub == null) continue;
          final sid = rawSub['id']?.toString() ?? '';
          if (sid.isNotEmpty) {
            nextAppSubagents[sid] = rawSub;
          }

        case 'ice-subagents.updated':
          final rawList = payload ?? change['iceSubagents'];
          if (rawList is List) {
            nextNativeIceSubagents
              ..clear()
              ..addAll(rawList.whereType<Json>());
          }

        case 'provider-thread.updated':
          final rawPt =
              (payload is Json ? payload : change['providerThread']) as Json?;
          if (rawPt != null) {
            final ptId =
                rawPt['id']?.toString() ?? '${nextProviderThreads.length}';
            nextProviderThreads[ptId] = rawPt;
          }

        case 'provider-session.attached' || 'provider-session.updated':
          final rawPs =
              (payload is Json ? payload : change['providerSession']) as Json?;
          if (rawPs != null) {
            final psId =
                rawPs['id']?.toString() ?? '${nextProviderSessions.length}';
            nextProviderSessions[psId] = rawPs;
          }

        case 'provider-session.detached':
          final psId =
              (payload is Json
                      ? payload['providerSessionId']
                      : change['providerSessionId'])
                  ?.toString();
          if (psId != null) {
            nextProviderSessions.remove(psId);
          }
      }
    }

    if (queuedPrompts.isNotEmpty) {
      final waiting = {
        for (final run in nextRuns)
          if (run.isQueued) run.id,
      };
      for (final key in queuedPrompts) {
        if (waiting.contains(nextRows[key]?.runId)) {
          nextRows.remove(key);
          nextRowPositions.remove(key);
        }
      }
    }
    if (rowPositionsDirty && nextRows.length > 1) {
      final entries = nextRows.entries.toList();
      final indexed = <({int index, MapEntry<RowId, TimelineRow> entry})>[
        for (var i = 0; i < entries.length; i++) (index: i, entry: entries[i]),
      ];
      indexed.sort((a, b) {
        final pa = nextRowPositions[a.entry.key] ?? a.index;
        final pb = nextRowPositions[b.entry.key] ?? b.index;
        final cmp = pa.compareTo(pb);
        return cmp != 0 ? cmp : a.index.compareTo(b.index);
      });
      nextRows
        ..clear()
        ..addEntries(indexed.map((e) => e.entry));
    }

    return (
      outcome: DeltaOutcome.applied,
      transcript: Transcript._fromParts(
        sequence: delta.sequence,
        epoch: delta.epoch ?? epoch,
        historyCursor: historyCursor,
        hasMoreHistory: hasMoreHistory,
        latestLocalTurnOrdinal: latestLocalTurnOrdinal,
        isDeleted: nextDeleted,
        threadId: threadId,
        projectId: projectId,
        title: nextTitle,
        providerInstanceId: nextProviderInstanceId,
        modelSelection: nextModelSelection,
        runtimeMode: nextRuntimeMode,
        interactionMode: nextInteractionMode,
        branch: nextBranch,
        worktreePath: nextWorktreePath,
        textBase: textOnly ? this : null,
        nextRows: nextRows,
        nextRowPositions: nextRowPositions,
        nextRuns: nextRuns,
        nextMessages: nextMessages,
        nextRequests: nextRequests,
        nextProviderThreads: nextProviderThreads,
        nextProviderSessions: nextProviderSessions,
        nextAppSubagents: nextAppSubagents,
        nextNativeIceSubagents: nextNativeIceSubagents,
        nextMessageRevisions: nextMessageRevisions,
        nextItemRevisions: nextItemRevisions,
      ),
    );
  }

  final int sequence;
  final String? epoch;
  final String? historyCursor;
  final bool hasMoreHistory;
  final int? latestLocalTurnOrdinal;
  final bool isDeleted;
  final String threadId;
  final String projectId;
  late final String title;
  late final String providerInstanceId;
  late final ModelConfigInfo modelSelection;
  late final String runtimeMode;
  late final String interactionMode;
  late final String? branch;
  late final String? worktreePath;

  // Text deltas never change the order, grouping or run membership of rows.
  Object layoutIdentity = Object();
  Map<String, ProjectedRun>? _runsById;
  Map<String, ProjectedRun> get runsById =>
      _runsById ??= {for (final run in runs) run.id: run};
  final rows = <RowId, TimelineRow>{};
  final runs = <ProjectedRun>[];
  final queuedRuns = <ProjectedRun>[];
  final messages = <String, ProjectedMessage>{};
  final runtimeRequests = <String, RuntimeRequestInfo>{};
  final pendingApprovals = <TimelineRow>[];
  final pendingQuestions = <TimelineRow>[];
  final subagents = <SubagentInfo>[];

  final _providerThreads = <String, Json>{};
  final _providerSessions = <String, Json>{};
  final _appSubagents = <String, Json>{};
  final _nativeIceSubagents = <Json>[];
  final _messageRevisions = <String, int>{};
  final _itemRevisions = <RowId, int>{};
  final _rowPositions = <RowId, int>{};

  ProjectedRun? activeRun;
  ProjectedRun? retryableRun;
  int? latestDiffTurnCount;
  bool queueHeld = false;
  bool supportsActiveSteering = false;
  ContextUsageInfo? contextUsage;

  bool get isHighPrivilegeMode =>
      runtimeMode == 'auto' || runtimeMode == 'full-access';
}

class RpcFailureCause {
  const RpcFailureCause({
    required this.tag,
    this.code,
    this.message,
    this.retryable = false,
  });

  // HTTP error bodies and Effect Fail.error share the same wire format.
  factory RpcFailureCause.fromError(Json error) {
    final code = error['code'];
    final message = error['message'];
    return RpcFailureCause(
      tag: 'Fail',
      code: code is String && code.isNotEmpty ? code : null,
      message: message is String ? message : null,
      retryable: error['retryable'] == true,
    );
  }

  factory RpcFailureCause.fromEffect(Json cause) {
    final tag = cause['_tag'];
    final error = cause['error'];
    if (tag == 'Fail' && error is Json) {
      return RpcFailureCause.fromError(error);
    }
    final message = tag == 'Die' ? cause['defect'] : error;
    return RpcFailureCause(
      tag: tag is String ? tag : 'unknown',
      message: message is String ? message : null,
    );
  }

  final String tag; // 'Die' | 'Fail' | 'Interrupt' | 'unknown'
  final String? code;
  final String? message;
  final bool retryable;

  bool get isInterrupt => tag == 'Interrupt';

  IceError toIceError({IceError? httpFallback}) {
    if (isInterrupt) return const IceError('请求已取消', code: 'interrupt');
    if (code == null && httpFallback != null) return httpFallback;
    final raw = message?.trim() ?? '';
    final label = switch (code) {
      'invalid_cursor' => '历史游标已失效',
      'permission_denied' => '当前配对缺少所需权限',
      'turn_active' => '当前已有活动轮次在运行，请改用排队发送',
      'request_resolved' => '该请求已在其他设备处理或已结束',
      'turn_ended' => '目标轮次已结束，无法插入或操作',
      'not_found' => '目标资源不存在或已被移除',
      _ =>
        httpFallback?.message ?? (raw.isEmpty ? '服务器拒绝了操作' : preview(raw, 180)),
    };
    final status =
        httpFallback?.status ??
        switch (code) {
          'permission_denied' => 403,
          'not_found' => 404,
          _ => null,
        };
    return IceError(
      label,
      code: code ?? 'rpc_failure',
      status: status,
      retry: retryable || httpFallback?.retry == true,
    );
  }
}

enum FrameKind { chunk, success, failure, pong, unknown }

class Frame {
  Frame(
    this.kind, {
    this.id = '',
    this.updates = const [],
    this.value,
    this.causes = const [],
  });

  final String id;
  final FrameKind kind;
  final List<Update> updates;
  final Object? value;
  final List<RpcFailureCause> causes;

  IceError get failure {
    if (causes.isEmpty) return const IceError('服务器拒绝了请求');
    return causes.first.toIceError();
  }

  static const Set<String> _shellSingleEventKinds = {
    'project.updated',
    'project.removed',
    'thread.updated',
    'thread.removed',
  };

  static Frame decode(String text, {String? topicTag}) {
    final data = jsonDecode(text) as Json;
    final id = data['requestId']?.toString() ?? '';
    switch (data['_tag']) {
      case 'Pong':
        return Frame(FrameKind.pong);
      case 'Chunk':
        final updates = <Update>[];
        for (final event in data['values'] as List) {
          if (event is! Json) continue;
          final kind = event['kind']?.toString();
          if (kind == 'synchronized') {
            updates.add(Synchronized());
          } else if (kind == 'snapshot-required') {
            updates.add(const SnapshotRequired());
          } else if (event['type'] == 'snapshot' && event['config'] is Json) {
            if (event['version'] != 1) throw const IceError('不支持此配置版本');
            final config = event['config'] as Json;
            updates.add(
              Configuration.fromConfigJson(
                event['threadSnapshotPagination'] == true
                    ? {...config, 'threadSnapshotPagination': true}
                    : config,
              ),
            );
          } else if (event['type'] == 'providerStatuses' &&
              event['payload'] is Json) {
            if (event['version'] == 1) {
              updates.add(
                ProviderStatusesUpdate.fromJson(event['payload'] as Json),
              );
            }
          } else if (kind == 'snapshot' && event['snapshot'] is Json) {
            updates.add(
              Shell(
                event['snapshot'] as Json,
                epoch: event['epoch']?.toString(),
              ),
            );
          } else if (kind == 'snapshot' && event['projection'] is Json) {
            updates.add(Transcript(event));
          } else if (kind == 'delta') {
            if (topicTag == 'orchestration.subscribeShell') {
              updates.add(ShellDelta.fromJson(event));
            } else if (topicTag == 'orchestration.subscribeThread') {
              updates.add(ThreadDelta.fromJson(event));
            } else {
              final rawChanges = event['changes'] as List? ?? const [];
              Json? firstChange;
              for (final item in rawChanges) {
                if (item is Json) {
                  firstChange = item;
                  break;
                }
              }
              final firstKind = firstChange?['kind']?.toString();
              final isShellChange =
                  firstKind != null &&
                  _shellSingleEventKinds.contains(firstKind);
              final isThreadDelta =
                  event['threadId'] is String ||
                  (!isShellChange && firstChange?['type'] is String);
              updates.add(
                isThreadDelta
                    ? ThreadDelta.fromJson(event)
                    : ShellDelta.fromJson(event),
              );
            }
          } else if (kind != null && _shellSingleEventKinds.contains(kind)) {
            updates.add(ShellDelta.fromSingleEvent(event));
          } else if (kind == 'event' && event['event'] is Json) {
            updates.add(ThreadDelta.fromSingleEvent(event));
          }
        }
        return Frame(FrameKind.chunk, id: id, updates: updates);
      case 'Exit':
        final exit = data['exit'] as Json;
        if (exit['_tag'] == 'Success') {
          return Frame(FrameKind.success, id: id, value: exit['value']);
        }
        final cause = exit['_tag'] == 'Failure' ? exit['cause'] : null;
        final parsedCauses = [
          for (final entry in cause is List ? cause : [cause])
            if (entry is Json) RpcFailureCause.fromEffect(entry),
        ];
        return Frame(
          FrameKind.failure,
          id: id,
          value: [for (final entry in parsedCauses) entry.tag],
          causes: parsedCauses,
        );
      default:
        return Frame(FrameKind.unknown);
    }
  }
}

// Only the compact result crosses back to the UI isolate.
Future<Frame> decodeLargeFrame(String text, {String? topicTag}) =>
    runOffMainThread(() => Frame.decode(text, topicTag: topicTag));
