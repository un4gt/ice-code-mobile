import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/layout.dart';
import '../../app/theme.dart';
import '../../connection/connection.dart';
import '../../protocol/snapshots.dart';
import '../../widgets/ice_filter_popover.dart';
import 'subpages/agents_and_code_subpages.dart';
import 'subpages/connections_and_app_subpages.dart';
import 'subpages/maintenance_and_system_subpages.dart';

/// Approved 18 directory entries across 5 grouped sections on Settings, each
/// opening its dedicated second-level sub-page.
enum SettingsCategory {
  // 1. Connections
  environments,
  notifications,

  // 2. App & Interface (unlabelled card)
  general,
  appearance,
  threadRows,
  chat,
  voice,

  // 3. Agents
  providers,
  threads,
  scheduledTasks,
  tools,

  // 4. Code
  projects,
  sourceControl,
  worktrees,

  // 5. Maintenance & System (unlabelled card)
  maintenance,
  labs,
  about,
  archive;

  String title(IceStrings s) => switch (this) {
    SettingsCategory.environments => s.rowEnvironments,
    SettingsCategory.notifications => s.rowNotifications,
    SettingsCategory.general => s.pageGeneral,
    SettingsCategory.appearance => s.pageAppearance,
    SettingsCategory.threadRows => s.pageThreadRows,
    SettingsCategory.chat => s.pageChat,
    SettingsCategory.voice => s.pageVoice,
    SettingsCategory.providers => s.pageProviders,
    SettingsCategory.threads => s.pageThreads,
    SettingsCategory.scheduledTasks => s.pageScheduledTasks,
    SettingsCategory.tools => s.pageTools,
    SettingsCategory.projects => s.pageProjects,
    SettingsCategory.sourceControl => s.pageSourceControl,
    SettingsCategory.worktrees => s.pageWorktrees,
    SettingsCategory.maintenance => s.pageMaintenance,
    SettingsCategory.labs => s.pageLabs,
    SettingsCategory.about => s.pageAbout,
    SettingsCategory.archive => s.pageArchive,
  };

  /// Categories dependent on an online host environment dim when disconnected.
  bool get requiresOnlineHost => switch (this) {
    SettingsCategory.providers ||
    SettingsCategory.threads ||
    SettingsCategory.tools ||
    SettingsCategory.sourceControl ||
    SettingsCategory.worktrees => true,
    _ => false,
  };

