import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../connection/connection.dart';
import '../../data/home_directory.dart';
import '../../data/preferences.dart';
import '../../protocol/snapshots.dart';
import '../../widgets/ice_filter_popover.dart';
import '../../widgets/slice.dart';

/// Supports both the T3-style Inbox V2 view (default in `HomePage`, with
/// urgency sorting, status & project filter, local + server search,
/// Snoozed/Settled shelves, and triage menu) AND the Project-grouped folder
/// view (`ProjectList`, also preserving full compatibility with existing
/// directory tests).
class ThreadInboxView extends StatefulWidget {
  const ThreadInboxView({
    super.key,
    required this.connection,
    this.selectedThreadId,
    this.onOpenThread,
    this.onStartNewTask,
    this.externalFilter,
    this.externalProjectFilterId,
    this.externalSearchQuery,
    this.hideInlineToolbar = false,
    this.now = DateTime.now,
  });

  final Connection connection;
  final String? selectedThreadId;
  final void Function(String threadId, {String? messageId})? onOpenThread;
  final VoidCallback? onStartNewTask;
  final ThreadInboxFilter? externalFilter;
  final String? externalProjectFilterId;
  final String? externalSearchQuery;
  final bool hideInlineToolbar;
  final DateTime Function() now;

  @override
  State<ThreadInboxView> createState() => _ThreadInboxViewState();
}

class _ThreadInboxViewState extends State<ThreadInboxView> {
  final _searchController = TextEditingController();
  ThreadInboxFilter _filter = ThreadInboxFilter.all;
  String? _projectFilterId;
  String _searchQuery = '';
  Map<String, ThreadSearchMatch> _remoteMatches = const {};
  bool _searchingRemote = false;
  Timer? _searchDebounce;
  Timer? _wakeTimer;
  DateTime? _scheduledWake;
  Timer? _secondTick;

