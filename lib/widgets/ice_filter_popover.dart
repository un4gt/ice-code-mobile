import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/theme.dart';

/// Displays a T3-styled filter / selection panel:
/// - On wide viewports (`width >= 600`): renders a crisp `20px`-rounded,
///   bordered floating popover anchored right below [anchorContext] with soft
///   shadow and scale+fade transition (eliminating raw Material `PopupMenu`).
/// - On compact phones (`width < 600`): renders a `28px` top-rounded modal
///   bottom sheet using the exact same grouped card body.
Future<T?> showIcePopoverOrSheet<T>({
  required BuildContext context,
  BuildContext? anchorContext,
  double popoverWidth = 316,
  required WidgetBuilder builder,
}) {
  final mq = MediaQuery.of(context);
  final size = mq.size;
  final shell = IceShellColors.of(context);
  final targetBox = (anchorContext ?? context).findRenderObject();

  if (size.width >= 600 && targetBox is RenderBox && targetBox.hasSize) {
    final overlay =
        Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    final anchorTopLeft = targetBox.localToGlobal(
      Offset.zero,
      ancestor: overlay,
    );
    final anchorSize = targetBox.size;
    final hostSize = overlay?.size ?? size;

    final maxW = math.min(popoverWidth, hostSize.width - 24);
    // Align right edge of popover with right edge of trigger button when near right side
    var left = anchorTopLeft.dx + anchorSize.width - maxW;
    left = left
        .clamp(12.0, math.max(12.0, hostSize.width - maxW - 12.0))
        .toDouble();
    final double top = (anchorTopLeft.dy + anchorSize.height + 6.0)
        .clamp(12.0, math.max(12.0, hostSize.height - 160.0))
        .toDouble();
    final maxHeight = math.max(180.0, hostSize.height - top - 16.0);

    return showGeneralDialog<T>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withValues(alpha: 0.06),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (dialogCtx, _, _) {
        final dialogShell = IceShellColors.of(dialogCtx);
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: maxW,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Material(
                    color: dialogShell.sheet,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                      side: BorderSide(color: dialogShell.subtleBorder),
                    ),
                    elevation: 0,
                    clipBehavior: Clip.antiAlias,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: builder(dialogCtx),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            alignment: Alignment.topRight,
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: shell.sheet,
    builder: (sheetCtx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 20),
        child: builder(sheetCtx),
      ),
    ),
  );
}

/// Header bar inside an Ice filter popover or bottom sheet (`Title` + optional `Reset`).
class IcePopoverHeader extends StatelessWidget {
  const IcePopoverHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 2, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: shell.ink,
                letterSpacing: -0.2,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            Material(
              color: shell.groupedCard,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  child: Text(
                    actionLabel!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: shell.primaryAccent,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Section caption above an [IceGroupedOptionList].
class IcePopoverSectionLabel extends StatelessWidget {
  const IcePopoverSectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: shell.muted,
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}

/// Inset T3 grouped card container (`shell.groupedCard`, `16px` radius, hairline dividers).
class IceGroupedOptionList extends StatelessWidget {
  const IceGroupedOptionList({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: shell.groupedCard,
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 40,
                color: shell.subtleBorder.withValues(alpha: 0.7),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Selectable option row inside [IceGroupedOptionList] with leading icon/glyph,
/// optional online dot / subtitle, and royal-blue circular check badge.
class IceFilterOptionTile extends StatelessWidget {
  const IceFilterOptionTile({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.leading,
    this.subtitle,
    this.trailingBadge,
    this.destructive = false,
    this.showSelectionIndicator = true,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailingBadge;
  final bool selected;
  final bool destructive;
  final bool showSelectionIndicator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final colors = Theme.of(context).colorScheme;
    final fg = destructive ? colors.error : shell.ink;

    return Material(
      color: selected
          ? shell.primaryAccent.withValues(alpha: 0.08)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10.5),
          child: Row(
            children: [
              if (leading != null) ...[
                SizedBox(
                  width: 22,
                  height: 22,
                  child: Center(child: leading),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 1.5),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: shell.muted),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingBadge != null) ...[
                const SizedBox(width: 8),
                trailingBadge!,
              ],
              if (showSelectionIndicator) ...[
                const SizedBox(width: 8),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 19,
                  height: 19,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? shell.primaryAccent : Colors.transparent,
                    border: selected
                        ? null
                        : Border.all(
                            color: shell.subtleBorder,
                            width: 1.4,
                          ),
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: Colors.white,
                        )
                      : null,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
