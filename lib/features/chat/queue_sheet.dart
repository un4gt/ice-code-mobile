import 'package:flutter/material.dart';

import '../../connection/connection.dart';
import '../../data/local_store.dart';
import '../../protocol/snapshots.dart';
import '../attachments/attachment_picker.dart';

/// Queue inspection & actions sheet (T3 `ThreadQueueControl` reference):
/// - View queued user messages;
/// - Cancel individual queued run (`queued-run.cancel`);
/// - Start immediately when idle (`queued-run.start`);
/// - M2: Edit queued message preserving untouched attachments & context (`queued-run.edit`);
/// - M2: Promote queued message to steer active run (`queued-message.promote-to-steer`).
class ThreadQueueSheet extends StatefulWidget {
  const ThreadQueueSheet({
    super.key,
    required this.connection,
    required this.threadId,
    required this.generation,
    required this.targetRunId,
  });

  final Connection connection;
  final String threadId;
  final int generation;
  final String? targetRunId;

  @override
  State<ThreadQueueSheet> createState() => _ThreadQueueSheetState();
}

class _ThreadQueueSheetState extends State<ThreadQueueSheet> {
  String? _busyRunId;

  bool get _isCurrent =>
      widget.connection.generation == widget.generation &&
      widget.connection.threadId == widget.threadId &&
      widget.connection.workspace.detail.value?.threadId == widget.threadId;

