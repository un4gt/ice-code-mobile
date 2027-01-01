import 'package:flutter/material.dart';

import '../../connection/connection.dart';
import '../../protocol/snapshots.dart';
import '../../widgets/markdown_body.dart';

class PendingRequests extends StatefulWidget {
  const PendingRequests({
    super.key,
    required this.connection,
    required this.detail,
    required this.threadTitle,
    required this.environmentLabel,
  });

  final Connection connection;
  final Transcript detail;
  final String threadTitle;
  final String environmentLabel;

  @override
  PendingRequestsState createState() => PendingRequestsState();
}

class PendingRequestsState extends State<PendingRequests> {
  RowId? selected;
  bool collapsed = false;

  bool collapse() {
    if (collapsed) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => collapsed = true);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final rows = [...detail.pendingApprovals, ...detail.pendingQuestions];
    final active = rows.any((row) => row.key == selected)
        ? selected
        : rows.first.key;
    return PopScope(
      canPop: collapsed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) collapse();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      for (final (index, row) in rows.indexed)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              '${row.type == 'approval_request' ? '审批' : '提问'} ${index + 1}/${rows.length}',
                            ),
                            selected: active == row.key,
                            onSelected: (_) {
                              FocusManager.instance.primaryFocus?.unfocus();
                              setState(() {
                                selected = row.key;
                                collapsed = false;
                              });
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: collapsed ? '展开待处理请求' : '收起待处理请求',
                onPressed: () {
                  if (!collapse()) setState(() => collapsed = false);
                },
                icon: Icon(collapsed ? Icons.expand_less : Icons.expand_more),
              ),
            ],
          ),
          for (final row in rows)
            Offstage(
              key: ValueKey((row.key, row.requestId)),
              offstage: collapsed || active != row.key,
              child: widget.connection.isPrivateRequest(detail.threadId, row)
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('敏感请求，请在电脑处理'),
                    )
                  : row.type == 'approval_request'
                  ? PendingApprovalCard(
                      connection: widget.connection,
                      threadId: detail.threadId,
                      threadTitle: widget.threadTitle,
                      environmentLabel: widget.environmentLabel,
                      approval: row,
                    )
                  : PendingUserInputCard(
                      connection: widget.connection,
                      threadId: detail.threadId,
                      questionRow: row,
                    ),
            ),
        ],
      ),
    );
  }
}

class PendingApprovalCard extends StatelessWidget {
  const PendingApprovalCard({
    super.key,
    required this.connection,
    required this.threadId,
    required this.threadTitle,
    required this.environmentLabel,
    required this.approval,
    this.index = 1,
    this.total = 1,
  });

  final Connection connection;
  final String threadId;
  final String threadTitle;
  final String environmentLabel;
  final TimelineRow approval;
  final int index;
  final int total;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reqId = approval.requestId ?? '';
    final busy = connection.respondingRequestIds.contains(reqId);
    final canOperate = connection.canOperateThread;

    final kindLabel = switch (approval.requestKind) {
      'command' => '命令执行审批',
      'file-change' => '文件改动审批',
      'mcp-elicitation' => '外部工具 (MCP) 请求',
      _ => '操作审批（${approval.requestKind ?? '未知'}）',
    };

    final allowAccept = approval.allowsDecision('accept');
    final allowDecline = approval.allowsDecision('decline');

