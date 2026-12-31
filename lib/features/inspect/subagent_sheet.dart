import 'package:flutter/material.dart';
import '../chat/work_log.dart';

import '../../connection/connection.dart';
import '../../protocol/snapshots.dart';
import '../../widgets/markdown_body.dart';

/// Read-only Subagent list & drill-down inspector (M2):
/// - App-owned subagents (`childThreadId != null`) -> `getThreadProjection`
/// - Provider-native subagents (`nativePath`) -> `getSubagentThread`
/// Never sends wake/mutate commands to the parent thread.
class SubagentInspectorPage extends StatefulWidget {
  const SubagentInspectorPage({
    super.key,
    required this.connection,
    required this.parentThreadId,
    required this.subagents,
    this.initialSubagent,
  });

  final Connection connection;
  final String parentThreadId;
  final List<SubagentInfo> subagents;
  final SubagentInfo? initialSubagent;

  @override
  State<SubagentInspectorPage> createState() => _SubagentInspectorPageState();
}

class _SubagentInspectorPageState extends State<SubagentInspectorPage> {
  SubagentInfo? _selected;

  @override
  void initState() {
    super.initState();
    _selected =
        widget.initialSubagent ??
        (widget.subagents.length == 1 ? widget.subagents.single : null);
  }

  @override
  Widget build(BuildContext context) {
    final active = _selected;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          active != null
              ? active.displayTitle
              : '子任务 (${widget.subagents.length})',
        ),
        actions: [
          if (active != null && widget.subagents.length > 1)
            TextButton(
              onPressed: () => setState(() => _selected = null),
              child: const Text('全部子任务'),
            ),
        ],
      ),
      body: active != null
          ? _SubagentDetailBody(
              key: ValueKey(active.id),
              connection: widget.connection,
              parentThreadId: widget.parentThreadId,
              subagent: active,
              onSelectNested: (nested) => setState(() => _selected = nested),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: widget.subagents.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final sub = widget.subagents[index];
                final colors = Theme.of(context).colorScheme;
                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                  child: ListTile(
                    leading: Icon(
                      sub.status == 'running'
                          ? Icons.sync_rounded
                          : sub.status == 'failed'
                          ? Icons.error_outline_rounded
                          : Icons.smart_toy_outlined,
                      color: sub.status == 'failed'
                          ? colors.error
                          : colors.primary,
                    ),
                    title: Text(
                      sub.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${activityStatus(sub.status)} · ${sub.driver}${sub.model != null ? ' · ${sub.model}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => setState(() => _selected = sub),
                  ),
                );
              },
            ),
    );
  }
}

class _SubagentDetailBody extends StatefulWidget {
  const _SubagentDetailBody({
    super.key,
    required this.connection,
    required this.parentThreadId,
    required this.subagent,
    required this.onSelectNested,
  });

  final Connection connection;
  final String parentThreadId;
  final SubagentInfo subagent;
  final ValueChanged<SubagentInfo> onSelectNested;

  @override
  State<_SubagentDetailBody> createState() => _SubagentDetailBodyState();
}

class _SubagentDetailBodyState extends State<_SubagentDetailBody> {
  Future<Transcript>? _appTranscript;
  Future<NativeSubagentThread>? _nativeHistory;

  @override
  void initState() {
    super.initState();
    final sub = widget.subagent;
    if (sub.childThreadId != null && sub.childThreadId!.isNotEmpty) {
      _appTranscript = widget.connection.fetchChildSubagentTranscript(
        sub.childThreadId!,
      );
    } else if (sub.nativePath.isNotEmpty) {
      _nativeHistory = widget.connection.fetchNativeSubagentHistory(
        parentThreadId: widget.parentThreadId,
        path: sub.nativePath,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (_appTranscript != null) {
      return FutureBuilder<Transcript>(
        future: _appTranscript,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }
          if (snapshot.hasError) {
            return _fallbackSummary(context, snapshot.error.toString());
          }
          final transcript = snapshot.data!;
          final rows = transcript.rows.values.toList();
          return ListView.builder(
            padding: const EdgeInsets.all(18),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final r = rows[index];
              final isUser = r.type == 'user_message';
              final isAssistant = r.type == 'assistant_message';
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isUser
                          ? '子任务输入'
                          : isAssistant
                          ? '子代理回复'
                          : r.type,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isAssistant
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (isAssistant)
                      IceMarkdownBody(
                        cacheKey: 'sub-${r.key.source}-${r.key.item}',
                        markdown: r.text,
                      )
                    else
                      SelectableText(
                        r.text,
                        style: TextStyle(
                          fontSize: 14.5,
                          color: isUser
                              ? colors.onSurface
                              : colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      );
    }

    if (_nativeHistory != null) {
      return FutureBuilder<NativeSubagentThread>(
        future: _nativeHistory,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }
          if (snapshot.hasError) {
            return _fallbackSummary(context, snapshot.error.toString());
          }
          final thread = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              if (thread.model.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '模型：${thread.model} · 只读子代理视图',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final turn in thread.turns) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(turn.prompt),
                ),
                const SizedBox(height: 10),
                for (final act in turn.activities)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '• [${act.kind}] ${act.title}',
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                for (var i = 0; i < turn.replies.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 14),
                    child: IceMarkdownBody(
                      cacheKey: 'nsub-${turn.id}-$i',
                      markdown: turn.replies[i],
                    ),
                  ),
                if (turn.error != null)
                  Text(turn.error!, style: TextStyle(color: colors.error)),
              ],
              if (thread.children.isNotEmpty) ...[
                const Divider(height: 24),
                const Text(
                  '下级子代理',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                for (final child in thread.children)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.account_tree_outlined),
                    title: Text(child.displayTitle),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => widget.onSelectNested(child),
                  ),
              ],
            ],
          );
        },
      );
    }

    return _fallbackSummary(context, null);
  }

  Widget _fallbackSummary(BuildContext context, String? loadError) {
    final colors = Theme.of(context).colorScheme;
    final sub = widget.subagent;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text(
          '状态：${activityStatus(sub.status)} · 来源：${sub.origin}',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        ),
        if (loadError != null) ...[
          const SizedBox(height: 8),
          Text(
            '读取完整子会话未成功（$loadError），以下为父会话投影中的摘要：',
            style: TextStyle(color: colors.error, fontSize: 13),
          ),
        ],
        if (sub.prompt.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('任务指令', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SelectableText(sub.prompt),
        ],
        if (sub.result != null && sub.result!.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('返回结果', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          IceMarkdownBody(cacheKey: 'sub-res-${sub.id}', markdown: sub.result!),
        ],
        if (sub.error != null && sub.error!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(sub.error!, style: TextStyle(color: colors.error)),
        ],
      ],
    );
  }
}
