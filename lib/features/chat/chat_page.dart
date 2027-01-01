import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../connection/connection.dart';
import '../../data/local_store.dart';
import '../../data/workspace.dart' show ReadingAnchor;
import '../../protocol/snapshots.dart';
import '../../widgets/markdown_body.dart';
import '../../widgets/slice.dart';
import '../attachments/message_attachments.dart';
import '../home/project_list.dart';
import '../inspect/diff_sheet.dart';
import '../inspect/subagent_sheet.dart';
import '../inspect/turn_item_page.dart';
import '../inspect/workspace_files_sheet.dart';
import '../requests/request_cards.dart';
import 'queue_sheet.dart';
import 'thread_composer.dart';
import 'work_log.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.connection,
    required this.threadId,
    this.embedded = false,
    this.hideAppBar = false,
    this.onClose,
  });

  final Connection connection;
  final String threadId;
  final bool embedded;
  final bool hideAppBar;
  final VoidCallback? onClose;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  late final _scroll = ScrollController(
    keepScrollOffset: false,
    initialScrollOffset: widget.connection.workspace.position(widget.threadId),
  );
  final _showLatest = ValueNotifier(false);
  final _unseen = ValueNotifier(false);
  final _viewport = GlobalKey();
  final _requests = GlobalKey<PendingRequestsState>();
  final _visible = <RowId, GlobalKey>{};
  final expanded = <RowId>{};
  late final source = widget.connection.workspace.detail;
  // Message keys and turn summaries occupy separate slots in the reversed list.
  final _feed = <LocalKey>[];
  final _indexByKey = <LocalKey, int>{};
  final _groups = <RowId, List<RowId>>{};
  final _lastReplyByRun = <(String, String), RowId>{};
  final _workHeaders = <RowId, Duration?>{};
  final _summarizedRuns = <String>{};
  final _openGroups = <RowId>{};
  final _foldedRuns = <String>{};
  Object? _layout;
  TimelineRow? _latestRow;
  bool _anchoring = false;
  String? _pendingJump;

  String get _draftKey => draftKeyForThread(widget.threadId);

  @override
  void initState() {
    super.initState();
    source.addListener(_changed);
    widget.connection.addListener(_onJumpRequested);
    _scroll.addListener(_scrolled);
    _showLatest.value = _scroll.initialScrollOffset > 48;
    _rebuildFeed();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreSemanticAnchorOrJump();
    });
  }

  void _scrolled() {
    if (!_scroll.hasClients) return;
    final anchorSample = _captureVisibleAnchor();
    widget.connection.workspace.remember(
      widget.threadId,
      _scroll.offset,
      itemKey: anchorSample?.$1,
      viewportDelta: anchorSample?.$2 ?? 0,
    );
    _showLatest.value = _scroll.offset > 48;
    if (!_showLatest.value) _unseen.value = false;
  }

  (RowId, double)? _captureVisibleAnchor() {
    final viewport = _viewport.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.attached) return null;
    for (final entry in _visible.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (y + box.size.height < 0 || y > viewport.size.height) continue;
      return (entry.key, y);
    }
    return null;
  }

  void _restoreSemanticAnchorOrJump({ReadingAnchor? beforeReload}) {
    if (!mounted || !_scroll.hasClients) return;
    final jumpMsg = widget.connection.jumpToMessageId;
    if (jumpMsg != null) {
      final detail = source.value;
      if (detail != null) {
        final idx = _feed.indexWhere(
          (key) =>
              key is ValueKey<RowId> &&
              detail.rows[key.value]?.messageId == jumpMsg,
        );
        if (idx >= 0) {
          widget.connection.clearJumpTarget();
          _pendingJump = null;
        }
        if (idx >= 0 && _feed.length > 1) {
          final target =
              (_scroll.position.maxScrollExtent * (idx / (_feed.length - 1)))
                  .clamp(0.0, _scroll.position.maxScrollExtent);
          _scroll.jumpTo(target);
          return;
        }
      }
    }
    final saved =
        beforeReload ?? widget.connection.workspace.anchor(widget.threadId);
    if (saved?.itemKey != null) {
      final keyBox = _visible[saved!.itemKey!]?.currentContext
          ?.findRenderObject();
      final viewport = _viewport.currentContext?.findRenderObject();
      if (keyBox is RenderBox &&
          viewport is RenderBox &&
          keyBox.attached &&
          viewport.attached) {
        final currentY = keyBox
            .localToGlobal(Offset.zero, ancestor: viewport)
            .dy;
        final delta = currentY - saved.viewportDelta;
        if (delta.abs() > 1.0) {
          _scroll.jumpTo(
            (_scroll.offset - delta).clamp(
              0.0,
              _scroll.position.maxScrollExtent,
            ),
          );
        }
      }
    }
  }

  void _onJumpRequested() {
    final target = widget.connection.jumpToMessageId;
    if (target == null || target == _pendingJump || source.value == null) {
      return;
    }
    setState(_rebuildFeed);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _restoreSemanticAnchorOrJump(),
    );
  }

  // Keep a mounted row at its current screen position while the tail grows.
  void _anchor() {
    if (!_showLatest.value ||
        _anchoring ||
        !_scroll.hasClients ||
        _scroll.position.isScrollingNotifier.value) {
      return;
    }
    final sample = _captureVisibleAnchor();
    if (sample == null) return;
    final (rowId, y) = sample;
    final viewport = _viewport.currentContext?.findRenderObject();
    if (viewport is! RenderBox) return;
    _anchoring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _anchoring = false;
      final box = _visible[rowId]?.currentContext?.findRenderObject();
      if (!mounted ||
          box is! RenderBox ||
          !box.attached ||
          !viewport.attached ||
          !_scroll.hasClients ||
          _scroll.position.isScrollingNotifier.value) {
        return;
      }
      final delta = box.localToGlobal(Offset.zero, ancestor: viewport).dy - y;
      if (delta.abs() > 0.5) {
        _scroll.jumpTo(
          (_scroll.offset - delta).clamp(0.0, _scroll.position.maxScrollExtent),
        );
      }
    });
  }

  void _rebuildFeed() {
    final snapshot = source.value;
    final data = snapshot?.threadId == widget.threadId ? snapshot : null;
    _pendingJump = widget.connection.jumpToMessageId;
    _layout = data?.layoutIdentity;
    _groups.clear();
    _lastReplyByRun.clear();
    _workHeaders.clear();
    _summarizedRuns.clear();
    _feed.clear();
    _indexByKey.clear();
    _latestRow = null;
    final visible = <RowId>[];
    if (data != null) {
      expanded.removeWhere((key) => !data.rows.containsKey(key));
      if (_foldedRuns.isNotEmpty) {
        _foldedRuns.retainAll({
          for (final row in data.rows.values)
            if (row.type == 'user_message' &&
                row.key.source == widget.threadId &&
                data.runsById[row.runId]?.isActive == false)
              row.runId!,
        });
      }
      // Find the final reply before grouping. A tool can finish after the answer.
      final keepVisible = <String>{};
      RowId? jumpTarget;
      for (final row in data.rows.values) {
        final runId = row.runId;
        if (_pendingJump != null && row.messageId == _pendingJump) {
          jumpTarget = row.key;
          if (row.key.source == widget.threadId) _foldedRuns.remove(runId);
        }
        if (runId == null) continue;
        if (row.type == 'assistant_message') {
          _lastReplyByRun[(row.key.source, runId)] = row.key;
        }
        if (row.key.source == widget.threadId &&
            (row.failed ||
                row.pending ||
                row.streaming ||
                row.status == 'running' ||
                row.status == 'in_progress')) {
          keepVisible.add(runId);
        }
      }

      bool isCompletedWork(TimelineRow row) {
        final id = row.runId;
        if (id == null ||
            row.key.source != widget.threadId ||
            keepVisible.contains(id)) {
          return false;
        }
        final run = data.runsById[id];
        if (run == null ||
            run.isQueued ||
            (run.status != 'completed' && run.status != 'succeeded')) {
          return false;
        }
        final answer = _lastReplyByRun[(row.key.source, id)];
        if (answer == null || row.key == answer) return false;
        return row.isActivity ||
            (row.type == 'assistant_message' &&
                !row.isFinalAnswer &&
                !row.iceTruncated &&
                row.attachments.isEmpty &&
                row.context == null);
      }

      TimelineRow? previous;
      List<RowId>? group;
      bool completedWork = false;
      // A history page can extend an open group at its leading edge.
      void flushGroup() {
        final ids = group;
        if (ids == null) return;
        group = null;
        visible.add(ids.first);
        if (ids.length == 1 && data.rows[ids.first]?.type == 'subagent') return;
        _groups[ids.first] = ids;
        if (completedWork) {
          final run = data.runsById[data.rows[ids.first]!.runId]!;
          final firstSection = _summarizedRuns.add(run.id);
          _workHeaders[ids.first] = firstSection && run.startedAt != null
              ? run.completedAt?.difference(run.startedAt!)
              : null;
        }
        if ((jumpTarget != null && ids.contains(jumpTarget)) ||
            (_openGroups.isNotEmpty && ids.any(_openGroups.contains))) {
          _openGroups.add(ids.first);
          visible.addAll(ids.skip(1));
        }
      }

      for (final row in data.rows.values) {
        _latestRow = row;
        final own = row.key.source == widget.threadId;
        if (own &&
            _foldedRuns.contains(row.runId) &&
            row.type != 'user_message' &&
            !row.pending &&
            !row.failed) {
          flushGroup();
          continue;
        }
        final subagent = row.type == 'subagent';
        final work = isCompletedWork(row);
        if (work || row.isActivity || subagent) {
          if (group == null ||
              completedWork != work ||
              previous?.runId != row.runId ||
              previous?.key.source != row.key.source ||
              (previous?.type == 'subagent') != subagent) {
            flushGroup();
            group = [];
            completedWork = work;
          }
          group!.add(row.key);
        } else {
          flushGroup();
          visible.add(row.key);
        }
        previous = row;
      }
      flushGroup();
      _openGroups.removeWhere((key) => !_groups.containsKey(key));

      // Only the last visible row of a local turn owns its summary. A steer or
      // interleaved tool result must not duplicate it or move it to a new turn.
      final seenRuns = <String>{};
      for (final id in visible.reversed) {
        final runId = data.rows[id]!.runId;
        if (id.source == widget.threadId &&
            runId != null &&
            seenRuns.add(runId)) {
          final run = data.runsById[runId];
          if (run != null &&
              run.isFinished &&
              (run.threadId.isEmpty || run.threadId == widget.threadId) &&
              (run.finishedDiffTurnCount != null ||
                  run.status == 'failed' ||
                  run.canRetryUnsent ||
                  (!_summarizedRuns.contains(runId) &&
                      run.startedAt != null &&
                      run.completedAt != null))) {
            _feed.add(ValueKey<String>(runId));
          }
        }
        _feed.add(ValueKey<RowId>(id));
      }
    } else {
      _openGroups.clear();
      _foldedRuns.clear();
      expanded.clear();
    }
    for (final (index, key) in _feed.indexed) {
      _indexByKey[key] = index;
    }
  }

  void _toggleFold<T>(Set<T> state, T id) {
    _anchor();
    setState(() {
      if (!state.remove(id)) state.add(id);
      _rebuildFeed();
    });
  }

  void _changed() {
    final snapshot = source.value;
    final reloaded = _layout == null && snapshot?.threadId == widget.threadId;
    _anchor();
    final previous = _latestRow;
    if (identical(_layout, snapshot?.layoutIdentity)) {
      // Visible Slice widgets receive text deltas directly.
      _latestRow = snapshot?.rows[previous?.key];
    } else {
      setState(_rebuildFeed);
    }
    if (!reloaded &&
        _showLatest.value &&
        _latestRow != null &&
        _latestRow != previous) {
      _unseen.value = true;
    }
    if (widget.connection.jumpToMessageId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _restoreSemanticAnchorOrJump();
      });
    } else if (reloaded) {
      // The route survived eviction but the ListView now has a new position.
      // Restore only within the returned window, without paging in history.
      final saved = widget.connection.workspace.anchor(widget.threadId);
      if (saved == null || saved.offset <= 0) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_scroll.hasClients ||
            source.value?.threadId != widget.threadId) {
          return;
        }
        _scroll.jumpTo(
          saved.offset.clamp(0.0, _scroll.position.maxScrollExtent),
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _restoreSemanticAnchorOrJump(beforeReload: saved);
        });
      });
    }
  }

  @override
  void dispose() {
    source.removeListener(_changed);
    widget.connection.removeListener(_onJumpRequested);
    _scroll.dispose();
    _showLatest.dispose();
    _unseen.dispose();
    super.dispose();
  }

  void _handleBack() {
    if (_requests.currentState?.collapse() == true) return;
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      widget.connection.leaveThread();
    }
  }

  void _openDiff(int turnCount, {bool full = false}) {
    final detail = source.value;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DiffViewerSheet(
          connection: widget.connection,
          threadId: widget.threadId,
          turnCount: turnCount,
          initialFullThread: full,
          onOpenFile: detail == null
              ? null
              : (file) => _openWorkspaceFile(detail.projectId, file),
        ),
      ),
    );
  }

  void _openWorkspaceFile(String projectId, [String? filePath]) {
    final root = widget.connection.workspace.rootForThread(widget.threadId);
    final target = filePath == null ? null : workspaceTarget(filePath, root);
    if (filePath != null && target == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法确认文件属于当前工作区')));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkspaceFilesPage(
          connection: widget.connection,
          projectId: projectId,
          threadId: widget.threadId,
          initialFilePath: target?.path,
          initialLine: target?.line,
        ),
      ),
    );
  }

  void _openSubagents(List<SubagentInfo> list, {SubagentInfo? initial}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SubagentInspectorPage(
          connection: widget.connection,
          parentThreadId: widget.threadId,
          subagents: list,
          initialSubagent: initial,
        ),
      ),
    );
  }

  void _openQueueSheet() {
    final connection = widget.connection;
    final threadId = widget.threadId;
    final generation = connection.generation;
    final targetRunId = source.value?.activeRun?.id;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => ThreadQueueSheet(
        connection: connection,
        threadId: threadId,
        generation: generation,
        targetRunId: targetRunId,
      ),
    );
  }

  Widget _timelineBody({required bool working}) {
    final connection = widget.connection;
    if (connection.detailError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(connection.detailError!, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => connection.openThread(widget.threadId),
                child: const Text('重新加载'),
              ),
            ],
          ),
        ),
      );
    }
    final hasHistory = source.value?.hasMoreHistory == true;
    if (source.value == null || (_feed.isEmpty && !hasHistory)) {
      if (working) return const SizedBox.shrink();
      return ValueListenableBuilder<Transcript?>(
        valueListenable: source,
        builder: (_, data, _) => Center(
          child: data == null
              ? const CircularProgressIndicator.adaptive()
              : const Text('此会话暂无消息'),
        ),
      );
    }
    final inset = widget.embedded ? 20.0 : 16.0;
    return SizedBox.expand(
      key: _viewport,
      child: ListView.builder(
        key: const ValueKey('timeline'),
        controller: _scroll,
        reverse: true,
        itemCount: _feed.length + (hasHistory ? 1 : 0),
        padding: EdgeInsets.fromLTRB(inset, 12, inset, 4),
        findChildIndexCallback: (key) => _indexByKey[key],
        itemBuilder: (context, index) {
          if (index == _feed.length) {
            final isEn = IceStrings.of(context).isEn;
            final failed = connection.historyError != null;
            return Center(
              child: TextButton.icon(
                key: const ValueKey('load-earlier-history'),
                onPressed: connection.threadReady && !connection.loadingHistory
                    ? connection.loadEarlierHistory
                    : null,
                icon: connection.loadingHistory
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(failed ? Icons.refresh : Icons.history, size: 18),
                label: Text(
                  failed
                      ? (isEn ? 'Retry loading earlier messages' : '加载失败，点击重试')
                      : (isEn ? 'Load earlier messages' : '加载更早的消息'),
                ),
              ),
            );
          }
          final key = _feed[index];
          if (key is ValueKey<String>) {
            final run = source.value!.runsById[key.value]!;
            return _RunFooter(
              key: key,
              connection: connection,
              threadId: widget.threadId,
              run: run,
              showElapsed: !_summarizedRuns.contains(run.id),
              onOpenDiff: _openDiff,
            );
          }
          final id = (key as ValueKey<RowId>).value;
          return Slice<Transcript?, (TimelineRow?, ProjectedRun?, String?)>(
            source,
            (data) {
              final row = data?.rows[id];
              final matchingRun = data?.runsById[row?.runId];
              return (row, matchingRun, data?.projectId);
            },
            (tuple) {
              final (row, run, projectId) = tuple;
              if (row == null) return const SizedBox.shrink();
              final group = _groups[id];
              final localRun = row.key.source == widget.threadId ? run : null;
              return _TimelineEntryWidget(
                connection: connection,
                threadId: widget.threadId,
                projectId: projectId,
                row: row,
                workHeader: _workHeaders.containsKey(id)
                    ? RunWorkHeader(
                        duration: _workHeaders[id],
                        expanded: _openGroups.contains(id),
                        onTap: () => _toggleFold(_openGroups, id),
                      )
                    : null,
                showReplyActions:
                    row.type == 'assistant_message' &&
                    !row.streaming &&
                    localRun?.isActive != true &&
                    localRun?.isQueued != true &&
                    (row.runId == null ||
                        _lastReplyByRun[(id.source, row.runId!)] == id),
                group: group,
                groupOpen: _openGroups.contains(id),
                toggleGroup: () => _toggleFold(_openGroups, id),
                folded: _foldedRuns.contains(row.runId),
                toggleRun:
                    localRun != null && !localRun.isActive && !localRun.isQueued
                    ? () => _toggleFold(_foldedRuns, localRun.id)
                    : null,
                visible: _visible,
                expanded: expanded,
                onToggle: _anchor,
                onOpenFile:
                    projectId == null || row.key.source != widget.threadId
                    ? null
                    : (file) => _openWorkspaceFile(projectId, file),
                onOpenSubagent: (sub) {
                  final all = source.value?.subagents ?? [sub];
                  _openSubagents(all.isEmpty ? [sub] : all, initial: sub);
                },
              );
            },
            key: key,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final colors = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([
        connection,
        connection.preferences,
        connection.workspace.directory,
        connection.workspace.config,
      ]),
      builder: (context, _) {
        final detail = source.value;
        if (detail != null && detail.threadId != widget.threadId) {
          return const SizedBox.shrink();
        }
        final hasOperateGrant = connection.grant?.canOperate ?? false;
        final pendingOutbox = connection.pendingSendsForThread(widget.threadId);
        final run = detail?.activeRun;
        final stopping = run != null && connection.isStoppingRun(run);
        final pendingSince = connection.threadId == widget.threadId
            ? connection.pendingRunSince
            : null;
        final working =
            connection.ready &&
            detail != null &&
            (run != null || pendingSince != null);
        final projectId =
            detail?.projectId ??
            connection
                .workspace
                .directory
                .value
                ?.threads[widget.threadId]
                ?.projectId;
        final threadTitle =
            detail?.title ??
            connection
                .workspace
                .directory
                .value
                ?.threads[widget.threadId]
                ?.title ??
            '会话';

        final shell = IceShellColors.of(context);
        return Scaffold(
          // The keyboard belongs to the active route, e.g. model search.
          resizeToAvoidBottomInset: ModalRoute.isCurrentOf(context),
          backgroundColor: widget.embedded ? shell.sheet : shell.frame,
          appBar: widget.hideAppBar
              ? null
              : AppBar(
                  toolbarHeight: 68,
                  automaticallyImplyLeading: false,
                  leading: widget.embedded
                      ? IconButton(
                          tooltip: '关闭会话视图',
                          onPressed: _handleBack,
                          icon: const Icon(Icons.close_rounded),
                        )
                      : BackButton(onPressed: _handleBack),
                  titleSpacing: 0,
                  title: Slice<Shell?, (ThreadSummary?, String?)>(
                    connection.workspace.directory,
                    (data) {
                      final thread = data?.threads[widget.threadId];
                      return (thread, data?.projects[thread?.projectId]?.title);
                    },
                    (selection) {
                      final (thread, project) = selection;
                      final displayTitle = thread?.title ?? detail?.title ?? '';
                      final subLine = [
                        if (project != null && project.isNotEmpty) project,
                        if (thread != null) statusLabel(thread),
                      ].join('  ·  ');
                      if (displayTitle.isEmpty && subLine.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayTitle.isEmpty ? '会话详情' : displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (subLine.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.normal,
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                  actions: [
                    if (detail?.latestDiffTurnCount != null)
                      IconButton(
                        tooltip: '查看代码变更 Diff',
                        onPressed: () =>
                            _openDiff(detail!.latestDiffTurnCount!, full: true),
                        icon: const Icon(Icons.difference_outlined, size: 21),
                      ),
                    if (projectId != null && connection.grant != null)
                      IconButton(
                        tooltip: '浏览工作区文件',
                        onPressed: () => _openWorkspaceFile(projectId),
                        icon: const Icon(Icons.folder_open_outlined, size: 21),
                      ),
                    if (!hasOperateGrant)
                      Padding(
                        padding: const EdgeInsets.only(right: 14, left: 4),
                        child: Center(
                          child: Text(
                            '只读',
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
          body: ScreenSheetCard(
            child: Material(
              type: MaterialType.transparency,
              child: SafeArea(
                top: false,
                minimum: EdgeInsets.only(bottom: hasOperateGrant ? 10 : 0),
                child: Column(
                  children: [
                    // Non-destructive reconnecting indicator (keeps conversation readable!)
                    if (connection.current != null && !connection.ready)
                      Container(
                        width: double.infinity,
                        color: colors.surfaceContainer,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator.adaptive(
                                strokeWidth: 2,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                connection.message ??
                                    '连接中断，正在重新同步（已冻结写入，草稿已保留）…',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: connection.retry,
                              child: const Text('立即重连'),
                            ),
                          ],
                        ),
                      ),

                    // High-privilege runtime mode notice (docs §7.1 & P0-19)
                    if (hasOperateGrant &&
                        detail != null &&
                        connection.workspace.needsHighPrivilegeNotice(
                          widget.threadId,
                          detail.runtimeMode,
                        ))
                      Container(
                        width: double.infinity,
                        color: const Color(0xffd97706).withValues(alpha: 0.14),
                        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.shield_outlined,
                              size: 18,
                              color: Color(0xffd97706),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '此会话由电脑端配置为高权限模式（${detail.runtimeMode}），继续发送指令可能让主机自动执行命令或改写文件。',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(() {
                                connection.workspace.acknowledgeHighPrivilege(
                                  widget.threadId,
                                  detail.runtimeMode,
                                );
                              }),
                              child: const Text('知悉'),
                            ),
                          ],
                        ),
                      ),

                    // Uncertain / Rejected Pending Sends Outbox Banner (P0-08)
                    for (final pending in pendingOutbox)
                      if (pending.phase == PendingSendPhase.uncertain ||
                          pending.phase == PendingSendPhase.rejected)
                        _PendingOutboxBanner(
                          connection: connection,
                          record: pending,
                        ),

                    // Main virtualized conversation feed
                    Expanded(child: _timelineBody(working: working)),
                    if (working)
                      _TurnProgress(
                        key: ValueKey(widget.threadId),
                        run: run,
                        pendingSince: pendingSince,
                        pendingMessageId: connection.pendingRunMessageId,
                        stopping: stopping,
                        waitingForApproval: detail.pendingApprovals.isNotEmpty,
                        waitingForInput: detail.pendingQuestions.any(
                          (question) => question.responseMode != 'message',
                        ),
                      ),

                    // Floating status / scroll-to-bottom / subagents / queue bar
                    _FloatingControlBar(
                      detail: detail,
                      showLatest: _showLatest,
                      showUsage: !hasOperateGrant,
                      unseen: _unseen,
                      onScrollToLatest: () => _scroll.animateTo(
                        0,
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOut,
                      ),
                      onOpenQueue: _openQueueSheet,
                      onOpenSubagents:
                          detail != null && detail.subagents.isNotEmpty
                          ? () => _openSubagents(detail.subagents)
                          : null,
                    ),

                    // Pending runtime requests (Approvals & Structured User Questions)
                    if (detail != null &&
                        (detail.pendingApprovals.isNotEmpty ||
                            detail.pendingQuestions.isNotEmpty))
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * 0.42,
                        ),
                        child: SingleChildScrollView(
                          child: PendingRequests(
                            key: _requests,
                            connection: connection,
                            detail: detail,
                            threadTitle: threadTitle,
                            environmentLabel:
                                connection.environments?.selectedDisplayLabel ??
                                '',
                          ),
                        ),
                      ),

                    // Bottom Composer (only rendered when connection grants operate;
                    // read-only connections hide write controls and explain scope)
                    if (hasOperateGrant)
                      ThreadComposerBar(
                        key: ValueKey(_draftKey),
                        connection: connection,
                        threadId: widget.threadId,
                        draftKey: _draftKey,
                        detail: detail,
                      )
                    else if (connection.grant != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          border: Border(
                            top: BorderSide(color: colors.outlineVariant),
                          ),
                        ),
                        child: Text(
                          '只读连接（仅含 orchestration:read）· 如需回复、新建或审批，请在电脑端创建含操作权限的分享链接。',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// Keep the clock outside the reversed list. Ticks must not rebuild the feed
// or change the reading position while a user browses older messages.
class _TurnProgress extends StatefulWidget {
  const _TurnProgress({
    super.key,
    required this.run,
    required this.pendingSince,
    required this.pendingMessageId,
    required this.stopping,
    required this.waitingForApproval,
    required this.waitingForInput,
  });

  final ProjectedRun? run;
  final DateTime? pendingSince;
  final String? pendingMessageId;
  final bool stopping;
  final bool waitingForApproval;
  final bool waitingForInput;

  @override
  State<_TurnProgress> createState() => _TurnProgressState();
}

class _TurnProgressState extends State<_TurnProgress> {
  late Timer _tick;
  int? _initialSeconds;
  String? _unconfirmedMessageId;

  @override
  void initState() {
    super.initState();
    _startClock();
  }

  @override
  void didUpdateWidget(_TurnProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    final run = widget.run;
    final previous = oldWidget.run;
    final changedRun = previous != null && previous.id != run?.id;
    final newSend =
        run == null &&
        (widget.pendingMessageId != oldWidget.pendingMessageId ||
            widget.pendingSince != oldWidget.pendingSince);
    // A run can arrive before its message ID. Keep the local clock until
    // the association is known, even if that takes more than one update.
    final linked = run != null && run.userMessageId.isNotEmpty;
    final otherMessage =
        linked &&
        _unconfirmedMessageId != null &&
        run.userMessageId != _unconfirmedMessageId;
    if (changedRun || newSend || otherMessage) {
      _tick.cancel();
      _startClock();
    } else if (_initialSeconds == null) {
      _seedElapsed();
    }
    if (linked) _unconfirmedMessageId = null;
  }

  void _startClock() {
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    _unconfirmedMessageId = widget.pendingMessageId;
    _initialSeconds = null;
    _seedElapsed();
  }

  // Seed once from the send or an existing run. Timer ticks then carry the
  // elapsed time across starting/running updates, even if startedAt arrives late.
  void _seedElapsed() {
    final start =
        widget.pendingSince ?? widget.run?.startedAt ?? widget.run?.requestedAt;
    if (start == null) return;
    final offset = DateTime.now().difference(start).inSeconds - _tick.tick;
    _initialSeconds = offset < 0 ? 0 : offset;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  String _label(IceStrings strings) {
    if (!widget.stopping) {
      if (widget.waitingForApproval) return strings.pendingApproval;
      if (widget.waitingForInput) return strings.awaitingInput;
    }
    final seconds = (_initialSeconds ?? 0) + _tick.tick;
    final duration = seconds < 60
        ? '${seconds}s'
        : '${seconds ~/ 60}m ${seconds % 60}s';
    return strings.workingRowElapsed(duration, stopping: widget.stopping);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('turn-progress'),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
      child: Row(
        children: [
          const WorkingHaloDot(),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              _label(IceStrings.of(context)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: IceShellColors.of(context).ink,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatingControlBar extends StatelessWidget {
  const _FloatingControlBar({
    required this.detail,
    required this.showLatest,
    required this.showUsage,
    required this.unseen,
    required this.onScrollToLatest,
    required this.onOpenQueue,
    this.onOpenSubagents,
  });

  final Transcript? detail;
  final ValueListenable<bool> showLatest;
  final bool showUsage;
  final ValueListenable<bool> unseen;
  final VoidCallback onScrollToLatest;
  final VoidCallback onOpenQueue;
  final VoidCallback? onOpenSubagents;

  @override
  Widget build(BuildContext context) {
    if (detail == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final queuedCount = detail?.queuedRuns.length ?? 0;
    final subCount = detail?.subagents.length ?? 0;
    final usage = showUsage ? detail?.contextUsage : null;
    final ratio = usage?.ratio;

    return ValueListenableBuilder<bool>(
      valueListenable: showLatest,
      builder: (context, showJump, _) {
        if (!showJump && queuedCount == 0 && subCount == 0 && usage == null) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (usage != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    ratio != null
                        ? '上下文 ${(ratio * 100).clamp(0, 100).toStringAsFixed(0)}%'
                        : '已用 ${(usage.usedTokens / 1000).toStringAsFixed(1)}k tok',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              if (subCount > 0 && onOpenSubagents != null)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.smart_toy_outlined, size: 15),
                  label: Text('子任务 ($subCount)'),
                  onPressed: onOpenSubagents,
                ),
              if (queuedCount > 0)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.queue_rounded, size: 15),
                  label: Text(
                    detail?.queueHeld == true
                        ? '队列已暂停 ($queuedCount)'
                        : '排队中 ($queuedCount)',
                  ),
                  onPressed: onOpenQueue,
                ),
              if (showJump)
                ValueListenableBuilder<bool>(
                  valueListenable: unseen,
                  builder: (context, hasNew, _) => FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.arrow_downward_rounded, size: 17),
                    label: Text(hasNew ? '有新内容' : '回到底部'),
                    onPressed: onScrollToLatest,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _PendingOutboxBanner extends StatefulWidget {
  const _PendingOutboxBanner({required this.connection, required this.record});

  final Connection connection;
  final PendingSendRecord record;

  @override
  State<_PendingOutboxBanner> createState() => _PendingOutboxBannerState();
}

class _PendingOutboxBannerState extends State<_PendingOutboxBanner> {
  bool _checking = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final rec = widget.record;
    final isUncertain = rec.phase == PendingSendPhase.uncertain;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isUncertain ? const Color(0xffd97706) : colors.error,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isUncertain
                ? '尚未确认发送结果：${rec.errorHint ?? '网络中断，未自动重发'}'
                : '发送被拒绝：${rec.errorHint ?? '请修改后重试'}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: isUncertain ? const Color(0xffd97706) : colors.error,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            preview(rec.text, 80),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (isUncertain)
                TextButton(
                  onPressed: _checking || !widget.connection.ready
                      ? null
                      : () async {
                          setState(() => _checking = true);
                          try {
                            final confirmed = await widget.connection
                                .recheckUncertainSend(rec);
                            if (context.mounted && !confirmed) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('服务器记录中尚未出现此消息，可恢复为草稿重新编辑发送'),
                                ),
                              );
                            }
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(error.toString())),
                              );
                            }
                          } finally {
                            if (mounted) setState(() => _checking = false);
                          }
                        },
                  child: Text(_checking ? '核对中…' : '重新核对'),
                ),
              TextButton(
                onPressed: () =>
                    widget.connection.recoverPendingSendToDraft(rec),
                child: const Text('恢复为草稿'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimelineEntryWidget extends StatefulWidget {
  const _TimelineEntryWidget({
    required this.connection,
    required this.threadId,
    required this.projectId,
    required this.row,
    required this.workHeader,
    required this.showReplyActions,
    required this.visible,
    required this.group,
    required this.groupOpen,
    required this.toggleGroup,
    required this.folded,
    required this.toggleRun,
    required this.expanded,
    required this.onToggle,
    required this.onOpenFile,
    required this.onOpenSubagent,
  });

  final Connection connection;
  final String threadId;
  final String? projectId;
  final TimelineRow row;
  final Widget? workHeader;
  final bool showReplyActions;
  final Map<RowId, GlobalKey> visible;
  final List<RowId>? group;
  final bool groupOpen;
  final VoidCallback toggleGroup;
  final bool folded;
  final VoidCallback? toggleRun;
  final Set<RowId> expanded;
  final VoidCallback onToggle;
  final ValueChanged<String>? onOpenFile;
  final ValueChanged<SubagentInfo> onOpenSubagent;

  @override
  State<_TimelineEntryWidget> createState() => _TimelineEntryWidgetState();
}

class _TimelineEntryWidgetState extends State<_TimelineEntryWidget> {
  final _key = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.visible[widget.row.key] = _key;
  }

  @override
  void dispose() {
    widget.visible.remove(widget.row.key);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final colors = Theme.of(context).colorScheme;
    final user = row.type == 'user_message';
    final assistant = row.type == 'assistant_message';
    final plan = row.type == 'proposed_plan';
    final hidden = widget.group != null && !widget.groupOpen;
    final privateRequest = widget.connection.isPrivateRequest(
      widget.threadId,
      row,
    );
    final message = !hidden && !privateRequest && (user || assistant || plan);
    final imagesFirst = user && row.attachments.any((file) => file.isImage);
    final belowText = imagesFirst
        ? row.attachments.where((file) => !file.isImage).toList()
        : row.attachments;
    final isExpanded = widget.expanded.contains(row.key);
    const previewLimit = 1200;
    const maxParagraph = 32768;
    final long = row.text.length > previewLimit;
    final collapsed = long && !isExpanded;

    final s = IceStrings.of(context);
    final attribution = user
        ? switch (row.createdBy) {
            'agent' || 'assistant' => s.isEn ? 'Agent' : '代理消息',
            'automation' || 'system' => s.isEn ? 'Automation' : '自动任务',
            'guest' => s.isEn ? 'Guest' : '访客',
            _ => switch (row.inputIntent) {
              'steer' || 'promoted_queued_to_steer' =>
                s.isEn ? 'You · Steer' : '你 · 插入当前轮',
              'queued_turn' => s.isEn ? 'You · Queued' : '你 · 排队',
              _ => null,
            },
          }
        : null;
    final label = switch (row.type) {
      'user_message' => attribution ?? s.youRole,
      'proposed_plan' => s.isEn ? 'Proposed plan' : '计划提案',
      'system_notice' || 'notification' => s.isEn ? 'Notice' : '通知',
      'error' => s.isEn ? 'Error' : '执行失败',
      'assistant_message' =>
        row.streaming
            ? (s.isEn ? 'Assistant · Streaming…' : '助手 · 生成中…')
            : s.assistantRole,
      'reasoning' => s.isEn ? 'Reasoning' : '思考',
      'command_execution' => s.isEn ? 'Command' : '命令',
      'file_change' => s.isEn ? 'File change' : '变更',
      'compaction' => s.isEn ? 'Compaction' : '上下文整理',
      'subagent' => s.isEn ? 'Subagent' : '子任务',
      'dynamic_tool' => s.isEn ? 'Tool' : '工具',
      'web_search' => s.isEn ? 'Web search' : '网页搜索',
      'file_search' => s.isEn ? 'File search' : '文件搜索',
      'approval_request' =>
        row.pending ? s.pendingApproval : (s.isEn ? 'Approval record' : '审批记录'),
      'user_input_request' =>
        row.pending ? s.awaitingInput : (s.isEn ? 'Input record' : '提问记录'),
      'secret_request' => s.isEn ? 'Secret request' : '敏感密钥请求',
      'link_request' => s.isEn ? 'Link request' : '环境链接请求',
      'handoff_request' => s.isEn ? 'Handoff' : '会话迁移',
      'feedback_request' => s.isEn ? 'Feedback' : '反馈请求',
      _ => row.type,
    };

    return Container(
      key: _key,
      margin: widget.workHeader != null
          ? const EdgeInsets.only(bottom: 4)
          : !message
          ? const EdgeInsets.symmetric(vertical: 4)
          : EdgeInsets.only(
              bottom: user
                  ? 8
                  : plan || widget.showReplyActions
                  ? 20
                  : 4,
            ),
      padding: plan
          ? const EdgeInsets.fromLTRB(14, 6, 14, 14)
          : message && assistant && widget.workHeader == null
          ? const EdgeInsets.symmetric(horizontal: 4)
          : null,
      decoration: plan
          ? BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.outlineVariant),
            )
          : null,
      child: Column(
        crossAxisAlignment: message && user
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (widget.workHeader != null)
            widget.workHeader!
          else if (widget.group != null)
            WorkSummary(
              source: widget.connection.workspace.detail,
              ids: widget.group!,
              expanded: widget.groupOpen,
              onTap: widget.toggleGroup,
            ),
          if (message) ...[
            if (plan || (assistant && row.streaming))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    if (plan) ...[
                      Icon(
                        Icons.checklist_rounded,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: colors.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (imagesFirst)
              MessageAttachments(
                connection: widget.connection,
                attachments: row.attachments
                    .where((file) => file.isImage)
                    .toList(),
                aboveText: true,
              ),
            if (row.text.isNotEmpty)
              Semantics(
                container: true,
                label: plan || row.streaming || attribution != null
                    ? null
                    : label,
                child: user
                    ? LayoutBuilder(
                        builder: (context, constraints) => Container(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.85,
                          ),
                          decoration: BoxDecoration(
                            color: Color.alphaBlend(
                              colors.onSurface.withValues(alpha: 0.025),
                              colors.surfaceContainer,
                            ),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: SelectableText(
                            preview(
                              row.text,
                              collapsed ? previewLimit : maxParagraph,
                            ),
                            style: IceMarkdownBody.bodyStyle,
                          ),
                        ),
                      )
                    : IceMarkdownBody(
                        cacheKey: '${row.key.source}:${row.key.item}',
                        markdown: preview(row.text, maxParagraph),
                        previewLimit: collapsed ? previewLimit : null,
                        incomplete:
                            row.iceTruncated ||
                            row.text.length > maxParagraph ||
                            row.streaming,
                        sourceText: row.iceTruncated || row.streaming
                            ? null
                            : row.text,
                        connection: widget.connection,
                        threadId: row.key.source,
                        onOpenWorkspaceFile: widget.onOpenFile,
                      ),
              ),
            if (belowText.isNotEmpty || row.context != null)
              MessageAttachments(
                connection: widget.connection,
                attachments: belowText,
                messageContext: row.context,
                onOpenFile: widget.onOpenFile,
              ),
          ] else if (privateRequest || row.desktopOnly) ...[
            _DesktopOnlyCard(
              connection: widget.connection,
              threadId: widget.threadId,
              label: label,
              reason: privateRequest ? '敏感请求，请在电脑处理' : row.text,
            ),
          ] else if (!hidden &&
              row.type == 'subagent' &&
              row.subagent != null) ...[
            _SubagentTimelineCard(
              subagent: row.subagent!,
              onTap: () => widget.onOpenSubagent(row.subagent!),
            ),
          ] else if (!hidden) ...[
            WorkActivityCard(
              connection: widget.connection,
              label: label,
              row: row,
              isExpanded: isExpanded || widget.group?.length == 1,
              onToggleExpand: () {
                if (widget.group?.length == 1) {
                  widget.toggleGroup();
                  return;
                }
                widget.onToggle();
                setState(() {
                  if (isExpanded) {
                    widget.expanded.remove(row.key);
                  } else {
                    widget.expanded.add(row.key);
                  }
                });
              },
              onOpenFile: widget.onOpenFile,
            ),
          ],

          if (row.iceTruncated &&
              !privateRequest &&
              !row.desktopOnly &&
              (!hidden ||
                  (widget.workHeader == null && widget.group!.length == 1)))
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TurnItemPage(
                    connection: widget.connection,
                    rowId: row.key,
                    title: label,
                  ),
                ),
              ),
              icon: const Icon(Icons.open_in_full, size: 16),
              label: Text(s.isEn ? 'View full content' : '查看完整内容'),
            ),
          if (!row.iceTruncated && message && row.text.length > maxParagraph)
            TextButton.icon(
              onPressed: () => openLocalText(context, label, row.text),
              icon: const Icon(Icons.open_in_full, size: 16),
              label: Text(s.isEn ? 'Full text' : '查看完整原文'),
            ),
          if (message && long && !row.iceTruncated)
            TextButton(
              onPressed: () {
                widget.onToggle();
                setState(() {
                  if (isExpanded) {
                    widget.expanded.remove(row.key);
                  } else {
                    widget.expanded.add(row.key);
                  }
                });
              },
              child: Text(isExpanded ? '收起' : '展开更多'),
            ),

          if (message && (user || plan || widget.showReplyActions))
            _buildMessageActions(context, attribution),
        ],
      ),
    );
  }

  Widget _buildMessageActions(BuildContext context, String? attribution) {
    final row = widget.row;
    final user = row.type == 'user_message';
    final canCopy =
        !row.streaming && !row.iceTruncated && row.text.trim().isNotEmpty;
    final clock = user
        ? row.startedAt ?? parseInstant(row.updatedAt)
        : parseInstant(row.updatedAt) ?? row.startedAt;
    final showTime =
        widget.connection.preferences.showMessageTimestamps && clock != null;
    final canFold = user && widget.toggleRun != null;
    if (!canCopy && !canFold && !showTime && attribution == null) {
      return const SizedBox.shrink();
    }

    final s = IceStrings.of(context);
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final canQuote =
        canCopy && widget.showReplyActions && widget.connection.canOperate;
    final foldLabel = widget.folded
        ? (s.isEn ? 'Expand turn' : '展开本轮')
        : (s.isEn ? 'Collapse turn' : '折叠本轮');
    final foldIcon = widget.folded ? Icons.unfold_more : Icons.unfold_less;

    Future<void> copy() async {
      await Clipboard.setData(ClipboardData(text: row.text));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.copiedRawToast),
          duration: const Duration(seconds: 1),
        ),
      );
    }

    void showActions() {
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canCopy)
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: Text(s.copyRawTooltip),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    copy();
                  },
                ),
              if (canQuote)
                ListTile(
                  leading: const Icon(Icons.format_quote_rounded),
                  title: Text(s.isEn ? 'Quote reply' : '引用回复'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    if (!mounted || !widget.connection.canOperate) return;
                    final quoted = row.text
                        .split('\n')
                        .map((line) => '> $line')
                        .join('\n');
                    widget.connection.updateDraft(
                      draftKeyForThread(widget.threadId),
                      (draft) => draft.copyWith(
                        text: [
                          if (draft.text.isNotEmpty) draft.text,
                          quoted,
                          '',
                        ].join('\n\n'),
                      ),
                    );
                  },
                ),
              if (canFold)
                ListTile(
                  leading: Icon(foldIcon),
                  title: Text(foldLabel),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    if (mounted) widget.toggleRun?.call();
                  },
                ),
            ],
          ),
        ),
      );
    }

    final more = canQuote || canFold ? showActions : null;
    final metaStyle = TextStyle(
      color: color,
      fontSize: 13,
      height: 17 / 13,
      fontWeight: FontWeight.w500,
    );
    final time = showTime
        ? InkWell(
            onTap: more,
            child: Center(
              widthFactor: 1,
              heightFactor: 1.6,
              child: Text(messageTime(context, clock), style: metaStyle),
            ),
          )
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        alignment: user ? WrapAlignment.end : WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          if (attribution != null) Text(attribution, style: metaStyle),
          if (user && time != null) time,
          if (canCopy)
            Semantics(
              label: s.copyRawTooltip,
              button: true,
              onLongPressHint: more == null
                  ? null
                  : (s.isEn ? 'More actions' : '更多操作'),
              child: InkResponse(
                onTap: copy,
                onLongPress: more,
                radius: 20,
                child: SizedBox.square(
                  dimension: user ? 28 : 32,
                  child: Icon(
                    Icons.copy_rounded,
                    size: user ? 13 : 14,
                    color: color,
                  ),
                ),
              ),
            ),
          if (canFold && (widget.folded || !canCopy))
            IconButton(
              tooltip: foldLabel,
              onPressed: widget.toggleRun,
              icon: Icon(foldIcon, size: 17),
            ),
          if (!user && time != null) time,
        ],
      ),
    );
  }
}

