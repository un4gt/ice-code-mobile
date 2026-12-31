import 'package:flutter/material.dart';

import 'layout.dart';

/// Bilingual (`简体中文` / `English`) UI localization aligned with
/// `t3coder/crates/desktop-i18n`.
class IceLocaleScope extends InheritedWidget {
  const IceLocaleScope({
    super.key,
    required this.languageCode,
    required super.child,
  });

  final String languageCode;

  static IceStrings of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<IceLocaleScope>();
    if (scope != null) {
      return IceStrings.fromCode(scope.languageCode);
    }
    final locale = Localizations.maybeLocaleOf(context);
    return IceStrings.fromCode(locale?.languageCode ?? 'zh');
  }

  @override
  bool updateShouldNotify(covariant IceLocaleScope oldWidget) =>
      oldWidget.languageCode != languageCode;
}

class IceStrings {
  const IceStrings._({required this.isEn});

  final bool isEn;

  static const IceStrings zh = IceStrings._(isEn: false);
  static const IceStrings en = IceStrings._(isEn: true);

  static IceStrings fromCode(String code) =>
      code.toLowerCase().startsWith('en') ? en : zh;

  static IceStrings of(BuildContext context) => IceLocaleScope.of(context);

  // ---------------------------------------------------------------------------
  // Shell & Navigation
  // ---------------------------------------------------------------------------
  String tabLabel(WorkspaceTab tab) => switch (tab) {
    WorkspaceTab.chats => isEn ? 'Chats' : '会话',
    WorkspaceTab.usage => isEn ? 'Usage' : '用量',
    WorkspaceTab.settings => isEn ? 'Settings' : '设置',
  };

  String get newThread => isEn ? 'New thread' : '新建会话';
  String get expandSidebar => isEn ? 'Expand sidebar' : '展开会话侧栏';
  String get collapseSidebar => isEn ? 'Collapse sidebar' : '收起会话侧栏';
  String get resizeSidebarTooltip => isEn
      ? 'Drag to resize thread list (double-tap to reset)'
      : '拖拽调整会话栏宽度（双击恢复默认）';
  String get selectThreadTitle => isEn ? 'Select a thread' : '选择一个会话';
  String get selectThreadSubtitle => isEn
      ? 'Choose a thread from the left sidebar to inspect progress, handle approvals, or continue chatting.'
      : '从左侧选择一个会话查看进度、处理审批或继续对话';
  String get closeTip => isEn ? 'Dismiss' : '关闭提示';

  // ---------------------------------------------------------------------------
  // Chats Header, Filter & Environment Switcher
  // ---------------------------------------------------------------------------
  String get connectFallback => isEn ? 'Connect' : '连接';
  String get searchThreadsTooltip => isEn ? 'Search threads' : '搜索会话';
  String get searchThreadsHint =>
      isEn ? 'Search thread title or messages…' : '搜索会话标题或历史消息…';
  String get exitSearchTooltip => isEn ? 'Exit search' : '退出搜索';
  String get clearSearchTooltip => isEn ? 'Clear search' : '清空关键词';
  String get filterAndViewTooltip => isEn ? 'Filter & view' : '筛选与视图';
  String get filterThreadsTitle => isEn ? 'Filter & view' : '筛选与视图';
  String get resetLabel => isEn ? 'Reset' : '重置';
  String get doneLabel => isEn ? 'Done' : '完成';
  String get statusSectionLabel => isEn ? 'Status' : '会话状态';
  String get filterAll => isEn ? 'All' : '全部';
  String get filterPending => isEn ? 'Pending' : '待处理';
  String get filterRunning => isEn ? 'Working' : '进行中';
  String get filterFailed => isEn ? 'Failed' : '失败';
  String get projectSectionLabel => isEn ? 'Project' : '所属项目';
  String get allProjects => isEn ? 'All projects' : '全部项目';
  String get viewModeSectionLabel => isEn ? 'Layout' : '列表组织方式';
  String get groupBySections => isEn ? 'Status sections' : '按状态分组 (活跃 / 进行中 / 已归置)';
  String get groupByProjectFolders => isEn ? 'Group by project folders' : '按项目目录折叠';

