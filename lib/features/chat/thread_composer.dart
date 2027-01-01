import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../connection/connection.dart';
import '../../protocol/snapshots.dart';
import '../../widgets/ice_filter_popover.dart';
import '../../widgets/ice_picker.dart';
import '../attachments/attachment_picker.dart';
import 'queue_sheet.dart';

class ThreadComposerBar extends StatefulWidget {
  const ThreadComposerBar({
    super.key,
    required this.connection,
    required this.threadId,
    required this.draftKey,
    required this.detail,
  });

  final Connection connection;
  final String threadId;
  final String draftKey;
  final Transcript? detail;

  @override
  State<ThreadComposerBar> createState() => _ThreadComposerBarState();
}

class _ThreadComposerBarState extends State<ThreadComposerBar> {
  late final TextEditingController _controller;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.connection.draftFor(widget.draftKey).text,
    );
  }

  @override
  void didUpdateWidget(covariant ThreadComposerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final latestDraftText = widget.connection.draftFor(widget.draftKey).text;
    // Sync controller only when not mid-IME-composing and text externally reset
    // (e.g. after send succeeded or outbox recovered to draft).
    final composing = _controller.value.composing;
    final isComposing = composing.isValid && !composing.isCollapsed;
    if (!isComposing && _controller.text != latestDraftText) {
      _controller.value = TextEditingValue(
        text: latestDraftText,
        selection: TextSelection.collapsed(offset: latestDraftText.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _isImeComposing {
    final range = _controller.value.composing;
    return range.isValid && !range.isCollapsed;
  }

  Future<void> _send({String followUpMode = 'auto'}) async {
    if (_sending || _isImeComposing) return;
    setState(() => _sending = true);
    try {
      await widget.connection.sendMessage(
        targetThreadId: widget.threadId,
        draftKey: widget.draftKey,
        followUpMode: followUpMode,
        modelOverride: widget.connection
            .draftFor(widget.draftKey)
            .modelSelection,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _chooseDispatch() async {
    final generation = widget.connection.generation;
    final targetRunId = widget.detail?.activeRun?.id;
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.queue_rounded),
              title: const Text('排队等待（默认安全方式）'),
              subtitle: const Text('在当前轮完成后再依次执行'),
              onTap: () => Navigator.pop(ctx, 'queue'),
            ),
            ListTile(
              leading: const Icon(Icons.bolt_rounded),
              title: const Text('插入当前轮（Steer）'),
              subtitle: const Text('立即补充给正在运行的同一模型轮次'),
              onTap: () => Navigator.pop(ctx, 'steer'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || action == null) return;
    final detail = widget.connection.workspace.detail.value;
    if (generation != widget.connection.generation ||
        detail?.threadId != widget.threadId ||
        (action == 'steer' && detail?.activeRun?.id != targetRunId)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('会话或轮次已变化，请重新选择发送方式')));
      return;
    }
    await _send(followUpMode: action);
  }

  Future<void> _stop(String runId) async {
    try {
      await widget.connection.interruptRun(
        targetThreadId: widget.threadId,
        runId: runId,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  void _showSettings(Transcript detail) {
    final conn = widget.connection;
    final generation = conn.generation;
    final draftKey = widget.draftKey;
    FocusScope.of(context).unfocus();
    showIceActionSheet<void>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: Listenable.merge([
          conn,
          conn.workspace.config,
          conn.workspace.detail,
          conn.preferences,
        ]),
        builder: (context, _) {
          final latest = conn.workspace.detail.value;
          if (generation != conn.generation ||
              latest == null ||
              latest.threadId != detail.threadId) {
            return const SafeArea(
              child: ListTile(title: Text('会话已切换，请重新打开设置')),
            );
          }
          final draft = conn.draftFor(draftKey);
          final selection = draft.modelSelection ?? latest.modelSelection;
          final providers = conn.modelCatalog.availableProviders(
            latest.runtimeMode,
          );
          final provider = providers
              .where((p) => p.instanceId == selection.instanceId)
              .firstOrNull;
          final usage = latest.contextUsage;
          final en = IceStrings.of(context).isEn;
          void selectModel(ModelConfigInfo? next) {
            if (!conn.canOperateThread ||
                generation != conn.generation ||
                conn.workspace.detail.value?.threadId != detail.threadId) {
              return;
            }
            conn.updateDraft(
              draftKey,
              (draft) => draft.copyWith(
                modelSelection: next,
                clearModelSelection:
                    next == null || next == latest.modelSelection,
              ),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              IcePopoverHeader(
                title: en ? 'Model & reasoning' : '模型与推理设置',
                actionLabel: draft.modelSelection == null
                    ? null
                    : (en ? 'Reset' : '还原'),
                onAction: conn.canOperateThread ? () => selectModel(null) : null,
              ),
              ModelPicker(
                key: ValueKey((selection.instanceId, selection.model)),
                connection: conn,
                provider: provider,
                runtimeMode: latest.runtimeMode,
                selection: selection,
                onChanged: conn.canOperateThread && providers.isNotEmpty
                    ? selectModel
                    : null,
              ),
              if (usage != null) _contextUsage(context, usage, en),
            ],
          );
        },
      ),
    );
  }

  Widget _contextUsage(BuildContext context, ContextUsageInfo usage, bool en) {
    final shell = IceShellColors.of(context);
    final ratio = usage.ratio?.clamp(0.0, 1.0);
    final label = en ? 'Context' : '上下文';
    final format = MaterialLocalizations.of(context).formatDecimal;
    final used = format(usage.usedTokens);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DefaultTextStyle.merge(
            style: TextStyle(
              color: shell.muted,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [
                Text(
                  ratio == null ? label : '$label ${(ratio * 100).round()}%',
                ),
                Text(
                  ratio == null
                      ? '$used tokens'
                      : '$used / ${format(usage.maxTokens!)} tokens',
                ),
              ],
            ),
          ),
          if (ratio != null) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: ratio,
              borderRadius: BorderRadius.circular(4),
              color: shell.primaryAccent,
              backgroundColor: shell.subtleBorder,
            ),
          ],
        ],
      ),
    );
  }

  bool _needsMoreSpace(double width, TextStyle style) {
    final text = _controller.text;
    if (text.isEmpty) return false;
    if (width <= 0 || text.contains('\n')) return true;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout(maxWidth: width);
    final wraps = painter.didExceedMaxLines;
    painter.dispose();
    return wraps;
  }

  Widget _attachmentButton(bool large) {
    return SizedBox.square(
      dimension: 44,
      child: IconButton(
        key: const ValueKey('thread-add-attachment'),
        tooltip: IceStrings.of(context).isEn ? 'Add attachment' : '添加图片或文件附件',
        padding: EdgeInsets.only(right: large ? 0 : 4),
        onPressed: widget.connection.canOperateThread && !_sending
            ? () => pickAttachmentsForDraft(
                context: context,
                connection: widget.connection,
                draftKey: widget.draftKey,
                threadId: widget.threadId,
              )
            : null,
        icon: Icon(Icons.add_rounded, size: large ? 26 : 21),
      ),
    );
  }

  Widget _modelButton(bool large, bool expanded, double modelWidth) {
    final conn = widget.connection;
    final draft = conn.draftFor(widget.draftKey);
    final detail = widget.detail;
    final selection = draft.modelSelection ?? detail?.modelSelection;
    final instance = selection?.instanceId.isNotEmpty == true
        ? selection!.instanceId
        : detail?.providerInstanceId;
    final provider = conn.workspace.config.value?.providers
        .where((p) => p.instanceId == instance)
        .firstOrNull;
    final label = [
      if (selection != null) selection.model,
      ?selection?.reasoningEffort,
      if (selection?.isFast == true) 'Fast',
    ].join(' · ');

    return Tooltip(
      message: '模型与推理设置 · $label',
      child: InkWell(
        key: const ValueKey('thread-model-settings'),
        onTap: detail == null || _sending ? null : () => _showSettings(detail),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: expanded ? null : modelWidth,
          height: 44,
          padding: EdgeInsets.only(left: large || expanded ? 0 : 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (instance != null)
                ProviderBrandGlyph(
                  provider: provider?.driver ?? instance,
                  size: large ? 20 : 16,
                )
              else
                const Icon(Icons.tune_rounded, size: 16),
              if (expanded)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: large ? 16 : 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 5),
              Icon(Icons.keyboard_arrow_down_rounded, size: large ? 15 : 12),
              if (expanded) const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionButton(bool large) {
    final conn = widget.connection;
    final draft = conn.draftFor(widget.draftKey);
    final detail = widget.detail;
    final activeRun = detail?.activeRun;
    if (draft.isEmpty && conn.canOperateThread && activeRun != null) {
      final stopping = conn.isStoppingRun(activeRun);
      return _ComposerAction(
        key: const ValueKey('stop-run-btn'),
        large: large,
        stop: true,
        busy: stopping,
        tooltip: stopping ? '正在停止当前轮…' : '停止当前轮',
        icon: Icons.stop_rounded,
        onTap: stopping ? null : () => _stop(activeRun.id),
      );
    }
    if (draft.isEmpty &&
        conn.canOperateThread &&
        activeRun == null &&
        detail != null &&
        detail.queueHeld &&
        detail.queuedRuns.isNotEmpty) {
      return _ComposerAction(
        key: const ValueKey('resume-queue-btn'),
        large: large,
        tooltip: '启动队列',
        icon: Icons.play_arrow_rounded,
        onTap: () async {
          try {
            await conn.startQueuedRun(
              targetThreadId: widget.threadId,
              runId: detail.queuedRuns.first.id,
            );
          } catch (error) {
            if (mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(error.toString())));
            }
          }
        },
      );
    }
    final canSend =
        conn.canOperateThread &&
        detail != null &&
        !draft.isEmpty &&
        !draft.attachments.any((a) => a.uploading) &&
        !_sending;
    final canSteer =
        canSend &&
        activeRun != null &&
        detail.supportsActiveSteering &&
        draft.modelSelection == null;
    return _ComposerAction(
      key: const ValueKey('send-message-btn'),
      large: large,
      busy: _sending,
      tooltip: activeRun == null
          ? '发送'
          : canSteer
          ? '排队发送（长按可选择插入当前轮）'
          : '加入排队',
      icon: activeRun == null
          ? Icons.file_upload_outlined
          : Icons.schedule_send_rounded,
      onTap: canSend
          ? () => _send(followUpMode: activeRun == null ? 'auto' : 'queue')
          : null,
      onLongPress: canSteer ? _chooseDispatch : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final conn = widget.connection;
    final draft = conn.draftFor(widget.draftKey);
    final shell = IceShellColors.of(context);
    final english = IceStrings.of(context).isEn;
    final large = MediaQuery.sizeOf(context).shortestSide >= 600;
    final actionWidth = large ? 62.0 : 44.0;
    final modelWidth = large ? 54.0 : 44.0;
    final textStyle = Theme.of(context).textTheme.bodyLarge!.copyWith(
      fontSize: large ? 16 : 15.75,
      height: 1.375,
      letterSpacing: 0,
      color: shell.ink,
    );
    final hint = !conn.ready
        ? (english ? 'Editing offline draft…' : '离线编辑草稿…')
        : (english ? 'Ask anything' : '随便问点什么');

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: Material(
          key: const ValueKey('thread-composer-surface'),
          color: Theme.of(context).brightness == Brightness.light
              ? const Color(0xfff4f4f4)
              : shell.groupedCard,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(large ? 31 : 27),
            side: BorderSide(color: shell.ink.withValues(alpha: 0.06)),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: large ? 9 : 1),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (draft.attachments.isNotEmpty)
                  ComposerAttachmentStrip(
                    connection: conn,
                    draftKey: widget.draftKey,
                    attachments: draft.attachments,
                  ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final left = large ? 48.0 : 46.0;
                    final right = modelWidth + actionWidth + 4;
                    final expanded = _needsMoreSpace(
                      constraints.maxWidth - left - right,
                      textStyle,
                    );
                    // Keep the editor mounted across wraps so IME composition and selection survive.
                    return Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        Padding(
                          padding: expanded
                              ? const EdgeInsets.fromLTRB(14, 0, 14, 52)
                              : EdgeInsets.only(left: left, right: right),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: expanded ? 36 : 44,
                            ),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              heightFactor: 1,
                              child: TextField(
                                key: const ValueKey('thread-composer-input'),
                                controller: _controller,
                                minLines: 1,
                                maxLines: 4,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                style: textStyle,
                                onChanged: (val) => conn.updateDraft(
                                  widget.draftKey,
                                  (curr) => curr.copyWith(text: val),
                                ),
                                decoration: InputDecoration(
                                  hintText: hint,
                                  hintMaxLines: 1,
                                  hintStyle: textStyle.copyWith(
                                    color: shell.muted,
                                  ),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Row(
                            children: [
                              _attachmentButton(large),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: _modelButton(
                                    large,
                                    expanded,
                                    modelWidth,
                                  ),
                                ),
                              ),
                              _actionButton(large),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ComposerAction extends StatelessWidget {
  const _ComposerAction({
    super.key,
    required this.large,
    this.stop = false,
    this.busy = false,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.onLongPress,
  });

  final bool large;
  final bool stop;
  final bool busy;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final disabled = onTap == null && !busy;
    final background = disabled
        ? colors.onSurface.withValues(alpha: 0.12)
        : stop
        ? colors.error
        : colors.primary;
    final foreground = disabled
        ? colors.onSurface.withValues(alpha: 0.38)
        : stop
        ? colors.onError
        : colors.onPrimary;
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          width: large ? 62 : 44,
          height: 44,
          child: Padding(
            padding: EdgeInsets.only(left: large ? 0 : 4),
            child: Center(
              child: Container(
                width: large ? 44 : 29,
                height: large ? 44 : 29,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: background,
                ),
                child: busy
                    ? SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(
                          color: foreground,
                          strokeWidth: 2,
                        ),
                      )
                    : Icon(icon, size: large ? 20 : 16, color: foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
