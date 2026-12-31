import 'package:flutter/material.dart';

import '../../../app/branding.dart';
import '../../../app/i18n.dart';
import '../../../app/theme.dart';
import '../../../connection/connection.dart';
import '../../../data/preferences.dart';
import '../../pairing/pairing_page.dart';
import '../settings_shared_widgets.dart';

class EnvironmentsSubpage extends StatelessWidget {
  const EnvironmentsSubpage({
    super.key,
    required this.connection,
    this.selectedEnvFilterId,
    this.onOpenPairing,
  });

  final Connection connection;
  final String? selectedEnvFilterId;
  final VoidCallback? onOpenPairing;

  Future<void> _openPairing(BuildContext context) async {
    final navigator = Navigator.of(context);
    // Connection.pair requires an empty current session. Keep the saved host.
    if (connection.current != null) connection.disconnect();

    final route = MaterialPageRoute<void>(
      builder: (_) => ListenableBuilder(
        listenable: connection,
        builder: (_, _) => PairingPage(connection: connection),
      ),
    );
    void closeWhenPaired() {
      if (connection.current != null && route.isCurrent) navigator.pop();
    }

    connection.addListener(closeWhenPaired);
    try {
      await navigator.push(route);
    } finally {
      connection.removeListener(closeWhenPaired);
    }
  }

  String _formatExpiry(BuildContext context, DateTime expiresAt) {
    final local = expiresAt.toLocal();
    final date = local.toString().substring(0, 10);
    final time = TimeOfDay.fromDateTime(local);
    final formats = MaterialLocalizations.of(context);
    if (connection.preferences.use24HourTime) {
      final clock = formats.formatTimeOfDay(time, alwaysUse24HourFormat: true);
      return '$date $clock';
    }

    // Some locales default to 24 hours even when alwaysUse24HourFormat is false.
    final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
    final clock = '$hour:${formats.formatMinute(time)}';
    final period = time.period == DayPeriod.am
        ? formats.anteMeridiemAbbreviation
        : formats.postMeridiemAbbreviation;
    final isEn = IceStrings.of(context).isEn;
    return isEn ? '$date $clock $period' : '$date $period$clock';
  }

