import 'package:flutter/material.dart';

import '../../../app/i18n.dart';
import '../../../app/theme.dart';
import '../../../connection/connection.dart';
import '../../../protocol/session.dart';
import '../../../protocol/snapshots.dart';
import '../../../widgets/ice_filter_popover.dart';
import '../../../widgets/model_catalog_sheet.dart';
import '../settings_shared_widgets.dart';

const _sectionGap = SizedBox(height: 24);

Widget _settingsPage({
  required Connection connection,
  String? selectedEnvFilterId,
  bool showOfflineNotice = true,
  required List<Widget> Function(
    bool isEn,
    Configuration? config,
    Shell? directory,
  )
  sections,
}) {
  final workspace = connection.workspace;
  return ListenableBuilder(
    listenable: Listenable.merge([
      connection,
      connection.preferences,
      workspace.config,
      workspace.directory,
    ]),
    builder: (context, _) {
      final isEn = IceStrings.of(context).isEn;
      final config = workspace.config.value;
      // Only the active environment has a synchronized workspace.
      final activeId =
          connection.environments?.active ??
          config?.environmentInfo.environmentId;
      final differentHost =
          selectedEnvFilterId != null &&
          activeId != null &&
          activeId.isNotEmpty &&
          selectedEnvFilterId != activeId;
      return SettingsSubpageScaffold(
        children: [
          if (showOfflineNotice && !connection.ready)
            const SettingsHostOfflineNotice(),
          if (differentHost)
            SettingsInfoBanner(
              icon: Icons.dns_outlined,
              text: isEn
                  ? 'Switch to the selected host in Settings → Environments to see its settings.'
                  : '请在「设置 → 运行环境」中切换到筛选的主机，再查看该环境的设置。',
            )
          else
            ...sections(isEn, config, workspace.directory.value),
        ],
      );
    },
  );
}