  String get authorizedEnvTitle => isEn ? 'Environments' : '运行环境';
  String get onlineLabel => isEn ? 'Online' : '在线';
  String get offlineLabel => isEn ? 'Offline' : '离线';
  String authExpiresAt(String time) =>
      isEn ? 'Expires $time' : '授权到期  $time';
  String get authScopeTitle => isEn ? 'Access scope' : '授权范围';
  String get authScopeOperate =>
      isEn ? 'View, chat & handle approvals' : '可查看、对话与处理审批';
  String get authScopeReadOnly =>
      isEn ? 'Read-only (view progress)' : '只读授权（仅查看会话进度）';
  String get authOperateWarning => isEn
      ? 'This link grants operate access. Prompts and approvals sent here can run commands or edit files on your host.'
      : '此分享链接包含会话操作权限，手机上提交的消息与批准动作可能让主机 Agent 执行命令或改写文件。';
  String get refreshConnection =>
      isEn ? 'Refresh connection' : '刷新授权与连接';
  String get disconnectAndManage =>
      isEn ? 'Disconnect pairing' : '断开当前连接';
  String get removePairing =>
      isEn ? 'Revoke & remove pairing' : '撤销并移除此配对';

  // ---------------------------------------------------------------------------
  // Chats Sections, Rows & Triage
  // ---------------------------------------------------------------------------
  String get sectionPinned => isEn ? 'Pinned' : '已置顶';
  String get sectionActive => isEn ? 'Active' : '活跃';
  String get sectionWorking => isEn ? 'Working' : '进行中';
  String get sectionSettled => isEn ? 'Settled' : '已归置';
  String get sectionSnoozed => isEn ? 'Snoozed' : '稍后提醒';

  String workingSummaryCount(int count) =>
      isEn ? '$count working…' : '$count 个进行中…';

  String workingRowElapsed(String duration, {bool stopping = false}) {
    if (stopping) {
      return isEn ? 'Stopping $duration' : '停止中 $duration';
    }
    return isEn ? 'Working $duration' : '进行中 $duration';
  }

  String relativeElapsed(DateTime? target, DateTime now, {bool working = false}) {
    if (target == null) return '';
    final diff = now.difference(target);
    if (diff.isNegative) {
      final ahead = target.difference(now);
      if (ahead.inHours < 1) return '${ahead.inMinutes.clamp(1, 59)}m';
      if (ahead.inHours < 24) return '${ahead.inHours}h';
      return '${ahead.inDays}d';
    }
    final seconds = diff.inSeconds;
    if (seconds < 60) {
      if (working) return '${seconds.clamp(1, 59)}s';
      return isEn ? 'Now' : '刚刚';
    }
    if (seconds < 3600) return '${seconds ~/ 60}m';
    if (working || seconds < 86400) return '${seconds ~/ 3600}h';
    if (diff.inDays < 365) return '${diff.inDays}d';
    return '${diff.inDays ~/ 365}y';
  }

  String get pendingApproval => isEn ? 'Approval' : '待审批';
  String get subagentApproval =>
      isEn ? 'Subagent approval' : '子会话待审批';
  String get awaitingInput => isEn ? 'Input' : '待回复';
  String get awaitingSupplement => isEn ? 'Optional input' : '待补充';
  String get desktopRequired => isEn ? 'On desktop' : '电脑端处理';
  String get usageLimitedShort => isEn ? 'Limit' : '限额';
  String get failedShort => isEn ? 'Failed' : '失败';
  String get untitledThread => isEn ? 'Untitled thread' : '未命名会话';

