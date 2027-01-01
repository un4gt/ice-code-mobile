import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../data/preferences.dart';
import '../../widgets/markdown_body.dart';
import 'update_service.dart';

class UpdateOnLaunch extends StatefulWidget {
  const UpdateOnLaunch({
    super.key,
    required this.preferences,
    required this.child,
  });

  final AppPreferences preferences;
  final Widget child;

  @override
  State<UpdateOnLaunch> createState() => _UpdateOnLaunchState();
}

class _UpdateOnLaunchState extends State<UpdateOnLaunch> {
  @override
  void initState() {
    super.initState();
    if (UpdateService.supported) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  Future<void> _check() async {
    if (!mounted) return;
    final prefs = widget.preferences;
    final available = await UpdateService.shared.check(
      automatic: true,
      enabled: prefs.checkUpdatesOnLaunch,
    );
    if (!mounted ||
        !available ||
        !prefs.checkUpdatesOnLaunch ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    await showUpdateDialog(context, prefs, automatic: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<void> showUpdateDialog(
  BuildContext context,
  AppPreferences preferences, {
  bool automatic = false,
  UpdateService? service,
}) async {
  final updates = service ?? UpdateService.shared;
  if (!automatic) unawaited(updates.check());
  await showDialog<void>(
    context: context,
    builder: (context) => ListenableBuilder(
      listenable: Listenable.merge([updates, preferences]),
      builder: (context, _) => _UpdateDialog(updates, preferences),
    ),
  );
  updates.cancelDownload();
}

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog(this.updates, this.preferences);

  final UpdateService updates;
  final AppPreferences preferences;

  String _status(bool en) {
    final release = updates.latest;
    switch (updates.phase) {
      case UpdatePhase.checking:
        return en ? 'Checking for updates…' : '正在检查更新…';
      case UpdatePhase.downloading:
        final percent = updates.received * 100 ~/ release!.size;
        return en ? 'Downloading $percent%' : '正在下载 $percent%';
      case UpdatePhase.verifying:
        return en ? 'Verifying APK…' : '正在校验安装包…';
      case UpdatePhase.installing:
        return en ? 'Opening Android…' : '正在打开系统界面…';
      case UpdatePhase.idle:
        break;
    }
    return switch (updates.failure) {
      UpdateFailure.network =>
        en ? 'Could not reach GitHub.' : '无法连接 GitHub，请重试',
      UpdateFailure.rateLimit =>
        en ? 'GitHub rate limit reached. Try later.' : 'GitHub 请求受限，请稍后重试',
      UpdateFailure.invalidRelease => en ? 'Invalid release data.' : '发布信息无效',
      UpdateFailure.checksum =>
        en ? 'Verification failed. Download again.' : '安装包校验失败，请重新下载',
      UpdateFailure.storage =>
        en ? 'Could not save the APK.' : '无法保存安装包，请检查存储空间',
      UpdateFailure.missingFile =>
        en ? 'APK removed. Download again.' : '安装包已清除，请重新下载',
      UpdateFailure.permission =>
        en ? 'Allow installs from this app in Settings.' : '请在系统设置中允许本应用安装未知应用',
      UpdateFailure.signature =>
        en ? 'Signing certificates differ. Cannot upgrade.' : '签名不同，无法覆盖安装',
      UpdateFailure.oldBuild =>
        en ? 'The build number must be higher.' : '安装包构建号未递增，无法升级',
      UpdateFailure.invalidApk => en ? 'Incompatible APK.' : '安装包与当前应用不匹配',
      UpdateFailure.system =>
        en ? 'Android could not complete this action.' : '系统无法完成此操作',
      null when release == null && updates.includeNightly =>
        en ? 'No releases yet' : '暂无可用版本',
      null when release == null => en ? 'No stable release yet' : '暂未发布正式版',
      null when !updates.available => en ? 'Up to date' : '已是最新版本',
      null when !release!.hasApk =>
        en ? 'No APK for this device' : '暂无匹配此设备的安装包',
      null when updates.downloaded => en ? 'Ready to install' : '已下载，等待安装',
      null =>
        '${updates.abi} · ${(release!.size / (1024 * 1024)).toStringAsFixed(1)} MB',
    };
  }

  @override
  Widget build(BuildContext context) {
    final en = IceStrings.of(context).isEn;
    final release = updates.latest;
    final available = updates.available;
    final downloading = updates.phase == UpdatePhase.downloading;
    final canInstall =
        available &&
        release!.hasApk &&
        !const {
          UpdateFailure.signature,
          UpdateFailure.invalidApk,
          UpdateFailure.oldBuild,
        }.contains(updates.failure);
    final checked = updates.lastChecked;
    final local = MaterialLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Row(
        children: [
          Expanded(
            child: Text(
              available
                  ? (en ? 'Update available' : '发现新版本')
                  : (en ? 'App update' : '应用更新'),
            ),
          ),
          IconButton(
            tooltip: en ? 'Check for updates' : '检查更新',
            onPressed: updates.busy ? null : () => updates.check(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (updates.installed != null)
              Text(
                available
                    ? 'v${updates.installed}  →  v${release!.version}'
                    : 'v${updates.installed}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            const SizedBox(height: 8),
            Text(
              _status(en),
              style: updates.failure == null
                  ? null
                  : TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            if (updates.busy) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: downloading ? updates.received / release!.size : null,
              ),
            ],
            if (available && release!.notes.isNotEmpty) ...[
              const SizedBox(height: 16),
              IceMarkdownBody(
                cacheKey: 'android-release-${release.version}',
                markdown: release.notes,
              ),
            ],
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(en ? 'Check on launch' : '启动时检查更新'),
              value: preferences.checkUpdatesOnLaunch,
              onChanged: preferences.setCheckUpdatesOnLaunch,
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(en ? 'Include Nightly builds' : '接收 Nightly 更新'),
              value: updates.includeNightly,
              onChanged: updates.busy
                  ? null
                  : (value) => updates.check(includeNightly: value),
            ),
            if (checked != null && !available && !updates.busy)
              Text(
                '${en ? 'Last checked' : '上次检查'}  ${local.formatShortDate(checked)} '
                '${local.formatTimeOfDay(TimeOfDay.fromDateTime(checked))}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            downloading
                ? (en ? 'Cancel' : '取消下载')
                : available
                ? (en ? 'Later' : '稍后')
                : (en ? 'Close' : '关闭'),
          ),
        ),
        if (!updates.busy) ...[
          TextButton(
            onPressed: updates.openReleases,
            child: Text(en ? 'Releases' : '发布页'),
          ),
          if (updates.failure == UpdateFailure.permission)
            FilledButton(
              onPressed: updates.openSettings,
              child: Text(en ? 'Settings' : '前往设置'),
            )
          else if (canInstall)
            FilledButton(
              onPressed: () => updates.prepareApk(install: updates.downloaded),
              child: Text(
                updates.downloaded
                    ? (en ? 'Install' : '继续安装')
                    : (en ? 'Download' : '下载更新'),
              ),
            ),
        ],
      ],
    );
  }
}