String? _text(Object? value) {
  if (value is! String && value is! num) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

String _providerName(String id) => switch (id.toLowerCase()) {
  'codex' => 'Codex',
  'antigravity' => 'Antigravity',
  'claude' || 'claude-code' || 'claudecode' => 'Claude',
  'pi' => 'Pi',
  'cursor' => 'Cursor',
  'opencode' => 'OpenCode',
  'grok' => 'Grok',
  'muse' => 'Muse',
  'freehand' => 'FreeHand',
  'acp' => 'ACP',
  _ => id,
};

String? _modelSummary(ModelConfigInfo selection) {
  final model = _text(selection.model);
  final provider = _providerName(selection.instanceId.trim());
  if (model == null) return null;
  return provider.isEmpty ? model : '$provider · $model';
}

class ProvidersSubpage extends StatefulWidget {
  const ProvidersSubpage({
    super.key,
    required this.connection,
    this.selectedEnvFilterId,
  });

  final Connection connection;
  final String? selectedEnvFilterId;

  @override
  State<ProvidersSubpage> createState() => _ProvidersSubpageState();
}

class _ProvidersSubpageState extends State<ProvidersSubpage> {
  bool _refreshing = false;

  Future<void> _refresh() async {
    final connection = widget.connection;
    if (_refreshing || !connection.ready) return;
    final generation = connection.generation;
    setState(() => _refreshing = true);
    final isEn = IceStrings.of(context).isEn;
    String message;
    try {
      await connection.syncProviderCatalog();
      message = isEn ? 'Host data synced' : '已同步主机数据';
    } catch (_) {
      message = isEn ? 'Sync failed. Showing previous data.' : '同步失败，已保留上次数据';
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
    if (!mounted || generation != connection.generation) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _queryQuota(ProviderCatalogInfo provider) async {
    final connection = widget.connection;
    final generation = connection.generation;
    final isEn = IceStrings.of(context).isEn;
    String message;
    try {
      final updated = await connection.queryAntigravityQuota(
        provider.instanceId,
      );
      message = updated
          ? (isEn ? 'Quota updated' : '额度已更新')
          : (isEn ? 'Waiting for a new quota report' : '暂未收到新的额度数据');
    } catch (_) {
      message = isEn ? 'Quota query failed' : '额度查询失败';
    }
    if (!mounted || generation != connection.generation) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${provider.displayName} · $message')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    return _settingsPage(
      connection: connection,
      selectedEnvFilterId: widget.selectedEnvFilterId,
      sections: (isEn, config, directory) {
        final providers = config?.providers ?? const <ProviderCatalogInfo>[];
        final titleModel = config?.settings['threadTitleModel'];
        final modelName = titleModel is Json
            ? _modelSummary(ModelConfigInfo.fromJson(titleModel)) ??
                  _text(titleModel['slug'])
            : _text(titleModel);
        return [
          SettingsGroupLabel(
            isEn ? 'Providers' : 'Provider 状态',
            trailing: TextButton(
              onPressed: connection.ready && !_refreshing ? _refresh : null,
              child: Text(
                _refreshing
                    ? (isEn ? 'Syncing…' : '同步中…')
                    : (isEn ? 'Sync host data' : '同步主机数据'),
              ),
            ),
          ),
          if (providers.isEmpty)
            _observedProviders(directory, isEn)
          else
            for (final provider in providers)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _providerCard(provider, isEn),
              ),
          _sectionGap,
          SettingsGroupLabel(isEn ? 'Thread titles' : '会话标题'),
          SettingsGroupCard(
            children: [
              SettingsActionTile(
                icon: Icons.title_rounded,
                title: isEn ? 'Thread title generation model' : '会话标题生成模型',
                subtitle: modelName ?? (isEn ? 'Automatic' : '自动选择'),
              ),
            ],
          ),
        ];
      },
    );
  }

  Widget _observedProviders(Shell? directory, bool isEn) {
    final observed = <String, Set<String>>{};
    for (final thread in directory?.threads.values ?? const <ThreadSummary>[]) {
      final id =
          _text(thread.providerInstanceId) ??
          _text(thread.modelSelection.instanceId);
      if (id == null) continue;
      final models = observed.putIfAbsent(id, () => <String>{});
      final model = _text(thread.modelSelection.model);
      if (model != null) models.add(model);
    }
    return SettingsGroupCard(
      children: [
        if (observed.isEmpty)
          SettingsActionTile(
            icon: Icons.hub_outlined,
            title: isEn ? 'No providers reported' : '暂无 Provider 信息',
          ),
        for (final entry in observed.entries)
          SettingsActionTile(
            leading: ProviderBrandGlyph(provider: entry.key, size: 24),
            title: _providerName(entry.key),
            subtitle: entry.value.join('\n'),
            trailing: SettingsStatusPill(
              label: isEn ? 'From threads' : '来自会话',
              accent: true,
            ),
          ),
      ],
    );
  }

  Widget _providerCard(ProviderCatalogInfo provider, bool isEn) {
    final status = switch (provider) {
      ProviderCatalogInfo(enabled: false) => isEn ? 'Disabled' : '已停用',
      ProviderCatalogInfo(isAvailable: true) => isEn ? 'Available' : '可用',
      ProviderCatalogInfo(installed: false) => isEn ? 'Not installed' : '未安装',
      _ => isEn ? 'Unavailable' : '不可用',
    };
    final connection = widget.connection;
    final catalog = connection.modelCatalog;
    final canQuery = connection.canQueryQuota(provider.instanceId);
    final querying = connection.queryingQuota(provider.instanceId);
    final models = catalog.models(provider);
    final visibleCount = models
        .where((model) => !catalog.isHidden(provider.instanceId, model))
        .length;
    final checked = provider.usageCheckedAt?.toLocal();
    final local = MaterialLocalizations.of(context);
    final checkedTime = checked == null
        ? null
        : local.formatTimeOfDay(
            TimeOfDay.fromDateTime(checked),
            alwaysUse24HourFormat: connection.preferences.use24HourTime,
          );
    return SettingsGroupCard(
      children: [
        SettingsActionTile(
          leading: ProviderBrandGlyph(
            provider: provider.driver.isNotEmpty
                ? provider.driver
                : provider.instanceId,
            size: 24,
          ),
          title: provider.displayName,
          subtitle: _text(provider.unavailableReason),
          trailing: SettingsStatusPill(
            label: status,
            positive: provider.isAvailable,
          ),
        ),
        if (canQuery || provider.usageWindows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            provider.usageWindows.isEmpty
                                ? (isEn ? 'Quota' : '额度')
                                : (isEn
                                      ? 'Quota · Last host report'
                                      : '额度 · 主机最近上报'),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          if (checked != null)
                            Text(
                              '${local.formatShortDate(checked)} $checkedTime',
                            ),
                        ],
                      ),
                    ),
                    if (canQuery)
                      TextButton(
                        onPressed: querying
                            ? null
                            : () => _queryQuota(provider),
                        child: Text(
                          querying
                              ? (isEn ? 'Checking…' : '查询中…')
                              : (isEn ? 'Check quota' : '查询额度'),
                        ),
                      ),
                  ],
                ),
                for (final window in provider.usageWindows)
                  _quotaBar(window, isEn),
              ],
            ),
          ),
        if (models.isNotEmpty)
          SettingsActionTile(
            icon: Icons.tune_rounded,
            title: isEn ? 'Models on this device' : '管理本机模型',
            trailingText: '$visibleCount / ${models.length}',
            showChevron: true,
            onTap: () => showModelCatalog(
              context,
              connection: widget.connection,
              manageInstance: provider.instanceId,
            ),
          ),
      ],
    );
  }

  Widget _quotaBar(UsageWindowInfo window, bool isEn) {
    final shell = IceShellColors.of(context);
    final percent = window.usedPercent.clamp(0.0, 100.0);
    final label =
        _text(window.label) ?? _text(window.id) ?? (isEn ? 'Usage' : '用量');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 13, color: shell.ink),
                ),
              ),
              Text(
                isEn ? '${percent.round()}% used' : '已用 ${percent.round()}%',
                style: TextStyle(fontSize: 12, color: shell.muted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: percent / 100,
            color: shell.primaryAccent,
            backgroundColor: shell.subtleBorder,
            borderRadius: BorderRadius.circular(8),
            minHeight: 5,
            semanticsLabel: label,
          ),
        ],
      ),
    );
  }
}