  String get unmatchedChildBanner => isEn
      ? 'A standalone subagent is awaiting input — please check on desktop.'
      : '有独立子会话待处理（父链缺失），请在电脑端查看';
  String get noMatchingThreads => isEn
      ? 'No threads match the current filter or search.'
      : '没有符合当前筛选或搜索条件的会话';
  String get noThreadsInEnv =>
      isEn ? 'No threads in this environment yet.' : '此环境暂无可查看的会话';
  String get noProjectsInEnv =>
      isEn ? 'No projects in this environment.' : '此环境暂无项目';
  String get startNewThreadInProject =>
      isEn ? 'New thread in project' : '在已有项目中新建会话';

  String get pinThread => isEn ? 'Pin thread' : '置顶会话';
  String get unpinThread => isEn ? 'Unpin thread' : '取消置顶';
  String get settleThread => isEn ? 'Settle thread' : '归置会话';
  String get activateThread => isEn ? 'Return to Active' : '恢复到活跃列表';
  String get wakeNow => isEn ? 'Wake now' : '取消稍后提醒（立即唤醒）';
  String get snooze1h => isEn ? 'Snooze · In 1 hour' : '稍后提醒 · 1 小时后';
  String get snoozeTomorrow9 =>
      isEn ? 'Snooze · Tomorrow 09:00' : '稍后提醒 · 明天上午 9:00';

  String get resyncingDirectory =>
      isEn ? 'Resyncing workspace…' : '正在重新同步目录…';
  String get retryLabel => isEn ? 'Retry' : '重试';
  String get retryNowLabel => isEn ? 'Retry now' : '立即重试';
  String get syncingWorkspace =>
      isEn ? 'Syncing projects & threads…' : '正在同步项目与会话…';
  String get connectingLabel => isEn ? 'Connecting…' : '正在连接…';

  String get threadDetailFallback => isEn ? 'Thread' : '会话详情';
  String get viewDiffTooltip => isEn ? 'View code diff' : '查看代码变更 Diff';
  String get browseFilesTooltip =>
      isEn ? 'Browse workspace files' : '浏览工作区文件';
  String get closeThreadTooltip => isEn ? 'Close thread' : '关闭当前会话';

  // ---------------------------------------------------------------------------
  // Usage Header, Filter Popover & Dashboard
  // ---------------------------------------------------------------------------
  String get usageTitle => isEn ? 'Usage' : '用量';
  String get filterUsageTooltip =>
      isEn ? 'Filter environments & providers' : '筛选环境与提供方';
  String get refreshUsageTooltip => isEn ? 'Refresh usage' : '刷新用量';
  String get filterUsageTitle => isEn ? 'Filter usage' : '用量筛选';
  String get environmentsGroup => isEn ? 'Environments' : '运行环境';
  String get allEnvironments => isEn ? 'All environments' : '全部运行环境';
  String get providersGroup => isEn ? 'Providers' : '提供方';
  String get allProviders => isEn ? 'All providers' : '全部提供方';

  String get metricCost => isEn ? 'Cost' : '费用';
  String get metricTokens => isEn ? 'Tokens' : 'Token';

  String sessionsCount(int count) => isEn
      ? '$count ${count == 1 ? 'session' : 'sessions'}'
      : '$count 次会话';

  String providerShareSessions(String pct, int sessions) => isEn
      ? '$pct% · $sessions ${sessions == 1 ? 'session' : 'sessions'}'
      : '占比 $pct% · $sessions 次会话';