  String _permissionSummary(bool isEn) {
    final permissions = connection.grant?.permissions;
    if (permissions == null) {
      return isEn ? 'Permissions unavailable' : '暂时无法获取授权信息';
    }
    if (permissions.isEmpty) return isEn ? 'No permissions' : '未授予权限';
    return permissions
        .map((permission) {
          return switch (permission) {
            'orchestration:read' => isEn ? 'View threads' : '查看会话',
            'orchestration:operate' =>
              isEn ? 'Chat and handle approvals' : '对话与处理审批',
            'filesystem:read' => isEn ? 'Read files' : '读取文件',
            'diagnostics:read' =>
              isEn ? 'View usage and diagnostics' : '查看用量与诊断',
            _ => permission,
          };
        })
        .join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([connection, connection.preferences]),
      builder: (context, _) {
        final strings = IceStrings.of(context);
        final isEn = strings.isEn;
        final currentKey = connection.current;
        final envs = connection.environments;
        final choices = envs?.choices.where(
          (item) =>
              selectedEnvFilterId == null || item.id == selectedEnvFilterId,
        );
        final online = connection.ready;
        return SettingsSubpageScaffold(
          children: [
            SettingsGroupLabel(isEn ? 'Paired host' : '已配对主机'),
            SettingsGroupCard(
              children: [
                SettingsActionTile(
                  icon: Icons.dns_outlined,
                  title:
                      currentKey?.origin.origin ??
                      (isEn ? 'No paired host' : '尚未配对主机'),
                  subtitle: currentKey == null
                      ? null
                      : strings.authExpiresAt(
                          _formatExpiry(context, currentKey.expiresAt),
                        ),
                  trailing: SettingsStatusPill(
                    label: online ? strings.onlineLabel : strings.offlineLabel,
                    positive: online,
                  ),
                ),
                if (currentKey != null)
                  SettingsActionTile(
                    icon: Icons.shield_outlined,
                    title: strings.authScopeTitle,
                    subtitle: _permissionSummary(isEn),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(strings.environmentsGroup),
            if (choices == null || choices.isEmpty)
              SettingsInfoBanner(
                icon: Icons.devices_outlined,
                text: selectedEnvFilterId == null
                    ? (isEn ? 'No environments available.' : '暂无可用的运行环境。')
                    : (isEn ? 'No matching environment.' : '未找到符合筛选条件的运行环境。'),
              )
            else
              SettingsGroupCard(
                children: [
                  for (final item in choices)
                    _choiceTile(
                      context,
                      icon: _environmentIcon(
                        envs?.displayLabel(item) ?? item.label,
                      ),
                      title: envs?.displayLabel(item) ?? item.label,
                      subtitle:
                          '${item.online ? strings.onlineLabel : strings.offlineLabel} · '
                          '${item.id.substring(item.id.length - 6)}',
                      selected: item.id == envs?.active,
                      enabled: !connection.busy,
                      onTap: () => connection.switchEnvironment(item.id),
                    ),
                ],
              ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Connection actions' : '连接操作'),
            SettingsGroupCard(
              children: [
                SettingsActionTile(
                  icon: Icons.refresh_rounded,
                  title: strings.refreshConnection,
                  enabled: !connection.busy && currentKey != null,
                  onTap: connection.retry,
                ),
                SettingsActionTile(
                  icon: Icons.add_link_rounded,
                  title: isEn ? 'Pair new host' : '配对新主机',
                  subtitle: currentKey != null && onOpenPairing == null
                      ? (isEn
                            ? 'Disconnects the current host and keeps its pairing.'
                            : '将断开当前连接并保留原配对。')
                      : null,
                  enabled: !connection.busy,
                  showChevron: true,
                  onTap: onOpenPairing ?? () => _openPairing(context),
                ),
                if (currentKey != null) ...[
                  SettingsActionTile(
                    icon: Icons.link_off_rounded,
                    title: strings.disconnectAndManage,
                    enabled: !connection.busy,
                    onTap: connection.disconnect,
                  ),
                  SettingsActionTile(
                    icon: Icons.delete_outline_rounded,
                    title: strings.removePairing,
                    destructive: true,
                    enabled: !connection.busy,
                    onTap: () => confirmRemove(context, connection, currentKey),
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}

class NotificationsSubpage extends StatelessWidget {
  const NotificationsSubpage({super.key, required this.connection});

  final Connection connection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([connection, connection.preferences]),
      builder: (context, _) {
        final isEn = IceStrings.of(context).isEn;
        final prefs = connection.preferences;
        return SettingsSubpageScaffold(
          children: [
            SettingsGroupLabel(isEn ? 'Alerts' : '通知提醒'),
            SettingsGroupCard(
              children: [
                SettingsSwitchTile(
                  icon: Icons.notifications_outlined,
                  title: isEn ? 'Thread notifications' : '会话通知',
                  subtitle: isEn
                      ? 'Notify me when a run finishes or fails.'
                      : '运行完成或失败时提醒我。',
                  value: prefs.notifyThreadEvents,
                  onChanged: prefs.setNotifyThreadEvents,
                ),
                SettingsSwitchTile(
                  icon: Icons.approval_outlined,
                  title: isEn ? 'Approval & question alerts' : '待审批与提问提醒',
                  subtitle: isEn
                      ? 'Alert me when a command, file change, or question needs my response.'
                      : '命令或文件变更需要审批，或任务在等待答复时提醒我。',
                  value: prefs.notifyApprovalAlerts,
                  onChanged: prefs.setNotifyApprovalAlerts,
                ),
              ],
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'In the app' : '应用内提示'),
            SettingsGroupCard(
              children: [
                SettingsSwitchTile(
                  icon: Icons.view_agenda_outlined,
                  title: isEn ? 'In-app completion banners' : '应用内完成提示横幅',
                  value: prefs.inAppCompletionBanners,
                  onChanged: prefs.setInAppCompletionBanners,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class GeneralSubpage extends StatelessWidget {
  const GeneralSubpage({super.key, required this.connection});

  final Connection connection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([connection, connection.preferences]),
      builder: (context, _) {
        final isEn = IceStrings.of(context).isEn;
        final prefs = connection.preferences;
        return SettingsSubpageScaffold(
          children: [
            SettingsGroupLabel(isEn ? 'Display language' : '界面语言'),
            SegmentedButton<String>(
              key: const ValueKey('settings-language-row'),
              segments: const [
                ButtonSegment(value: 'zh', label: Text('简体中文')),
                ButtonSegment(value: 'en', label: Text('English')),
              ],
              selected: {prefs.languageCode},
              onSelectionChanged: (codes) =>
                  prefs.setLanguageCode(codes.single),
              showSelectedIcon: false,
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Thread list' : '会话列表'),
            SettingsGroupCard(
              children: [
                SettingsSwitchTile(
                  icon: Icons.view_list_outlined,
                  title: isEn ? 'Separate Working section' : '独立「进行中」分组',
                  subtitle: isEn
                      ? 'Group running threads separately from other active threads.'
                      : '将正在运行的会话从活跃列表中单独列出。',
                  value: prefs.showWorkingSection,
                  onChanged: prefs.setShowWorkingSection,
                ),
              ],
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Time format' : '时间格式'),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: true,
                  label: Text(isEn ? '24-hour' : '24 小时制'),
                ),
                ButtonSegment(
                  value: false,
                  label: Text(isEn ? '12-hour' : '12 小时制'),
                ),
              ],
              selected: {prefs.use24HourTime},
              onSelectionChanged: (choices) =>
                  prefs.setUse24HourTime(choices.single),
              showSelectedIcon: false,
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Confirmations' : '二次确认'),
            SettingsGroupCard(
              children: [
                SettingsSwitchTile(
                  icon: Icons.push_pin_outlined,
                  title: isEn ? 'Confirm before unpinning' : '取消置顶前确认',
                  value: prefs.confirmUnpin,
                  onChanged: prefs.setConfirmUnpin,
                ),
                SettingsSwitchTile(
                  icon: Icons.archive_outlined,
                  title: isEn ? 'Confirm before archiving' : '归档前确认',
                  value: prefs.confirmArchive,
                  onChanged: prefs.setConfirmArchive,
                ),
                SettingsSwitchTile(
                  icon: Icons.delete_outline_rounded,
                  title: isEn
                      ? 'Confirm before deleting or removing a pairing'
                      : '删除或移除配对前确认',
                  value: prefs.confirmDelete,
                  onChanged: prefs.setConfirmDelete,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class AppearanceSubpage extends StatelessWidget {
  const AppearanceSubpage({super.key, required this.connection});

  final Connection connection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([connection, connection.preferences]),
      builder: (context, _) {
        final isEn = IceStrings.of(context).isEn;
        final prefs = connection.preferences;
        return SettingsSubpageScaffold(
          children: [
            SettingsGroupLabel(isEn ? 'Color mode' : '配色模式'),
            SegmentedButton<ThemeMode>(
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(isEn ? 'System' : '跟随系统'),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text(isEn ? 'Light' : '浅色'),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text(isEn ? 'Dark' : '深色'),
                ),
              ],
              selected: {prefs.themeMode},
              onSelectionChanged: (modes) => prefs.setThemeMode(modes.single),
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Theme & chat background' : '主题与聊天背景'),
            SettingsGroupCard(children: [_ChatBackgroundPicker(prefs: prefs)]),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Font size' : '字号缩放'),
            SettingsGroupCard(
              children: [
                _FontScaleSlider(
                  title: isEn ? 'Interface' : '界面字号',
                  value: prefs.textScale,
                  onChanged: prefs.setTextScale,
                ),
                _FontScaleSlider(
                  title: isEn ? 'Chat messages' : '聊天消息字号',
                  value: prefs.chatTextScale,
                  onChanged: prefs.setChatTextScale,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ChatBackgroundPicker extends StatelessWidget {
  const _ChatBackgroundPicker({required this.prefs});

  final AppPreferences prefs;

  @override
  Widget build(BuildContext context) {
    final isEn = IceStrings.of(context).isEn;
    final shell = IceShellColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tints = {
      'none': (label: isEn ? 'None' : '无', color: shell.sheet),
      'warm': (
        label: isEn ? 'Warm' : '暖色',
        color: dark ? const Color(0xFF30251F) : const Color(0xFFFFEFE0),
      ),
      'slate': (
        label: isEn ? 'Slate' : '岩灰',
        color: dark ? const Color(0xFF1C2838) : const Color(0xFFE3EBF6),
      ),
      'mint': (
        label: isEn ? 'Mint' : '薄荷绿',
        color: dark ? const Color(0xFF152E27) : const Color(0xFFDCF5EC),
      ),
    };
    final tint = tints.containsKey(prefs.chatBackgroundTint)
        ? prefs.chatBackgroundTint
        : 'none';
    final previewStyle = TextStyle(
      fontSize: 15 * prefs.chatTextScale,
      height: 1.4,
      color: shell.ink,
    );
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final entry in tints.entries)
                Expanded(
                  child: _swatch(
                    context,
                    label: entry.value.label,
                    color: entry.value.color,
                    selected: entry.key == tint,
                    onTap: () => prefs.setChatBackgroundTint(entry.key),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tints[tint]!.color,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: shell.subtleBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: shell.primaryAccent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      isEn ? 'Run the tests.' : '运行测试。',
                      style: previewStyle.copyWith(color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  isEn ? 'All tests passed.' : '所有测试均已通过。',
                  style: previewStyle,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _swatch(
    BuildContext context, {
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final shell = IceShellColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    border: Border.all(
                      color: selected
                          ? shell.primaryAccent
                          : shell.subtleBorder,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: selected
                      ? Icon(Icons.check_rounded, size: 20, color: shell.ink)
                      : null,
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? shell.ink : shell.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FontScaleSlider extends StatelessWidget {
  const _FontScaleSlider({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    const min = 0.90;
    const max = 1.30;
    final shell = IceShellColors.of(context);
    final percent = '${(value * 100).round()}%';
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 2),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: shell.ink,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Text(percent, style: TextStyle(color: shell.muted)),
              ],
            ),
          ),
          Semantics(
            label: title,
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: 4,
              label: percent,
              onChanged: onChanged,
              semanticFormatterCallback: (scale) => '${(scale * 100).round()}%',
            ),
          ),
        ],
      ),
    );
  }
}

class ThreadRowsSubpage extends StatelessWidget {
  const ThreadRowsSubpage({super.key, required this.connection});

  final Connection connection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([connection, connection.preferences]),
      builder: (context, _) {
        final strings = IceStrings.of(context);
        final isEn = strings.isEn;
        final prefs = connection.preferences;
        return SettingsSubpageScaffold(
          children: [
            SettingsGroupLabel(strings.viewModeSectionLabel),
            SettingsGroupCard(
              children: [
                _choiceTile(
                  context,
                  icon: Icons.view_agenda_outlined,
                  title: isEn ? 'Group by status' : '按状态分组',
                  subtitle:
                      '${strings.sectionActive} · ${strings.sectionWorking} · ${strings.sectionSettled}',
                  selected: prefs.homeLayout == HomeLayoutMode.inbox,
                  onTap: () => prefs.setHomeLayout(HomeLayoutMode.inbox),
                ),
                _choiceTile(
                  context,
                  icon: Icons.folder_open_rounded,
                  title: strings.groupByProjectFolders,
                  selected: prefs.homeLayout == HomeLayoutMode.projectTree,
                  onTap: () => prefs.setHomeLayout(HomeLayoutMode.projectTree),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Sort projects by' : '项目排序'),
            SettingsGroupCard(
              children: [
                _choiceTile(
                  context,
                  icon: Icons.history_rounded,
                  title: isEn ? 'Recent activity' : '最近活动',
                  selected: !prefs.projectSortByName,
                  onTap: () => prefs.setProjectSortByName(false),
                ),
                _choiceTile(
                  context,
                  icon: Icons.sort_by_alpha_rounded,
                  title: isEn ? 'Project name' : '项目名称',
                  selected: prefs.projectSortByName,
                  onTap: () => prefs.setProjectSortByName(true),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Thread row details' : '会话行信息'),
            SettingsGroupCard(
              children: [
                SettingsSwitchTile(
                  icon: Icons.badge_outlined,
                  title: isEn ? 'Project monogram' : '项目缩写',
                  value: prefs.showRowMonogram,
                  onChanged: prefs.setShowRowMonogram,
                ),
                SettingsSwitchTile(
                  icon: Icons.computer_outlined,
                  title: isEn ? 'Environment badge' : '运行环境标识',
                  value: prefs.showRowEnvBadge,
                  onChanged: prefs.setShowRowEnvBadge,
                ),
                SettingsSwitchTile(
                  icon: Icons.auto_awesome_outlined,
                  title: isEn ? 'Provider icon' : '提供方图标',
                  value: prefs.showRowProviderIcon,
                  onChanged: prefs.setShowRowProviderIcon,
                ),
              ],
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Preview' : '预览'),
            SettingsGroupCard(
              children: [
                _ThreadRowPreview(
                  prefs: prefs,
                  environment:
                      connection.environments?.selectedDisplayLabel ??
                      'Windows',
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ThreadRowPreview extends StatelessWidget {
  const _ThreadRowPreview({required this.prefs, required this.environment});

  final AppPreferences prefs;
  final String environment;

  @override
  Widget build(BuildContext context) {
    const project = 'ice-code-mobile';
    final isEn = IceStrings.of(context).isEn;
    final shell = IceShellColors.of(context);
    final metadata = TextStyle(color: shell.muted, fontSize: 12.5, height: 1.2);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isEn ? 'Improve the settings page' : '优化设置页面',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.32,
                    fontWeight: FontWeight.w600,
                    color: shell.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('2m', style: metadata),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              if (prefs.showRowMonogram) ...[
                const ProjectMonogramBadge(projectTitle: project, size: 18),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        project,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: metadata,
                      ),
                    ),
                    if (prefs.showRowEnvBadge) ...[
                      Text(' · ', style: metadata),
                      Icon(
                        _environmentIcon(environment),
                        size: 12,
                        color: shell.muted,
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          environment,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: metadata,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (prefs.showRowProviderIcon) ...[
                const SizedBox(width: 8),
                const ProviderBrandGlyph(provider: 'codex', size: 15),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class ChatSubpage extends StatelessWidget {
  const ChatSubpage({super.key, required this.connection});

  final Connection connection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([connection, connection.preferences]),
      builder: (context, _) {
        final isEn = IceStrings.of(context).isEn;
        final prefs = connection.preferences;
        return SettingsSubpageScaffold(
          children: [
            SettingsGroupLabel(isEn ? 'Follow-ups during a run' : '运行中追问行为'),
            SettingsGroupCard(
              children: [
                _choiceTile(
                  context,
                  icon: Icons.playlist_add_rounded,
                  title: isEn ? 'Queue' : '排队下一轮',
                  subtitle: isEn
                      ? 'Send the message when the current run finishes.'
                      : '等当前运行结束后再发送追问。',
                  selected: !prefs.defaultFollowUpSteer,
                  onTap: () => prefs.setDefaultFollowUpSteer(false),
                ),
                _choiceTile(
                  context,
                  icon: Icons.alt_route_rounded,
                  title: isEn ? 'Steer' : '实时引导当前运行',
                  subtitle: isEn
                      ? 'Send the message now to guide the current run.'
                      : '立即发送追问，调整当前任务的执行方向。',
                  selected: prefs.defaultFollowUpSteer,
                  onTap: () => prefs.setDefaultFollowUpSteer(true),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Messages' : '消息'),
            SettingsGroupCard(
              children: [
                SettingsSwitchTile(
                  icon: Icons.code_rounded,
                  title: isEn ? 'Show skills in the / menu' : '在 / 菜单中显示技能',
                  value: prefs.showSlashSkills,
                  onChanged: prefs.setShowSlashSkills,
                ),
                SettingsSwitchTile(
                  icon: Icons.schedule_rounded,
                  title: isEn ? 'Show message timestamps' : '显示消息发送时间',
                  value: prefs.showMessageTimestamps,
                  onChanged: prefs.setShowMessageTimestamps,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class VoiceSubpage extends StatelessWidget {
  const VoiceSubpage({super.key, required this.connection});

  final Connection connection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([connection, connection.preferences]),
      builder: (context, _) {
        final isEn = IceStrings.of(context).isEn;
        final prefs = connection.preferences;
        return SettingsSubpageScaffold(
          children: [
            SettingsGroupLabel(isEn ? 'Voice input' : '语音输入'),
            SettingsGroupCard(
              children: [
                SettingsSwitchTile(
                  icon: Icons.mic_none_rounded,
                  title: isEn ? 'Use system dictation' : '使用系统听写',
                  value: prefs.voiceInputEnabled,
                  onChanged: prefs.setVoiceInputEnabled,
                ),
              ],
            ),
            const SizedBox(height: 20),
            SettingsGroupLabel(isEn ? 'Dictation language' : '听写识别语言'),
            SettingsGroupCard(
              children: [
                _choiceTile(
                  context,
                  icon: Icons.language_rounded,
                  title: isEn ? 'Match display language' : '自动跟随界面',
                  selected: prefs.voiceLocaleMode == 'auto',
                  onTap: () => prefs.setVoiceLocaleMode('auto'),
                ),
                _choiceTile(
                  context,
                  icon: Icons.record_voice_over_outlined,
                  title: isEn ? 'Mandarin Chinese' : '中文普通话',
                  selected: prefs.voiceLocaleMode == 'zh-CN',
                  onTap: () => prefs.setVoiceLocaleMode('zh-CN'),
                ),
                _choiceTile(
                  context,
                  icon: Icons.record_voice_over_outlined,
                  title: 'English',
                  selected: prefs.voiceLocaleMode == 'en-US',
                  onTap: () => prefs.setVoiceLocaleMode('en-US'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SettingsInfoBanner(
              icon: Icons.privacy_tip_outlined,
              text: isEn
                  ? 'Your system keyboard handles dictation. $appDisplayName does not relay audio '
                        'to third parties. Your keyboard’s privacy settings apply.'
                  : '听写由系统输入法处理。$appDisplayName 不会将音频转发给第三方。'
                        '语音数据的处理方式取决于输入法的隐私设置。',
            ),
          ],
        );
      },
    );
  }
}

IconData _environmentIcon(String label) {
  return label.toLowerCase().contains('wsl')
      ? Icons.terminal_rounded
      : Icons.desktop_windows_outlined;
}

Widget _choiceTile(
  BuildContext context, {
  required IconData icon,
  required String title,
  String? subtitle,
  required bool selected,
  bool enabled = true,
  required VoidCallback onTap,
}) {
  return Semantics(
    selected: selected,
    inMutuallyExclusiveGroup: true,
    child: SettingsActionTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: selected
          ? Icon(
              Icons.check_rounded,
              color: IceShellColors.of(context).primaryAccent,
            )
          : null,
      enabled: enabled,
      onTap: onTap,
    ),
  );
}