class ThreadsSubpage extends StatelessWidget {
  const ThreadsSubpage({
    super.key,
    required this.connection,
    this.selectedEnvFilterId,
  });

  final Connection connection;
  final String? selectedEnvFilterId;

  @override
  Widget build(BuildContext context) {
    final prefs = connection.preferences;
    return _settingsPage(
      connection: connection,
      selectedEnvFilterId: selectedEnvFilterId,
      sections: (isEn, config, directory) {
        final catalog = connection.modelCatalog;
        final slugs = <String>{
          for (final provider in catalog.availableProviders(
            'approval-required',
          ))
            for (final model in catalog.visibleModels(provider)) model.slug,
          if (config == null || config.providers.isEmpty)
            for (final thread
                in directory?.threads.values ?? const <ThreadSummary>[])
              if (!catalog.isHiddenSlug(
                thread.modelSelection.instanceId,
                thread.modelSelection.model,
              ))
                ?_text(thread.modelSelection.model),
        };
        final models = {for (final slug in slugs) slug: slug};
        return [
          SettingsGroupLabel(isEn ? 'New thread defaults' : '新会话默认设置'),
          SettingsGroupCard(
            children: [
              _choiceTile(
                icon: Icons.auto_awesome_outlined,
                title: isEn ? 'Default model' : '默认模型',
                value: slugs.contains(prefs.defaultModelSlug)
                    ? prefs.defaultModelSlug
                    : '',
                options: {'': isEn ? 'Automatic' : '自动选择', ...models},
                onChanged: prefs.setDefaultModelSlug,
              ),
              _choiceTile(
                icon: Icons.swap_horiz_rounded,
                title: isEn ? 'Fallback model' : '备选模型',
                value: slugs.contains(prefs.fallbackModelSlug)
                    ? prefs.fallbackModelSlug
                    : '',
                options: {'': isEn ? 'None' : '无', ...models},
                onChanged: prefs.setFallbackModelSlug,
              ),
              _choiceTile(
                icon: Icons.shield_outlined,
                title: isEn ? 'Default execution permission' : '默认执行权限',
                value: prefs.defaultRuntimeMode,
                options: {
                  'approval-required': isEn ? 'Approval required' : '需审批',
                  'full-access': isEn ? 'Full access' : '完全授权',
                },
                onChanged: prefs.setDefaultRuntimeMode,
              ),
              _choiceTile(
                icon: Icons.psychology_outlined,
                title: isEn ? 'Default thinking effort' : '默认思考强度',
                value: prefs.defaultReasoningEffort,
                options: {
                  'low': isEn ? 'Low' : '低',
                  'medium': isEn ? 'Medium' : '中',
                  'high': isEn ? 'High' : '高',
                  'xhigh': isEn ? 'Extra high' : '极高',
                },
                onChanged: prefs.setDefaultReasoningEffort,
              ),
            ],
          ),
          _sectionGap,
          SettingsGroupLabel(isEn ? 'Inactive threads' : '不活跃会话'),
          SettingsGroupCard(
            children: [
              SettingsSwitchTile(
                icon: Icons.inventory_2_outlined,
                title: isEn ? 'Auto-settle inactive threads' : '自动归置不活跃会话',
                value: prefs.autoSettleThreads,
                onChanged: prefs.setAutoSettleThreads,
              ),
              _choiceTile(
                icon: Icons.timer_outlined,
                title: isEn ? 'Settle after' : '归置前等待时间',
                enabled: prefs.autoSettleThreads,
                value: prefs.autoSettleDays,
                options: {
                  for (final days in const [3, 7, 14, 30])
                    days: isEn ? '$days days' : '$days 天',
                },
                onChanged: prefs.setAutoSettleDays,
              ),
            ],
          ),
        ];
      },
    );
  }