  @override
  void initState() {
    super.initState();
    _secondTick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant ThreadInboxView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.externalSearchQuery != null &&
        widget.externalSearchQuery != oldWidget.externalSearchQuery) {
      _onSearchChanged(widget.externalSearchQuery!);
    }
  }

  ThreadInboxFilter get _effectiveFilter => widget.externalFilter ?? _filter;
  String? get _effectiveProjectFilterId =>
      widget.hideInlineToolbar ? widget.externalProjectFilterId : _projectFilterId;
  String get _effectiveSearchQuery =>
      widget.externalSearchQuery ?? _searchQuery;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _wakeTimer?.cancel();
    _secondTick?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    setState(() {
      _searchQuery = raw;
      if (raw.trim().runes.length < 2) {
        _remoteMatches = const {};
        _searchingRemote = false;
      }
    });
    _searchDebounce?.cancel();
    final trimmed = raw.trim();
    if (trimmed.runes.length < 2 || !widget.connection.ready) return;
    _searchDebounce = Timer(const Duration(milliseconds: 320), () async {
      if (!mounted) return;
      setState(() => _searchingRemote = true);
      try {
        final hits = await widget.connection.searchRemoteThreads(
          trimmed,
          projectIds: _projectFilterId != null ? [_projectFilterId!] : null,
        );
        if (!mounted || _searchQuery.trim() != trimmed) return;
        setState(() {
          _remoteMatches = {for (final h in hits) h.threadId: h};
          _searchingRemote = false;
        });
      } catch (_) {
        if (mounted) setState(() => _searchingRemote = false);
      }
    });
  }

  void _armWakeTimer(DateTime? nextWake, DateTime now) {
    if (_scheduledWake == nextWake) return;
    _wakeTimer?.cancel();
    _scheduledWake = nextWake;
    if (nextWake != null && nextWake.isAfter(now)) {
      _wakeTimer = Timer(nextWake.difference(now), () {
        if (mounted) setState(() => _scheduledWake = null);
      });
    }
  }

  void _open(String threadId, {String? messageId}) {
    if (widget.onOpenThread != null) {
      widget.onOpenThread!(threadId, messageId: messageId);
    } else {
      widget.connection.openThread(threadId, targetMessageId: messageId);
    }
  }

  Future<void> _showTriageMenu(
    BuildContext context,
    InboxThreadRow row,
  ) async {
    final connection = widget.connection;
    if (!connection.canOperate) return;
    final t = row.thread;
    final now = DateTime.now();
    final s = IceStrings.fromCode(connection.preferences.languageCode);
    final choice = await showIcePopoverOrSheet<String>(
      context: context,
      builder: (ctx) {
        final shell = IceShellColors.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IcePopoverHeader(
              title: t.title.isEmpty ? s.untitledThread : t.title,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text(
                row.project.title,
                style: TextStyle(fontSize: 12, color: shell.muted),
              ),
            ),
            IceGroupedOptionList(
              children: [
                IceFilterOptionTile(
                  leading: Icon(
                    t.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                    size: 18,
                    color: shell.ink,
                  ),
                  title: t.pinned ? s.unpinThread : s.pinThread,
                  selected: false,
                  showSelectionIndicator: false,
                  onTap: () => Navigator.pop(ctx, t.pinned ? 'unpin' : 'pin'),
                ),
                if (!t.running && t.hint == null)
                  IceFilterOptionTile(
                    leading: Icon(
                      row.settled
                          ? Icons.undo_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 18,
                      color: shell.ink,
                    ),
                    title: row.settled ? s.activateThread : s.settleThread,
                    selected: false,
                    showSelectionIndicator: false,
                    onTap: () =>
                        Navigator.pop(ctx, row.settled ? 'unsettle' : 'settle'),
                  ),
                if (row.snoozed)
                  IceFilterOptionTile(
                    leading: Icon(
                      Icons.alarm_off_rounded,
                      size: 18,
                      color: shell.ink,
                    ),
                    title: s.wakeNow,
                    selected: false,
                    showSelectionIndicator: false,
                    onTap: () => Navigator.pop(ctx, 'unsnooze'),
                  )
                else if (!t.running && t.hint == null) ...[
                  IceFilterOptionTile(
                    leading: Icon(
                      Icons.schedule_rounded,
                      size: 18,
                      color: shell.ink,
                    ),
                    title: s.snooze1h,
                    selected: false,
                    showSelectionIndicator: false,
                    onTap: () => Navigator.pop(ctx, 'snooze_1h'),
                  ),
                  IceFilterOptionTile(
                    leading: Icon(
                      Icons.wb_sunny_outlined,
                      size: 18,
                      color: shell.ink,
                    ),
                    title: s.snoozeTomorrow9,
                    selected: false,
                    showSelectionIndicator: false,
                    onTap: () => Navigator.pop(ctx, 'snooze_tomorrow'),
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
    if (!context.mounted || choice == null) return;
    try {
      switch (choice) {
        case 'pin':
        case 'unpin':
        case 'settle':
        case 'unsettle':
        case 'unsnooze':
          await connection.triageThread(targetThreadId: t.id, action: choice);
        case 'snooze_1h':
          await connection.triageThread(
            targetThreadId: t.id,
            action: 'snooze',
            snoozeUntil: now.add(const Duration(hours: 1)),
          );
        case 'snooze_tomorrow':
          final tomorrow = DateTime(now.year, now.month, now.day + 1, 9);
          await connection.triageThread(
            targetThreadId: t.id,
            action: 'snooze',
            snoozeUntil: tomorrow,
          );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final workspace = connection.workspace;
    final colors = Theme.of(context).colorScheme;
    final synced = connection.ready;

    return ListenableBuilder(
      listenable: connection.preferences,
      builder: (context, _) {
        final effFilter = _effectiveFilter;
        final effProject = _effectiveProjectFilterId;
        final effSearch = _effectiveSearchQuery;
        final useTree =
            connection.preferences.homeLayout == HomeLayoutMode.projectTree &&
            effFilter == ThreadInboxFilter.all &&
            effProject == null &&
            effSearch.trim().isEmpty;

        return Slice<Shell?, Shell?>(
          workspace.directory,
          (s) => s,
          (shell) {
            if (shell == null) return const SizedBox.shrink();
            final now = widget.now().toUtc();
            final prefs = connection.preferences;
            final layout = buildInboxDirectory(
              shell,
              now,
              filter: effFilter,
              projectFilterId: effProject,
              searchQuery: effSearch,
              remoteMatches: _remoteMatches,
              autoSettle: prefs.autoSettleThreads,
              autoSettleDays: prefs.autoSettleDays,
              showWorkingSection: prefs.showWorkingSection,
            );
            _armWakeTimer(layout.nextWakeAt, now);

            final projects = shell.projects.values.toList()
              ..sort((a, b) => a.title.compareTo(b.title));

            return Column(
              children: [
                if (!widget.hideInlineToolbar) ...[
                // Search & layout switch bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 40,
                          child: TextField(
                            key: const ValueKey('home-search'),
                            controller: _searchController,
                            onChanged: _onSearchChanged,
                            style: const TextStyle(fontSize: 14),
                            decoration: InputDecoration(
                              hintText: '查找会话标题或历史消息…',
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 19,
                              ),
                              suffixIcon: _searchingRemote
                                  ? const Padding(
                                      padding: EdgeInsets.all(10),
                                      child: SizedBox(
                                        width: 16,
                                        height: 16,
                                        child:
                                            CircularProgressIndicator.adaptive(
                                              strokeWidth: 2,
                                            ),
                                      ),
                                    )
                                  : _searchQuery.isNotEmpty
                                  ? IconButton(
                                      tooltip: '清除搜索',
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
                                      onPressed: () {
                                        _searchController.clear();
                                        _onSearchChanged('');
                                      },
                                    )
                                  : null,
                              filled: true,
                              fillColor: colors.surfaceContainer,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              border: OutlineInputBorder(
                                borderSide: BorderSide.none,
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip:
                            connection.preferences.homeLayout ==
                                HomeLayoutMode.inbox
                            ? '切换为项目分组视图'
                            : '切换为任务收件箱视图',
                        onPressed: () => connection.preferences.setHomeLayout(
                          connection.preferences.homeLayout ==
                                  HomeLayoutMode.inbox
                              ? HomeLayoutMode.projectTree
                              : HomeLayoutMode.inbox,
                        ),
                        icon: Icon(
                          connection.preferences.homeLayout ==
                                  HomeLayoutMode.inbox
                              ? Icons.account_tree_outlined
                              : Icons.inbox_outlined,
                          size: 21,
                        ),
                      ),
                    ],
                  ),
                ),

                // Horizontal status & project filter pills (T3 ThreadListFilters style)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      _FilterPill(
                        label: '全部',
                        selected: _filter == ThreadInboxFilter.all,
                        onTap: () =>
                            setState(() => _filter = ThreadInboxFilter.all),
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: !synced
                            ? '待处理 · 等待同步'
                            : layout.pendingCount > 0
                            ? '${layout.pendingCount} 条会话待处理'
                            : '待处理',
                        selected: _filter == ThreadInboxFilter.pending,
                        highlight: synced && layout.pendingCount > 0,
                        onTap: () =>
                            setState(() => _filter = ThreadInboxFilter.pending),
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: layout.runningCount > 0
                            ? '运行中 (${layout.runningCount})'
                            : '运行中',
                        selected: _filter == ThreadInboxFilter.running,
                        onTap: () =>
                            setState(() => _filter = ThreadInboxFilter.running),
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: layout.failedCount > 0
                            ? '失败 (${layout.failedCount})'
                            : '失败',
                        selected: _filter == ThreadInboxFilter.failed,
                        isError: layout.failedCount > 0,
                        onTap: () =>
                            setState(() => _filter = ThreadInboxFilter.failed),
                      ),
                      if (projects.length > 1) ...[
                        const SizedBox(width: 8),
                        PopupMenuButton<String?>(
                          tooltip: '按项目筛选',
                          onSelected: (value) => setState(
                            () => _projectFilterId = value == '__all__'
                                ? null
                                : value,
                          ),
                          itemBuilder: (ctx) => [
                            CheckedPopupMenuItem<String?>(
                              value: '__all__',
                              checked: _projectFilterId == null,
                              child: const Text('全部项目'),
                            ),
                            for (final p in projects)
                              CheckedPopupMenuItem<String?>(
                                value: p.id,
                                checked: _projectFilterId == p.id,
                                child: Text(p.title),
                              ),
                          ],
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: _projectFilterId != null
                                  ? colors.primaryContainer
                                  : colors.surfaceContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.folder_outlined,
                                  size: 15,
                                  color: _projectFilterId != null
                                      ? colors.onPrimaryContainer
                                      : colors.onSurfaceVariant,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _projectFilterId == null
                                      ? '全部项目'
                                      : (shell.projects[_projectFilterId]
                                                ?.title ??
                                            '项目'),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: _projectFilterId != null
                                        ? colors.onPrimaryContainer
                                        : colors.onSurface,
                                  ),
                                ),
                                const Icon(Icons.arrow_drop_down, size: 16),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ],

                if (layout.unmatchedChildRequest)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      '有独立子会话待处理（父链缺失），请在电脑端查看',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),

                // Main list body
                Expanded(
                  child: useTree
                      ? ProjectList(
                          connection: connection,
                          selectedThreadId: widget.selectedThreadId,
                          onOpenThread: (id) => _open(id),
                          now: widget.now,
                        )
                      : _buildInboxList(context, layout, now),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildInboxList(
    BuildContext context,
    InboxDirectoryLayout layout,
    DateTime now,
  ) {
    final colors = Theme.of(context).colorScheme;
    final s = IceStrings.of(context);
    final workspace = widget.connection.workspace;
    final effFilter = _effectiveFilter;
    final effProject = _effectiveProjectFilterId;
    final effSearch = _effectiveSearchQuery.trim();
    if (layout.isEmpty) {
      final hasFilters =
          effFilter != ThreadInboxFilter.all ||
          effProject != null ||
          effSearch.isNotEmpty;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasFilters
                    ? Icons.filter_list_off_rounded
                    : Icons.inbox_outlined,
                size: 36,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                hasFilters
                    ? s.noMatchingThreads
                    : (layout.hasProjects
                          ? s.noThreadsInEnv
                          : s.noProjectsInEnv),
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              if (hasFilters && !widget.hideInlineToolbar)
                TextButton(
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _filter = ThreadInboxFilter.all;
                      _projectFilterId = null;
                      _searchQuery = '';
                      _remoteMatches = const {};
                    });
                  },
                  child: Text(s.resetLabel),
                )
              else if (!hasFilters &&
                  layout.hasProjects &&
                  widget.connection.canOperate &&
                  widget.onStartNewTask != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FilledButton.tonalIcon(
                    onPressed: widget.onStartNewTask,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(s.startNewThreadInProject),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final searching = effSearch.isNotEmpty;
    final activeExpanded = workspace.activeSectionExpanded || searching;
    final workingExpanded = workspace.workingSectionExpanded || searching;
    final settledExpanded = workspace.settledShelfExpanded || searching;
    final snoozedExpanded = workspace.snoozedShelfExpanded || searching;
    final envLabel = widget.connection.environments?.selectedDisplayLabel;

    final items = <Object>[];

    if (layout.pinnedRows.isNotEmpty) {
      items.add(
        _SectionHeaderItem(
          id: 'pinned',
          label: s.sectionPinned,
          count: layout.pinnedRows.length,
          expanded: true,
          collapsible: false,
        ),
      );
      items.addAll(layout.pinnedRows);
    }

    if (layout.activeRows.isNotEmpty) {
      items.add(
        _SectionHeaderItem(
          id: 'active',
          label: s.sectionActive,
          count: layout.activeRows.length,
          expanded: activeExpanded,
          collapsible: true,
        ),
      );
      if (activeExpanded) {
        items.addAll(layout.activeRows);
      }
    }

    if (layout.workingRows.isNotEmpty) {
      final useCompactPill =
          widget.connection.preferences.labCompactWorkingPill;
      if (workingExpanded || !useCompactPill) {
        items.add(
          _SectionHeaderItem(
            id: 'working',
            label: s.sectionWorking,
            count: layout.workingRows.length,
            expanded: workingExpanded,
            collapsible: true,
          ),
        );
        if (workingExpanded) {
          items.addAll(layout.workingRows);
        }
      } else {
        items.add(_CollapsedWorkingItem(layout.workingRows));
      }
    }

    if (layout.settledRows.isNotEmpty) {
      items.add(
        _SectionHeaderItem(
          id: 'settled',
          label: s.sectionSettled,
          count: layout.settledRows.length,
          expanded: settledExpanded,
          collapsible: true,
        ),
      );
      if (settledExpanded) {
        items.addAll(layout.settledRows);
      }
    }

    if (layout.snoozedRows.isNotEmpty) {
      items.add(
        _SectionHeaderItem(
          id: 'snoozed',
          label: s.sectionSnoozed,
          count: layout.snoozedRows.length,
          expanded: snoozedExpanded,
          collapsible: true,
        ),
      );
      if (snoozedExpanded) {
        items.addAll(layout.snoozedRows);
      }
    }

    return ListView.builder(
      key: PageStorageKey((
        'inbox',
        widget.connection.current?.id,
        widget.connection.environments?.active,
      )),
      padding: const EdgeInsets.only(bottom: 84, top: 6),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        if (item is _SectionHeaderItem) {
          return _InboxSectionHeader(
            key: ValueKey('section-header-${item.id}'),
            label: item.label,
            count: item.count,
            expanded: item.expanded,
            onToggle: !item.collapsible
                ? null
                : () => setState(() {
                    switch (item.id) {
                      case 'active':
                        workspace.activeSectionExpanded =
                            !workspace.activeSectionExpanded;
                      case 'working':
                        workspace.workingSectionExpanded =
                            !workspace.workingSectionExpanded;
                      case 'settled':
                        workspace.settledShelfExpanded =
                            !workspace.settledShelfExpanded;
                      case 'snoozed':
                        workspace.snoozedShelfExpanded =
                            !workspace.snoozedShelfExpanded;
                    }
                  }),
          );
        }
        if (item is _CollapsedWorkingItem) {
          return _CollapsedWorkingSummaryRow(
            key: const ValueKey('working-summary-pill'),
            rows: item.rows,
            onTap: () => setState(() {
              workspace.workingSectionExpanded = true;
            }),
          );
        }
        final row = item as InboxThreadRow;
        final selected = widget.selectedThreadId == row.thread.id;
        final prefs = widget.connection.preferences;
        return _InboxRowCard(
          key: ValueKey(('inbox-row', row.thread.id)),
          row: row,
          now: now,
          selected: selected,
          environmentLabel: envLabel,
          showMonogram: prefs.showRowMonogram,
          showEnvBadge: prefs.showRowEnvBadge,
          showProviderIcon: prefs.showRowProviderIcon,
          onTap: () =>
              _open(row.thread.id, messageId: row.searchMatch?.messageId),
          onLongPress: widget.connection.canOperate
              ? () => _showTriageMenu(context, row)
              : null,
        );
      },
    );
  }
}

class _SectionHeaderItem {
  const _SectionHeaderItem({
    required this.id,
    required this.label,
    required this.count,
    required this.expanded,
    required this.collapsible,
  });

  final String id;
  final String label;
  final int count;
  final bool expanded;
  final bool collapsible;
}

class _CollapsedWorkingItem {
  const _CollapsedWorkingItem(this.rows);
  final List<InboxThreadRow> rows;
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.highlight = false,
    this.isError = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool highlight;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bg = selected
        ? colors.primary
        : highlight
        ? colors.primaryContainer
        : isError
        ? colors.errorContainer
        : colors.surfaceContainer;
    final fg = selected
        ? colors.onPrimary
        : highlight
        ? colors.onPrimaryContainer
        : isError
        ? colors.onErrorContainer
        : colors.onSurface;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected || highlight
                  ? FontWeight.w600
                  : FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

/// Desktop-aligned collapsible section heading (`Active 9 v`, `Working 1 v`,
/// `Settled 17 >`), matching `crates/desktop-panels/src/sidebar/list.rs`.
class _InboxSectionHeader extends StatelessWidget {
  const _InboxSectionHeader({
    super.key,
    required this.label,
    required this.count,
    required this.expanded,
    this.onToggle,
  });

  final String label;
  final int count;
  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: shell.muted,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: shell.muted.withValues(alpha: 0.75),
            ),
          ),
          if (onToggle != null) ...[
            const SizedBox(width: 3),
            Icon(
              expanded
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.chevron_right_rounded,
              size: 16,
              color: shell.muted.withValues(alpha: 0.8),
            ),
          ],
          const Spacer(),
        ],
      ),
    );

    if (onToggle == null) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onToggle,
      child: row,
    );
  }
}

/// Compact summary row shown when `Working` is collapsed (`[IC][EN] 2 working… >`),
/// matching `working_summary(...)` in `crates/desktop-panels/src/sidebar/list.rs`.
class _CollapsedWorkingSummaryRow extends StatelessWidget {
  const _CollapsedWorkingSummaryRow({
    super.key,
    required this.rows,
    required this.onTap,
  });

  final List<InboxThreadRow> rows;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final seenProjectIds = <String>{};
    final previewProjects = <Project>[];
    for (final r in rows) {
      if (seenProjectIds.add(r.project.id)) {
        previewProjects.add(r.project);
        if (previewProjects.length >= 3) break;
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: shell.groupedCard.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 18.0 + (previewProjects.length - 1).clamp(0, 2) * 13.0,
                  height: 18,
                  child: Stack(
                    children: [
                      for (var i = 0; i < previewProjects.length; i++)
                        Positioned(
                          left: i * 13.0,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: shell.sheet,
                                width: 1.2,
                              ),
                            ),
                            child: ProjectMonogramBadge(
                              projectTitle: previewProjects[i].title,
                              size: 16,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const _WorkingHaloDot(),
                const SizedBox(width: 5),
                Text(
                  IceStrings.of(context).workingSummaryCount(rows.length),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: shell.muted,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: shell.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkingHaloDot extends StatelessWidget {
  const _WorkingHaloDot();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final core = dark ? const Color(0xFFF59E0B) : const Color(0xFFD97706);
    return Container(
      width: 10,
      height: 10,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: core.withValues(alpha: 0.20),
        shape: BoxShape.circle,
      ),
      child: Container(
        width: 5.5,
        height: 5.5,
        decoration: BoxDecoration(color: core, shape: BoxShape.circle),
      ),
    );
  }
}

String _shortEnvironmentTag(String? raw) {
  if (raw == null || raw.trim().isEmpty) return '';
  final trimmed = raw.trim();
  if (trimmed.toLowerCase().startsWith('wsl')) return 'WSL';
  return trimmed;
}

class _InboxRowCard extends StatelessWidget {
  const _InboxRowCard({
    super.key,
    required this.row,
    required this.now,
    required this.selected,
    required this.onTap,
    this.environmentLabel,
    this.showMonogram = true,
    this.showEnvBadge = true,
    this.showProviderIcon = true,
    this.onLongPress,
  });

  final InboxThreadRow row;
  final DateTime now;
  final bool selected;
  final String? environmentLabel;
  final bool showMonogram;
  final bool showEnvBadge;
  final bool showProviderIcon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final thread = row.thread;

    final stamp = s.relativeElapsed(
      row.snoozed ? thread.snoozedUntil : row.activityTime,
      now,
    );
    final workingColor =
        dark ? const Color(0xFFF59E0B) : const Color(0xFFC25E28);
    final envTag = _shortEnvironmentTag(environmentLabel);
    final isWsl = envTag == 'WSL';

    Widget buildTrailingStatus() {
      switch (row.visualStatus) {
        case InboxVisualStatus.approval:
        case InboxVisualStatus.desktopOnlyRequest:
          final text = row.visualStatus == InboxVisualStatus.desktopOnlyRequest
              ? s.desktopRequired
              : (row.childPending && thread.hint == null
                    ? s.subagentApproval
                    : s.pendingApproval);
          final fg = dark ? const Color(0xFFFBBF24) : const Color(0xFF92400E);
          final bg = fg.withValues(alpha: dark ? 0.18 : 0.11);
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          );
        case InboxVisualStatus.userInput:
          final text = thread.pendingBlocking
              ? s.awaitingInput
              : s.awaitingSupplement;
          final fg = dark ? const Color(0xFFA5B4FC) : const Color(0xFF4338CA);
          final bg = fg.withValues(alpha: dark ? 0.18 : 0.10);
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          );
        case InboxVisualStatus.working:
          final elapsed = s.relativeElapsed(
            row.workingStartedAt ?? row.activityTime,
            now,
            working: true,
          );
          final label = s.workingRowElapsed(
            elapsed,
            stopping: thread.stopRequested,
          );
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _WorkingHaloDot(),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: workingColor,
                ),
              ),
            ],
          );
        case InboxVisualStatus.usageLimited:
        case InboxVisualStatus.failed:
          final errColor = row.visualStatus == InboxVisualStatus.usageLimited
              ? (dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706))
              : colors.error;
          final errText = row.visualStatus == InboxVisualStatus.usageLimited
              ? s.usageLimitedShort
              : s.failedShort;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 5.5,
                height: 5.5,
                decoration: BoxDecoration(
                  color: errColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                stamp.isEmpty ? errText : '$errText · $stamp',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: errColor,
                ),
              ),
            ],
          );
        case InboxVisualStatus.woke:
        case InboxVisualStatus.unseenDone:
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 5.5,
                height: 5.5,
                decoration: BoxDecoration(
                  color: shell.primaryAccent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                stamp,
                style: TextStyle(
                  fontSize: 12.5,
                  color: shell.muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          );
        case InboxVisualStatus.ready:
          return Text(
            stamp,
            style: TextStyle(
              fontSize: 12.5,
              color: shell.muted,
              fontWeight: FontWeight.w400,
            ),
          );
      }
    }

    final emphasized =
        selected ||
        row.hasAnyPending ||
        row.visualStatus == InboxVisualStatus.unseenDone;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
      child: Material(
        color: selected ? shell.rowSelected : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9.5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Line 1: Full-width Thread Title + Status / Working Elapsed / Relative Time
                Row(
                  children: [
                    if (thread.pinned) ...[
                      Icon(
                        Icons.push_pin_rounded,
                        size: 13,
                        color: shell.muted,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        thread.title.isEmpty ? s.untitledThread : thread.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.32,
                          color: shell.ink,
                          fontWeight:
                              emphasized ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    buildTrailingStatus(),
                  ],
                ),
                const SizedBox(height: 5),
                // Line 2: [Monogram] project-name · [Env] + Provider Brand Glyph
                Row(
                  children: [
                    if (showMonogram) ...[
                      ProjectMonogramBadge(
                        projectTitle: row.project.title,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              row.project.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: shell.muted,
                                height: 1.2,
                              ),
                            ),
                          ),
                          if (showEnvBadge && envTag.isNotEmpty) ...[
                            Text(
                              ' · ',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: shell.muted.withValues(alpha: 0.75),
                              ),
                            ),
                            Icon(
                              isWsl
                                  ? Icons.terminal_rounded
                                  : Icons.desktop_windows_outlined,
                              size: 12,
                              color: shell.muted.withValues(alpha: 0.85),
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                envTag,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: shell.muted,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (showProviderIcon) ...[
                      const SizedBox(width: 8),
                      Opacity(
                        opacity: row.settled ? 0.65 : 0.92,
                        child: ProviderBrandGlyph(
                          provider: thread.providerInstanceId.isNotEmpty
                              ? thread.providerInstanceId
                              : thread.modelSelection.model,
                          size: 15,
                        ),
                      ),
                    ],
                  ],
                ),
                if (row.searchMatch != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    row.searchMatch!.snippet,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: shell.primaryAccent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// ProjectList (Project-grouped directory view; preserves M0 test contract)
// ---------------------------------------------------------------------------

class ProjectList extends StatefulWidget {
  const ProjectList({
    super.key,
    required this.connection,
    this.selectedThreadId,
    this.onOpenThread,
    this.now = DateTime.now,
  });

  final Connection connection;
  final String? selectedThreadId;
  final ValueChanged<String>? onOpenThread;
  final DateTime Function() now;

  @override
  State<ProjectList> createState() => _ProjectListState();
}

class _ProjectListState extends State<ProjectList> {
  Timer? _timer;
  DateTime? _scheduledAt;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  HomeDirectory? _group(Shell? shell) {
    final workspace = widget.connection.workspace;
    final now = widget.now().toUtc();
    final result = shell == null
        ? null
        : homeDirectory(
            shell,
            now,
            collapsed: workspace.collapsedProjects,
            includeOlder: workspace.includeOlder,
          );

    final next = result?.nextChange;
    if (_scheduledAt != next) {
      _timer?.cancel();
      _scheduledAt = next;
      if (next != null) {
        _timer = Timer(next.difference(now), () {
          if (mounted) setState(() => _scheduledAt = null);
        });
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final workspace = connection.workspace;
    final source = workspace.directory;
    return Slice<Shell?, HomeDirectory?>(
      source,
      _group,
      (directory) {
        if (directory == null) return const SizedBox.shrink();
        final entries = directory.entries;
        final header = directory.older > 0 || directory.unmatchedRequest;
        if (entries.isEmpty && !header) {
          return Center(
            child: Text(
              directory.hasProjects ? '此环境暂无可查看的会话' : '此环境暂无项目',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        return ListView.builder(
          key: PageStorageKey((
            connection.current?.id,
            connection.environments?.active,
          )),
          padding: const EdgeInsets.only(bottom: 32, top: 8),
          itemCount: entries.length + (header ? 1 : 0),
          itemBuilder: (context, index) {
            if (header && index == 0) {
              return Column(
                children: [
                  if (directory.unmatchedRequest)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      child: Text('有子会话待处理，请在电脑查看'),
                    ),
                  if (directory.older > 0)
                    TextButton.icon(
                      icon: Icon(
                        workspace.includeOlder
                            ? Icons.expand_less_rounded
                            : Icons.history_rounded,
                        size: 18,
                      ),
                      label: Text(
                        workspace.includeOlder
                            ? '只看近期会话'
                            : '显示其余 ${directory.older} 条会话',
                      ),
                      onPressed: () => setState(() {
                        workspace.includeOlder = !workspace.includeOlder;
                      }),
                    ),
                ],
              );
            }
            final entry = entries[index - (header ? 1 : 0)];
            final id = entry.thread;
            if (id == null) return _projectHeader(context, entry);
            return Slice<Shell?, ThreadSummary?>(
              source,
              (snapshot) => snapshot?.threads[id],
              (thread) {
                if (thread == null) return const SizedBox.shrink();
                return _ThreadTile(
                  thread: thread,
                  now: widget.now(),
                  selected: widget.selectedThreadId == id,
                  childPending: entry.childPending,
                  older: entry.older,
                  onTap: () {
                    if (widget.onOpenThread != null) {
                      widget.onOpenThread!(id);
                    } else {
                      connection.openThread(id);
                    }
                  },
                );
              },
              key: ValueKey(('thread', id)),
            );
          },
        );
      },
      equals: (a, b) =>
          a?.older == b?.older &&
          a?.hasProjects == b?.hasProjects &&
          a?.unmatchedRequest == b?.unmatchedRequest &&
          listEquals(a?.entries, b?.entries),
    );
  }

  Widget _projectHeader(BuildContext context, HomeEntry entry) {
    final colors = Theme.of(context).colorScheme;
    final collapsed = widget.connection.workspace.collapsedProjects;
    final project = entry.project;
    final closed = collapsed.contains(project.id);
    return InkWell(
      key: ValueKey(('project', project.id)),
      onTap: () => setState(() {
        if (closed) {
          collapsed.remove(project.id);
        } else {
          collapsed.add(project.id);
        }
      }),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 11),
        child: Row(
          children: [
            Icon(
              closed ? Icons.folder_outlined : Icons.folder_open_rounded,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                project.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              entry.childPending ? '待处理 · ${entry.count}' : '${entry.count}',
              style: TextStyle(
                fontSize: 13,
                color: entry.childPending
                    ? colors.primary
                    : colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 6),
            AnimatedRotation(
              duration: const Duration(milliseconds: 150),
              turns: closed ? -0.25 : 0,
              child: Icon(
                Icons.expand_more_rounded,
                color: colors.onSurfaceVariant,
                size: 19,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String statusLabel(ThreadSummary thread) {
  return thread.hint ??
      switch (thread.status) {
        'running' || 'starting' || 'queued' || 'compacting' => '进行中',
        'completed' => '已完成',
        'failed' => '失败',
        'cancelled' || 'interrupted' => '已停止',
        'idle' => '空闲',
        'waiting' => '等待中',
        _ => '状态未知',
      };
}

class _ThreadTile extends StatelessWidget {
  const _ThreadTile({
    required this.thread,
    required this.onTap,
    required this.childPending,
    required this.older,
    required this.now,
    this.selected = false,
  });

  final bool childPending;
  final bool older;
  final bool selected;
  final DateTime now;
  final ThreadSummary thread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final status = statusLabel(thread);
    final label = childPending
        ? (thread.hint == null ? '子会话待处理，请在电脑查看' : '$status · 子会话待处理')
        : older
        ? '${thread.snoozedUntil?.isAfter(now) == true ? '稍后提醒' : '历史'} · $status'
        : status;
    final color = childPending || thread.hint != null || status == '进行中'
        ? colors.primary
        : status == '失败'
        ? colors.error
        : colors.onSurfaceVariant;
    final date = activityAt(thread, now)?.toLocal();
    final today = now.toLocal();
    final stamp = date == null
        ? ''
        : DateUtils.isSameDay(date, today)
        ? date.toString().substring(11, 16)
        : '${date.month}/${date.day}';
    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: 0.42)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 18,
                height: 24,
                child: thread.pinned
                    ? Icon(
                        Icons.push_pin_outlined,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      )
                    : Center(child: Icon(Icons.circle, size: 6, color: color)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            thread.title.isEmpty ? '未命名会话' : thread.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              height: 1.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          stamp,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        text: label,
                        style: TextStyle(fontSize: 13, color: color),
                        children: [
                          if (thread.preview.isNotEmpty)
                            TextSpan(
                              text: '  ·  ${thread.preview}',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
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