  List<_ChildKeywordEntry> get _childSearchEntries => switch (this) {
    SettingsCategory.environments => const [
      _ChildKeywordEntry(
        en: 'Paired host & environments',
        zh: '已配对主机与多环境切换',
        keywords:
            'host address online offline expiry windows wsl ubuntu refresh pair disconnect revoke 主机 地址 在线 离线 过期 刷新 配对 断开 撤销',
      ),
    ],
    SettingsCategory.notifications => const [
      _ChildKeywordEntry(
        en: 'Thread & approval notifications',
        zh: '会话通知与待审批提醒',
        keywords:
            'thread notification completion failed approval question banner 会话通知 完成 失败 待审批 提问 提醒',
      ),
    ],
    SettingsCategory.general => const [
      _ChildKeywordEntry(
        en: 'Display language',
        zh: '界面语言',
        keywords: 'language english chinese 简体中文 英文 语言 i18n',
      ),
      _ChildKeywordEntry(
        en: 'Working section',
        zh: '独立「进行中」分组',
        keywords: 'working section active 进行中 分组',
      ),
      _ChildKeywordEntry(
        en: 'Time format',
        zh: '时间格式',
        keywords: '24h 12h clock 时间 24小时制 12小时制',
      ),
      _ChildKeywordEntry(
        en: 'Confirmations',
        zh: '二次确认开关',
        keywords: 'confirm unpin archive delete 二次确认 取消置顶 归档 删除',
      ),
    ],
    SettingsCategory.appearance => const [
      _ChildKeywordEntry(
        en: 'Color mode',
        zh: '配色模式',
        keywords: 'color mode system light dark 跟随系统 浅色 深色 主题',
      ),
      _ChildKeywordEntry(
        en: 'Theme & chat background',
        zh: '主题与聊天背景',
        keywords: 'theme wallpaper chat background 主题 聊天背景 壁纸',
      ),
      _ChildKeywordEntry(
        en: 'Font size scaling',
        zh: '界面与对话字号缩放',
        keywords: 'font text size scale 字号 字体 缩放',
      ),
    ],
    SettingsCategory.threadRows => const [
      _ChildKeywordEntry(
        en: 'List organization & project order',
        zh: '列表组织方式与项目排序',
        keywords:
            'active working settled project folder sort recent name 状态分组 项目目录 排序 最近活动',
      ),
      _ChildKeywordEntry(
        en: 'Thread row metadata',
        zh: '会话行元信息展示',
        keywords: 'monogram provider icon 项目缩写 提供方图标',
      ),
    ],
    SettingsCategory.chat => const [
      _ChildKeywordEntry(
        en: 'Follow-up behavior (Queue / Steer)',
        zh: '运行中追问行为（排队 / 实时引导）',
        keywords: 'queue steer follow up 追问 排队 实时引导',
      ),
      _ChildKeywordEntry(
        en: 'Show skills in slash menu',
        zh: '斜杠菜单显示技能',
        keywords: 'slash skill menu 斜杠 技能',
      ),
      _ChildKeywordEntry(
        en: 'Message timestamps',
        zh: '显示消息发送时间',
        keywords: 'timestamp message time 发送时间 时间戳',
      ),
    ],
    SettingsCategory.voice => const [
      _ChildKeywordEntry(
        en: 'Voice input & dictation',
        zh: '语音输入与听写',
        keywords: 'voice mic speech dictation 语音 听写 麦克风',
      ),
    ],
    SettingsCategory.providers => const [
      _ChildKeywordEntry(
        en: 'Provider status, quota & models',
        zh: 'Provider 状态、额度与模型管理',
        keywords:
            'provider codex antigravity claude pi cursor opencode model title quota fast hidden 模型提供方 标题生成 额度 隐藏模型 速度',
      ),
    ],
    SettingsCategory.threads => const [
      _ChildKeywordEntry(
        en: 'Default model, permissions & auto-settle',
        zh: '会话默认配置（模型、执行权限、自动归置）',
        keywords:
            'default fallback model approval full access thinking auto-settle 会话默认配置 备选模型 思考强度 自动归置',
      ),
    ],
    SettingsCategory.scheduledTasks => const [
      _ChildKeywordEntry(
        en: 'Scheduled & recurring tasks',
        zh: '主机端定时与周期任务',
        keywords: 'cron schedule recurring task 定时 周期 任务',
      ),
    ],
    SettingsCategory.tools => const [
      _ChildKeywordEntry(
        en: 'MCP servers, terminal & subagent tools',
        zh: 'MCP 服务、终端命令与子智能体工具',
        keywords: 'mcp terminal file subagent tool 终端 文件 子智能体 工具',
      ),
    ],
    SettingsCategory.projects => const [
      _ChildKeywordEntry(
        en: 'Workspace projects & default directory',
        zh: '工作区项目列表与默认存放目录',
        keywords: 'project workspace root default directory 项目 根目录 存放目录',
      ),
    ],
    SettingsCategory.sourceControl => const [
      _ChildKeywordEntry(
        en: 'Diff preferences & commit/PR rules',
        zh: 'Diff 检视偏好与 Commit/PR 规范',
        keywords:
            'git diff review commit pr pull request issue 差异 代码审查 提交规范 议题',
      ),
    ],
    SettingsCategory.worktrees => const [
      _ChildKeywordEntry(
        en: 'Remote branch & worktree location',
        zh: '远程分支创建与 Worktree 存放位置',
        keywords: 'worktree remote branch directory 工作树 远程分支',
      ),
    ],
    SettingsCategory.maintenance => const [
      _ChildKeywordEntry(
        en: 'Clear temporary cache & local drafts',
        zh: '清除临时图片缓存与本地草稿',
        keywords: 'cache image drafts clear 本机清理 缓存 未发送草稿',
      ),
      _ChildKeywordEntry(
        en: 'Sanitized diagnostics log',
        zh: '脱敏诊断日志',
        keywords: 'diagnostics sanitized log report 脱敏 诊断 日志 报告',
      ),
      _ChildKeywordEntry(
        en: 'Resync host directory snapshot',
        zh: '主机目录快照重同步',
        keywords: 'resync snapshot directory 快照 重同步',
      ),
    ],
    SettingsCategory.labs => const [
      _ChildKeywordEntry(
        en: 'Experimental feature flags',
        zh: '实验性功能开关',
        keywords: 'labs beta experimental 实验 实验室',
      ),
    ],
    SettingsCategory.about => const [
      _ChildKeywordEntry(
        en: 'Check for updates',
        zh: '检查更新',
        keywords: 'android release apk download update 升级 下载更新 自动更新',
      ),
      _ChildKeywordEntry(
        en: 'Version, protocol & open-source licenses',
        zh: '客户端版本、协议版本与开源许可证',
        keywords: 'about version protocol host license 关于 版本 协议 开源许可证',
      ),
    ],
    SettingsCategory.archive => const [
      _ChildKeywordEntry(
        en: 'Archived threads',
        zh: '已归档会话查看与恢复',
        keywords: 'archive restore history 归档 恢复',
      ),
    ],
  };
}

class _ChildKeywordEntry {
  const _ChildKeywordEntry({
    required this.en,
    required this.zh,
    required this.keywords,
  });

  final String en;
  final String zh;
  final String keywords;

  String label(IceStrings s) => s.isEn ? en : zh;
}