  Widget _choiceTile<T extends Object>({
    required IconData icon,
    required String title,
    required T value,
    required Map<T, String> options,
    required ValueChanged<T> onChanged,
    bool enabled = true,
  }) {
    return Builder(
      builder: (context) => SettingsActionTile(
        icon: icon,
        title: title,
        subtitle: options[value] ?? value.toString(),
        enabled: enabled,
        showChevron: true,
        onTap: () async {
          final choice = await showIcePopoverOrSheet<T>(
            context: context,
            builder: (panelContext) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IcePopoverHeader(title: title),
                IceGroupedOptionList(
                  children: [
                    for (final option in options.entries)
                      IceFilterOptionTile(
                        title: option.value,
                        selected: option.key == value,
                        onTap: () => Navigator.of(panelContext).pop(option.key),
                      ),
                  ],
                ),
              ],
            ),
          );
          if (context.mounted && choice != null) onChanged(choice);
        },
      ),
    );
  }
}

SettingsStatusPill _enabledPill(bool enabled, bool isEn) {
  return SettingsStatusPill(
    label: enabled ? (isEn ? 'Enabled' : '已启用') : (isEn ? 'Disabled' : '已停用'),
    positive: enabled,
  );
}

class ScheduledTasksSubpage extends StatelessWidget {
  const ScheduledTasksSubpage({
    super.key,
    required this.connection,
    this.selectedProjectFilterId,
  });

  final Connection connection;
  final String? selectedProjectFilterId;

  @override
  Widget build(BuildContext context) {
    return _settingsPage(
      connection: connection,
      showOfflineNotice: false,
      sections: (isEn, config, directory) {
        final raw = config?.settings['scheduledTasks'];
        final tasks = [
          if (raw is List)
            for (final task in raw.whereType<Json>())
              if (selectedProjectFilterId == null ||
                  _text(task['projectId']) == selectedProjectFilterId)
                task,
        ];
        return [
          SettingsGroupLabel(isEn ? 'Recurring tasks' : '周期任务'),
          SettingsGroupCard(
            children: [
              if (tasks.isEmpty)
                SettingsActionTile(
                  icon: Icons.event_available_outlined,
                  title: isEn ? 'No scheduled tasks' : '暂无定时任务',
                ),
              for (final task in tasks) _taskTile(task, directory, isEn),
            ],
          ),
          const SizedBox(height: 14),
          SettingsInfoBanner(
            icon: Icons.schedule_rounded,
            text: isEn
                ? 'The t3coder daemon on your paired desktop runs recurring tasks on a cron schedule or at fixed intervals, even when your phone is offline. Results appear in Chats.'
                : '配对电脑上的 t3coder 守护进程会按 cron 表达式或固定间隔执行任务。手机离线时任务也会照常运行，结果会推送到「会话」。',
          ),
        ];
      },
    );
  }