    Future<void> respond(String decision) async {
      if (reqId.isEmpty) return;
      try {
        await connection.respondToApproval(
          targetThreadId: threadId,
          requestId: reqId,
          decision: decision,
        );
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString())));
        }
      }
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xffd97706).withValues(alpha: 0.55),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.gpp_maybe_outlined,
                size: 18,
                color: Color(0xffd97706),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  total > 1 ? '$kindLabel ($index/$total)' : kindLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  environmentLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '会话：$threadTitle',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
          if (approval.prompt != null &&
              approval.prompt!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 130),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    approval.prompt!,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (approval.workingDirectory?.isNotEmpty == true)
            SelectableText('目录：${approval.workingDirectory}'),
          if (approval.reason != null &&
              approval.reason!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '原因：${approval.reason}',
              style: TextStyle(
                fontSize: 13,
                color: colors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
          for (final warning
              in approval.approvalOptions
                  .map((option) => option.warning)
                  .whereType<String>()
                  .toSet())
            Text(warning, style: TextStyle(color: colors.error)),
          if (!approval.hasApprovalContext) ...[
            const SizedBox(height: 8),
            Text(
              approval.iceTruncated
                  ? '审批内容已裁剪，请在电脑核对完整内容后处理。'
                  : '此请求缺少命令或影响范围说明，请在电脑确认。',
              style: TextStyle(fontSize: 12.5, color: colors.error),
            ),
          ] else if (!allowAccept && !allowDecline) ...[
            const SizedBox(height: 8),
            Text(
              '无法核实请求类型、来源或可用操作，请在电脑处理。',
              style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          if (!canOperate)
            Text(
              '当前连接仅有只读权限（缺少 orchestration:operate），请在电脑端处理此审批。',
              style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
            )
          else
            Row(
              children: [
                if (allowDecline)
                  Expanded(
                    child: OutlinedButton(
                      key: ValueKey('decline-$reqId'),
                      onPressed: busy ? null : () => respond('decline'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.error,
                        minimumSize: const Size(48, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('拒绝'),
                    ),
                  ),
                if (allowDecline && allowAccept) const SizedBox(width: 10),
                if (allowAccept)
                  Expanded(
                    child: FilledButton(
                      key: ValueKey('accept-$reqId'),
                      onPressed: busy ? null : () => respond('accept'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(busy ? '提交中…' : '仅批准一次'),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class PendingUserInputCard extends StatefulWidget {
  const PendingUserInputCard({
    super.key,
    required this.connection,
    required this.threadId,
    required this.questionRow,
  });

  final Connection connection;
  final String threadId;
  final TimelineRow questionRow;

  @override
  State<PendingUserInputCard> createState() => _PendingUserInputCardState();
}

class _PendingUserInputCardState extends State<PendingUserInputCard> {
  bool _collapsed = false;
  final _selectedOptions = <String, Set<String>>{};
  final _customControllers = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final c in _customControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PendingUserInputCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.questionRow.requestId != widget.questionRow.requestId ||
        !sameList(
          oldWidget.questionRow.questions,
          widget.questionRow.questions,
        )) {
      _selectedOptions.clear();
      for (final c in _customControllers.values) {
        c.clear();
      }
      _collapsed = false;
    }
  }

  List<String> _answersFor(UserInputQuestion q) {
    final chosen = _selectedOptions[q.id]?.toList() ?? <String>[];
    final custom = _customControllers[q.id]?.text.trim() ?? '';
    if (!q.multiSelect && custom.isNotEmpty) return [custom];
    return [
      ...chosen,
      if (custom.isNotEmpty && !chosen.contains(custom)) custom,
    ];
  }

  bool get _allRequiredAnswered {
    for (final q in widget.questionRow.questions) {
      if (!q.optional && _answersFor(q).isEmpty) return false;
    }
    return widget.questionRow.questions.isNotEmpty;
  }

  Future<void> _submit() async {
    final reqId = widget.questionRow.requestId;
    if (reqId == null || !_allRequiredAnswered) return;
    final payload = <String, List<String>>{};
    for (final q in widget.questionRow.questions) {
      final values = _answersFor(q);
      if (values.isNotEmpty) payload[q.id] = values;
    }
    try {
      await widget.connection.respondToUserInput(
        targetThreadId: widget.threadId,
        requestId: reqId,
        answersByQuestionId: payload,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _dismissAsync() async {
    final reqId = widget.questionRow.requestId;
    if (reqId == null) return;
    try {
      await widget.connection.dismissAsyncQuestion(
        targetThreadId: widget.threadId,
        requestId: reqId,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final row = widget.questionRow;
    final reqId = row.requestId ?? '';
    final busy = widget.connection.respondingRequestIds.contains(reqId);
    final canOperate = widget.connection.canOperateThread;
    final count = row.questions.length;

    if (_collapsed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Material(
          color: colors.surfaceContainer,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
            side: BorderSide(color: colors.primary.withValues(alpha: 0.4)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => setState(() => _collapsed = false),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    Icons.help_outline_rounded,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '待回复提问（$count 题）· 点击展开作答',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Icon(Icons.expand_less_rounded, size: 20),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.primary.withValues(alpha: 0.45)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.45,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.help_outline_rounded,
                  size: 18,
                  color: colors.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    row.responseMode == 'message'
                        ? '待补充回答（$count 题 · 非阻塞）'
                        : '需要你的回答（$count 题）',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '收起面板阅读上文（不取消提问）',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _collapsed = true),
                  icon: const Icon(Icons.expand_more_rounded),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final q in row.questions) ...[
                      const SizedBox(height: 10),
                      if (q.header.isNotEmpty)
                        Text(
                          '${q.header}${q.optional ? '（选填）' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                        ),
                      const SizedBox(height: 4),
                      IceMarkdownBody(
                        cacheKey: 'q-${row.requestId}-${q.id}',
                        markdown: q.question,
                      ),
                      const SizedBox(height: 8),
                      for (final opt in q.options)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: _OptionTile(
                            option: opt,
                            multiSelect: q.multiSelect,
                            selected:
                                _selectedOptions[q.id]?.contains(opt.value) ==
                                true,
                            enabled: canOperate && row.respondable && !busy,
                            onTap: () => setState(() {
                              final set = _selectedOptions.putIfAbsent(
                                q.id,
                                () => <String>{},
                              );
                              if (q.multiSelect) {
                                if (!set.remove(opt.value)) set.add(opt.value);
                              } else {
                                _customControllers[q.id]?.clear();
                                if (set.contains(opt.value)) {
                                  set.clear();
                                } else {
                                  set
                                    ..clear()
                                    ..add(opt.value);
                                }
                              }
                            }),
                          ),
                        ),
                      if (q.allowCustom)
                        Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 4),
                          child: TextField(
                            controller: _customControllers.putIfAbsent(
                              q.id,
                              TextEditingController.new,
                            ),
                            enabled: canOperate && row.respondable && !busy,
                            onChanged: (value) => setState(() {
                              if (!q.multiSelect && value.trim().isNotEmpty) {
                                _selectedOptions.remove(q.id);
                              }
                            }),
                            minLines: 1,
                            maxLines: 3,
                            style: const TextStyle(fontSize: 14),
                            decoration: InputDecoration(
                              hintText: q.options.isEmpty
                                  ? '输入你的回答…'
                                  : '其他补充说明（自由输入）…',
                              filled: true,
                              fillColor: colors.surface,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (!row.respondable)
              Text(
                '问题不完整或当前不可回答，请在电脑处理。',
                style: TextStyle(color: colors.error),
              )
            else if (!canOperate)
              Text(
                '当前连接为只读权限，无法在手机端提交回答。',
                style: TextStyle(
                  fontSize: 12.5,
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              Row(
                children: [
                  if (row.responseMode == 'message') ...[
                    OutlinedButton(
                      onPressed: busy ? null : _dismissAsync,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('忽略提问'),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton(
                      key: ValueKey('submit-question-$reqId'),
                      onPressed:
                          busy || !row.respondable || !_allRequiredAnswered
                          ? null
                          : _submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(busy ? '提交中…' : '提交回答'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.option,
    required this.multiSelect,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final QuestionOption option;
  final bool multiSelect;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: 0.55)
          : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
          width: selected ? 1.4 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                multiSelect
                    ? (selected
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded)
                    : (selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded),
                size: 19,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      option.label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    if (option.description != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        option.description!,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