  String get totalsTitle => isEn ? 'Totals' : '汇总';
  String get processedTokens => isEn ? 'Processed tokens' : '处理 Token 总量';
  String get cachedInput => isEn ? 'Cached input' : '缓存命中输入';
  String get uncachedInput => isEn ? 'Uncached input' : '未缓存输入';
  String get outputLabel => isEn ? 'Output' : '输出';
  String get cacheSavings => isEn ? 'Cache savings' : '缓存节省费用';
  String get tokensByType => isEn ? 'Tokens by type' : '按类型分布';
  String get hourlyTokensTitle =>
      isEn ? 'Hourly processed tokens' : '每小时处理 Token 数';
  String get dailyTokensTitle =>
      isEn ? 'Daily processed tokens' : '每日处理 Token 数';
  String get hourlyCostTitle => isEn ? 'Hourly cost' : '每小时费用';
  String get dailyCostTitle => isEn ? 'Daily cost' : '每日费用';
  String get tapOrHoverChartHint =>
      isEn ? 'Tap or hover bars to inspect' : '点击或滑动柱状图可查看单点明细';

  String hourAxisLabel(DateTime utcInstant, {bool includeDate = false}) {
    final local = utcInstant.toLocal();
    final h = local.hour;
    if (!isEn) {
      final hh = '${h.toString().padLeft(2, '0')}:00';
      return includeDate ? '${local.month}月${local.day}日 $hh' : hh;
    }
    final h12 = h % 12 == 0 ? 12 : h % 12;
    final mer = h < 12 ? 'AM' : 'PM';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final timeStr = '$h12 $mer';
    return includeDate
        ? '${months[local.month - 1]} ${local.day}, $timeStr'
        : timeStr;
  }
  String get noActivityInWindow =>
      isEn ? 'No activity in selected window.' : '所选时间范围内暂无用量记录';
  String get noUsageData =>
      isEn ? 'No usage data available.' : '暂无连接的用量数据';
  String get missingDiagnosticsScope => isEn
      ? 'This pairing link does not include diagnostics:read permission.'
      : '当前分享链接未包含 diagnostics:read 权限，无法读取用量统计。';
  String envUsageReadFailed(String label, String error) => isEn
      ? '$label failed to load (excluded): $error'
      : '$label 读取失败（未计入汇总）：$error';

