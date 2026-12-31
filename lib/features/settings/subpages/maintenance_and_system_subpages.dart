import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/branding.dart';
import '../../../app/i18n.dart';
import '../../../app/theme.dart';
import '../../../connection/connection.dart';
import '../../../protocol/snapshots.dart';
import '../../update/update_dialog.dart';
import '../../update/update_service.dart';
import '../settings_shared_widgets.dart';

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class MaintenanceSubpage extends StatelessWidget {
  const MaintenanceSubpage({super.key, required this.connection});

  final Connection connection;

  Future<void> _confirmCleanup(
    BuildContext context, {
    required bool clearDrafts,
  }) async {
    final strings = IceStrings.of(context);
    final pairingId = connection.current?.id;
    var description = strings.clearCacheDialogBody;
    if (clearDrafts) {
      description = strings.clearDraftsDialogBody;
      // Without a connection ID, the local store deletes drafts for all pairings.
      if (pairingId == null) {
        description = strings.isEn
            ? 'This permanently deletes unsent drafts for all pairings on this device. Server threads are unaffected.'
            : '将永久删除本机所有配对下的未发送草稿。已发送到服务器的会话不受影响。';
      }
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(
          clearDrafts
              ? strings.clearDraftsDialogTitle
              : strings.clearCacheDialogTitle,
        ),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings.cancelBtn),
          ),
          TextButton(
            style: clearDrafts
                ? TextButton.styleFrom(
                    foregroundColor: Theme.of(dialogContext).colorScheme.error,
                  )
                : null,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              clearDrafts
                  ? strings.clearDraftsConfirmBtn
                  : strings.clearCacheConfirmBtn,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    if (clearDrafts && connection.current?.id != pairingId) {
      _showMessage(
        context,
        strings.isEn
            ? 'Pairing changed. No drafts were deleted.'
            : '当前配对已变更，未删除草稿。',
      );
      return;
    }
    try {
      if (clearDrafts) {
        await connection.clearAllDraftsForCurrentConnection();
      } else {
        await connection.clearTemporaryCaches();
      }
    } catch (_) {
      if (context.mounted) {
        _showMessage(
          context,
          strings.isEn ? 'Cleanup failed. Try again.' : '清理失败，请重试。',
        );
      }
      return;
    }
    if (!context.mounted) return;
    _showMessage(
      context,
      clearDrafts ? strings.clearDraftsToast : strings.clearCacheToast,
    );
  }

  Future<void> _showDiagnostics(BuildContext context) async {
    final strings = IceStrings.of(context);
    final report = connection.diagnostics.exportReport(
      phase: connection.phase.name,
      activeSubscriptions: connection.subscriptions,
      reconnectAttempts: connection.attempts,
      imageCacheBytes: connection.assetCache.currentBytes,
    );
    final copy = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.diagDialogTitle),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.diagDialogHint),
              const SizedBox(height: 12),
              SelectableText(
                report,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              connection.diagnostics.clear();
              Navigator.pop(dialogContext);
            },
            child: Text(strings.diagClearBtn),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings.closeBtn),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings.diagCopyBtn),
          ),
        ],
      ),
    );
    if (copy != true) return;
    var message = strings.diagCopiedToast;
    try {
      await Clipboard.setData(ClipboardData(text: report));
    } catch (_) {
      message = strings.isEn ? 'Could not copy the report.' : '复制报告失败。';
    }
    if (context.mounted) _showMessage(context, message);
  }

  Future<void> _resync(BuildContext context) async {
    if (connection.current == null || connection.busy) return;
    final strings = IceStrings.of(context);
    var message = strings.isEn
        ? 'Could not resync the host directory.'
        : '主机目录同步失败。';
    try {
      await connection.retry();
      if (connection.ready || connection.phase == Phase.syncing) {
        message = strings.isEn
            ? 'Host directory sync requested.'
            : '已请求重新同步主机目录。';
      }
    } catch (_) {
      // retry can also report a failed connection through its phase.
    }
    if (context.mounted) _showMessage(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final isEn = IceStrings.of(context).isEn;
    return ListenableBuilder(
      listenable: Listenable.merge([
        connection,
        connection.diagnostics,
        connection.workspace.directory,
      ]),
      builder: (context, _) {
        final cacheKiB = connection.assetCache.currentBytes / 1024;
        final draftCount = connection.drafts.length;
        final eventCount = connection.diagnostics.records.length;
        final sequence = connection.workspace.directory.value?.sequence;
        return SettingsSubpageScaffold(
          children: [
            SettingsGroupLabel(isEn ? 'Local cleanup' : '本机清理'),
            SettingsGroupCard(
              children: [
                SettingsActionTile(
                  key: const ValueKey('settings-clear-cache-row'),
                  icon: Icons.cleaning_services_outlined,
                  title: isEn ? 'Clear temporary image cache' : '清除临时图片缓存',
                  trailingText: '${cacheKiB.toStringAsFixed(1)} KiB',
                  onTap: () => _confirmCleanup(context, clearDrafts: false),
                ),
                SettingsActionTile(
                  key: const ValueKey('settings-clear-drafts-row'),
                  icon: Icons.delete_outline_rounded,
                  title: isEn ? 'Delete unsent local drafts' : '删除本机未发送草稿',
                  subtitle: isEn
                      ? '$draftCount encrypted ${draftCount == 1 ? 'draft' : 'drafts'} saved'
                      : '已加密保存 $draftCount 份草稿',
                  destructive: true,
                  onTap: () => _confirmCleanup(context, clearDrafts: true),
                ),
              ],
            ),
            const SizedBox(height: 22),
            SettingsGroupLabel(isEn ? 'Diagnostics' : '诊断'),
            SettingsGroupCard(
              children: [
                SettingsActionTile(
                  key: const ValueKey('settings-diagnostics-row'),
                  icon: Icons.description_outlined,
                  title: isEn ? 'Sanitized diagnostics log' : '脱敏诊断日志',
                  subtitle: isEn
                      ? '$eventCount ${eventCount == 1 ? 'event' : 'events'} recorded'
                      : '已记录 $eventCount 条事件',
                  showChevron: true,
                  onTap: () => _showDiagnostics(context),
                ),
              ],
            ),
            const SizedBox(height: 22),
            SettingsGroupLabel(isEn ? 'Host synchronization' : '主机同步'),
            SettingsGroupCard(
              children: [
                SettingsActionTile(
                  key: const ValueKey('settings-resync-host-row'),
                  icon: Icons.sync_rounded,
                  title: isEn ? 'Resync host directory snapshot' : '重新同步主机目录快照',
                  subtitle: isEn
                      ? 'Current sequence · ${sequence ?? '—'}'
                      : '当前同步序号 · ${sequence ?? '—'}',
                  enabled: connection.current != null && !connection.busy,
                  onTap: () => _resync(context),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class LabsSubpage extends StatelessWidget {
  const LabsSubpage({super.key, required this.connection});

  final Connection connection;

  @override
  Widget build(BuildContext context) {
    final isEn = IceStrings.of(context).isEn;
    final preferences = connection.preferences;
    return ListenableBuilder(
      listenable: preferences,
      builder: (context, _) => SettingsSubpageScaffold(
        children: [
          SettingsGroupLabel(isEn ? 'Mobile experiments' : '移动端实验功能'),
          SettingsGroupCard(
            children: [
              SettingsSwitchTile(
                icon: Icons.pending_outlined,
                title: isEn
                    ? 'Collapsed Working summary pill'
                    : '折叠态「进行中」实时摘要胶囊',
                subtitle: isEn
                    ? 'Show a live summary when the Working section is collapsed.'
                    : '收起「进行中」分组时，仍可查看实时进度。',
                value: preferences.labCompactWorkingPill,
                onChanged: preferences.setLabCompactWorkingPill,
              ),
              SettingsSwitchTile(
                icon: Icons.vertical_split_outlined,
                title: isEn
                    ? 'Tablet split-pane drag resize handle'
                    : '平板与宽屏双栏拖拽调宽手柄',
                subtitle: isEn
                    ? 'Drag the divider to resize the thread list on wide screens.'
                    : '在双栏布局中拖动分隔线，调整会话列表宽度。',
                value: preferences.labResizableSplitPane,
                onChanged: preferences.setLabResizableSplitPane,
              ),
            ],
          ),
          const SizedBox(height: 14),
          SettingsInfoBanner(
            icon: Icons.science_outlined,
            text: isEn
                ? 'These experiments take effect immediately on this device. Your paired host stays unchanged.'
                : '实验功能仅在本机即时生效，不会更改已配对主机的设置。',
          ),
        ],
      ),
    );
  }
}

class AboutSubpage extends StatelessWidget {
  const AboutSubpage({super.key, required this.connection});

  final Connection connection;

  @override
  Widget build(BuildContext context) {
    final isEn = IceStrings.of(context).isEn;
    final updates = UpdateService.shared;
    return ListenableBuilder(
      listenable: Listenable.merge([connection.workspace.config, updates]),
      builder: (context, _) {
        final envInfo = connection.workspace.config.value?.environmentInfo;
        final version =
            updates.installed?.toString() ?? appBuild.split('+').first;
        return SettingsSubpageScaffold(
          children: [
            SettingsGroupCard(
              children: [
                SettingsActionTile(
                  leading: Image.asset('assets/ice.png', width: 48, height: 48),
                  title: appDisplayName,
                  subtitle: isEn
                      ? 'Follow progress and continue coding sessions from your phone.'
                      : '在手机上查看任务进度，继续电脑上的编程会话。',
                ),
              ],
            ),
            const SizedBox(height: 22),
            SettingsGroupLabel(isEn ? 'Client & protocol' : '客户端与协议'),
            SettingsGroupCard(
              children: [
                SettingsActionTile(
                  icon: Icons.phone_iphone_rounded,
                  title: isEn ? 'Client version' : '客户端版本',
                  trailing: SettingsStatusPill(label: version, accent: true),
                ),
                if (UpdateService.supported)
                  SettingsActionTile(
                    icon: Icons.system_update_rounded,
                    title: isEn ? 'Check for updates' : '检查更新',
                    trailingText: updates.available
                        ? 'v${updates.latest!.version}'
                        : null,
                    showChevron: true,
                    onTap: () =>
                        showUpdateDialog(context, connection.preferences),
                  ),
                SettingsActionTile(
                  icon: Icons.schema_outlined,
                  title: isEn ? 'Protocol schema' : '协议版本',
                  subtitle:
                      'Shell Schema v1 · Orchestration v${envInfo?.protocolVersion ?? 2}',
                ),
                SettingsActionTile(
                  icon: Icons.computer_outlined,
                  title: isEn ? 'Paired host system' : '配对主机系统',
                  subtitle: envInfo != null
                      ? '${envInfo.label} · ${envInfo.os} (${envInfo.arch}) · Server ${envInfo.serverVersion}'
                      : (isEn ? 'Host information unavailable' : '暂无主机信息'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SettingsGroupCard(
              children: [
                SettingsActionTile(
                  key: const ValueKey('settings-open-licenses-row'),
                  icon: Icons.article_outlined,
                  title: isEn ? 'Open-source licenses' : '开源许可证',
                  showChevron: true,
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: appDisplayName,
                    applicationVersion: version,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SettingsInfoBanner(
              icon: Icons.lock_outline_rounded,
              text: isEn
                  ? 'This app connects directly to your self-hosted Ice Code server. Only pair with hosts you trust and keep pairing links private.'
                  : '本应用直连你自行部署的 Ice Code 服务。请仅配对可信主机，并妥善保管配对链接。',
            ),
          ],
        );
      },
    );
  }
}

class ArchiveSubpage extends StatefulWidget {
  const ArchiveSubpage({
    super.key,
    required this.connection,
    this.selectedProjectFilterId,
  });

  final Connection connection;
  final String? selectedProjectFilterId;

  @override
  State<ArchiveSubpage> createState() => _ArchiveSubpageState();
}

class _ArchiveSubpageState extends State<ArchiveSubpage> {
  final _search = TextEditingController();
  final _restoring = <String>{};
  late Listenable _changes;
  late int _generation;
  late bool _ready;
  Set<String>? _archivedIds;
  late List<ArchivedThreadSummary> _items;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(ArchiveSubpage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connection != widget.connection) {
      _changes.removeListener(_onChange);
      _restoring.clear();
      _listen();
    }
  }

  @override
  void dispose() {
    _changes.removeListener(_onChange);
    _search.dispose();
    super.dispose();
  }

  void _listen() {
    final connection = widget.connection;
    _changes = Listenable.merge([connection, connection.workspace.directory]);
    _changes.addListener(_onChange);
    _loadDirectory();
  }

  void _onChange() {
    final connection = widget.connection;
    final directory = connection.workspace.directory.value;
    if (_generation != connection.generation) _restoring.clear();
    // Ordinary updates to active threads don't need another archive request.
    if (_generation != connection.generation ||
        _ready != connection.ready ||
        !setEquals(_archivedIds, directory?.archivedIds)) {
      _loadDirectory();
    }
    setState(() {});
  }

  void _loadDirectory() {
    final connection = widget.connection;
    final directory = connection.workspace.directory.value;
    _generation = connection.generation;
    _ready = connection.ready;
    _archivedIds = directory?.archivedIds;
    // Render the shell immediately, even when the full snapshot is still pending.
    _items = directory?.archivedThreads.values.toList() ?? const [];
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final request = ++_request;
    final connection = widget.connection;
    final generation = connection.generation;
    try {
      final items = await connection.fetchArchivedThreads();
      if (!mounted ||
          request != _request ||
          generation != connection.generation) {
        return;
      }
      setState(() => _items = items);
    } catch (_) {
      if (!mounted || request != _request) return;
      final isEn = IceStrings.of(context).isEn;
      _showMessage(
        context,
        isEn ? 'Could not refresh the archive.' : '归档刷新失败。',
      );
    }
  }

  Future<void> _restore(ArchivedThreadSummary item) async {
    final connection = widget.connection;
    if (!connection.canOperate || _restoring.contains(item.id)) return;
    final generation = connection.generation;
    final isEn = IceStrings.of(context).isEn;
    setState(() => _restoring.add(item.id));
    bool restored;
    try {
      await connection.unarchiveThread(item.id);
      restored = true;
    } catch (_) {
      restored = false;
    }
    if (!mounted ||
        connection != widget.connection ||
        generation != connection.generation) {
      return;
    }
    setState(() {
      _restoring.remove(item.id);
      if (restored) {
        _items = _items.where((thread) => thread.id != item.id).toList();
      }
    });
    if (restored) {
      _showMessage(context, isEn ? 'Thread restored.' : '已恢复会话。');
      unawaited(_refresh());
    } else {
      _showMessage(context, isEn ? 'Could not restore the thread.' : '恢复会话失败。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEn = IceStrings.of(context).isEn;
    final shell = IceShellColors.of(context);
    final connection = widget.connection;
    final projects = connection.workspace.directory.value?.projects;
    final projectId = widget.selectedProjectFilterId;
    final query = _search.text.trim().toLowerCase();
    final rows = <Widget>[];
    var hasThreads = false;
    for (final item in _items) {
      if (projectId != null && item.projectId != projectId) continue;
      hasThreads = true;
      var project = projects?[item.projectId]?.title.trim() ?? '';
      if (project.isEmpty) project = item.projectId;
      if (project.isEmpty) project = isEn ? 'Unknown project' : '未知项目';
      final title = item.title.trim().isNotEmpty
          ? item.title.trim()
          : '${isEn ? 'Untitled' : '未命名会话'} · ${preview(item.id, 8)}';
      if (query.isNotEmpty &&
          !'$title $project ${item.id}'.toLowerCase().contains(query)) {
        continue;
      }
      final canRestore = connection.canOperate && !_restoring.contains(item.id);
      rows.add(
        Padding(
          key: ValueKey(item.id),
          padding: const EdgeInsets.only(bottom: 10),
          child: SettingsGroupCard(
            children: [
              _ArchivedThreadRow(
                item: item,
                title: title,
                project: project,
                onRestore: canRestore ? () => _restore(item) : null,
              ),
            ],
          ),
        ),
      );
    }
    return SettingsSubpageScaffold(
      children: [
        SettingsGroupLabel(
          isEn ? 'Archived threads' : '已归档会话',
          trailing: IconButton(
            tooltip: isEn ? 'Refresh archive' : '刷新归档',
            icon: const Icon(Icons.refresh_rounded, size: 21),
            onPressed: _refresh,
          ),
        ),
        if (hasThreads) ...[
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: isEn ? 'Search threads or projects' : '搜索会话或项目',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: IceStrings.of(context).clearSearchTooltip,
                      onPressed: () => setState(_search.clear),
                      icon: const Icon(Icons.close_rounded),
                    ),
              filled: true,
              fillColor: shell.groupedCard,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (rows.isEmpty)
          SettingsGroupCard(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 32,
                ),
                child: Column(
                  children: [
                    Icon(
                      hasThreads
                          ? Icons.search_off_rounded
                          : Icons.inventory_2_outlined,
                      size: 30,
                      color: shell.muted,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      hasThreads
                          ? IceStrings.of(context).noMatchingThreads
                          : (isEn ? 'No archived threads' : '暂无已归档会话'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: shell.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ...rows,
      ],
    );
  }
}

class _ArchivedThreadRow extends StatelessWidget {
  const _ArchivedThreadRow({
    required this.item,
    required this.title,
    required this.project,
    required this.onRestore,
  });

  final ArchivedThreadSummary item;
  final String title;
  final String project;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final isEn = IceStrings.of(context).isEn;
    final shell = IceShellColors.of(context);
    final date = (item.archivedAt ?? item.updatedAt)?.toLocal();
    final dateLabel = date == null
        ? null
        : MaterialLocalizations.of(context).formatCompactDate(date);
    final detailStyle = TextStyle(fontSize: 12.8, color: shell.muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
      child: Row(
        children: [
          ProjectMonogramBadge(projectTitle: project, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    color: shell.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  project,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: detailStyle,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    ProviderBrandGlyph(
                      provider: item.providerInstanceId,
                      size: 14,
                    ),
                    if (dateLabel != null) ...[
                      const SizedBox(width: 6),
                      Flexible(child: Text(dateLabel, style: detailStyle)),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed: onRestore,
            child: Text(isEn ? 'Restore' : '恢复'),
          ),
        ],
      ),
    );
  }
}