  Widget _taskTile(Json task, Shell? directory, bool isEn) {
    final projectId = _text(task['projectId']);
    final projectName =
        directory?.projects[projectId]?.title ??
        _text(task['projectName']) ??
        projectId;
    final schedule = task['schedule'];
    final timing = schedule is Json ? schedule : task;
    final minutes = _text(timing['intervalMinutes']);
    final frequency =
        _text(schedule) ??
        _text(timing['cron']) ??
        _text(timing['expression']) ??
        _text(timing['interval']) ??
        (minutes == null
            ? null
            : (isEn ? 'Every $minutes min' : '每 $minutes 分钟'));
    return SettingsActionTile(
      icon: Icons.event_repeat_rounded,
      title:
          _text(task['title']) ??
          _text(task['name']) ??
          (isEn ? 'Untitled task' : '未命名任务'),
      subtitle: [?frequency, ?projectName].join(' · '),
      trailing: _enabledPill(task['enabled'] != false, isEn),
    );
  }
}

Json _capabilities(Configuration? config) {
  final capabilities = config?.environment['capabilities'];
  return capabilities is Json ? capabilities : const {};
}

bool? _isSupported(Object? capability) {
  if (capability is bool) return capability;
  if (capability is Json) {
    if (capability['enabled'] == false) return false;
    if (capability['supported'] is bool) return capability['supported'];
    if (capability['enabled'] == true) return true;
  }
  return null;
}

SettingsStatusPill _capabilityPill(bool? supported, bool isEn) {
  return SettingsStatusPill(
    label: switch (supported) {
      true => isEn ? 'Supported' : '支持',
      false => isEn ? 'Unsupported' : '不支持',
      null => isEn ? 'Unknown' : '未知',
    },
    positive: supported == true,
  );
}

class ToolsSubpage extends StatelessWidget {
  const ToolsSubpage({
    super.key,
    required this.connection,
    this.selectedEnvFilterId,
  });

  final Connection connection;
  final String? selectedEnvFilterId;

  @override
  Widget build(BuildContext context) {
    return _settingsPage(
      connection: connection,
      selectedEnvFilterId: selectedEnvFilterId,
      sections: (isEn, config, directory) {
        final permissions = connection.grant?.permissions;
        final capabilities = _capabilities(config);
        final servers = config?.settings['mcpServers'];
        final bridge = capabilities['mcpToolBridge'] ?? capabilities['mcp'];
        final subagentSupport = _isSupported(
          capabilities['subagentTree'] ?? capabilities['subagents'],
        );
        return [
          SettingsGroupLabel(isEn ? 'MCP servers' : 'MCP 服务'),
          SettingsGroupCard(
            children: [
              if (servers is Json || servers is List)
                ..._serverTiles(servers, isEn)
              else
                SettingsActionTile(
                  icon: Icons.hub_outlined,
                  title: isEn ? 'Built-in MCP tool bridge' : '内置 MCP 工具桥接',
                  trailing: _capabilityPill(_isSupported(bridge), isEn),
                ),
            ],
          ),
          _sectionGap,
          SettingsGroupLabel(
            isEn ? 'Terminal commands & approvals' : '终端命令与审批',
          ),
          SettingsGroupCard(
            children: [
              SettingsActionTile(
                icon: Icons.terminal_rounded,
                title: isEn ? 'Read terminal output' : '查看终端输出',
                subtitle: isEn
                    ? 'Commands run on the host. Reading output requires terminal:read.'
                    : '命令在主机执行，读取输出需要 terminal:read 权限。',
                trailing: _grantPill(
                  permissions?.contains('terminal:read'),
                  isEn,
                ),
              ),
              SettingsActionTile(
                icon: Icons.phonelink_lock_rounded,
                title: isEn ? 'Remote approval on mobile' : '移动端远程审批',
                subtitle: 'orchestration:operate',
                trailing: _grantPill(
                  permissions?.contains('orchestration:operate'),
                  isEn,
                ),
              ),
            ],
          ),
          _sectionGap,
          SettingsGroupLabel(isEn ? 'Workspace' : '工作区'),
          SettingsGroupCard(
            children: [
              SettingsActionTile(
                icon: Icons.difference_outlined,
                title: isEn ? 'File inspection & unified diff' : '文件预览与统一差异视图',
                subtitle: 'filesystem:read',
                trailing: _grantPill(
                  permissions?.contains('filesystem:read'),
                  isEn,
                ),
              ),
            ],
          ),
          _sectionGap,
          SettingsGroupLabel(isEn ? 'Parallel subagents' : '并行子智能体'),
          SettingsGroupCard(
            children: [
              SettingsActionTile(
                icon: Icons.account_tree_outlined,
                title: isEn ? 'Inspect subagent trees' : '查看子智能体树',
                subtitle: isEn
                    ? 'App-managed (app_owned) and provider-native (provider_native) subagents.'
                    : '包括应用管理（app_owned）和提供方原生（provider_native）的子智能体。',
                trailing: subagentSupport == null
                    ? _grantPill(
                        permissions?.contains('orchestration:read'),
                        isEn,
                      )
                    : _capabilityPill(subagentSupport, isEn),
              ),
            ],
          ),
        ];
      },
    );
  }