  Future<void> _editQueued(
    BuildContext context,
    ProjectedRun run,
    ProjectedMessage? msg,
  ) async {
    final controller = TextEditingController(text: msg?.text ?? '');
    final keptAttachments = List<AttachmentRef>.from(
      msg?.attachments ?? const <AttachmentRef>[],
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('编辑排队消息'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  minLines: 2,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    hintText: '修改排队消息内容…',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (keptAttachments.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final att in keptAttachments)
                        InputChip(
                          label: Text(att.name),
                          onDeleted: () => setModalState(() {
                            keptAttachments.removeWhere((a) => a.id == att.id);
                          }),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存修改'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || saved != true || !_isCurrent) return;
    setState(() => _busyRunId = run.id);
    try {
      await widget.connection.editQueuedRun(
        targetThreadId: widget.threadId,
        runId: run.id,
        text: controller.text,
        attachments: keptAttachments,
        context: msg?.context,
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busyRunId = null);
    }
  }

  Future<void> _runAction(
    BuildContext context,
    String runId,
    Future<void> Function() action,
  ) async {
    if (!_isCurrent || _busyRunId != null) return;
    setState(() => _busyRunId = runId);
    try {
      await action();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busyRunId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.connection,
        widget.connection.workspace.detail,
      ]),
      builder: (context, _) {
        if (!_isCurrent) {
          final route = ModalRoute.of(context);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && route != null && route.isCurrent && !_isCurrent) {
              Navigator.of(context).pop();
            }
          });
          return const SizedBox.shrink();
        }
        final detail = widget.connection.workspace.detail.value!;
        final queued = detail.queuedRuns;
        final activeRun = detail.activeRun;
        final canOperate = widget.connection.canOperate;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.queue_rounded, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      '排队中的消息 (${queued.length})',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                if (detail.queueHeld) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      '当前队列已暂停，不会自动投递。若当前无活动轮次，可手动点击“立即启动”。',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                if (queued.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        '队列中暂无等待发送的消息',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: queued.length,
                      separatorBuilder: (_, _) => const Divider(height: 16),
                      itemBuilder: (context, index) {
                        final run = queued[index];
                        final msg = detail.messages[run.userMessageId];
                        final busy = _busyRunId != null;
                        final canStartNow = canOperate && activeRun == null;
                        final canPromoteSteer =
                            canOperate &&
                            activeRun != null &&
                            activeRun.id == widget.targetRunId &&
                            detail.canPromoteToSteer(run, activeRun.id);

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.primaryContainer,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '#${run.queuePosition ?? (index + 1)}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: colors.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    msg?.text.trim().isNotEmpty == true
                                        ? msg!.text.trim()
                                        : '（仅附件消息）',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                ),
                              ],
                            ),
                            if (msg != null && msg.attachments.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                '含 ${msg.attachments.length} 个附件：${msg.attachments.map((a) => a.name).join(', ')}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                            if (canOperate) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                children: [
                                  if (canStartNow)
                                    FilledButton.tonal(
                                      onPressed: busy
                                          ? null
                                          : () => _runAction(
                                              context,
                                              run.id,
                                              () => widget.connection
                                                  .startQueuedRun(
                                                    targetThreadId:
                                                        widget.threadId,
                                                    runId: run.id,
                                                  ),
                                            ),
                                      child: const Text('立即启动'),
                                    ),
                                  if (canPromoteSteer)
                                    FilledButton.tonal(
                                      onPressed: busy
                                          ? null
                                          : () => _runAction(
                                              context,
                                              run.id,
                                              () => widget.connection
                                                  .promoteQueuedToSteer(
                                                    targetThreadId:
                                                        widget.threadId,
                                                    queuedRunId: run.id,
                                                    targetRunId: activeRun.id,
                                                  ),
                                            ),
                                      child: const Text('插入当前轮'),
                                    ),
                                  if (msg?.isEditableUserQueueMessage == true)
                                    OutlinedButton(
                                      onPressed: busy
                                          ? null
                                          : () =>
                                                _editQueued(context, run, msg),
                                      child: const Text('编辑'),
                                    ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: colors.error,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => _runAction(
                                            context,
                                            run.id,
                                            () => widget.connection
                                                .cancelQueuedRun(
                                                  targetThreadId:
                                                      widget.threadId,
                                                  runId: run.id,
                                                ),
                                          ),
                                    child: const Text('取消排队'),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// New conversation creation page inside an existing project (`launchThread`),
/// with real server model catalog selection & M2 `optionDescriptors`.
class NewTaskPage extends StatefulWidget {
  const NewTaskPage({
    super.key,
    required this.connection,
    this.initialProjectId,
    this.onCreated,
  });

  final Connection connection;
  final String? initialProjectId;
  final ValueChanged<String>? onCreated;

  @override
  State<NewTaskPage> createState() => _NewTaskPageState();
}

class _NewTaskPageState extends State<NewTaskPage> {
  final _textController = TextEditingController();
  String? _projectId;
  ModelConfigInfo? _modelSelection;
  bool _launching = false;
  bool _refreshingCatalog = false;
  String? _error;

  String get _draftKey =>
      draftKeyForNewTask(_projectId ?? 'default', 'composer');

  @override
  void initState() {
    super.initState();
    final shell = widget.connection.workspace.directory.value;
    final projects = shell?.projects.values.toList() ?? const <Project>[];
    _projectId =
        widget.initialProjectId ??
        (projects.isNotEmpty ? projects.first.id : null);
    _syncDefaults();
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _syncDefaults() {
    final conn = widget.connection;
    final draft = conn.draftFor(_draftKey);
    if (_textController.text != draft.text) {
      _textController.text = draft.text;
    }
    if (draft.modelSelection != null &&
        draft.modelSelection!.model.isNotEmpty) {
      _modelSelection = draft.modelSelection;
      return;
    }
    final shell = conn.workspace.directory.value;
    final project = _projectId != null ? shell?.projects[_projectId] : null;
    final providers = conn.workspace.config.value?.providers ?? const [];
    final available = providers.where((p) => p.isAvailable).toList();

    if (project?.defaultModelSelection != null &&
        project!.defaultModelSelection!.model.isNotEmpty) {
      final def = project.defaultModelSelection!;
      final matchesAvailable = available.any(
        (p) =>
            p.instanceId == def.instanceId &&
            p.models.any((m) => m.slug == def.model),
      );
      if (matchesAvailable || available.isEmpty) {
        _modelSelection = def;
        return;
      }
    }
    if (available.isNotEmpty) {
      final inst = available.first;
      final defModel = inst.models.firstWhere(
        (m) => m.isDefault,
        orElse: () => inst.models.first,
      );
      _modelSelection = ModelConfigInfo(
        instanceId: inst.instanceId,
        model: defModel.slug,
      );
    }
  }

  Future<void> _refreshCatalog() async {
    setState(() {
      _refreshingCatalog = true;
      _error = null;
    });
    try {
      await widget.connection.refreshProviders();
      if (mounted) {
        setState(() {
          _refreshingCatalog = false;
          _syncDefaults();
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _refreshingCatalog = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _launch() async {
    final pid = _projectId;
    final model = _modelSelection;
    if (pid == null) {
      setState(() => _error = '请先选择一个已有项目');
      return;
    }
    if (model == null || model.model.isEmpty) {
      setState(() => _error = '当前环境无可用模型，请刷新目录或回电脑端配置 Provider');
      return;
    }
    setState(() {
      _launching = true;
      _error = null;
    });
    try {
      final createdId = await widget.connection.createNewThread(
        projectId: pid,
        draftKey: _draftKey,
        modelSelection: model,
      );
      if (!mounted) return;
      if (widget.onCreated != null) {
        widget.onCreated!(createdId);
      } else {
        Navigator.of(context).pop(createdId);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _launching = false;
          _error = error.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = widget.connection;
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        conn,
        conn.workspace.directory,
        conn.workspace.config,
      ]),
      builder: (context, _) {
        final shell = conn.workspace.directory.value;
        final projects = shell?.projects.values.toList() ?? const <Project>[];
        final providers =
            conn.workspace.config.value?.providers ??
            const <ProviderCatalogInfo>[];
        final availableProviders = providers
            .where((p) => p.isAvailable)
            .toList();
        final draft = conn.draftFor(_draftKey);

        ProviderCatalogInfo? activeProvider;
        ProviderModelCatalog? activeCatalogModel;
        if (_modelSelection != null) {
          activeProvider = availableProviders
              .where((p) => p.instanceId == _modelSelection!.instanceId)
              .firstOrNull;
          activeCatalogModel = activeProvider?.findModel(
            _modelSelection!.model,
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('新建会话'),
            actions: [
              IconButton(
                tooltip: '刷新模型目录',
                onPressed: _refreshingCatalog ? null : _refreshCatalog,
                icon: _refreshingCatalog
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '所属项目',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: projects.any((p) => p.id == _projectId)
                            ? _projectId
                            : null,
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: colors.surfaceContainer,
                          border: OutlineInputBorder(
                            borderSide: BorderSide.none,
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        items: [
                          for (final p in projects)
                            DropdownMenuItem(value: p.id, child: Text(p.title)),
                        ],
                        onChanged: _launching
                            ? null
                            : (next) {
                                setState(() {
                                  _projectId = next;
                                  _syncDefaults();
                                });
                              },
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          const Text(
                            '模型与实例',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '权限：需审批 (approval-required)',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (availableProviders.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                color: colors.onSurfaceVariant,
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  '服务器尚未返回已就绪的模型目录。请点击右上角刷新，或在电脑端检查 Provider 登录状态。',
                                  style: TextStyle(fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        ModelPicker(
                          providers: availableProviders,
                          selection: _modelSelection,
                          onChanged: _launching
                              ? null
                              : (next) {
                                  setState(() => _modelSelection = next);
                                  conn.updateDraft(
                                    _draftKey,
                                    (c) => c.copyWith(modelSelection: next),
                                  );
                                },
                        ),

                      // M2: Dynamic model optionDescriptors (reasoningEffort / serviceTier / fastMode)
                      if (activeCatalogModel != null &&
                          activeCatalogModel.optionDescriptors.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        for (final desc
                            in activeCatalogModel.optionDescriptors) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: ModelOptionControl(
                              descriptor: desc,
                              selection: _modelSelection!,
                              onChanged: (updated) {
                                setState(() => _modelSelection = updated);
                                conn.updateDraft(
                                  _draftKey,
                                  (c) => c.copyWith(modelSelection: updated),
                                );
                              },
                            ),
                          ),
                        ],
                      ],

                      const SizedBox(height: 16),
                      const Text(
                        '首条指令',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('new-task-input'),
                        controller: _textController,
                        enabled: !_launching,
                        minLines: 4,
                        maxLines: 10,
                        onChanged: (value) => conn.updateDraft(
                          _draftKey,
                          (c) => c.copyWith(
                            text: value,
                            modelSelection: _modelSelection,
                          ),
                        ),
                        decoration: InputDecoration(
                          hintText: '交代任务目标（草稿会自动加密保存在本机）…',
                          filled: true,
                          fillColor: colors.surfaceContainer,
                          border: OutlineInputBorder(
                            borderSide: BorderSide.none,
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      if (draft.attachments.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ComposerAttachmentStrip(
                          connection: conn,
                          draftKey: _draftKey,
                          attachments: draft.attachments,
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Text(_error!, style: TextStyle(color: colors.error)),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: _launching
                                ? null
                                : () => pickAttachmentsForDraft(
                                    context: context,
                                    connection: conn,
                                    draftKey: _draftKey,
                                    imagesOnly: true,
                                  ),
                            icon: const Icon(Icons.image_outlined, size: 18),
                            label: const Text('图片'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _launching
                                ? null
                                : () => pickAttachmentsForDraft(
                                    context: context,
                                    connection: conn,
                                    draftKey: _draftKey,
                                    imagesOnly: false,
                                  ),
                            icon: const Icon(
                              Icons.attach_file_rounded,
                              size: 18,
                            ),
                            label: const Text('文件'),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            key: const ValueKey('launch-thread-btn'),
                            onPressed: _launching || !conn.canOperate
                                ? null
                                : _launch,
                            icon: const Icon(Icons.send_rounded, size: 18),
                            label: Text(_launching ? '正在启动…' : '创建并发送'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class ModelPicker extends StatelessWidget {
  const ModelPicker({
    super.key,
    required this.providers,
    required this.selection,
    required this.onChanged,
  });

  final List<ProviderCatalogInfo> providers;
  final ModelConfigInfo? selection;
  final ValueChanged<ModelConfigInfo>? onChanged;

  @override
  Widget build(BuildContext context) {
    final current = selection;
    final available =
        current != null &&
        providers.any(
          (provider) =>
              provider.instanceId == current.instanceId &&
              provider.findModel(current.model) != null,
        );
    return DropdownButtonFormField<(String, String)>(
      initialValue: available ? (current.instanceId, current.model) : null,
      hint: current == null ? null : Text(current.model),
      isExpanded: true,
      decoration: InputDecoration(
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainer,
        border: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      items: [
        for (final provider in providers)
          for (final model in provider.models)
            DropdownMenuItem(
              value: (provider.instanceId, model.slug),
              child: Text(
                '${provider.displayName} · ${model.name}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
      ],
      onChanged: onChanged == null
          ? null
          : (value) {
              if (value == null) return;
              if (value == (current?.instanceId, current?.model)) return;
              onChanged!(
                ModelConfigInfo(instanceId: value.$1, model: value.$2),
              );
            },
    );
  }
}

class ModelOptionControl extends StatelessWidget {
  const ModelOptionControl({
    super.key,
    required this.descriptor,
    required this.selection,
    required this.onChanged,
  });

  final ModelOptionDescriptor descriptor;
  final ModelConfigInfo selection;
  final ValueChanged<ModelConfigInfo> onChanged;

  @override
  Widget build(BuildContext context) {
    final currentOpt = selection.options
        .where((o) => o.id == descriptor.id)
        .firstOrNull;
    final currentVal = currentOpt?.value ?? descriptor.currentValue;

    if (descriptor.type == 'boolean') {
      return SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(descriptor.label, style: const TextStyle(fontSize: 14)),
        value: currentVal == true,
        onChanged: (next) =>
            onChanged(selection.withOption(descriptor.id, next)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          descriptor.label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final choice in descriptor.options)
              ChoiceChip(
                label: Text(choice.label),
                selected:
                    currentVal?.toString() == choice.id ||
                    (currentVal == null && choice.isDefault),
                onSelected: (_) =>
                    onChanged(selection.withOption(descriptor.id, choice.id)),
              ),
          ],
        ),
      ],
    );
  }
}
