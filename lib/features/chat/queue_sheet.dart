import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../connection/connection.dart';
import '../../data/local_store.dart';
import '../../protocol/snapshots.dart';
import '../../widgets/ice_filter_popover.dart';
import '../../widgets/ice_picker.dart';
import '../../widgets/model_catalog_sheet.dart';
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
        final canOperate = widget.connection.canOperateThread;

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
    _restoreDraftText();
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _restoreDraftText() {
    _textController.text = widget.connection.draftFor(_draftKey).text;
  }

  Future<void> _refreshCatalog() async {
    final connection = widget.connection;
    final generation = connection.generation;
    setState(() {
      _refreshingCatalog = true;
      _error = null;
    });
    try {
      await connection.syncProviderCatalog();
    } catch (_) {
      if (mounted && generation == connection.generation) {
        setState(() => _error = '模型目录同步失败，已保留上次数据');
      }
    } finally {
      if (mounted) setState(() => _refreshingCatalog = false);
    }
  }

  Future<void> _launch(ModelConfigInfo? model) async {
    final pid = _projectId;
    if (pid == null) {
      setState(() => _error = '请先选择一个已有项目');
      return;
    }
    if (model == null || model.model.isEmpty) {
      setState(() => _error = '请先选择可用模型');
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
        conn.preferences,
      ]),
      builder: (context, _) {
        final shell = conn.workspace.directory.value;
        final projects = shell?.projects.values.toList() ?? const <Project>[];
        final catalog = conn.modelCatalog;
        final attachmentStyle = OutlinedButton.styleFrom(
          minimumSize: const Size(48, 50),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          textStyle: pickerTextStyle,
        );
        final providers = catalog.availableProviders('approval-required');
        final draft = conn.draftFor(_draftKey);
        final model =
            draft.modelSelection ??
            catalog.newThreadDefault(
              providers,
              shell?.projects[_projectId]?.defaultModelSelection,
            );
        final activeProvider = providers
            .where((provider) => provider.instanceId == model?.instanceId)
            .firstOrNull;
        final activeCatalogModel = model == null
            ? null
            : activeProvider?.findModel(model.model);
        final waitingForCatalog = catalog.config?.providers.isEmpty ?? true;
        final canLaunch =
            model != null &&
            (activeCatalogModel != null || waitingForCatalog) &&
            conn.canOperate &&
            !_launching;

        void selectModel(ModelConfigInfo selection) {
          conn.updateDraft(
            _draftKey,
            (draft) => draft.copyWith(modelSelection: selection),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('新建会话'),
            actions: [
              TextButton(
                onPressed: _refreshingCatalog || !conn.ready
                    ? null
                    : _refreshCatalog,
                child: Text(_refreshingCatalog ? '同步中…' : '同步模型目录'),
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
                      const IcePopoverHeader(title: '所属项目'),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        style: pickerTextStyle.copyWith(
                          color: colors.onSurface,
                        ),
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
                            DropdownMenuItem(
                              value: p.id,
                              child: Text(
                                p.title,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _launching
                            ? null
                            : (next) {
                                setState(() {
                                  _projectId = next;
                                  _restoreDraftText();
                                });
                              },
                      ),
                      const SizedBox(height: 18),
                      const IcePopoverHeader(title: '模型与推理设置'),
                      if (model != null)
                        ModelPicker(
                          connection: conn,
                          provider: activeProvider,
                          selection: model,
                          onChanged: _launching || providers.isEmpty
                              ? null
                              : selectModel,
                        )
                      else if (providers.isEmpty)
                        const Text('主机暂无可用模型')
                      else
                        const Text('所有模型均已隐藏，请在 Provider 设置中恢复'),
                      const SizedBox(height: 16),
                      const IcePopoverHeader(title: '首条指令'),
                      TextField(
                        style: pickerTextStyle.copyWith(
                          fontWeight: FontWeight.w400,
                        ),
                        key: const ValueKey('new-task-input'),
                        controller: _textController,
                        enabled: !_launching,
                        minLines: 4,
                        maxLines: 10,
                        onChanged: (value) => conn.updateDraft(
                          _draftKey,
                          (c) => c.copyWith(text: value, modelSelection: model),
                        ),
                        decoration: InputDecoration(
                          hintText: '交代任务目标…',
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
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            OutlinedButton.icon(
                              style: attachmentStyle,
                              onPressed: _launching || !conn.canOperate
                                  ? null
                                  : () => pickAttachmentsForDraft(
                                      context: context,
                                      connection: conn,
                                      draftKey: _draftKey,
                                    ),
                              icon: const Icon(
                                Icons.attach_file_rounded,
                                size: 18,
                              ),
                              label: const Text('添加附件'),
                            ),
                            FilledButton.icon(
                              key: const ValueKey('launch-thread-btn'),
                              onPressed: canLaunch
                                  ? () => _launch(model)
                                  : null,
                              icon: const Icon(Icons.send_rounded, size: 18),
                              label: Text(_launching ? '正在启动…' : '创建并发送'),
                            ),
                          ],
                        ),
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
    required this.connection,
    required this.provider,
    required this.selection,
    required this.onChanged,
    this.runtimeMode = 'approval-required',
  });

  final Connection connection;
  final ProviderCatalogInfo? provider;
  final ModelConfigInfo selection;
  final ValueChanged<ModelConfigInfo>? onChanged;
  final String runtimeMode;

  @override
  Widget build(BuildContext context) {
    final current = provider?.findModel(selection.model);
    final label = current?.name.isNotEmpty == true
        ? current!.name
        : selection.model;
    final instance = provider?.displayName ?? selection.instanceId;
    final change = onChanged;
    final shell = IceShellColors.of(context);
    return IcePickerGroup(
      children: [
        ListTile(
          leading: ProviderBrandGlyph(
            provider: provider?.driver ?? selection.instanceId,
            size: 20,
          ),
          title: Text(instance.isEmpty ? label : '$instance · $label'),
          trailing: change == null
              ? null
              : const Icon(Icons.chevron_right_rounded, size: 20),
          onTap: change == null
              ? null
              : () async {
                  final next = await showModelCatalog(
                    context,
                    connection: connection,
                    runtimeMode: runtimeMode,
                    selection: selection,
                  );
                  if (context.mounted && next != null) change(next);
                },
        ),
        if (change != null && current != null)
          for (final descriptor in current.optionDescriptors)
            ModelOptionControl(
              descriptor: descriptor,
              selection: selection,
              onChanged: change,
            ),
        if (runtimeMode.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.shield_outlined, size: 20),
            title: Text(IceStrings.of(context).isEn ? 'Permissions' : '执行权限'),
            trailing: Text(
              _permissionLabel(IceStrings.of(context).isEn),
              style: pickerTextStyle.copyWith(color: shell.muted),
            ),
          ),
      ],
    );
  }

  String _permissionLabel(bool en) => switch (runtimeMode) {
    'approval-required' => en ? 'Ask first' : '需审批',
    'auto-accept-edits' => en ? 'Accept edits' : '自动接受编辑',
    'auto' => en ? 'Auto' : '自动',
    'full-access' => en ? 'Full access' : '完全授权',
    _ => runtimeMode,
  };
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
    final en = IceStrings.of(context).isEn;
    final shell = IceShellColors.of(context);
    final currentOpt = selection.options
        .where((o) => o.id == descriptor.id)
        .firstOrNull;
    final currentVal = currentOpt?.value ?? descriptor.defaultValue;
    final fastValue = descriptor.fastValue;
    final fastSwitch =
        fastValue != null &&
        (descriptor.type == 'boolean' || descriptor.options.length == 2);
    if (descriptor.type == 'boolean' || fastSwitch) {
      return SwitchListTile.adaptive(
        secondary: Icon(
          fastSwitch ? Icons.bolt_rounded : Icons.tune_rounded,
          size: 20,
        ),
        title: Text(
          fastSwitch ? (en ? 'Fast mode' : 'Fast 模式') : descriptor.label,
        ),
        value: fastSwitch ? currentVal == fastValue : currentVal == true,
        onChanged: (enabled) {
          final value = fastSwitch
              ? (enabled ? fastValue : descriptor.standardValue)
              : enabled;
          onChanged(selection.withOption(descriptor.id, value));
        },
      );
    }

    final reasoning =
        descriptor.id == 'reasoningEffort' ||
        descriptor.id == 'reasoning_effort';
    final title = reasoning ? (en ? 'Reasoning' : '推理强度') : descriptor.label;
    final current = descriptor.options
        .where((item) => item.id == currentVal)
        .firstOrNull;
    final value =
        current?.label ?? currentVal?.toString() ?? (en ? 'Default' : '默认');
    return ListTile(
      leading: Icon(
        reasoning ? Icons.psychology_outlined : Icons.tune_rounded,
        size: 20,
      ),
      title: Row(
        children: [
          Expanded(child: Text(title)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: pickerTextStyle.copyWith(color: shell.muted),
            ),
          ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right_rounded, size: 20),
      onTap: descriptor.options.isEmpty
          ? null
          : () async {
              final choice = await showIceActionSheet<String>(
                context: context,
                builder: (context) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IcePopoverHeader(title: title),
                    IcePickerGroup(
                      children: [
                        for (final choice in descriptor.options)
                          ListTile(
                            title: Text(choice.label),
                            selected: choice.id == currentVal,
                            trailing: choice.id == currentVal
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 20,
                                    color: shell.primaryAccent,
                                  )
                                : null,
                            onTap: () => Navigator.pop(context, choice.id),
                          ),
                      ],
                    ),
                  ],
                ),
              );
              if (!context.mounted || choice == null || choice == currentVal) {
                return;
              }
              onChanged(selection.withOption(descriptor.id, choice));
            },
    );
  }
}
