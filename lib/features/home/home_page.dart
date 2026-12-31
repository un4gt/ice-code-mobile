import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/layout.dart';
import '../../app/shell.dart';
import '../../app/theme.dart';
import '../../connection/connection.dart';
import '../../data/home_directory.dart';
import '../../data/preferences.dart';
import '../../protocol/snapshots.dart';
import '../../widgets/ice_filter_popover.dart';
import '../../widgets/slice.dart';
import '../chat/chat_page.dart';
import '../chat/queue_sheet.dart';
import '../inspect/diff_sheet.dart';
import '../inspect/workspace_files_sheet.dart';
import '../pairing/pairing_page.dart';
import '../settings/settings_page.dart';
import '../usage/usage_page.dart';
import 'project_list.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.connection,
    this.initialTab = WorkspaceTab.chats,
  });

  final Connection connection;
  final WorkspaceTab initialTab;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late WorkspaceTab _selectedTab = widget.initialTab;
  Route<void>? _pushedChatRoute;
  String? _pushedThreadId;

  // Compact header search & filter state for Chats tab
  bool _chatsSearchOpen = false;
  final _searchController = TextEditingController();
  String _searchQuery = '';
  ThreadInboxFilter _filter = ThreadInboxFilter.all;
  String? _projectFilterId;

  // Usage tab controls
  String? _usageEnvFilterId;
  String? _usageProviderFilter;
  List<String> _usageAvailableProviders = const [
    'Codex',
    'Antigravity',
    'Claude',
    'Pi',
  ];
  final _usageRefreshSignal = ValueNotifier<int>(0);

  // Settings directory tree, sub-page navigation, search & scope filter
  SettingsCategory? _compactSettingsCategory;
  SettingsCategory _splitSettingsCategory = SettingsCategory.general;
  bool _settingsSearchOpen = false;
  final _settingsSearchController = TextEditingController();
  String _settingsSearchQuery = '';
  String? _settingsEnvFilterId;
  String? _settingsProjectFilterId;

  @override
  void initState() {
    super.initState();
    widget.connection.addListener(_syncNavigationWithThreadState);
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connection != widget.connection) {
      oldWidget.connection.removeListener(_syncNavigationWithThreadState);
      widget.connection.addListener(_syncNavigationWithThreadState);
    }
  }

  @override
  void dispose() {
    widget.connection.removeListener(_syncNavigationWithThreadState);
    _searchController.dispose();
    _settingsSearchController.dispose();
    _usageRefreshSignal.dispose();
    super.dispose();
  }

  bool _isSplitViewport(BuildContext context) =>
      WorkspaceLayoutSpec.fromSize(MediaQuery.sizeOf(context)).usesSplitChats;

  /// Pops the compact pushed `ChatPage` route if the thread was deleted/archived
  /// remotely or closed via `connection.leaveThread()`, while never popping
  /// during transient network reconnects.
  void _syncNavigationWithThreadState() {
    if (!mounted) return;
    final activeId = widget.connection.threadId;
    if (activeId == null && _pushedChatRoute != null) {
      final route = _pushedChatRoute!;
      _pushedChatRoute = null;
      _pushedThreadId = null;
      if (route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
      return;
    }
    final isSplit = _isSplitViewport(context);
    if (!isSplit && activeId != null && _pushedThreadId != activeId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!_isSplitViewport(context) &&
            widget.connection.threadId == activeId &&
            _pushedThreadId != activeId) {
          _pushCompactChatRoute(activeId);
        }
      });
    }
  }

  void _pushCompactChatRoute(String threadId) {
    if (_pushedChatRoute != null && _pushedChatRoute!.isActive) {
      Navigator.of(context).removeRoute(_pushedChatRoute!);
    }
    _pushedThreadId = threadId;
    late final MaterialPageRoute<void> route;
    route = MaterialPageRoute<void>(
      settings: RouteSettings(name: '/threads/$threadId'),
      builder: (_) => ChatPage(
        key: ValueKey(('route-chat', threadId)),
        connection: widget.connection,
        threadId: threadId,
        onClose: () {
          widget.connection.leaveThread();
        },
      ),
    );
    _pushedChatRoute = route;
    Navigator.of(context).push(route).whenComplete(() {
      if (_pushedChatRoute == route) {
        _pushedChatRoute = null;
        _pushedThreadId = null;
        if (widget.connection.threadId == threadId) {
          widget.connection.leaveThread();
        }
      }
    });
  }

  void _openThreadFromHome(String threadId, {String? messageId}) {
    if (_selectedTab != WorkspaceTab.chats) {
      setState(() => _selectedTab = WorkspaceTab.chats);
    }
    widget.connection.openThread(threadId, targetMessageId: messageId);
    if (!_isSplitViewport(context) && _pushedThreadId != threadId) {
      _pushCompactChatRoute(threadId);
    }
  }

  void _openNewTaskPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => NewTaskPage(
          connection: widget.connection,
          onCreated: (createdId) {
            Navigator.of(ctx).pop();
            _openThreadFromHome(createdId);
          },
        ),
      ),
    );
  }

  void _closeChatsSearch() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _chatsSearchOpen = false;
    });
  }

  Future<void> _showChatsFilterSheet(
    BuildContext context, {
    BuildContext? anchorContext,
  }) async {
    final connection = widget.connection;
    final shellData = connection.workspace.directory.value;
    final projects = (shellData?.projects.values.toList() ?? <Project>[])
      ..sort((a, b) => a.title.compareTo(b.title));

    await showIcePopoverOrSheet<void>(
      context: context,
      anchorContext: anchorContext,
      popoverWidth: 320,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final s = IceStrings.fromCode(connection.preferences.languageCode);
            final layoutMode = connection.preferences.homeLayout;
            final hasReset =
                _filter != ThreadInboxFilter.all || _projectFilterId != null;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IcePopoverHeader(
                  title: s.filterThreadsTitle,
                  actionLabel: hasReset ? s.resetLabel : null,
                  onAction: hasReset
                      ? () {
                          setState(() {
                            _filter = ThreadInboxFilter.all;
                            _projectFilterId = null;
                          });
                          setModalState(() {});
                        }
                      : null,
                ),
                IcePopoverSectionLabel(s.statusSectionLabel),
                IceGroupedOptionList(
                  children: [
                    for (final (f, label, icon) in [
                      (
                        ThreadInboxFilter.all,
                        s.filterAll,
                        Icons.all_inbox_rounded,
                      ),
                      (
                        ThreadInboxFilter.pending,
                        s.filterPending,
                        Icons.notifications_active_outlined,
                      ),
                      (
                        ThreadInboxFilter.running,
                        s.filterRunning,
                        Icons.bolt_rounded,
                      ),
                      (
                        ThreadInboxFilter.failed,
                        s.filterFailed,
                        Icons.error_outline_rounded,
                      ),
                    ])
                      IceFilterOptionTile(
                        leading: Icon(
                          icon,
                          size: 17,
                          color: IceShellColors.of(ctx).muted,
                        ),
                        title: label,
                        selected: _filter == f,
                        onTap: () {
                          setState(() => _filter = f);
                          setModalState(() {});
                        },
                      ),
                  ],
                ),
                if (projects.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  IcePopoverSectionLabel(s.projectSectionLabel),
                  IceGroupedOptionList(
                    children: [
                      IceFilterOptionTile(
                        leading: Icon(
                          Icons.folder_copy_outlined,
                          size: 17,
                          color: IceShellColors.of(ctx).muted,
                        ),
                        title: s.allProjects,
                        selected: _projectFilterId == null,
                        onTap: () {
                          setState(() => _projectFilterId = null);
                          setModalState(() {});
                        },
                      ),
                      for (final p in projects)
                        IceFilterOptionTile(
                          leading: ProjectMonogramBadge(
                            projectTitle: p.title,
                            size: 18,
                          ),
                          title: p.title,
                          selected: _projectFilterId == p.id,
                          onTap: () {
                            setState(() => _projectFilterId = p.id);
                            setModalState(() {});
                          },
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                IcePopoverSectionLabel(s.viewModeSectionLabel),
                IceGroupedOptionList(
                  children: [
                    IceFilterOptionTile(
                      leading: Icon(
                        Icons.view_agenda_outlined,
                        size: 17,
                        color: IceShellColors.of(ctx).muted,
                      ),
                      title: s.groupBySections,
                      selected: layoutMode == HomeLayoutMode.inbox,
                      onTap: () async {
                        await connection.preferences.setHomeLayout(
                          HomeLayoutMode.inbox,
                        );
                        setModalState(() {});
                      },
                    ),
                    IceFilterOptionTile(
                      leading: Icon(
                        Icons.account_tree_outlined,
                        size: 17,
                        color: IceShellColors.of(ctx).muted,
                      ),
                      title: s.groupByProjectFolders,
                      selected: layoutMode == HomeLayoutMode.projectTree,
                      onTap: () async {
                        await connection.preferences.setHomeLayout(
                          HomeLayoutMode.projectTree,
                        );
                        setModalState(() {});
                      },
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showUsageFilterPopover(
    BuildContext context, {
    BuildContext? anchorContext,
  }) async {
    final connection = widget.connection;
    final envs = connection.environments;

    await showIcePopoverOrSheet<void>(
      context: context,
      anchorContext: anchorContext,
      popoverWidth: 316,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final shell = IceShellColors.of(ctx);
            final s = IceStrings.fromCode(connection.preferences.languageCode);
            final hasFilter =
                _usageEnvFilterId != null || _usageProviderFilter != null;

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IcePopoverHeader(
                  title: s.filterUsageTitle,
                  actionLabel: hasFilter ? s.resetLabel : null,
                  onAction: hasFilter
                      ? () {
                          setState(() {
                            _usageEnvFilterId = null;
                            _usageProviderFilter = null;
                          });
                          setModalState(() {});
                        }
                      : null,
                ),
                if (envs != null && envs.choices.isNotEmpty) ...[
                  IcePopoverSectionLabel(s.environmentsGroup),
                  IceGroupedOptionList(
                    children: [
                      IceFilterOptionTile(
                        key: const ValueKey('usage-filter-env-all'),
                        leading: Icon(
                          Icons.layers_outlined,
                          size: 18,
                          color: shell.muted,
                        ),
                        title: s.allEnvironments,
                        trailingBadge: Text(
                          '${envs.choices.length}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: shell.muted,
                          ),
                        ),
                        selected: _usageEnvFilterId == null,
                        onTap: () {
                          setState(() => _usageEnvFilterId = null);
                          setModalState(() {});
                        },
                      ),
                      for (final env in envs.choices)
                        Builder(
                          builder: (_) {
                            final label = envs.displayLabel(env);
                            final isWsl = label.toLowerCase().contains('wsl');
                            return IceFilterOptionTile(
                              key: ValueKey('usage-filter-env-${env.id}'),
                              leading: Icon(
                                isWsl
                                    ? Icons.terminal_rounded
                                    : Icons.desktop_windows_outlined,
                                size: 17,
                                color: shell.ink,
                              ),
                              title: label,
                              trailingBadge: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6.5,
                                    height: 6.5,
                                    decoration: BoxDecoration(
                                      color: env.online
                                          ? const Color(0xFF16A34A)
                                          : shell.muted,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    env.online ? s.onlineLabel : s.offlineLabel,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: shell.muted,
                                    ),
                                  ),
                                ],
                              ),
                              selected: _usageEnvFilterId == env.id,
                              onTap: () {
                                setState(() => _usageEnvFilterId = env.id);
                                setModalState(() {});
                              },
                            );
                          },
                        ),
                    ],
                  ),
                ],
                if (_usageAvailableProviders.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  IcePopoverSectionLabel(s.providersGroup),
                  IceGroupedOptionList(
                    children: [
                      IceFilterOptionTile(
                        key: const ValueKey('usage-filter-provider-all'),
                        leading: Icon(
                          Icons.hub_outlined,
                          size: 17,
                          color: shell.muted,
                        ),
                        title: s.allProviders,
                        selected: _usageProviderFilter == null,
                        onTap: () {
                          setState(() => _usageProviderFilter = null);
                          setModalState(() {});
                        },
                      ),
                      for (final prov in _usageAvailableProviders)
                        IceFilterOptionTile(
                          key: ValueKey('usage-filter-provider-$prov'),
                          leading: ProviderBrandGlyph(provider: prov, size: 17),
                          title: prov,
                          selected: _usageProviderFilter == prov,
                          onTap: () {
                            setState(() => _usageProviderFilter = prov);
                            setModalState(() {});
                          },
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _chooseEnvironment(
    BuildContext context, {
    BuildContext? anchorContext,
  }) async {
    final connection = widget.connection;
    final key = connection.current;
    if (key == null) return;
    final entries = connection.environments;
    final permissions = connection.grant?.permissions;
    final canOperate = connection.grant?.canOperate ?? false;
    final expiry = key.expiresAt.toLocal().toString().substring(0, 16);
    final s = IceStrings.fromCode(connection.preferences.languageCode);

    final choice = await showIcePopoverOrSheet<String>(
      context: context,
      anchorContext: anchorContext,
      popoverWidth: 332,
      builder: (ctx) {
        final shell = IceShellColors.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IcePopoverHeader(title: s.authorizedEnvTitle),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text(
                '${key.origin.origin} · ${s.authExpiresAt(expiry)}',
                style: TextStyle(fontSize: 12, color: shell.muted),
              ),
            ),
            if (entries != null && entries.choices.isNotEmpty)
              IceGroupedOptionList(
                children: [
                  for (final item in entries.choices)
                    IceFilterOptionTile(
                      leading: Icon(
                        entries.displayLabel(item).toLowerCase().contains('wsl')
                            ? Icons.terminal_rounded
                            : Icons.desktop_windows_outlined,
                        size: 18,
                        color: shell.ink,
                      ),
                      title: entries.displayLabel(item),
                      subtitle:
                          '${item.online ? s.onlineLabel : s.offlineLabel} · ${item.id.substring(item.id.length - 6)}',
                      selected: item.id == entries.active,
                      onTap: () => Navigator.pop(ctx, item.id),
                    ),
                ],
              ),
            if (permissions != null) ...[
              const SizedBox(height: 10),
              IcePopoverSectionLabel(s.authScopeTitle),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: shell.groupedCard,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      canOperate ? s.authScopeOperate : s.authScopeReadOnly,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: shell.ink,
                      ),
                    ),
                    if (permissions.contains('orchestration:operate')) ...[
                      const SizedBox(height: 4),
                      Text(
                        s.authOperateWarning,
                        style: TextStyle(fontSize: 11.5, color: shell.muted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            IceGroupedOptionList(
              children: [
                IceFilterOptionTile(
                  leading: Icon(
                    Icons.refresh_rounded,
                    size: 18,
                    color: shell.ink,
                  ),
                  title: s.refreshConnection,
                  selected: false,
                  showSelectionIndicator: false,
                  onTap: () => Navigator.pop(ctx, 'retry'),
                ),
                IceFilterOptionTile(
                  leading: Icon(
                    Icons.link_off_rounded,
                    size: 18,
                    color: shell.ink,
                  ),
                  title: s.disconnectAndManage,
                  selected: false,
                  showSelectionIndicator: false,
                  onTap: () => Navigator.pop(ctx, 'disconnect'),
                ),
                IceFilterOptionTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: Theme.of(ctx).colorScheme.error,
                  ),
                  title: s.removePairing,
                  selected: false,
                  destructive: true,
                  showSelectionIndicator: false,
                  onTap: () => Navigator.pop(ctx, 'remove'),
                ),
              ],
            ),
          ],
        );
      },
    );
    if (!context.mounted || connection.current != key || choice == null) return;
    switch (choice) {
      case 'disconnect':
        connection.disconnect();
      case 'remove':
        await confirmRemove(context, connection, key);
      case 'retry':
        await connection.retry();
      default:
        if (choice != entries?.active || !connection.ready) {
          await connection.switchEnvironment(choice);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    return ListenableBuilder(
      listenable: Listenable.merge([connection, connection.preferences]),
      builder: (context, _) => IceLocaleScope(
        languageCode: connection.preferences.languageCode,
        child: Builder(
          builder: (scopedCtx) => _buildWorkspace(scopedCtx, connection),
        ),
      ),
    );
  }

  Widget _buildWorkspace(BuildContext context, Connection connection) {
    final isSplit = _isSplitViewport(context);
    if (isSplit && _pushedChatRoute != null && _pushedChatRoute!.isActive) {
      final route = _pushedChatRoute!;
      _pushedChatRoute = null;
      _pushedThreadId = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      });
    }

    return WorkspaceShell(
      selectedTab: _selectedTab,
      onSelectTab: (tab) {
        setState(() {
          if (tab == WorkspaceTab.settings &&
              _selectedTab == WorkspaceTab.settings &&
              _compactSettingsCategory != null) {
            _compactSettingsCategory = null;
          } else {
            _selectedTab = tab;
          }
        });
      },
      preferredListPaneWidth: connection.preferences.splitListPaneWidth,
      onListPaneWidthChanged: connection.preferences.setSplitListPaneWidth,
      enableSplitResizeHandle: connection.preferences.labResizableSplitPane,
      canCreateThread: connection.canOperate,
      onNewThread: connection.canOperate ? _openNewTaskPage : null,
      topBanner: _buildTopWarningBanner(context, connection),
      railFooter: _buildRailEnvironmentBadge(context, connection),
      chatsHeaderBuilder: (ctx, layout, collapsed, onToggle) =>
          _buildChatsHeader(ctx, connection, layout),
      chatsListBuilder: (ctx, layout) =>
          _buildChatsDirectoryBody(ctx, connection, layout),
      hasSelectedChat: connection.threadId != null,
      chatsDetailBuilder: (ctx, layout, sidebarCollapsed, onToggleSidebar) =>
          _buildSplitChatDetail(
            ctx,
            connection,
            sidebarCollapsed: sidebarCollapsed,
            onToggleSidebar: onToggleSidebar,
          ),
      usageHeaderBuilder: (ctx) => _buildUsageHeader(ctx, connection),
      usageBodyBuilder: (ctx) => UsagePage(
        connection: connection,
        embeddedInTab: true,
        selectedEnvFilterId: _usageEnvFilterId,
        selectedProviderFilter: _usageProviderFilter,
        onProvidersDiscovered: (providers) {
          if (providers.isNotEmpty &&
              providers.join(',') != _usageAvailableProviders.join(',')) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() => _usageAvailableProviders = providers);
              }
            });
          }
        },
        refreshSignal: _usageRefreshSignal,
      ),
      settingsHeaderBuilder: (ctx) => _buildSettingsHeader(ctx, connection),
      settingsBodyBuilder: (ctx) => _buildSettingsPrimaryPane(ctx, connection),
      settingsSplitDetailBuilder: (ctx, layout) =>
          _buildSettingsSplitDetailPane(ctx, connection),
      canPopSettingsSubPage: _compactSettingsCategory != null,
      onPopSettingsSubPage: () {
        if (_compactSettingsCategory != null) {
          setState(() => _compactSettingsCategory = null);
          return true;
        }
        return false;
      },
    );
  }

  Widget? _buildTopWarningBanner(BuildContext context, Connection connection) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    if (connection.warning != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Material(
          color: shell.groupedCard,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    connection.warning!,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: s.closeTip,
                  onPressed: connection.dismissWarning,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return null;
  }

  Widget _buildRailEnvironmentBadge(
    BuildContext context,
    Connection connection,
  ) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final online = connection.ready;
    return Builder(
      builder: (btnCtx) => Tooltip(
        message:
            connection.environments?.selectedDisplayLabel ??
            s.authorizedEnvTitle,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: connection.busy
              ? null
              : () => _chooseEnvironment(context, anchorContext: btnCtx),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: online ? const Color(0xFF16A34A) : shell.muted,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.computer_rounded, size: 18, color: shell.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChatsHeader(
    BuildContext context,
    Connection connection,
    WorkspaceLayoutSpec layout,
  ) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final envLabel = connection.environments?.selectedDisplayLabel;
    final hasActiveFilter =
        _filter != ThreadInboxFilter.all || _projectFilterId != null;

    if (_chatsSearchOpen) {
      return SizedBox(
        height: 54,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              IconButton(
                tooltip: s.exitSearchTooltip,
                onPressed: _closeChatsSearch,
                icon: Icon(Icons.arrow_back_rounded, color: shell.ink),
              ),
              Expanded(
                child: TextField(
                  key: const ValueKey('home-search'),
                  controller: _searchController,
                  autofocus: true,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: const TextStyle(fontSize: 15.5),
                  decoration: InputDecoration(
                    hintText: s.searchThreadsHint,
                    hintStyle: TextStyle(color: shell.muted),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              if (_searchQuery.isNotEmpty)
                IconButton(
                  tooltip: s.clearSearchTooltip,
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                  icon: Icon(Icons.close_rounded, size: 19, color: shell.muted),
                ),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 54,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tight = constraints.maxWidth < 305;
          return Padding(
            padding: EdgeInsets.fromLTRB(tight ? 14 : 18, 0, tight ? 4 : 8, 0),
            child: Row(
              children: [
                // T3 Wordmark style: Bold brand + regular secondary (compacts to "Ice" when sidebar is dragged narrow)
                RichText(
                  text: TextSpan(
                    style: TextStyle(
                      fontSize: tight ? 20 : 22,
                      letterSpacing: -0.6,
                      color: shell.ink,
                      fontFamilyFallback: kCjkFontFallback,
                    ),
                    children: [
                      const TextSpan(
                        text: 'Ice',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      if (!tight)
                        TextSpan(
                          text: ' Code',
                          style: TextStyle(
                            fontWeight: FontWeight.w400,
                            color: shell.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(width: tight ? 8 : 10),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Builder(
                      builder: (pillCtx) => InkWell(
                        key: const ValueKey('environments'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: connection.busy
                            ? null
                            : () => _chooseEnvironment(
                                context,
                                anchorContext: pillCtx,
                              ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: shell.sheet.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: connection.ready
                                      ? const Color(0xFF16A34A)
                                      : const Color(0xFFD97706),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  envLabel ?? s.connectFallback,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: shell.ink,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: shell.muted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('home-search'),
                  visualDensity: VisualDensity.compact,
                  tooltip: s.searchThreadsTooltip,
                  onPressed: () => setState(() => _chatsSearchOpen = true),
                  icon: Icon(Icons.search_rounded, size: 22, color: shell.ink),
                ),
                Builder(
                  builder: (filterBtnCtx) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconButton(
                        key: const ValueKey('chats-filter-button'),
                        visualDensity: VisualDensity.compact,
                        tooltip: s.filterAndViewTooltip,
                        onPressed: () => _showChatsFilterSheet(
                          context,
                          anchorContext: filterBtnCtx,
                        ),
                        icon: Icon(
                          Icons.filter_alt_outlined,
                          size: 21,
                          color: hasActiveFilter
                              ? shell.primaryAccent
                              : shell.ink,
                        ),
                      ),
                      if (hasActiveFilter)
                        Positioned(
                          right: 8,
                          top: 8,
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: shell.primaryAccent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildChatsDirectoryBody(
    BuildContext context,
    Connection connection,
    WorkspaceLayoutSpec layout,
  ) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final hasCachedShell = connection.workspace.directory.value != null;
    final working =
        connection.phase == Phase.syncing ||
        connection.phase == Phase.connecting;

    return Column(
      children: [
        if (!connection.ready && hasCachedShell)
          Container(
            width: double.infinity,
            color: shell.groupedCard,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    connection.message ?? s.resyncingDirectory,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: connection.retry,
                  child: Text(s.retryLabel),
                ),
              ],
            ),
          ),
        if (connection.ready || hasCachedShell)
          Expanded(
            child: ThreadInboxView(
              connection: connection,
              selectedThreadId: layout.usesSplitChats
                  ? connection.threadId
                  : null,
              onOpenThread: _openThreadFromHome,
              onStartNewTask: _openNewTaskPage,
              externalFilter: _filter,
              externalProjectFilterId: _projectFilterId,
              externalSearchQuery: _searchQuery,
              hideInlineToolbar: true,
            ),
          )
        else
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (working)
                      const CircularProgressIndicator.adaptive()
                    else
                      Icon(
                        Icons.cloud_off_outlined,
                        size: 34,
                        color: shell.muted,
                      ),
                    const SizedBox(height: 16),
                    Text(
                      connection.message ??
                          (connection.phase == Phase.syncing
                              ? s.syncingWorkspace
                              : s.connectingLabel),
                      textAlign: TextAlign.center,
                    ),
                    if (!working)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextButton(
                          onPressed: connection.retry,
                          child: Text(s.retryNowLabel),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSplitChatDetail(
    BuildContext context,
    Connection connection, {
    required bool sidebarCollapsed,
    required VoidCallback onToggleSidebar,
  }) {
    final activeThreadId = connection.threadId;
    if (activeThreadId == null) {
      return WorkspaceEmptyDetail(
        sidebarCollapsed: sidebarCollapsed,
        onToggleSidebar: onToggleSidebar,
        onNewThread: connection.canOperate ? _openNewTaskPage : null,
      );
    }

    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final dir = connection.workspace.directory.value;
    final summary = dir?.threads[activeThreadId];
    final detail = connection.workspace.detail.value;
    final projectTitle = summary != null
        ? dir?.projects[summary.projectId]?.title
        : null;
    final title = summary?.title ?? detail?.title ?? s.threadDetailFallback;
    final projectId = detail?.projectId ?? summary?.projectId;

    return Column(
      children: [
        SizedBox(
          height: 54,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                IconButton(
                  tooltip: sidebarCollapsed
                      ? s.expandSidebar
                      : s.collapseSidebar,
                  onPressed: onToggleSidebar,
                  icon: Icon(
                    sidebarCollapsed
                        ? Icons.view_sidebar_outlined
                        : Icons.menu_open_rounded,
                    size: 21,
                    color: shell.ink,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: shell.ink,
                        ),
                      ),
                      if (projectTitle != null)
                        Text(
                          projectTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: shell.muted),
                        ),
                    ],
                  ),
                ),
                Slice<Transcript?, int?>(
                  connection.workspace.detail,
                  (data) => data?.threadId == activeThreadId
                      ? data?.latestDiffTurnCount
                      : null,
                  (count) {
                    if (count == null) return const SizedBox.shrink();
                    return IconButton(
                      tooltip: s.viewDiffTooltip,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => DiffViewerSheet(
                            connection: connection,
                            threadId: activeThreadId,
                            turnCount: count,
                            initialFullThread: true,
                          ),
                        ),
                      ),
                      icon: Icon(
                        Icons.difference_outlined,
                        size: 20,
                        color: shell.ink,
                      ),
                    );
                  },
                ),
                if (projectId != null && connection.grant != null)
                  IconButton(
                    tooltip: s.browseFilesTooltip,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => WorkspaceFilesPage(
                          connection: connection,
                          projectId: projectId,
                          threadId: activeThreadId,
                        ),
                      ),
                    ),
                    icon: Icon(
                      Icons.folder_open_outlined,
                      size: 20,
                      color: shell.ink,
                    ),
                  ),
                IconButton(
                  tooltip: s.closeThreadTooltip,
                  onPressed: connection.leaveThread,
                  icon: Icon(Icons.close_rounded, size: 20, color: shell.muted),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ScreenSheetCard(
            insetHorizontal: true,
            child: ChatPage(
              key: ValueKey(('split-chat', activeThreadId)),
              connection: connection,
              threadId: activeThreadId,
              embedded: true,
              hideAppBar: true,
              onClose: connection.leaveThread,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildUsageHeader(BuildContext context, Connection connection) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final envs = connection.environments;
    final hasUsageFilter =
        _usageEnvFilterId != null || _usageProviderFilter != null;

    String? activeEnvName;
    if (_usageEnvFilterId != null && envs != null) {
      for (final env in envs.choices) {
        if (env.id == _usageEnvFilterId) {
          activeEnvName = envs.displayLabel(env);
          break;
        }
      }
    }

    return SizedBox(
      height: 54,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
        child: Row(
          children: [
            Text(
              s.usageTitle,
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.5,
                color: shell.ink,
              ),
            ),
            if (activeEnvName != null || _usageProviderFilter != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (activeEnvName != null)
                        _ActiveFilterHeaderChip(
                          label: activeEnvName,
                          onClear: () =>
                              setState(() => _usageEnvFilterId = null),
                        ),
                      if (activeEnvName != null && _usageProviderFilter != null)
                        const SizedBox(width: 6),
                      if (_usageProviderFilter != null)
                        _ActiveFilterHeaderChip(
                          leading: ProviderBrandGlyph(
                            provider: _usageProviderFilter!,
                            size: 13,
                          ),
                          label: _usageProviderFilter!,
                          onClear: () =>
                              setState(() => _usageProviderFilter = null),
                        ),
                    ],
                  ),
                ),
              ),
            ] else
              const Spacer(),
            Builder(
              builder: (filterBtnCtx) => Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    key: const ValueKey('usage-filter-button'),
                    tooltip: s.filterUsageTooltip,
                    onPressed: () => _showUsageFilterPopover(
                      context,
                      anchorContext: filterBtnCtx,
                    ),
                    icon: Icon(
                      Icons.filter_alt_outlined,
                      size: 22,
                      color: hasUsageFilter ? shell.primaryAccent : shell.ink,
                    ),
                  ),
                  if (hasUsageFilter)
                    Positioned(
                      right: 10,
                      top: 10,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: shell.primaryAccent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: s.refreshUsageTooltip,
              onPressed: () => _usageRefreshSignal.value++,
              icon: Icon(Icons.refresh_rounded, size: 22, color: shell.ink),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsHeader(BuildContext context, Connection connection) {
    final isSplit = _isSplitViewport(context);
    if (!isSplit && _compactSettingsCategory != null) {
      final shell = IceShellColors.of(context);
      final s = IceStrings.of(context);
      return SizedBox(
        height: 54,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 14, 0),
          child: Row(
            children: [
              IconButton(
                key: const ValueKey('settings-subpage-back'),
                tooltip: s.backToSettingsTooltip,
                onPressed: () =>
                    setState(() => _compactSettingsCategory = null),
                icon: Icon(Icons.arrow_back_rounded, color: shell.ink),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: Text(
                  _compactSettingsCategory!.title(s),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.4,
                    color: shell.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SettingsDirectoryHeaderBar(
      connection: connection,
      searchOpen: _settingsSearchOpen,
      searchController: _settingsSearchController,
      searchQuery: _settingsSearchQuery,
      selectedEnvFilterId: _settingsEnvFilterId,
      selectedProjectFilterId: _settingsProjectFilterId,
      onOpenSearch: () => setState(() => _settingsSearchOpen = true),
      onCloseSearch: () {
        _settingsSearchController.clear();
        setState(() {
          _settingsSearchQuery = '';
          _settingsSearchOpen = false;
        });
      },
      onSearchChanged: (v) => setState(() => _settingsSearchQuery = v),
      onScopeFilterChanged: (envId, projId) => setState(() {
        _settingsEnvFilterId = envId;
        _settingsProjectFilterId = projId;
      }),
    );
  }

  Widget _buildSettingsPrimaryPane(
    BuildContext context,
    Connection connection,
  ) {
    final isSplit = _isSplitViewport(context);
    if (!isSplit && _compactSettingsCategory != null) {
      return SettingsCategorySubpageView(
        connection: connection,
        category: _compactSettingsCategory!,
        selectedEnvFilterId: _settingsEnvFilterId,
        selectedProjectFilterId: _settingsProjectFilterId,
      );
    }

    return SettingsDirectoryTree(
      connection: connection,
      searchQuery: _settingsSearchQuery,
      selectedCategory: isSplit ? _splitSettingsCategory : null,
      isSidebar: isSplit,
      selectedEnvFilterId: _settingsEnvFilterId,
      selectedProjectFilterId: _settingsProjectFilterId,
      onSelectCategory: (cat) {
        setState(() {
          _splitSettingsCategory = cat;
          if (!isSplit) {
            _compactSettingsCategory = cat;
          }
        });
      },
    );
  }

  Widget _buildSettingsSplitDetailPane(
    BuildContext context,
    Connection connection,
  ) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 54,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _splitSettingsCategory.title(s),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.4,
                  color: shell.ink,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: ScreenSheetCard(
            insetHorizontal: true,
            child: SettingsCategorySubpageView(
              connection: connection,
              category: _splitSettingsCategory,
              selectedEnvFilterId: _settingsEnvFilterId,
              selectedProjectFilterId: _settingsProjectFilterId,
            ),
          ),
        ),
      ],
    );
  }
}

class _ActiveFilterHeaderChip extends StatelessWidget {
  const _ActiveFilterHeaderChip({
    required this.label,
    required this.onClear,
    this.leading,
  });

  final String label;
  final Widget? leading;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return Material(
      color: shell.sheet.withValues(alpha: 0.78),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onClear,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 4, 7, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 5)],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: shell.ink,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.close_rounded, size: 14, color: shell.muted),
            ],
          ),
        ),
      ),
    );
  }
}