  String shortDateLabel(String yyyyMmDd) {
    final parts = yyyyMmDd.split('-');
    if (parts.length != 3) return yyyyMmDd;
    final m = (int.tryParse(parts[1]) ?? 1).clamp(1, 12);
    final d = int.tryParse(parts[2]) ?? 1;
    if (!isEn) return '$m月$d日';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[m - 1]} $d';
  }

  // ---------------------------------------------------------------------------
  // Settings First-Level Directory Tree, Search & Scope Filter
  // ---------------------------------------------------------------------------
  String get settingsTitle => isEn ? 'Settings' : '设置';
  String get searchSettingsTooltip => isEn ? 'Search settings' : '搜索设置';
  String get searchSettingsHint => isEn ? 'Search settings…' : '搜索设置…';
  String get filterSettingsTooltip =>
      isEn ? 'Filter environment & project scope' : '筛选运行环境与项目范围';
  String get filterSettingsTitle => isEn ? 'Settings scope' : '设置作用域';
  String get noMatchingSettingsTitle => isEn ? 'No results' : '无匹配结果';
  String noMatchingSettingsDetail(String query) => isEn
      ? 'No settings match “$query”.'
      : '没有与“$query”匹配的设置项。';
  String get backToSettingsTooltip => isEn ? 'Back to Settings' : '返回设置目录';

  // Directory section headings
  String get sectionConnections => isEn ? 'Connections' : '连接';
  String get sectionAgents => isEn ? 'Agents' : '智能体';
  String get sectionCode => isEn ? 'Code' : '代码';

  // 18 Approved First-Level Directory Rows
  // 1. Connections
  String get rowEnvironments => isEn ? 'Environments' : '运行环境';
  String get rowNotifications => isEn ? 'Notifications' : '通知';

  // 2. App & Interface (unlabelled group)
  String get pageGeneral => isEn ? 'General' : '通用';
  String get pageAppearance => isEn ? 'Appearance' : '外观';
  String get pageThreadRows => isEn ? 'Thread rows' : '会话行';
  String get pageChat => isEn ? 'Chat' : '对话';
  String get pageVoice => isEn ? 'Voice' : '语音';

  // 3. Agents
  String get pageProviders => isEn ? 'Providers' : 'Provider';
  String get pageThreads => isEn ? 'Threads' : '会话';
  String get pageScheduledTasks => isEn ? 'Scheduled tasks' : '定时任务';
  String get pageTools => isEn ? 'Tools' : '工具';

  // 4. Code
  String get pageProjects => isEn ? 'Projects' : '项目';
  String get pageSourceControl =>
      isEn ? 'Source control & issues' : '源码管理与议题';
  String get pageWorktrees => isEn ? 'Worktrees' : '工作树';

  // 5. Maintenance & System (unlabelled group)
  String get pageMaintenance => isEn ? 'Maintenance' : '维护';
  String get pageLabs => isEn ? 'Labs' : '实验功能';
  String get pageAbout => isEn ? 'About' : '关于';
  String get pageArchive => isEn ? 'Archive' : '归档';

  String get diagDialogTitle =>
      isEn ? 'Sanitized Diagnostics Preview' : '脱敏诊断报告预览';
  String get diagDialogHint => isEn
      ? 'URLs, tokens, cookies, prompts, commands, and file paths are excluded:'
      : '已排除 URL、令牌、Cookie、会话正文、命令与文件路径。请核对后再复制：';
  String get diagClearBtn => isEn ? 'Clear' : '清空记录';
  String get closeBtn => isEn ? 'Close' : '关闭';
  String get cancelBtn => isEn ? 'Cancel' : '取消';
  String get diagCopyBtn => isEn ? 'Copy report' : '复制报告';
  String get diagCopiedToast =>
      isEn ? 'Copied sanitized diagnostics report' : '已复制脱敏诊断报告';

  String get clearCacheDialogTitle =>
      isEn ? 'Clear temporary cache?' : '清除临时缓存？';
  String get clearCacheDialogBody => isEn
      ? 'Frees in-memory image previews and signed asset tokens without deleting credentials or unsent drafts.'
      : '将释放内存中的图片预览与临时资源签名，不会删除你的连接凭据或未发送的本地草稿。';
  String get clearCacheConfirmBtn => isEn ? 'Clear cache' : '清除缓存';
  String get clearCacheToast =>
      isEn ? 'Cleared temporary asset cache' : '已清除临时资源缓存';

  String get clearDraftsDialogTitle =>
      isEn ? 'Delete unsent local drafts?' : '删除本机未发送草稿？';
  String get clearDraftsDialogBody => isEn
      ? 'Permanently removes unsent draft text and pending attachment handles on this device. Server threads are unaffected.'
      : '将永久删除当前配对下保存在手机上的所有未发送草稿文本与待传附件引用。已发送到服务器的会话不受影响。';
  String get clearDraftsConfirmBtn => isEn ? 'Delete drafts' : '确认删除草稿';
  String get clearDraftsToast =>
      isEn ? 'Cleared local drafts' : '已清除本地草稿';

  // ---------------------------------------------------------------------------
  // Chat Timeline & Composer
  // ---------------------------------------------------------------------------
  String get youRole => isEn ? 'You' : '你';
  String get assistantRole => isEn ? 'Assistant' : '助手';
  String get copyRawTooltip => isEn ? 'Copy raw text' : '复制原文';
  String get copiedRawToast => isEn ? 'Copied raw text' : '已复制原始文本';
  String get replyPlaceholder => isEn ? 'Reply…' : '继续对话…';
  String get readOnlyPlaceholder =>
      isEn ? 'Read-only access' : '当前为只读模式（无法发送消息）';
  String get jumpToBottom => isEn ? 'Jump to bottom' : '回到底部';
  String get newActivity => isEn ? 'New activity' : '有新内容';
}