class _DirectorySectionDef {
  const _DirectorySectionDef({this.heading, required this.categories});

  final String Function(IceStrings s)? heading;
  final List<SettingsCategory> categories;
}

final List<_DirectorySectionDef> _kSettingsDirectorySections = [
  // 1. Connections
  _DirectorySectionDef(
    heading: (s) => s.sectionConnections,
    categories: const [
      SettingsCategory.environments,
      SettingsCategory.notifications,
    ],
  ),
  // 2. Unlabelled App & Interface group
  const _DirectorySectionDef(
    categories: [
      SettingsCategory.general,
      SettingsCategory.appearance,
      SettingsCategory.threadRows,
      SettingsCategory.chat,
      SettingsCategory.voice,
    ],
  ),
  // 3. Agents
  _DirectorySectionDef(
    heading: (s) => s.sectionAgents,
    categories: const [
      SettingsCategory.providers,
      SettingsCategory.threads,
      SettingsCategory.scheduledTasks,
      SettingsCategory.tools,
    ],
  ),
  // 4. Code
  _DirectorySectionDef(
    heading: (s) => s.sectionCode,
    categories: const [
      SettingsCategory.projects,
      SettingsCategory.sourceControl,
      SettingsCategory.worktrees,
    ],
  ),
  // 5. Unlabelled Maintenance & System group
  const _DirectorySectionDef(
    categories: [
      SettingsCategory.maintenance,
      SettingsCategory.labs,
      SettingsCategory.about,
      SettingsCategory.archive,
    ],
  ),
];

/// Dispatches any of the 18 `SettingsCategory` targets to its dedicated
/// second-level sub-page widget.
class SettingsCategorySubpageView extends StatelessWidget {
  const SettingsCategorySubpageView({
    super.key,
    required this.connection,
    required this.category,
    this.selectedEnvFilterId,
    this.selectedProjectFilterId,
    this.onOpenPairing,
  });

  final Connection connection;
  final SettingsCategory category;
  final String? selectedEnvFilterId;
  final String? selectedProjectFilterId;
  final VoidCallback? onOpenPairing;

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: ValueKey('settings-subpage-${category.name}'),
      child: switch (category) {
        SettingsCategory.environments => EnvironmentsSubpage(
          connection: connection,
          selectedEnvFilterId: selectedEnvFilterId,
          onOpenPairing: onOpenPairing,
        ),
        SettingsCategory.notifications => NotificationsSubpage(
          connection: connection,
        ),
        SettingsCategory.general => GeneralSubpage(connection: connection),
        SettingsCategory.appearance => AppearanceSubpage(
          connection: connection,
        ),
        SettingsCategory.threadRows => ThreadRowsSubpage(
          connection: connection,
        ),
        SettingsCategory.chat => ChatSubpage(connection: connection),
        SettingsCategory.voice => VoiceSubpage(connection: connection),
        SettingsCategory.providers => ProvidersSubpage(
          connection: connection,
          selectedEnvFilterId: selectedEnvFilterId,
        ),
        SettingsCategory.threads => ThreadsSubpage(
          connection: connection,
          selectedEnvFilterId: selectedEnvFilterId,
        ),
        SettingsCategory.scheduledTasks => ScheduledTasksSubpage(
          connection: connection,
          selectedProjectFilterId: selectedProjectFilterId,
        ),
        SettingsCategory.tools => ToolsSubpage(
          connection: connection,
          selectedEnvFilterId: selectedEnvFilterId,
        ),
        SettingsCategory.projects => ProjectsSubpage(
          connection: connection,
          selectedProjectFilterId: selectedProjectFilterId,
        ),
        SettingsCategory.sourceControl => SourceControlSubpage(
          connection: connection,
          selectedEnvFilterId: selectedEnvFilterId,
        ),
        SettingsCategory.worktrees => WorktreesSubpage(
          connection: connection,
          selectedEnvFilterId: selectedEnvFilterId,
        ),
        SettingsCategory.maintenance => MaintenanceSubpage(
          connection: connection,
        ),
        SettingsCategory.labs => LabsSubpage(connection: connection),
        SettingsCategory.about => AboutSubpage(connection: connection),
        SettingsCategory.archive => ArchiveSubpage(
          connection: connection,
          selectedProjectFilterId: selectedProjectFilterId,
        ),
      },
    );
  }
}

