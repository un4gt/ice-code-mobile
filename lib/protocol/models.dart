import 'session.dart';

bool sameList<T>(List<T>? a, List<T>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

DateTime? parseInstant(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toUtc() : null;

class ModelOptionValue {
  const ModelOptionValue({required this.id, required this.value});
  final String id;
  final Object? value;

  factory ModelOptionValue.fromJson(Json json) =>
      ModelOptionValue(id: json['id']?.toString() ?? '', value: json['value']);

  Json toJson() => {'id': id, 'value': value};

  @override
  bool operator ==(Object other) =>
      other is ModelOptionValue && other.id == id && other.value == value;

  @override
  int get hashCode => Object.hash(id, value);
}

class ModelConfigInfo {
  const ModelConfigInfo({
    required this.instanceId,
    required this.model,
    this.options = const [],
  });

  final String instanceId;
  final String model;
  final List<ModelOptionValue> options;

  factory ModelConfigInfo.fromJson(Object? raw) {
    if (raw is! Json) {
      return const ModelConfigInfo(instanceId: '', model: '');
    }
    final rawOptions = raw['options'];
    final parsed = <ModelOptionValue>[];
    if (rawOptions is List) {
      for (final item in rawOptions) {
        if (item is Json && item['id'] is String) {
          parsed.add(ModelOptionValue.fromJson(item));
        }
      }
    } else if (rawOptions is Json) {
      for (final entry in rawOptions.entries) {
        parsed.add(ModelOptionValue(id: entry.key, value: entry.value));
      }
    }
    return ModelConfigInfo(
      instanceId:
          (raw['instanceId'] ?? raw['provider'])?.toString().trim() ?? '',
      model: raw['model']?.toString().trim() ?? '',
      options: parsed,
    );
  }

  String? get reasoningEffort {
    for (final opt in options) {
      if ((opt.id == 'reasoningEffort' || opt.id == 'reasoning_effort') &&
          opt.value is String) {
        final text = (opt.value as String).trim();
        if (text.isNotEmpty) return text;
      }
    }
    return null;
  }

  bool get isFast {
    for (final opt in options) {
      if (opt.id == 'fastMode' && opt.value == true) return true;
      if (opt.id == 'serviceTier' &&
          (opt.value == 'fast' || opt.value == 'priority')) {
        return true;
      }
    }
    return false;
  }

  ModelConfigInfo copyWith({
    String? instanceId,
    String? model,
    List<ModelOptionValue>? options,
  }) => ModelConfigInfo(
    instanceId: instanceId ?? this.instanceId,
    model: model ?? this.model,
    options: options ?? this.options,
  );

  ModelConfigInfo withOption(String id, Object? value) {
    const speedKeys = {'fastMode', 'serviceTier'};
    final replacedKeys = speedKeys.contains(id) ? speedKeys : {id};
    final next = [
      for (final item in options)
        if (!replacedKeys.contains(item.id)) item,
      if (value != null) ModelOptionValue(id: id, value: value),
    ];
    return copyWith(options: next);
  }

  Json toJson() => {
    'instanceId': instanceId,
    'model': model,
    'options': [for (final opt in options) opt.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is ModelConfigInfo &&
      other.instanceId == instanceId &&
      other.model == model &&
      sameList(other.options, options);

  @override
  int get hashCode => Object.hash(instanceId, model, Object.hashAll(options));
}

class OptionChoice {
  const OptionChoice({
    required this.id,
    required this.label,
    this.isDefault = false,
  });

  final String id;
  final String label;
  final bool isDefault;

  factory OptionChoice.fromJson(Json json) => OptionChoice(
    id: json['id']?.toString() ?? '',
    label: json['label']?.toString() ?? json['id']?.toString() ?? '',
    isDefault: json['isDefault'] == true,
  );
}

class ModelOptionDescriptor {
  const ModelOptionDescriptor({
    required this.id,
    required this.type,
    required this.label,
    this.options = const [],
    this.currentValue,
  });

  final String id;
  final String type; // 'select' | 'boolean'
  final String label;
  final List<OptionChoice> options;
  final Object? currentValue;

  Object? get defaultValue =>
      currentValue ??
      options.where((choice) => choice.isDefault).firstOrNull?.id;

  // Keep the wire value advertised by this model. A service tier can also
  // describe unrelated options, so only expose the switch for a known pair.
  Object? get fastValue {
    if (id == 'fastMode' && type == 'boolean') return true;
    if (id != 'serviceTier' || type != 'select') return null;
    final tiers = options.map((choice) => choice.id).toSet();
    if (!tiers.contains('default')) return null;
    if (defaultValue == 'fast' && tiers.contains('fast')) return 'fast';
    if (tiers.contains('priority')) return 'priority';
    return tiers.contains('fast') ? 'fast' : null;
  }

  Object get standardValue => id == 'fastMode' ? false : 'default';

  bool get defaultsToFast => fastValue != null && defaultValue == fastValue;

  factory ModelOptionDescriptor.fromJson(Json json) => ModelOptionDescriptor(
    id: json['id']?.toString() ?? '',
    type: json['type']?.toString() ?? 'select',
    label: json['label']?.toString() ?? json['id']?.toString() ?? '',
    options: [
      for (final item in json['options'] as List? ?? const [])
        if (item is Json) OptionChoice.fromJson(item),
    ],
    currentValue: json['currentValue'],
  );
}

class ProviderModelCatalog {
  const ProviderModelCatalog({
    required this.slug,
    required this.name,
    this.isDefault = false,
    this.isCustom = false,
    this.optionDescriptors = const [],
  });

  final String slug;
  final String name;
  final bool isDefault;
  final bool isCustom;
  final List<ModelOptionDescriptor> optionDescriptors;

  ModelOptionDescriptor? get speedOption =>
      optionDescriptors.where((option) => option.fastValue != null).firstOrNull;

  factory ProviderModelCatalog.fromJson(Json json) {
    final caps = json['capabilities'];
    final descriptors = caps is Json
        ? (caps['optionDescriptors'] as List? ?? const [])
        : const [];
    return ProviderModelCatalog(
      slug: json['slug']?.toString() ?? '',
      name: json['name']?.toString() ?? json['slug']?.toString() ?? '',
      isDefault: json['isDefault'] == true,
      isCustom: json['isCustom'] == true,
      optionDescriptors: [
        for (final item in descriptors)
          if (item is Json) ModelOptionDescriptor.fromJson(item),
      ],
    );
  }
}

class UsageWindowInfo {
  const UsageWindowInfo({
    required this.id,
    required this.label,
    required this.usedPercent,
    this.resetsAt,
    this.description,
  });

  final String id;
  final String label;
  final double usedPercent;
  final String? resetsAt;
  final String? description;

  factory UsageWindowInfo.fromJson(Json json) => UsageWindowInfo(
    id: json['id']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    usedPercent: (json['usedPercent'] as num).toDouble(),
    resetsAt: json['resetsAt'] as String?,
    description: json['description'] as String?,
  );
}

class ProviderCatalogInfo {
  const ProviderCatalogInfo({
    required this.instanceId,
    required this.driver,
    required this.displayName,
    required this.enabled,
    required this.installed,
    required this.status,
    required this.availability,
    required this.supportedRuntimeModes,
    required this.models,
    this.unavailableReason,
    this.usageCheckedAt,
    this.usageWindows = const [],
  });

  final String instanceId;
  final String driver;
  final String displayName;
  final bool enabled;
  final bool installed;
  final String status;
  final String availability;
  final List<String> supportedRuntimeModes;
  final List<ProviderModelCatalog> models;
  final String? unavailableReason;
  final DateTime? usageCheckedAt;
  final List<UsageWindowInfo> usageWindows;

  bool get isAvailable =>
      enabled && availability == 'available' && models.isNotEmpty;

  bool get supportsApprovalRequired =>
      supportedRuntimeModes.isEmpty ||
      supportedRuntimeModes.contains('approval-required');

  bool get supportsSteer =>
      const {'codex', 'opencode', 'pi', 'antigravity'}.contains(driver);

  ProviderModelCatalog? findModel(String slug) {
    for (final m in models) {
      if (m.slug == slug) return m;
    }
    return null;
  }

  factory ProviderCatalogInfo.fromJson(Json json) {
    final limits = json['usageLimits'];
    final windows = limits is Json
        ? (limits['windows'] as List? ?? const [])
        : const [];
    return ProviderCatalogInfo(
      instanceId: json['instanceId']?.toString() ?? '',
      driver: json['driver']?.toString() ?? 'codex',
      displayName: (json['displayName'] as String?)?.trim().isNotEmpty == true
          ? (json['displayName'] as String).trim()
          : (json['instanceId']?.toString() ?? 'Provider'),
      enabled: json['enabled'] != false,
      installed: json['installed'] == true,
      status: json['status']?.toString() ?? 'unknown',
      availability: json['availability']?.toString() ?? 'unavailable',
      supportedRuntimeModes: [
        for (final m in json['supportedRuntimeModes'] as List? ?? const [])
          m.toString(),
      ],
      models: [
        for (final m in json['models'] as List? ?? const [])
          if (m is Json) ProviderModelCatalog.fromJson(m),
      ],
      unavailableReason:
          (json['unavailableReason'] ?? json['message']) as String?,
      usageCheckedAt: limits is Json ? parseInstant(limits['checkedAt']) : null,
      usageWindows: [
        for (final w in windows)
          if (w is Json && w['usedPercent'] is num) UsageWindowInfo.fromJson(w),
      ],
    );
  }
}

class ServerEnvironmentInfo {
  const ServerEnvironmentInfo({
    required this.environmentId,
    required this.label,
    required this.serverVersion,
    required this.protocolVersion,
    this.os = 'unknown',
    this.arch = 'other',
    this.maxUploadBytes = 16 * 1024 * 1024,
  });

  final String environmentId;
  final String label;
  final String serverVersion;
  final int protocolVersion;
  final String os;
  final String arch;
  final int maxUploadBytes;

  factory ServerEnvironmentInfo.fromJson(Json json) {
    final platform = json['platform'];
    final caps = json['capabilities'];
    final fileAttachments = caps is Json ? caps['fileAttachments'] : null;
    final rawMax = fileAttachments is Json
        ? (fileAttachments['maxUploadBytes'] as num?)?.toInt()
        : null;
    final clampedMax = rawMax != null && rawMax > 0
        ? (rawMax < 16 * 1024 * 1024 ? rawMax : 16 * 1024 * 1024)
        : 16 * 1024 * 1024;
    return ServerEnvironmentInfo(
      environmentId: json['environmentId']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      serverVersion: json['serverVersion']?.toString() ?? '',
      protocolVersion:
          (json['orchestrationProtocolVersion'] as num?)?.toInt() ?? 0,
      os: platform is Json
          ? (platform['os']?.toString() ?? 'unknown')
          : 'unknown',
      arch: platform is Json
          ? (platform['arch']?.toString() ?? 'other')
          : 'other',
      maxUploadBytes: clampedMax,
    );
  }
}

String inferMimeTypeFromName(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot >= 0 ? name.substring(dot + 1).trim().toLowerCase() : '';
  return switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'pdf' => 'application/pdf',
    'json' => 'application/json',
    'md' || 'markdown' => 'text/markdown',
    'txt' ||
    'log' ||
    'csv' ||
    'dart' ||
    'rs' ||
    'ts' ||
    'tsx' ||
    'js' ||
    'py' => 'text/plain',
    _ => 'application/octet-stream',
  };
}

bool isImageFile(String path) =>
    inferMimeTypeFromName(path).startsWith('image/') ||
    path.trim().toLowerCase().endsWith('.bmp');

class AttachmentRef {
  const AttachmentRef({
    required this.id,
    required this.type,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
  });

  final String id;
  final String type; // 'image' | 'file'
  final String name;
  final String mimeType;
  final int sizeBytes;

  bool get isImage =>
      type == 'image' ||
      mimeType.toLowerCase().startsWith('image/') ||
      ((mimeType.isEmpty || mimeType == 'application/octet-stream') &&
          isImageFile(name));

  factory AttachmentRef.fromJson(Json json) => AttachmentRef(
    id: json['id']?.toString() ?? '',
    type: json['type']?.toString() ?? 'file',
    name: json['name']?.toString() ?? 'attachment',
    mimeType: json['mimeType']?.toString() ?? 'application/octet-stream',
    sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
  );

  Json toJson() => {
    'id': id,
    'type': type,
    'name': name,
    'mimeType': mimeType,
    'sizeBytes': sizeBytes,
  };

  @override
  bool operator ==(Object other) =>
      other is AttachmentRef &&
      other.id == id &&
      other.type == type &&
      other.name == name &&
      other.mimeType == mimeType &&
      other.sizeBytes == sizeBytes;

  @override
  int get hashCode => Object.hash(id, type, name, mimeType, sizeBytes);
}

class ProviderFailureInfo {
  const ProviderFailureInfo({
    required this.code,
    required this.stage,
    this.rpcCode,
  });

  final String code;
  final String stage;
  final int? rpcCode;

  factory ProviderFailureInfo.fromJson(Json json) => ProviderFailureInfo(
    code: json['code']?.toString() ?? 'unknown',
    stage: json['stage']?.toString() ?? 'unknown',
    rpcCode: (json['rpcCode'] as num?)?.toInt(),
  );

  String describe([String? fallbackError]) {
    final stageLabel = switch (stage) {
      'connect' => '连接模型服务',
      'new' => '创建会话',
      'resume' => '恢复会话',
      'configure' => '应用模型设置',
      'prompt' => '发送消息',
      _ => stage,
    };
    final action = switch (code) {
      'model_options_unavailable' ||
      'model_not_offered' => '当前模型不在可用列表中，请同步模型目录或切换模型',
      'reasoning_options_unavailable' ||
      'reasoning_not_offered' => '所选推理强度不受支持，请改用默认推理档位',
      'setting_not_applied' => '模型配置未能生效，请检查模型参数',
      'auth_required' => '模型实例需要登录认证，请回电脑端完成登录',
      'session_not_found' => '底层会话已失效，可尝试新建会话继续',
      'request_timeout' => '请求模型服务超时，请稍后重试',
      'agent_disconnected' => 'Agent 进程已断开，请检查主机状态后重试',
      'agent_error' => fallbackError ?? 'Agent 执行返回错误',
      _ => fallbackError ?? '模型服务异常（$code）',
    };
    return '[$stageLabel] $action';
  }

  @override
  bool operator ==(Object other) =>
      other is ProviderFailureInfo &&
      other.code == code &&
      other.stage == stage &&
      other.rpcCode == rpcCode;

  @override
  int get hashCode => Object.hash(code, stage, rpcCode);
}

class ContextUsageInfo {
  const ContextUsageInfo({
    required this.usedTokens,
    this.maxTokens,
    this.totalProcessedTokens,
    this.autoCompactThreshold,
  });

  final int usedTokens;
  final int? maxTokens;
  final int? totalProcessedTokens;
  final int? autoCompactThreshold;

  double? get ratio =>
      maxTokens != null && maxTokens! > 0 ? usedTokens / maxTokens! : null;

  factory ContextUsageInfo.fromJson(Json json) => ContextUsageInfo(
    usedTokens: (json['usedTokens'] as num?)?.toInt() ?? 0,
    maxTokens: (json['maxTokens'] as num?)?.toInt(),
    totalProcessedTokens: (json['totalProcessedTokens'] as num?)?.toInt(),
    autoCompactThreshold: (json['autoCompactThreshold'] as num?)?.toInt(),
  );

  @override
  bool operator ==(Object other) =>
      other is ContextUsageInfo &&
      other.usedTokens == usedTokens &&
      other.maxTokens == maxTokens;

  @override
  int get hashCode => Object.hash(usedTokens, maxTokens);
}

class ApprovalOption {
  const ApprovalOption({
    required this.decision,
    required this.label,
    this.warning,
  });
  final String decision;
  final String label;
  final String? warning;

  factory ApprovalOption.fromJson(Json json) => ApprovalOption(
    decision: json['decision']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    warning: json['warning']?.toString(),
  );

  @override
  bool operator ==(Object other) =>
      other is ApprovalOption &&
      other.warning == warning &&
      other.decision == decision &&
      other.label == label;

  @override
  int get hashCode => Object.hash(decision, label, warning);
}

class QuestionOption {
  const QuestionOption({
    required this.label,
    required this.value,
    this.description,
  });

  final String label;
  final String value;
  final String? description;

  factory QuestionOption.fromJson(Json json) {
    final label = json['label']?.toString() ?? '';
    final rawValue = json['value']?.toString().trim();
    final desc = json['description']?.toString().trim();
    return QuestionOption(
      label: label,
      value: rawValue != null && rawValue.isNotEmpty ? rawValue : label.trim(),
      description: desc != null && desc.isNotEmpty && desc != label
          ? desc
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is QuestionOption &&
      other.label == label &&
      other.value == value &&
      other.description == description;

  @override
  int get hashCode => Object.hash(label, value, description);
}

class UserInputQuestion {
  const UserInputQuestion({
    required this.id,
    required this.header,
    required this.question,
    this.optional = false,
    this.multiSelect = false,
    this.allowCustom = false,
    this.options = const [],
  });

  final String id;
  final String header;
  final String question;
  final bool optional;
  final bool multiSelect;
  final bool allowCustom;
  final List<QuestionOption> options;

  factory UserInputQuestion.fromJson(Json json, int fallbackIndex) {
    final opts = [
      for (final item in json['options'] as List? ?? const [])
        if (item is Json) QuestionOption.fromJson(item),
    ];
    return UserInputQuestion(
      id: json['id']?.toString().trim().isNotEmpty == true
          ? json['id'].toString().trim()
          : 'q$fallbackIndex',
      header: json['header']?.toString() ?? '',
      question: json['question']?.toString() ?? '',
      optional: json['optional'] == true,
      multiSelect: json['multiSelect'] == true || json['isMultiSelect'] == true,
      allowCustom:
          opts.isEmpty ||
          json['isOther'] == true ||
          json['allowCustom'] == true ||
          json['freeText'] == true,
      options: opts,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is UserInputQuestion &&
      other.id == id &&
      other.header == header &&
      other.question == question &&
      other.optional == optional &&
      other.multiSelect == multiSelect &&
      other.allowCustom == allowCustom &&
      sameList(other.options, options);

  @override
  int get hashCode => Object.hash(
    id,
    header,
    question,
    optional,
    multiSelect,
    allowCustom,
    Object.hashAll(options),
  );
}

class RuntimeRequestInfo {
  const RuntimeRequestInfo({
    required this.id,
    required this.kind,
    required this.status,
    required this.capabilityType,
    this.threadId,
    this.runId,
    this.userOnly = false,
    this.decision,
    this.answers,
    this.providerSessionId,
    this.createdAt,
    this.resolvedAt,
  });

  final String id;
  final String kind;
  final String status;
  final String capabilityType; // 'live' | 'message' | 'not_resumable' | ...
  final String? threadId;
  final String? runId;
  final bool userOnly;
  final String? decision;
  final Json? answers;
  final String? providerSessionId;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  bool get isPending => status == 'pending';
  bool get isRespondable =>
      isPending &&
      !userOnly &&
      (capabilityType == 'live' ||
          (kind == 'user_input' && capabilityType == 'message'));

  factory RuntimeRequestInfo.fromJson(Json json) {
    final cap = json['responseCapability'];
    final response = json['response'];
    final answers = response is Json ? response['answers'] : json['answers'];
    return RuntimeRequestInfo(
      threadId: json['threadId']?.toString(),
      runId: json['runId']?.toString(),
      userOnly: json['userOnly'] == true,
      decision: (response is Json ? response['decision'] : json['decision'])
          ?.toString(),
      answers: answers is Json ? answers : null,
      id: json['id']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'unknown',
      status: json['status']?.toString() ?? 'unknown',
      capabilityType: cap is Json
          ? (cap['type']?.toString() ?? 'unknown')
          : (cap?.toString() ?? 'unknown'),
      providerSessionId: cap is Json
          ? cap['providerSessionId'] as String?
          : null,
      createdAt: parseInstant(json['createdAt']),
      resolvedAt: parseInstant(json['resolvedAt']),
    );
  }
}

class ProjectedRun {
  const ProjectedRun({
    required this.id,
    required this.threadId,
    required this.ordinal,
    required this.providerInstanceId,
    required this.modelSelection,
    required this.runtimeMode,
    required this.interactionMode,
    required this.status,
    required this.userMessageId,
    this.queuePosition,
    this.queueHeld = false,
    this.stopRequested = false,
    this.freshContext = false,
    this.steerWhenReadyRunId,
    this.error,
    this.providerFailure,
    this.canRetryUnsent = false,
    this.diffTurnCount,
    this.contextUsage,
    this.requestedAt,
    this.startedAt,
    this.completedAt,
  });

  final String id;
  final String threadId;
  final int ordinal;
  final String providerInstanceId;
  final ModelConfigInfo modelSelection;
  final String runtimeMode;
  final String interactionMode;
  final String status;
  final String userMessageId;
  final int? queuePosition;
  final bool queueHeld;
  final bool stopRequested;
  final bool freshContext;
  final String? steerWhenReadyRunId;
  final String? error;
  final ProviderFailureInfo? providerFailure;
  final bool canRetryUnsent;
  final int? diffTurnCount;
  final ContextUsageInfo? contextUsage;
  final DateTime? requestedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;

  bool get isActive =>
      const {'starting', 'running', 'waiting', 'compacting'}.contains(status);

  bool get isQueued =>
      status == 'queued' || (status == 'idle' && queuePosition != null);

  bool get isFinished => const {
    'completed',
    'succeeded',
    'failed',
    'interrupted',
    'cancelled',
    'canceled',
    'stopped',
  }.contains(status);

  // A run can already carry a diff while tools or compaction are in progress.
  int? get finishedDiffTurnCount =>
      isFinished && (diffTurnCount ?? 0) > 0 ? diffTurnCount : null;

  factory ProjectedRun.fromJson(Json json) => ProjectedRun(
    id: json['id']?.toString() ?? '',
    threadId: json['threadId']?.toString() ?? '',
    ordinal: (json['ordinal'] as num?)?.toInt() ?? 0,
    providerInstanceId: json['providerInstanceId']?.toString() ?? '',
    modelSelection: ModelConfigInfo.fromJson(json['modelSelection']),
    runtimeMode: json['runtimeMode']?.toString() ?? 'approval-required',
    interactionMode: json['interactionMode']?.toString() ?? 'default',
    status: json['status']?.toString() ?? 'idle',
    userMessageId: json['userMessageId']?.toString() ?? '',
    queuePosition: (json['queuePosition'] as num?)?.toInt(),
    queueHeld: json['queueHeld'] == true,
    stopRequested: json['iceStopRequested'] == true,
    freshContext: json['freshContext'] == true,
    steerWhenReadyRunId: json['steerWhenReadyRunId'] as String?,
    error: json['error'] as String?,
    providerFailure: json['iceProviderFailure'] is Json
        ? ProviderFailureInfo.fromJson(json['iceProviderFailure'] as Json)
        : null,
    canRetryUnsent: json['iceCanRetryUnsent'] == true,
    diffTurnCount: (json['iceDiffTurnCount'] as num?)?.toInt(),
    contextUsage: json['iceContextUsage'] is Json
        ? ContextUsageInfo.fromJson(json['iceContextUsage'] as Json)
        : null,
    requestedAt: parseInstant(json['requestedAt']),
    startedAt: parseInstant(json['startedAt']),
    completedAt: parseInstant(json['completedAt']),
  );
}

class ProjectedMessage {
  const ProjectedMessage({
    required this.id,
    required this.threadId,
    required this.runId,
    required this.role,
    required this.text,
    this.attachments = const [],
    this.createdBy = 'user',
    this.creationSource = 'web',
    this.streaming = false,
    this.isDelegatedCompletion = false,
    this.context,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String threadId;
  final String runId;
  final String role;
  final String text;
  final List<AttachmentRef> attachments;
  final String createdBy;
  final String creationSource;
  final bool streaming;
  final bool isDelegatedCompletion;
  final Object? context;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isQueuePrompt =>
      role == 'user' &&
      !isDelegatedCompletion &&
      !id.startsWith('ice-task-completion:') &&
      (createdBy == 'user' ||
          createdBy == 'guest' ||
          (createdBy == 'agent' &&
              const {'cli', 'mcp', 'server'}.contains(creationSource)));

  bool get isEditableUserQueueMessage => isQueuePrompt && createdBy == 'user';

  ProjectedMessage copyWith({
    String? text,
    List<AttachmentRef>? attachments,
    bool? streaming,
    Object? context,
    DateTime? updatedAt,
  }) => ProjectedMessage(
    id: id,
    threadId: threadId,
    runId: runId,
    role: role,
    text: text ?? this.text,
    attachments: attachments ?? this.attachments,
    createdBy: createdBy,
    creationSource: creationSource,
    streaming: streaming ?? this.streaming,
    isDelegatedCompletion: isDelegatedCompletion,
    context: context ?? this.context,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  factory ProjectedMessage.fromJson(Json json) => ProjectedMessage(
    id: json['id']?.toString() ?? '',
    threadId: json['threadId']?.toString() ?? '',
    runId: json['runId']?.toString() ?? '',
    role: json['role']?.toString() ?? 'user',
    text: json['text']?.toString() ?? '',
    attachments: [
      for (final a in json['attachments'] as List? ?? const [])
        if (a is Json) AttachmentRef.fromJson(a),
    ],
    createdBy: json['createdBy']?.toString() ?? 'user',
    creationSource: json['creationSource']?.toString() ?? 'web',
    streaming: json['streaming'] == true,
    isDelegatedCompletion: json['delegatedCompletion'] != null,
    context: json['context'],
    createdAt: parseInstant(json['createdAt']),
    updatedAt: parseInstant(json['updatedAt']),
  );
}

class SubagentInfo {
  const SubagentInfo({
    required this.id,
    required this.origin,
    required this.status,
    this.runId,
    this.driver = 'codex',
    this.providerInstanceId = 'codex',
    this.childThreadId,
    this.parentSubagentId,
    this.nativePath = const [],
    this.title,
    this.prompt = '',
    this.result,
    this.error,
    this.model,
    this.startedAt,
    this.completedAt,
  });

  final String id;
  final String origin; // 'app_owned' | 'provider_native'
  final String status;
  final String? runId;
  final String driver;
  final String providerInstanceId;
  final String? childThreadId;
  final String? parentSubagentId;
  final List<String> nativePath;
  final String? title;
  final String prompt;
  final String? result;
  final String? error;
  final String? model;
  final DateTime? startedAt;
  final DateTime? completedAt;

  String get displayTitle => title != null && title!.trim().isNotEmpty
      ? title!.trim()
      : (prompt.trim().isNotEmpty
            ? prompt.trim()
            : '子任务 ${id.substring(0, id.length.clamp(0, 8))}');

  factory SubagentInfo.fromProjectedRecord(Json json) => SubagentInfo(
    id:
        (json['type'] == 'subagent' ? json['subagentId'] : null)?.toString() ??
        json['id']?.toString() ??
        '',
    origin: json['origin']?.toString() ?? 'app_owned',
    status: json['status']?.toString() ?? 'completed',
    runId: json['runId'] as String?,
    driver: json['driver']?.toString() ?? 'codex',
    providerInstanceId: json['providerInstanceId']?.toString() ?? 'codex',
    childThreadId: json['childThreadId'] as String?,
    title: json['title'] as String?,
    prompt: json['prompt']?.toString() ?? '',
    result: json['result'] as String?,
    error: json['error'] as String?,
    model: json['model'] as String?,
    startedAt: parseInstant(json['startedAt']),
    completedAt: parseInstant(json['completedAt']),
  );

  factory SubagentInfo.fromNativeIceSubagent(
    Json json, {
    List<String>? computedPath,
  }) {
    final id = json['id']?.toString() ?? '';
    return SubagentInfo(
      id: id,
      origin: 'provider_native',
      status: json['status']?.toString() ?? 'completed',
      parentSubagentId: json['parent'] as String?,
      nativePath: computedPath ?? (id.isNotEmpty ? [id] : const []),
      title: (json['title'] ?? json['role']) as String?,
      prompt: json['prompt']?.toString() ?? '',
      result: json['result'] as String?,
      error: json['error'] as String?,
      model: json['model'] as String?,
      startedAt: parseInstant(json['startedAt'] ?? json['started_at']),
      completedAt: parseInstant(json['completedAt'] ?? json['completed_at']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SubagentInfo &&
      other.id == id &&
      other.status == status &&
      other.childThreadId == childThreadId &&
      other.result == result &&
      other.error == error;

  @override
  int get hashCode => Object.hash(id, status, childThreadId, result, error);
}

class SignedAssetUrl {
  const SignedAssetUrl({
    required this.relativeUrl,
    required this.expiresAtMs,
    this.width,
    this.height,
  });

  final String relativeUrl;
  final int expiresAtMs;
  final int? width;
  final int? height;

  bool isExpired(DateTime now) =>
      now.millisecondsSinceEpoch + 15000 >= expiresAtMs;

  factory SignedAssetUrl.fromJson(Json json) {
    final dims = json['imageDimensions'];
    return SignedAssetUrl(
      relativeUrl: requiredId(json['relativeUrl']),
      expiresAtMs: (json['expiresAt'] as num).toInt(),
      width: dims is Json ? (dims['width'] as num?)?.toInt() : null,
      height: dims is Json ? (dims['height'] as num?)?.toInt() : null,
    );
  }
}

class TurnDiffResult {
  const TurnDiffResult({
    required this.threadId,
    required this.fromTurnCount,
    required this.toTurnCount,
    required this.diff,
    this.runId,
  });

  final String threadId;
  final int fromTurnCount;
  final int toTurnCount;
  final String diff;
  final String? runId;

  bool get isTruncated => diff.endsWith('\n\n[truncated]');

  factory TurnDiffResult.fromJson(Json json) => TurnDiffResult(
    threadId: json['threadId']?.toString() ?? '',
    fromTurnCount: (json['fromTurnCount'] as num?)?.toInt() ?? 0,
    toTurnCount: (json['toTurnCount'] as num?)?.toInt() ?? 0,
    diff: json['diff']?.toString() ?? '',
    runId: json['iceRunId'] as String?,
  );
}

class WorkspaceDirEntry {
  const WorkspaceDirEntry({required this.path, required this.kind});
  final String path;
  final String kind; // 'directory' | 'file'
  bool get isDirectory => kind == 'directory';

  String get name {
    final clean = path.replaceAll('\\', '/');
    final idx = clean.lastIndexOf('/');
    return idx >= 0 ? clean.substring(idx + 1) : clean;
  }

  factory WorkspaceDirEntry.fromJson(Json json) => WorkspaceDirEntry(
    path: json['path']?.toString() ?? '',
    kind: json['kind']?.toString() ?? 'file',
  );
}

class WorkspaceFilePreview {
  const WorkspaceFilePreview({
    required this.path,
    required this.text,
    required this.byteLen,
    required this.truncated,
    this.revision,
  });

  final String path;
  final String? text;
  final int byteLen;
  final bool truncated;
  final String? revision;

  bool get isBinary => text == null;

  factory WorkspaceFilePreview.fromJson(String path, Json json) =>
      WorkspaceFilePreview(
        path: path,
        text: json['text'] as String?,
        byteLen: (json['byteLen'] as num?)?.toInt() ?? 0,
        truncated: json['truncated'] == true,
        revision: json['revision'] as String?,
      );
}

class ThreadSearchMatch {
  const ThreadSearchMatch({
    required this.threadId,
    required this.projectId,
    required this.source,
    required this.snippet,
    required this.messageId,
    required this.createdAt,
    required this.hits,
  });

  final String threadId;
  final String projectId;
  final String source;
  final String snippet;
  final String messageId;
  final String createdAt;
  final int hits;

  factory ThreadSearchMatch.fromJson(Json json) => ThreadSearchMatch(
    threadId: json['threadId']?.toString() ?? '',
    projectId: json['projectId']?.toString() ?? '',
    source: json['source']?.toString() ?? 'assistant',
    snippet: json['snippet']?.toString() ?? '',
    messageId: json['messageId']?.toString() ?? '',
    createdAt: json['messageCreatedAt']?.toString() ?? '',
    hits: (json['hits'] as num?)?.toInt() ?? 1,
  );
}

class UsageBucketInfo {
  const UsageBucketInfo({
    required this.day,
    this.hourStart,
    required this.provider,
    required this.model,
    required this.uncachedInputTokens,
    required this.cachedInputTokens,
    required this.cacheCreationTokens,
    required this.outputTokens,
    required this.reasoningTokens,
    required this.costUsd,
    required this.cacheSavingsUsd,
    required this.records,
    required this.sessions,
  });

  final String day;
  final String? hourStart;
  final String provider;
  final String model;
  final int uncachedInputTokens;
  final int cachedInputTokens;
  final int cacheCreationTokens;
  final int outputTokens;
  final int reasoningTokens;
  final double costUsd;
  final double cacheSavingsUsd;
  final int records;
  final int sessions;

  int get totalTokens =>
      uncachedInputTokens +
      cachedInputTokens +
      cacheCreationTokens +
      outputTokens;

  factory UsageBucketInfo.fromJson(Json json) {
    final totals = json['totals'] as Json? ?? const {};
    return UsageBucketInfo(
      day: json['day']?.toString() ?? '',
      hourStart: json['hourStart'] as String?,
      provider: json['provider']?.toString() ?? '',
      model: json['model']?.toString() ?? '',
      uncachedInputTokens:
          (totals['uncachedInputTokens'] as num?)?.toInt() ?? 0,
      cachedInputTokens: (totals['cachedInputTokens'] as num?)?.toInt() ?? 0,
      cacheCreationTokens:
          (totals['cacheCreationTokens'] as num?)?.toInt() ?? 0,
      outputTokens: (totals['outputTokens'] as num?)?.toInt() ?? 0,
      reasoningTokens: (totals['reasoningTokens'] as num?)?.toInt() ?? 0,
      costUsd: (json['costUsd'] as num?)?.toDouble() ?? 0,
      cacheSavingsUsd: (json['cacheSavingsUsd'] as num?)?.toDouble() ?? 0,
      records: (json['records'] as num?)?.toInt() ?? 0,
      sessions: (json['sessions'] as num?)?.toInt() ?? 0,
    );
  }
}

class UsageSummaryResult {
  const UsageSummaryResult({
    required this.sinceDay,
    required this.untilDay,
    required this.timeZone,
    required this.buckets,
    required this.pricingStatus,
    required this.scanDurationMs,
  });

  final String sinceDay;
  final String untilDay;
  final String timeZone;
  final List<UsageBucketInfo> buckets;
  final String pricingStatus;
  final int scanDurationMs;

  int get totalTokens => buckets.fold(0, (sum, item) => sum + item.totalTokens);
  int get totalInputTokens => buckets.fold(
    0,
    (sum, item) =>
        sum +
        item.uncachedInputTokens +
        item.cachedInputTokens +
        item.cacheCreationTokens,
  );
  int get totalOutputTokens =>
      buckets.fold(0, (sum, item) => sum + item.outputTokens);
  double get totalCostUsd =>
      buckets.fold(0.0, (sum, item) => sum + item.costUsd);
  double get totalCacheSavingsUsd =>
      buckets.fold(0.0, (sum, item) => sum + item.cacheSavingsUsd);

  factory UsageSummaryResult.fromJson(Json json) {
    final pricing = json['pricing'];
    return UsageSummaryResult(
      sinceDay: json['sinceDay']?.toString() ?? '',
      untilDay: json['untilDay']?.toString() ?? '',
      timeZone: json['timeZone']?.toString() ?? 'UTC',
      buckets: [
        for (final b in json['buckets'] as List? ?? const [])
          if (b is Json) UsageBucketInfo.fromJson(b),
      ],
      pricingStatus: pricing is Json
          ? (pricing['status']?.toString() ?? 'unavailable')
          : 'unavailable',
      scanDurationMs: (json['scanDurationMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class SubagentTurnView {
  const SubagentTurnView({
    required this.id,
    required this.prompt,
    required this.status,
    this.activities = const [],
    this.replies = const [],
    this.error,
  });

  final String id;
  final String prompt;
  final String status;
  final List<({String kind, String title, String? detail, String status})>
  activities;
  final List<String> replies;
  final String? error;
}

/// Decodes the Rust `ice::orchestration::Thread` returned by
/// `orchestration.getSubagentThread`.
class NativeSubagentThread {
  const NativeSubagentThread({
    required this.id,
    required this.title,
    required this.model,
    required this.turns,
    this.children = const [],
  });

  final String id;
  final String title;
  final String model;
  final List<SubagentTurnView> turns;
  final List<SubagentInfo> children;

  factory NativeSubagentThread.fromJson(
    Json json, {
    List<String> parentPath = const [],
  }) {
    final id = json['id']?.toString() ?? '';
    final modelObj = json['model'];
    final modelName = modelObj is Json
        ? (modelObj['model']?.toString() ?? '')
        : '';
    final turns = <SubagentTurnView>[];
    for (final rawRun in json['runs'] as List? ?? const []) {
      if (rawRun is! Json) continue;
      final acts =
          <({String kind, String title, String? detail, String status})>[];
      for (final act in rawRun['activities'] as List? ?? const []) {
        if (act is! Json) continue;
        acts.add((
          kind: act['kind']?.toString() ?? 'tool',
          title: act['title']?.toString() ?? '',
          detail: act['detail'] as String?,
          status: act['status']?.toString() ?? 'completed',
        ));
      }
      final replies = <String>[
        for (final r in rawRun['replies'] as List? ?? const [])
          if (r is Json && (r['text'] as String?)?.isNotEmpty == true)
            r['text'] as String,
      ];
      turns.add(
        SubagentTurnView(
          id: rawRun['id']?.toString() ?? '',
          prompt: rawRun['prompt']?.toString() ?? '',
          status: rawRun['status']?.toString() ?? 'completed',
          activities: acts,
          replies: replies,
          error: rawRun['error'] as String?,
        ),
      );
    }
    final children = <SubagentInfo>[
      for (final rawChild in json['subagents'] as List? ?? const [])
        if (rawChild is Json && (rawChild['id']?.toString() ?? '').isNotEmpty)
          SubagentInfo.fromNativeIceSubagent(
            rawChild,
            computedPath: [...parentPath, rawChild['id'].toString()],
          ),
    ];
    return NativeSubagentThread(
      id: id,
      title: json['title']?.toString() ?? '子代理会话',
      model: modelName,
      turns: turns,
      children: children,
    );
  }
}