class _RunFooter extends StatelessWidget {
  const _RunFooter({
    super.key,
    required this.connection,
    required this.threadId,
    required this.run,
    required this.showElapsed,
    required this.onOpenDiff,
  });

  final Connection connection;
  final String threadId;
  final ProjectedRun run;
  final bool showElapsed;
  final ValueChanged<int> onOpenDiff;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final diff = run.finishedDiffTurnCount;
    final elapsed =
        showElapsed && run.startedAt != null && run.completedAt != null
        ? run.completedAt!.difference(run.startedAt!)
        : null;
    final canRetry =
        run.canRetryUnsent &&
        connection.workspace.detail.value?.retryableRun?.id == run.id;
    final hasError =
        run.status == 'failed' &&
        ((run.error?.trim().isNotEmpty ?? false) ||
            run.providerFailure != null);
    if (diff == null && !hasError && !canRetry && elapsed == null) {
      return const SizedBox.shrink();
    }

    final failureDesc = run.providerFailure != null
        ? run.providerFailure!.describe(run.error)
        : (run.error ?? '本轮执行失败');

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasError)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.errorContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                failureDesc,
                style: TextStyle(fontSize: 12.5, color: colors.error),
              ),
            ),
          if (diff != null)
            TextButton.icon(
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              icon: const Icon(Icons.difference_outlined, size: 18),
              label: Text('查看本轮 Diff (#$diff)'),
              onPressed: () => onOpenDiff(diff),
            ),
          if (elapsed != null && !elapsed.isNegative)
            Text(
              '${activityStatus(run.status)} · ${elapsed.inMinutes} 分 ${elapsed.inSeconds % 60} 秒',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
            ),
          if (canRetry && connection.canOperateThread)
            ActionChip(
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.replay_rounded, size: 15),
              label: const Text('重试未发出消息'),
              onPressed: () async {
                try {
                  await connection.retryUnsentRun(
                    targetThreadId: threadId,
                    runId: run.id,
                  );
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(e.toString())));
                  }
                }
              },
            ),
        ],
      ),
    );
  }
}