/// Opens the T3-styled environment & project scope filter popover (`▽ Filter`).
Future<void> showSettingsScopeFilterPopover({
  required BuildContext context,
  BuildContext? anchorContext,
  required Connection connection,
  required String? selectedEnvId,
  required String? selectedProjectId,
  required void Function(String? envId, String? projectId) onChanged,
}) async {
  final envs = connection.environments;
  final projects =
      (connection.workspace.directory.value?.projects.values.toList() ??
            <Project>[])
        ..sort((a, b) => a.title.compareTo(b.title));

  var currentEnv = selectedEnvId;
  var currentProject = selectedProjectId;

  await showIcePopoverOrSheet<void>(
    context: context,
    anchorContext: anchorContext,
    popoverWidth: 316,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final shell = IceShellColors.of(ctx);
          final s = IceStrings.fromCode(connection.preferences.languageCode);
          final hasFilter = currentEnv != null || currentProject != null;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IcePopoverHeader(
                title: s.filterSettingsTitle,
                actionLabel: hasFilter ? s.resetLabel : null,
                onAction: hasFilter
                    ? () {
                        currentEnv = null;
                        currentProject = null;
                        onChanged(null, null);
                        setModalState(() {});
                      }
                    : null,
              ),
              if (envs != null && envs.choices.isNotEmpty) ...[
                IcePopoverSectionLabel(s.environmentsGroup),
                IceGroupedOptionList(
                  children: [
                    IceFilterOptionTile(
                      key: const ValueKey('settings-filter-env-all'),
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
                      selected: currentEnv == null,
                      onTap: () {
                        currentEnv = null;
                        onChanged(currentEnv, currentProject);
                        setModalState(() {});
                      },
                    ),
                    for (final env in envs.choices)
                      Builder(
                        builder: (_) {
                          final label = envs.displayLabel(env);
                          final isWsl = label.toLowerCase().contains('wsl');
                          return IceFilterOptionTile(
                            key: ValueKey('settings-filter-env-${env.id}'),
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
                            selected: currentEnv == env.id,
                            onTap: () {
                              currentEnv = env.id;
                              onChanged(currentEnv, currentProject);
                              setModalState(() {});
                            },
                          );
                        },
                      ),
                  ],
                ),
              ],
              if (projects.isNotEmpty) ...[
                const SizedBox(height: 10),
                IcePopoverSectionLabel(s.projectSectionLabel),
                IceGroupedOptionList(
                  children: [
                    IceFilterOptionTile(
                      key: const ValueKey('settings-filter-project-all'),
                      leading: Icon(
                        Icons.folder_copy_outlined,
                        size: 17,
                        color: shell.muted,
                      ),
                      title: s.allProjects,
                      selected: currentProject == null,
                      onTap: () {
                        currentProject = null;
                        onChanged(currentEnv, currentProject);
                        setModalState(() {});
                      },
                    ),
                    for (final p in projects)
                      IceFilterOptionTile(
                        key: ValueKey('settings-filter-project-${p.id}'),
                        leading: ProjectMonogramBadge(
                          projectTitle: p.title,
                          size: 18,
                        ),
                        title: p.title,
                        selected: currentProject == p.id,
                        onTap: () {
                          currentProject = p.id;
                          onChanged(currentEnv, currentProject);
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

/// Top `54 dp` header bar for the Settings Directory Tree (`Settings` title +
/// optional active scope chips + `🔍 Search` + `▽ Filter`).
class SettingsDirectoryHeaderBar extends StatelessWidget {
  const SettingsDirectoryHeaderBar({
    super.key,
    required this.connection,
    required this.searchOpen,
    required this.searchController,
    required this.searchQuery,
    required this.selectedEnvFilterId,
    required this.selectedProjectFilterId,
    required this.onOpenSearch,
    required this.onCloseSearch,
    required this.onSearchChanged,
    required this.onScopeFilterChanged,
  });

  final Connection connection;
  final bool searchOpen;
  final TextEditingController searchController;
  final String searchQuery;
  final String? selectedEnvFilterId;
  final String? selectedProjectFilterId;
  final VoidCallback onOpenSearch;
  final VoidCallback onCloseSearch;
  final ValueChanged<String> onSearchChanged;
  final void Function(String? envId, String? projectId) onScopeFilterChanged;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);

    if (searchOpen) {
      return SizedBox(
        height: 54,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              IconButton(
                tooltip: s.exitSearchTooltip,
                onPressed: onCloseSearch,
                icon: Icon(Icons.arrow_back_rounded, color: shell.ink),
              ),
              Expanded(
                child: TextField(
                  key: const ValueKey('settings-search-input'),
                  controller: searchController,
                  autofocus: true,
                  onChanged: onSearchChanged,
                  style: const TextStyle(fontSize: 15.5),
                  decoration: InputDecoration(
                    hintText: s.searchSettingsHint,
                    hintStyle: TextStyle(color: shell.muted),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              if (searchQuery.isNotEmpty)
                IconButton(
                  tooltip: s.clearSearchTooltip,
                  onPressed: () {
                    searchController.clear();
                    onSearchChanged('');
                  },
                  icon: Icon(Icons.close_rounded, size: 19, color: shell.muted),
                ),
            ],
          ),
        ),
      );
    }

    final envs = connection.environments;
    String? envChipLabel;
    if (selectedEnvFilterId != null && envs != null) {
      for (final env in envs.choices) {
        if (env.id == selectedEnvFilterId) {
          envChipLabel = envs.displayLabel(env);
          break;
        }
      }
    }
    final projectChipLabel = selectedProjectFilterId != null
        ? connection
              .workspace
              .directory
              .value
              ?.projects[selectedProjectFilterId]
              ?.title
        : null;
    final hasFilter = envChipLabel != null || projectChipLabel != null;

    return SizedBox(
      height: 54,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
        child: Row(
          children: [
            Text(
              s.settingsTitle,
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.5,
                color: shell.ink,
              ),
            ),
            if (hasFilter) ...[
              const SizedBox(width: 10),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (envChipLabel != null)
                        _ScopeChip(
                          label: envChipLabel,
                          onClear: () => onScopeFilterChanged(
                            null,
                            selectedProjectFilterId,
                          ),
                        ),
                      if (envChipLabel != null && projectChipLabel != null)
                        const SizedBox(width: 6),
                      if (projectChipLabel != null)
                        _ScopeChip(
                          label: projectChipLabel,
                          onClear: () =>
                              onScopeFilterChanged(selectedEnvFilterId, null),
                        ),
                    ],
                  ),
                ),
              ),
            ] else
              const Spacer(),
            IconButton(
              key: const ValueKey('settings-search-button'),
              visualDensity: VisualDensity.compact,
              tooltip: s.searchSettingsTooltip,
              onPressed: onOpenSearch,
              icon: Icon(Icons.search_rounded, size: 22, color: shell.ink),
            ),
            Builder(
              builder: (filterBtnCtx) => Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    key: const ValueKey('settings-filter-button'),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.filterSettingsTooltip,
                    onPressed: () => showSettingsScopeFilterPopover(
                      context: context,
                      anchorContext: filterBtnCtx,
                      connection: connection,
                      selectedEnvId: selectedEnvFilterId,
                      selectedProjectId: selectedProjectFilterId,
                      onChanged: onScopeFilterChanged,
                    ),
                    icon: Icon(
                      Icons.filter_alt_outlined,
                      size: 21,
                      color: hasFilter ? shell.primaryAccent : shell.ink,
                    ),
                  ),
                  if (hasFilter)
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
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({required this.label, required this.onClear});

  final String label;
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

/// Complete Settings experience supporting:
/// - Portrait / compact (`< 760 dp`): First-level Directory Tree root that
///   drills down into any of the 18 second-level sub-pages with `←` back.
/// - Tablet / wide (`>= 760 dp`): Dual `28px`-rounded Master-Detail split panes
///   (left Directory Tree sidebar + right active second-level Sub-page).
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.connection,
    this.embeddedInTab = false,
    this.initialCategory,
    this.externalSearchQuery,
    this.selectedEnvFilterId,
    this.selectedProjectFilterId,
    this.onSelectCategory,
    this.onOpenPairing,
  });

  final Connection connection;
  final bool embeddedInTab;
  final SettingsCategory? initialCategory;
  final String? externalSearchQuery;
  final String? selectedEnvFilterId;
  final String? selectedProjectFilterId;
  final ValueChanged<SettingsCategory>? onSelectCategory;
  final VoidCallback? onOpenPairing;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late SettingsCategory? _compactCategory = widget.initialCategory;
  late SettingsCategory _splitCategory =
      widget.initialCategory ?? SettingsCategory.general;

  bool _searchOpen = false;
  final _searchController = TextEditingController();
  String _localSearchQuery = '';
  String? _localEnvFilterId;
  String? _localProjectFilterId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _selectCategory(SettingsCategory cat, {required bool isSplit}) {
    widget.onSelectCategory?.call(cat);
    setState(() {
      _splitCategory = cat;
      if (!isSplit) {
        _compactCategory = cat;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final prefs = connection.preferences;

    return ListenableBuilder(
      listenable: Listenable.merge([connection, prefs]),
      builder: (context, _) {
        final shell = IceShellColors.of(context);
        final s = IceStrings.fromCode(prefs.languageCode);
        final layout = WorkspaceLayoutSpec.fromSize(MediaQuery.sizeOf(context));
        final isSplit = layout.usesSplitChats;

        return IceLocaleScope(
          languageCode: prefs.languageCode,
          child: Builder(
            builder: (scopedCtx) {
              final effectiveQuery =
                  widget.externalSearchQuery ?? _localSearchQuery;
              final effectiveEnvId =
                  widget.selectedEnvFilterId ?? _localEnvFilterId;
              final effectiveProjectId =
                  widget.selectedProjectFilterId ?? _localProjectFilterId;

              if (widget.embeddedInTab) {
                return SettingsDirectoryTree(
                  connection: connection,
                  searchQuery: effectiveQuery,
                  selectedCategory: isSplit ? _splitCategory : null,
                  isSidebar: isSplit,
                  selectedEnvFilterId: effectiveEnvId,
                  selectedProjectFilterId: effectiveProjectId,
                  onSelectCategory: (cat) =>
                      _selectCategory(cat, isSplit: isSplit),
                );
              }

              // Standalone responsive Settings route (e.g. direct navigation or widget tests)
              return PopScope(
                canPop: isSplit || _compactCategory == null,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop && !isSplit && _compactCategory != null) {
                    setState(() => _compactCategory = null);
                  }
                },
                child: Scaffold(
                  backgroundColor: shell.frame,
                  body: SafeArea(
                    bottom: false,
                    child: isSplit
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  width: layout.listPaneWidth ?? 332,
                                  child: Column(
                                    children: [
                                      _buildStandaloneDirectoryHeader(),
                                      Expanded(
                                        child: ScreenSheetCard(
                                          insetHorizontal: true,
                                          child: SettingsDirectoryTree(
                                            connection: connection,
                                            searchQuery: effectiveQuery,
                                            selectedCategory: _splitCategory,
                                            isSidebar: true,
                                            selectedEnvFilterId: effectiveEnvId,
                                            selectedProjectFilterId:
                                                effectiveProjectId,
                                            onSelectCategory: (cat) =>
                                                _selectCategory(
                                                  cat,
                                                  isSplit: true,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _buildSubpageHeader(
                                        scopedCtx,
                                        _splitCategory.title(s),
                                      ),
                                      Expanded(
                                        child: ScreenSheetCard(
                                          insetHorizontal: true,
                                          child: SettingsCategorySubpageView(
                                            connection: connection,
                                            category: _splitCategory,
                                            selectedEnvFilterId: effectiveEnvId,
                                            selectedProjectFilterId:
                                                effectiveProjectId,
                                            onOpenPairing: widget.onOpenPairing,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          )
                        : Column(
                            children: [
                              _compactCategory == null
                                  ? _buildStandaloneDirectoryHeader()
                                  : _buildSubpageHeader(
                                      scopedCtx,
                                      _compactCategory!.title(s),
                                      onBack: () => setState(
                                        () => _compactCategory = null,
                                      ),
                                    ),
                              Expanded(
                                child: ScreenSheetCard(
                                  child: _compactCategory == null
                                      ? SettingsDirectoryTree(
                                          connection: connection,
                                          searchQuery: effectiveQuery,
                                          selectedEnvFilterId: effectiveEnvId,
                                          selectedProjectFilterId:
                                              effectiveProjectId,
                                          onSelectCategory: (cat) =>
                                              _selectCategory(
                                                cat,
                                                isSplit: false,
                                              ),
                                        )
                                      : SettingsCategorySubpageView(
                                          connection: connection,
                                          category: _compactCategory!,
                                          selectedEnvFilterId: effectiveEnvId,
                                          selectedProjectFilterId:
                                              effectiveProjectId,
                                          onOpenPairing: widget.onOpenPairing,
                                        ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildStandaloneDirectoryHeader() {
    return SettingsDirectoryHeaderBar(
      connection: widget.connection,
      searchOpen: _searchOpen,
      searchController: _searchController,
      searchQuery: _localSearchQuery,
      selectedEnvFilterId: _localEnvFilterId,
      selectedProjectFilterId: _localProjectFilterId,
      onOpenSearch: () => setState(() => _searchOpen = true),
      onCloseSearch: () {
        _searchController.clear();
        setState(() {
          _localSearchQuery = '';
          _searchOpen = false;
        });
      },
      onSearchChanged: (v) => setState(() => _localSearchQuery = v),
      onScopeFilterChanged: (envId, projId) => setState(() {
        _localEnvFilterId = envId;
        _localProjectFilterId = projId;
      }),
    );
  }

  Widget _buildSubpageHeader(
    BuildContext context,
    String title, {
    VoidCallback? onBack,
  }) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    return SizedBox(
      height: 54,
      child: Padding(
        padding: EdgeInsets.fromLTRB(onBack != null ? 6 : 18, 0, 16, 0),
        child: Row(
          children: [
            if (onBack != null) ...[
              IconButton(
                key: const ValueKey('settings-subpage-back'),
                tooltip: s.backToSettingsTooltip,
                onPressed: onBack,
                icon: Icon(Icons.arrow_back_rounded, color: shell.ink),
              ),
              const SizedBox(width: 2),
            ],
            Expanded(
              child: Text(
                title,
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
}

/// Renders the 5 grouped `#F4F4F6` (`shell.groupedCard`) `24px`-rounded
/// Settings directory cards.
class SettingsDirectoryTree extends StatelessWidget {
  const SettingsDirectoryTree({
    super.key,
    required this.connection,
    required this.searchQuery,
    this.selectedCategory,
    this.isSidebar = false,
    this.selectedEnvFilterId,
    this.selectedProjectFilterId,
    this.onSelectCategory,
  });

  final Connection connection;
  final String searchQuery;
  final SettingsCategory? selectedCategory;
  final bool isSidebar;
  final String? selectedEnvFilterId;
  final String? selectedProjectFilterId;
  final ValueChanged<SettingsCategory>? onSelectCategory;

  bool _hasOnlineHostTarget() {
    if (!connection.ready) return false;
    final envs = connection.environments;
    if (envs == null || envs.choices.isEmpty) {
      return connection.current != null;
    }
    if (selectedEnvFilterId != null) {
      for (final item in envs.choices) {
        if (item.id == selectedEnvFilterId) return item.online;
      }
      return false;
    }
    return envs.choices.any((e) => e.online);
  }

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final query = searchQuery.trim().toLowerCase();
    final onlineHost = _hasOnlineHostTarget();

    final envCount =
        connection.environments?.choices.length ??
        (connection.current != null ? 1 : 0);
    final dir = connection.workspace.directory.value;
    final projectCount = dir?.projects.length ?? 0;
    final archivedCount = dir?.archivedIds.length ?? 0;
    final scopedProjectTitle = selectedProjectFilterId != null
        ? dir?.projects[selectedProjectFilterId]?.title
        : null;

    final filteredSections =
        <({String? heading, List<(SettingsCategory, String?)> rows})>[];

    for (final sec in _kSettingsDirectorySections) {
      final secHeadingEn = sec.heading?.call(IceStrings.en) ?? '';
      final secHeadingZh = sec.heading?.call(IceStrings.zh) ?? '';
      final sectionMatched =
          query.isNotEmpty &&
          (secHeadingEn.toLowerCase().contains(query) ||
              secHeadingZh.toLowerCase().contains(query));

      final matchedRows = <(SettingsCategory, String?)>[];
      for (final cat in sec.categories) {
        if (query.isEmpty || sectionMatched) {
          matchedRows.add((cat, null));
          continue;
        }
        final titleEn = cat.title(IceStrings.en).toLowerCase();
        final titleZh = cat.title(IceStrings.zh).toLowerCase();
        final catMatches = titleEn.contains(query) || titleZh.contains(query);

        final matchedChildren = <String>[];
        for (final child in cat._childSearchEntries) {
          final haystack =
              '${child.en} ${child.zh} ${child.keywords}'.toLowerCase();
          if (haystack.contains(query)) {
            matchedChildren.add(child.label(s));
          }
        }

        if (catMatches || matchedChildren.isNotEmpty) {
          final subtitle = matchedChildren.isEmpty
              ? null
              : matchedChildren.join(' · ');
          matchedRows.add((cat, subtitle));
        }
      }

      if (matchedRows.isNotEmpty) {
        filteredSections.add((
          heading: sec.heading?.call(s),
          rows: matchedRows,
        ));
      }
    }

    if (filteredSections.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.search_off_rounded, size: 34, color: shell.muted),
              const SizedBox(height: 12),
              Text(
                s.noMatchingSettingsTitle,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: shell.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                s.noMatchingSettingsDetail(searchQuery.trim()),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: shell.muted),
              ),
            ],
          ),
        ),
      );
    }

    String? trailingValueFor(SettingsCategory cat) => switch (cat) {
      SettingsCategory.environments => '$envCount',
      SettingsCategory.projects =>
        scopedProjectTitle ?? (projectCount > 0 ? '$projectCount' : null),
      SettingsCategory.archive => archivedCount > 0 ? '$archivedCount' : null,
      _ => null,
    };

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView.separated(
          key: const ValueKey('settings-directory-tree'),
          padding: EdgeInsets.fromLTRB(
            isSidebar ? 14 : 18,
            16,
            isSidebar ? 14 : 18,
            isSidebar ? 32 : 96,
          ),
          itemCount: filteredSections.length,
          separatorBuilder: (_, _) => const SizedBox(height: 18),
          itemBuilder: (context, index) {
            final section = filteredSections[index];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (section.heading != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 12, bottom: 8),
                    child: Text(
                      section.heading!,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: shell.muted,
                      ),
                    ),
                  ),
                _DirectoryGroupCard(
                  shell: shell,
                  children: [
                    for (final (cat, matchedSubtitle) in section.rows)
                      _DirectoryNodeRow(
                        key: ValueKey('settings-node-${cat.name}'),
                        category: cat,
                        title: cat.title(s),
                        subtitle: matchedSubtitle,
                        trailingText: trailingValueFor(cat),
                        selected: isSidebar && selectedCategory == cat,
                        dimmed: cat.requiresOnlineHost && !onlineHost,
                        compactSidebar: isSidebar,
                        onTap: () => onSelectCategory?.call(cat),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DirectoryGroupCard extends StatelessWidget {
  const _DirectoryGroupCard({required this.shell, required this.children});

  final IceShellColors shell;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: shell.groupedCard,
        borderRadius: BorderRadius.circular(24),
      ),
      padding: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _DirectoryNodeRow extends StatelessWidget {
  const _DirectoryNodeRow({
    super.key,
    required this.category,
    required this.title,
    this.subtitle,
    this.trailingText,
    required this.selected,
    required this.dimmed,
    required this.compactSidebar,
    this.onTap,
  });

  final SettingsCategory category;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final bool selected;
  final bool dimmed;
  final bool compactSidebar;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final fgColor = dimmed && !selected
        ? shell.ink.withValues(alpha: 0.40)
        : shell.ink;
    final chevronColor = dimmed && !selected
        ? shell.muted.withValues(alpha: 0.30)
        : shell.muted.withValues(alpha: 0.65);

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compactSidebar ? 6 : 4,
        vertical: 1.5,
      ),
      child: Material(
        color: selected ? shell.rowSelected : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compactSidebar ? 12 : 14,
              vertical: compactSidebar ? 12.5 : 14.5,
            ),
            child: Row(
              children: [
                _SettingsCategoryGlyph(
                  category: category,
                  color: fgColor,
                  size: 22,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compactSidebar ? 15.5 : 16.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          letterSpacing: -0.15,
                          color: fgColor,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: shell.muted),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailingText != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 132),
                    child: Text(
                      trailingText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, color: shell.muted),
                    ),
                  ),
                ],
                const SizedBox(width: 5),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: chevronColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp `22×22` outline icons matching the T3 Mobile Settings directory tree.
class _SettingsCategoryGlyph extends StatelessWidget {
  const _SettingsCategoryGlyph({
    required this.category,
    required this.color,
    this.size = 22,
  });

  final SettingsCategory category;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return switch (category) {
      SettingsCategory.sourceControl => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _GitBranchGlyphPainter(color)),
      ),
      SettingsCategory.worktrees => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _WorktreesGlyphPainter(color)),
      ),
      _ => Icon(_iconDataFor(category), size: size, color: color),
    };
  }

  static IconData _iconDataFor(SettingsCategory cat) => switch (cat) {
    SettingsCategory.environments => Icons.desktop_windows_outlined,
    SettingsCategory.notifications => Icons.notifications_none_rounded,
    SettingsCategory.general => Icons.settings_outlined,
    SettingsCategory.appearance => Icons.palette_outlined,
    SettingsCategory.threadRows => Icons.notes_rounded,
    SettingsCategory.chat => Icons.chat_outlined,
    SettingsCategory.voice => Icons.mic_none_rounded,
    SettingsCategory.providers => Icons.account_circle_outlined,
    SettingsCategory.threads => Icons.sms_outlined,
    SettingsCategory.scheduledTasks => Icons.access_time_rounded,
    SettingsCategory.tools => Icons.build_outlined,
    SettingsCategory.projects => Icons.folder_outlined,
    SettingsCategory.sourceControl => Icons.account_tree_outlined,
    SettingsCategory.worktrees => Icons.copy_rounded,
    SettingsCategory.maintenance => Icons.refresh_rounded,
    SettingsCategory.labs => Icons.science_outlined,
    SettingsCategory.about => Icons.info_outline_rounded,
    SettingsCategory.archive => Icons.inventory_2_outlined,
  };
}

class _GitBranchGlyphPainter extends CustomPainter {
  const _GitBranchGlyphPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final r = w * 0.105;
    final leftX = w * 0.30;
    final rightX = w * 0.72;
    final topY = h * 0.23;
    final botY = h * 0.77;

    canvas.drawCircle(Offset(leftX, topY), r, paint);
    canvas.drawCircle(Offset(leftX, botY), r, paint);
    canvas.drawCircle(Offset(rightX, topY + h * 0.04), r, paint);

    canvas.drawLine(Offset(leftX, topY + r), Offset(leftX, botY - r), paint);

    final branch = Path()
      ..moveTo(rightX, topY + h * 0.04 + r)
      ..cubicTo(rightX, h * 0.56, leftX, h * 0.48, leftX, botY - r);
    canvas.drawPath(branch, paint);
  }

  @override
  bool shouldRepaint(covariant _GitBranchGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _WorktreesGlyphPainter extends CustomPainter {
  const _WorktreesGlyphPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.32, h * 0.32, w * 0.52, h * 0.52),
        const Radius.circular(4.2),
      ),
      paint,
    );

    final back = Path()
      ..moveTo(w * 0.66, h * 0.24)
      ..lineTo(w * 0.66, h * 0.22)
      ..quadraticBezierTo(w * 0.66, h * 0.15, w * 0.58, h * 0.15)
      ..lineTo(w * 0.23, h * 0.15)
      ..quadraticBezierTo(w * 0.15, h * 0.15, w * 0.15, h * 0.23)
      ..lineTo(w * 0.15, h * 0.58)
      ..quadraticBezierTo(w * 0.15, h * 0.66, w * 0.22, h * 0.66)
      ..lineTo(w * 0.24, h * 0.66);
    canvas.drawPath(back, paint);
  }

  @override
  bool shouldRepaint(covariant _WorktreesGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
}