  SettingsStatusPill _grantPill(bool? granted, bool isEn) {
    return SettingsStatusPill(
      label: switch (granted) {
        true => isEn ? 'Granted' : '已授权',
        false => isEn ? 'Not granted' : '未授权',
        null => isEn ? 'Unknown' : '未知',
      },
      positive: granted == true,
    );
  }

  List<Widget> _serverTiles(Object? servers, bool isEn) {
    final tiles = <Widget>[];
    void addServer(String? key, Object? server) {
      final details = server is Json ? server : const <String, dynamic>{};
      final name =
          _text(details['name']) ??
          key ??
          _text(details['id']) ??
          _text(server);
      if (name == null) return;
      final enabled = server is bool
          ? server
          : details['enabled'] != false && details['disabled'] != true;
      tiles.add(
        SettingsActionTile(
          icon: Icons.dns_outlined,
          title: name,
          trailing: _enabledPill(enabled, isEn),
        ),
      );
    }

    if (servers is Json) {
      servers.forEach(addServer);
    } else if (servers is List) {
      for (final server in servers) {
        addServer(null, server);
      }
    }
    if (tiles.isEmpty) {
      tiles.add(
        SettingsActionTile(
          icon: Icons.dns_outlined,
          title: isEn ? 'No MCP servers configured' : '未配置 MCP 服务',
        ),
      );
    }
    return tiles;
  }
}

class ProjectsSubpage extends StatelessWidget {
  const ProjectsSubpage({
    super.key,
    required this.connection,
    this.selectedProjectFilterId,
  });

  final Connection connection;
  final String? selectedProjectFilterId;

  @override
  Widget build(BuildContext context) {
    return _settingsPage(
      connection: connection,
      showOfflineNotice: false,
      sections: (isEn, config, directory) {
        final projects = [
          for (final project in directory?.projects.values ?? const <Project>[])
            if (selectedProjectFilterId == null ||
                project.id == selectedProjectFilterId)
              project,
        ];
        final counts = <String, int>{};
        for (final thread
            in directory?.threads.values ?? const <ThreadSummary>[]) {
          counts[thread.projectId] = (counts[thread.projectId] ?? 0) + 1;
        }
        final defaultDirectory =
            _text(config?.settings['defaultProjectsDirectory']) ??
            _text(config?.cwd);
        return [
          SettingsGroupLabel(isEn ? 'Workspace projects' : '工作区项目'),
          SettingsGroupCard(
            children: [
              if (projects.isEmpty)
                SettingsActionTile(
                  icon: Icons.folder_open_rounded,
                  title: isEn ? 'No projects' : '暂无项目',
                ),
              for (final project in projects)
                _projectTile(project, counts[project.id] ?? 0, isEn),
            ],
          ),
          _sectionGap,
          SettingsGroupLabel(isEn ? 'New projects' : '新建项目'),
          SettingsGroupCard(
            children: [
              SettingsActionTile(
                icon: Icons.folder_outlined,
                title: isEn ? 'Default projects directory' : '默认项目存放目录',
                subtitle:
                    defaultDirectory ??
                    (connection.ready
                        ? (isEn ? 'Host default' : '主机默认目录')
                        : (isEn
                              ? 'Connect to the host to see the directory.'
                              : '连接主机后可查看目录。')),
              ),
            ],
          ),
        ];
      },
    );
  }