class _SubagentTimelineCard extends StatelessWidget {
  const _SubagentTimelineCard({required this.subagent, required this.onTap});
  final SubagentInfo subagent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: ListTile(
        dense: true,
        leading: Icon(
          subagent.status == 'running'
              ? Icons.sync_rounded
              : Icons.smart_toy_outlined,
          size: 19,
          color: colors.primary,
        ),
        title: Text(
          '子任务 · ${subagent.displayTitle}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
        subtitle: Text(
          '状态：${activityStatus(subagent.status)} · 点击查看子代理记录',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, size: 19),
        onTap: onTap,
      ),
    );
  }
}

class _DesktopOnlyCard extends StatelessWidget {
  const _DesktopOnlyCard({
    required this.connection,
    required this.threadId,
    required this.label,
    required this.reason,
  });

  final Connection connection;
  final String threadId;
  final String label;
  final String reason;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final env = connection.environments?.selectedDisplayLabel ?? '当前环境';
    final shell = connection.workspace.directory.value;
    final thread = shell?.threads[threadId];
    final project = thread != null
        ? (shell?.projects[thread.projectId]?.title ?? '')
        : '';
    final locator = '$env / $project / ${thread?.title ?? threadId}';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.desktop_windows_outlined, size: 17),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: locator));
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('已复制桌面定位信息')));
                },
                icon: const Icon(Icons.copy_rounded, size: 14),
                label: const Text('复制定位', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(reason, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 2),
          Text(
            '位置：$locator',
            style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
