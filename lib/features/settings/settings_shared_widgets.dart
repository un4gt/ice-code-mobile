import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';

/// Reusable T3-styled UI building blocks shared across all 18 Settings
/// second-level sub-pages.
class SettingsSubpageScaffold extends StatelessWidget {
  const SettingsSubpageScaffold({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 72),
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(padding: padding, children: children),
      ),
    );
  }
}

class SettingsGroupLabel extends StatelessWidget {
  const SettingsGroupLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: shell.muted,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({
    super.key,
    required this.children,
    this.showDividers = true,
  });

  final List<Widget> children;
  final bool showDividers;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: shell.groupedCard,
        borderRadius: BorderRadius.circular(24),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (showDividers && i > 0)
              Divider(
                height: 1,
                indent: 52,
                color: shell.subtleBorder.withValues(alpha: 0.55),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

class SettingsActionTile extends StatelessWidget {
  const SettingsActionTile({
    super.key,
    this.leading,
    this.icon,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.trailing,
    this.destructive = false,
    this.showChevron = false,
    this.enabled = true,
    this.onTap,
  });

  final Widget? leading;
  final IconData? icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final Widget? trailing;
  final bool destructive;
  final bool showChevron;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final errColor = Theme.of(context).colorScheme.error;
    final fg = !enabled
        ? shell.ink.withValues(alpha: 0.4)
        : (destructive ? errColor : shell.ink);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: 14),
              ] else if (icon != null) ...[
                Icon(icon, size: 21, color: fg),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2.5),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12.8,
                          height: 1.35,
                          color: shell.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
              if (trailingText != null && trailingText!.isNotEmpty) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: Text(
                    trailingText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 13.8, color: shell.muted),
                  ),
                ),
              ],
              if (showChevron) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: shell.muted.withValues(alpha: 0.65),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    this.enabled = true,
    required this.onChanged,
  });

  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final fg = enabled ? shell.ink : shell.ink.withValues(alpha: 0.4);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? () => onChanged(!value) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 21, color: fg),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2.5),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12.8,
                          height: 1.35,
                          color: shell.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Switch.adaptive(
                value: value,
                onChanged: enabled ? onChanged : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SettingsStatusPill extends StatelessWidget {
  const SettingsStatusPill({
    super.key,
    required this.label,
    this.positive = true,
    this.accent = false,
  });

  final String label;
  final bool positive;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final fg = accent
        ? shell.primaryAccent
        : (positive ? const Color(0xFF16A34A) : shell.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!accent) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsInfoBanner extends StatelessWidget {
  const SettingsInfoBanner({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
  });

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: shell.groupedCard,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: shell.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.8,
                height: 1.4,
                color: shell.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsHostOfflineNotice extends StatelessWidget {
  const SettingsHostOfflineNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final isEn = IceStrings.of(context).isEn;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SettingsInfoBanner(
        icon: Icons.cloud_off_outlined,
        text: isEn
            ? 'No online host environment is connected. Connect or switch to an online environment in Settings → Environments to inspect live host configurations.'
            : '当前未连接在线主机环境。可在「设置 → 运行环境」中连接或切换到在线环境以同步实时主机配置。',
      ),
    );
  }
}