  Widget _projectTile(Project project, int count, bool isEn) {
    final selection = project.defaultModelSelection;
    final model = selection == null ? null : _modelSummary(selection);
    final countLabel = count == 1 ? '1 thread' : '$count threads';
    return SettingsActionTile(
      leading: ProjectMonogramBadge(projectTitle: project.title, size: 28),
      title: project.title,
      subtitle: [
        ?_text(project.workspaceRoot),
        if (model != null) isEn ? 'Default model · $model' : '默认模型 · $model',
      ].join('\n'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (project.pinned) ...[
            Icon(
              Icons.push_pin_rounded,
              size: 15,
              semanticLabel: isEn ? 'Pinned' : '已置顶',
            ),
            const SizedBox(width: 6),
          ],
          SettingsStatusPill(
            label: isEn ? countLabel : '$count 个会话',
            accent: true,
          ),
        ],
      ),
    );
  }
}

class SourceControlSubpage extends StatelessWidget {
  const SourceControlSubpage({
    super.key,
    required this.connection,
    this.selectedEnvFilterId,
  });

  final Connection connection;
  final String? selectedEnvFilterId;

  @override
  Widget build(BuildContext context) {
    final prefs = connection.preferences;
    return _settingsPage(
      connection: connection,
      selectedEnvFilterId: selectedEnvFilterId,
      sections: (isEn, config, directory) {
        final branches = <String, Set<String>>{};
        for (final thread
            in directory?.threads.values ?? const <ThreadSummary>[]) {
          final branch = _text(thread.branch);
          if (branch == null) continue;
          branches.putIfAbsent(thread.projectId, () => <String>{}).add(branch);
        }
        return [
          SettingsGroupLabel(isEn ? 'Diff inspection' : '差异检视'),
          SettingsGroupCard(
            children: [
              SettingsActionTile(
                icon: Icons.difference_outlined,
                title: isEn ? 'Diff layout' : '差异布局',
                trailing: SettingsStatusPill(
                  label: isEn ? 'Unified' : '统一视图',
                  accent: true,
                ),
              ),
              SettingsSwitchTile(
                icon: Icons.space_bar_rounded,
                title: isEn ? 'Ignore whitespace' : '忽略空白字符',
                value: prefs.diffIgnoreWhitespace,
                onChanged: prefs.setDiffIgnoreWhitespace,
              ),
            ],
          ),
          _sectionGap,
          SettingsGroupLabel(isEn ? 'Active branches' : '活跃分支'),
          SettingsGroupCard(
            children: [
              if (branches.isEmpty)
                SettingsActionTile(
                  icon: Icons.account_tree_outlined,
                  title: isEn ? 'No branches in current threads' : '当前会话暂无分支信息',
                ),
              for (final entry in branches.entries)
                _branchTile(
                  directory?.projects[entry.key]?.title ?? entry.key,
                  entry.value,
                ),
            ],
          ),
          _sectionGap,
          SettingsGroupLabel(isEn ? 'Host instructions' : '主机同步的规范'),
          _instructions(config?.settings, isEn),
        ];
      },
    );
  }

  Widget _branchTile(String title, Set<String> branches) {
    return SettingsActionTile(
      leading: ProjectMonogramBadge(projectTitle: title, size: 28),
      title: title,
      subtitle: branches.join('\n'),
    );
  }

