import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/i18n.dart';
import '../../connection/connection.dart';
import '../../protocol/snapshots.dart';
import '../../widgets/markdown_body.dart';
import '../../widgets/code_text.dart';
import '../../widgets/slice.dart';
import '../attachments/message_attachments.dart';
import '../inspect/turn_item_page.dart';

String messageTime(BuildContext context, DateTime value) {
  final local = value.toLocal();
  final now = DateTime.now();
  final time = TimeOfDay.fromDateTime(local).format(context);
  if (DateUtils.isSameDay(local, now)) return time;
  final year = now.year == local.year ? '' : '${local.year}/';
  return '$year${local.month}/${local.day} $time';
}

String activityStatus(String status) => switch (status) {
  'running' || 'in_progress' => '进行中',
  'completed' || 'succeeded' => '已完成',
  'failed' => '失败',
  'queued' => '排队中',
  'pending' || 'waiting' => '等待中',
  'cancelled' => '已取消',
  'interrupted' || 'stopped' => '已停止',
  'declined' => '已拒绝',
  'resolved' => '已处理',
  _ => status,
};

/// One disclosure for a finished turn's intermediate messages and tool results.
class RunWorkHeader extends StatelessWidget {
  const RunWorkHeader({
    super.key,
    required this.duration,
    required this.expanded,
    required this.onTap,
  });

  final Duration? duration;
  final bool expanded;
  final VoidCallback onTap;