  Widget _instructions(Json? settings, bool isEn) {
    final sourceControl = settings?['sourceControl'];
    final rules = sourceControl is Json
        ? sourceControl
        : const <String, dynamic>{};
    final style = settings?['sourceControlWritingStyle'];
    final writingStyle = switch (style) {
      {'mode': 'repo_conventions'} =>
        isEn ? 'Follow repository conventions' : '遵循仓库规范',
      {'mode': 'conventional_commits'} =>
        isEn ? 'Conventional Commits' : '约定式提交',
      {'mode': 'custom', 'customInstructions': final instructions} => _text(
        instructions,
      ),
      _ => null,
    };
    final templates = switch (style) {
      {'followChangeRequestTemplates': true} =>
        isEn ? 'Use the repository PR template' : '使用仓库的 PR 模板',
      {'followChangeRequestTemplates': false} =>
        isEn ? 'Skip the repository PR template' : '不使用仓库的 PR 模板',
      _ => null,
    };
    final commit =
        _text(rules['commitInstructions']) ??
        _text(settings?['commitInstructions']) ??
        writingStyle;
    final pullRequest =
        _text(rules['pullRequestInstructions']) ??
        _text(rules['prInstructions']) ??
        _text(settings?['pullRequestInstructions']) ??
        templates;
    final review =
        _text(rules['reviewInstructions']) ??
        _text(rules['reviewGuideInstructions']) ??
        _text(settings?['reviewInstructions']);
    final guidesEnabled =
        rules['reviewGuidesEnabled'] ?? settings?['reviewGuidesEnabled'];
    final general = _text(sourceControl) ?? _text(rules['instructions']);
    final fallback = settings == null
        ? (isEn ? 'Not synced yet' : '尚未同步')
        : (isEn ? 'Host default' : '使用主机默认规范');
    return SettingsGroupCard(
      children: [
        if (general != null)
          SettingsActionTile(
            icon: Icons.description_outlined,
            title: isEn ? 'Source control' : '源码管理',
            subtitle: preview(general, 200),
          ),
        SettingsActionTile(
          icon: Icons.commit_rounded,
          title: isEn ? 'Commit instructions' : '提交规范',
          subtitle: preview(commit ?? fallback, 200),
        ),
        SettingsActionTile(
          icon: Icons.merge_rounded,
          title: isEn ? 'Pull request instructions' : '拉取请求（PR）规范',
          subtitle: preview(pullRequest ?? fallback, 200),
        ),
        SettingsActionTile(
          icon: Icons.rate_review_outlined,
          title: isEn ? 'Review guide' : '代码审查指南',
          subtitle: preview(review ?? fallback, 200),
          trailing: guidesEnabled is bool
              ? _enabledPill(guidesEnabled, isEn)
              : null,
        ),
      ],
    );
  }
}

class WorktreesSubpage extends StatelessWidget {
  const WorktreesSubpage({
    super.key,
    required this.connection,
    this.selectedEnvFilterId,
  });

  final Connection connection;
  final String? selectedEnvFilterId;

  @override
  Widget build(BuildContext context) {
    final prefs = connection.preferences;
    return _settingsPage(
      connection: connection,
      selectedEnvFilterId: selectedEnvFilterId,
      sections: (isEn, config, directory) {
        final storage =
            _text(config?.settings['worktreeDirectory']) ??
            '~/.ice-code/worktrees';
        final launch = _isSupported(_capabilities(config)['worktreeLaunch']);
        final worktrees = [
          for (final thread
              in directory?.threads.values ?? const <ThreadSummary>[])
            if (thread.worktreePath?.trim().isNotEmpty == true) thread,
        ];
        return [
          SettingsGroupLabel(isEn ? 'New worktrees' : '新建工作树'),
          SettingsGroupCard(
            children: [
              SettingsSwitchTile(
                icon: Icons.cloud_download_outlined,
                title: isEn ? 'Start from remote branch' : '从远程分支创建',
                value: prefs.worktreeStartFromRemote,
                onChanged: prefs.setWorktreeStartFromRemote,
              ),
              SettingsActionTile(
                icon: Icons.folder_outlined,
                title: isEn ? 'Worktree storage directory' : '工作树存放目录',
                subtitle: storage,
              ),
              SettingsActionTile(
                icon: Icons.rocket_launch_outlined,
                title: isEn ? 'Launch worktrees on host' : '主机启动工作树',
                trailing: _capabilityPill(launch, isEn),
              ),
            ],
          ),
          _sectionGap,
          SettingsGroupLabel(isEn ? 'Active worktrees' : '活跃工作树'),
          SettingsGroupCard(
            children: [
              if (worktrees.isEmpty)
                SettingsActionTile(
                  icon: Icons.account_tree_outlined,
                  title: isEn ? 'No active worktrees' : '暂无活跃工作树',
                  subtitle: directory?.threads.isNotEmpty == true
                      ? (isEn
                            ? 'All threads use their primary checkout.'
                            : '所有会话均在项目主目录中运行。')
                      : null,
                ),
              for (final thread in worktrees)
                SettingsActionTile(
                  icon: Icons.account_tree_outlined,
                  title: thread.title,
                  subtitle: [
                    ?_text(thread.branch),
                    ?_text(thread.worktreePath),
                  ].join('\n'),
                ),
            ],
          ),
        ];
      },
    );
  }
}