  String _label(bool en) {
    final elapsed = duration;
    if (elapsed == null || elapsed.isNegative) {
      return en ? 'Work details' : '执行过程';
    }
    if (elapsed.inSeconds == 0) {
      return en ? 'Worked for <1s' : '用时不到 1 秒';
    }
    final minutes = elapsed.inMinutes;
    final seconds = elapsed.inSeconds % 60;
    final parts = [
      if (minutes > 0) en ? '${minutes}m' : '$minutes 分钟',
      if (seconds > 0 || minutes == 0) en ? '${seconds}s' : '$seconds 秒',
    ];
    return en ? "Worked for ${parts.join(' ')}" : "用时 ${parts.join(' ')}";
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = _label(IceStrings.of(context).isEn);
    return Semantics(
      expanded: expanded,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedRotation(
                turns: expanded ? .25 : 0,
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WorkSummary extends StatelessWidget {
  const WorkSummary({
    super.key,
    required this.source,
    required this.ids,
    required this.expanded,
    required this.onTap,
  });

  final ValueListenable<Transcript?> source;
  final List<RowId> ids;
  final bool expanded;
  final VoidCallback onTap;

  (String, bool) _summary(Transcript? data, bool en) {
    final counts = <String, int>{};
    final paths = <String>{};
    final sources = <String>{};
    var failed = 0;
    var running = 0;
    for (final id in ids) {
      final row = data?.rows[id];
      if (row == null) continue;
      if (row.failed) failed++;
      if (row.status == 'running' ||
          row.status == 'in_progress' ||
          row.streaming) {
        running++;
      }
      paths.addAll(row.readPaths);
      if (row.type == 'dynamic_tool' &&
          row.integrationName?.isNotEmpty == true) {
        sources.add(row.integrationName!);
      }
      if (row.type == 'dynamic_tool' &&
          (row.readPaths.isNotEmpty ||
              row.integrationName?.isNotEmpty == true)) {
        continue;
      }
      counts.update(row.type, (count) => count + 1, ifAbsent: () => 1);
    }
    final parts = <String>[];
    if (sources.isNotEmpty) {
      parts.add(en ? 'Used ${sources.join(', ')}' : '使用了 ${sources.join('、')}');
    }
    for (final entry in counts.entries) {
      final n = entry.value;
      final suffix = n == 1 ? '' : 's';
      parts.add(switch (entry.key) {
        'command_execution' => en ? 'Ran $n command$suffix' : '执行了 $n 条命令',
        'file_change' => en ? 'Made $n edit$suffix' : '进行了 $n 次编辑',
        'reasoning' => en ? 'Reasoning · $n' : '思考 $n 次',
        'file_search' => en ? 'File search · $n' : '搜索文件 $n 次',
        'web_search' => en ? 'Web search · $n' : '搜索网页 $n 次',
        'subagent' => en ? '$n subagent$suffix' : '$n 个子任务',
        _ => en ? 'Used $n tool$suffix' : '调用工具 $n 次',
      });
    }
    if (paths.isNotEmpty) {
      parts.add(
        en
            ? 'Read ${paths.length} ${paths.length == 1 ? 'file' : 'files'}'
            : '读取了 ${paths.length} 个文件',
      );
    }
    if (running > 0) parts.add(en ? '$running running' : '$running 项进行中');
    if (failed > 0) parts.add(en ? '$failed failed' : '$failed 项失败');
    return (parts.join(en ? ', ' : '，'), failed > 0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final en = IceStrings.of(context).isEn;
    return Slice<Transcript?, (String, bool)>(
      source,
      (data) => _summary(data, en),
      (summary) {
        final (label, failed) = summary;
        final tint = failed ? colors.error : colors.onSurfaceVariant;
        return Semantics(
          expanded: expanded,
          button: true,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  if (failed)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(Icons.error_outline, size: 16, color: tint),
                    ),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(color: tint, fontSize: 14, height: 1.45),
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? .25 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(Icons.chevron_right, size: 18, color: tint),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class WorkActivityCard extends StatelessWidget {
  const WorkActivityCard({
    super.key,
    required this.connection,
    required this.label,
    required this.row,
    required this.isExpanded,
    required this.onToggleExpand,
    this.onOpenFile,
  });

  final Connection connection;
  final String label;
  final TimelineRow row;
  final bool isExpanded;
  final VoidCallback onToggleExpand;
  final ValueChanged<String>? onOpenFile;

  String _title() {
    final operation = switch (row.operation) {
      'create' => '新建',
      'edit' => '编辑',
      'move' => '移动',
      'delete' => '删除',
      _ => label,
    };
    final decision = switch (row.decision) {
      'accept' => '已批准一次',
      'decline' => '已拒绝',
      'acceptForSession' => '已批准本会话',
      _ => null,
    };
    final completedActivity =
        row.isActivity &&
        (row.status == 'completed' || row.status == 'succeeded');
    return [
      operation,
      if (row.type != 'compaction' && row.text.isNotEmpty)
        preview(row.text, 100).split('\n').first,
      if (row.additions != null) '+${row.additions}',
      if (row.deletions != null) '−${row.deletions}',
      if (row.results.isNotEmpty) '${row.results.length} 项',
      if (row.exitCode != null) '退出码 ${row.exitCode}',
      if (decision != null)
        decision
      else if (row.status.isNotEmpty && !completedActivity)
        activityStatus(row.status),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final failed = row.failed;
    final tint = failed ? colors.error : colors.onSurfaceVariant;
    final icon = switch (row.type) {
      'command_execution' => Icons.terminal_rounded,
      'file_change' => Icons.edit_document,
      'reasoning' => Icons.psychology_outlined,
      'web_search' => Icons.travel_explore,
      'file_search' => Icons.manage_search_rounded,
      'dynamic_tool' => Icons.build_outlined,
      'compaction' => Icons.compress_rounded,
      'approval_request' => Icons.gpp_maybe_outlined,
      'user_input_request' => Icons.help_outline_rounded,
      _ => Icons.info_outline,
    };
    final body = row.expandableDetail;
    final isDiff = row.type == 'file_change' && body == row.detail;
    final language = switch (row.type) {
      'command_execution' => 'terminal',
      'file_change' when isDiff => 'diff',
      'dynamic_tool' => 'json',
      _ => '',
    };
    final bodyLabel = switch (row.type) {
      'reasoning' => '思考',
      'file_change' when isDiff => '变更',
      'compaction' => '整理摘要',
      _ => '输出',
    };
    final hasDetail =
        body != null ||
        row.text.length > 100 ||
        row.text.contains('\n') ||
        row.commandInput != null ||
        row.results.isNotEmpty ||
        row.readPaths.isNotEmpty ||
        row.questions.isNotEmpty ||
        row.fileName != null ||
        row.answers != null ||
        row.answerQuestions != null ||
        row.answerAttachments != null ||
        row.workingDirectory != null;
    final divider = row.type == 'compaction';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: hasDetail ? onToggleExpand : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                if (divider) const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(
                    failed ? Icons.error_outline : icon,
                    size: 16,
                    color: tint,
                  ),
                ),
                Flexible(
                  flex: divider ? 3 : 12,
                  child: Text(
                    _title(),
                    style: TextStyle(color: tint, fontSize: 13.5, height: 1.45),
                  ),
                ),
                if (hasDetail)
                  Icon(
                    isExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: tint,
                  ),
                if (divider) const Expanded(child: Divider()),
              ],
            ),
          ),
        ),
        if (isExpanded && hasDetail)
          Container(
            margin: const EdgeInsets.only(left: 14, top: 2, bottom: 6),
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: colors.outlineVariant, width: 2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (row.commandInput case final input?)
                  _field(
                    context,
                    row.type == 'command_execution' ? '命令' : '参数',
                    input,
                    language: row.type == 'command_execution'
                        ? 'shell'
                        : 'json',
                  )
                else if (row.type != 'reasoning' &&
                    row.questions.isEmpty &&
                    (row.text.length > 100 || row.text.contains('\n')))
                  _field(context, label, row.text),
                if (row.workingDirectory case final directory?)
                  SelectableText('目录：$directory'),
                if (row.fileName case final path?) _fileLink(path),
                if (row.readPaths.isNotEmpty || row.results.isNotEmpty)
                  _results(),
                if (row.type == 'user_input_request')
                  ..._answerHistory(context),
                if (row.detail != null && row.detail != body)
                  _field(
                    context,
                    row.type == 'file_change' ? '变更' : '详情',
                    row.detail!,
                    language: row.type == 'file_change' ? 'diff' : '',
                  ),
                if (body != null)
                  _field(context, bodyLabel, body, language: language),
              ],
            ),
          ),
      ],
    );
  }

  Widget _results() => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 260),
    child: ListView.builder(
      shrinkWrap: true,
      primary: false,
      itemCount: row.readPaths.length + row.results.length,
      itemBuilder: (_, index) {
        if (index < row.readPaths.length) {
          return _fileLink(row.readPaths[index]);
        }
        final result = row.results[index - row.readPaths.length];
        final path = result['fileName'] ?? result['path'];
        final line = result['line'];
        if (path is String) {
          return _fileLink(
            path,
            line: line is int ? line : null,
            subtitle: (result['preview'] ?? result['operation'])?.toString(),
          );
        }
        final url = result['url'];
        return ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text((result['title'] ?? url ?? '网页').toString()),
          subtitle: SelectableText(
            [
              if (url is String) url,
              if (result['snippet'] != null) result['snippet'],
            ].join('\n'),
          ),
          trailing: url is String
              ? IconButton(
                  tooltip: '复制来源网址',
                  onPressed: () => Clipboard.setData(ClipboardData(text: url)),
                  icon: const Icon(Icons.copy, size: 16),
                )
              : null,
        );
      },
    ),
  );

  Iterable<Widget> _answerHistory(BuildContext context) sync* {
    final questions = {
      for (final question in row.questions) question.id: question,
    };
    final ids = <String>{
      ...questions.keys,
      ...?row.answerQuestions?.keys,
      ...?row.answers?.keys,
      ...?row.answerAttachments?.keys,
    };
    for (final id in ids) {
      final question = questions[id];
      final title = row.answerQuestions?[id] ?? question?.question;
      if (title is String) yield SelectableText(title);
      final answer = row.answers?[id];
      final values = answer is Map ? answer['answers'] : answer;
      final options = {
        for (final option in question?.options ?? const <QuestionOption>[])
          option.value: option.label,
      };
      final text = values is List
          ? values.map((v) => options[v] ?? v).join('、')
          : itemFieldText(values);
      if (text != null && text.isNotEmpty) {
        yield SelectableText(
          '回答：$text',
          style: TextStyle(color: Theme.of(context).colorScheme.primary),
        );
      }
      final files = row.answerAttachments?[id];
      if (files is List && files.isNotEmpty) {
        yield MessageAttachments(
          connection: connection,
          attachments: [
            for (final file in files.whereType<Map<String, dynamic>>())
              AttachmentRef.fromJson(file),
          ],
        );
      }
    }
  }

  Widget _fileLink(String path, {int? line, String? subtitle}) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: const Icon(Icons.insert_drive_file_outlined, size: 16),
    title: Text(line == null ? path : '$path:$line'),
    subtitle: subtitle == null ? null : Text(preview(subtitle, 240)),
    onTap: onOpenFile == null
        ? null
        : () => onOpenFile!(line == null ? path : '$path:$line'),
  );

  Widget _field(
    BuildContext context,
    String title,
    String text, {
    String language = '',
  }) {
    final long = text.length > 16384;
    final terminal = language == 'terminal';
    var display = text;
    if (long && terminal) {
      var start = text.length - 16384;
      final unit = text.codeUnitAt(start);
      if (unit >= 0xdc00 && unit <= 0xdfff) start++;
      display = text.substring(start);
    } else if (long) {
      display = preview(text, 16383);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(title, style: Theme.of(context).textTheme.labelMedium),
            const Spacer(),
            if (long && !row.iceTruncated)
              TextButton(
                onPressed: () => openLocalText(context, title, text),
                child: const Text('查看完整内容'),
              ),
            if (!row.iceTruncated)
              IconButton(
                tooltip: '复制$title',
                icon: const Icon(Icons.copy_rounded, size: 16),
                onPressed: () => Clipboard.setData(ClipboardData(text: text)),
              ),
          ],
        ),
        if (long && terminal) const Text('仅显示末尾输出'),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: SingleChildScrollView(
            primary: false,
            reverse: terminal,
            child: row.type == 'reasoning'
                ? IceMarkdownBody(
                    cacheKey: 'reasoning-${row.key}',
                    markdown: display,
                    sourceText: row.iceTruncated || row.streaming ? null : text,
                    connection: connection,
                    threadId: row.key.source,
                    onOpenWorkspaceFile: onOpenFile,
                    incomplete: long || row.iceTruncated || row.streaming,
                  )
                : SelectableText.rich(
                    codeSpans(context, language, display),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      height: 1.55,
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
