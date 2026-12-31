import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// T3 Mobile v0.14-inspired shell surface tokens (`generated-uniwind-default-theme-variables.json`).
@immutable
class IceShellColors extends ThemeExtension<IceShellColors> {
  const IceShellColors({
    required this.frame,
    required this.sheet,
    required this.groupedCard,
    required this.navBar,
    required this.navIndicator,
    required this.navSelected,
    required this.navUnselected,
    required this.primaryAccent,
    required this.ink,
    required this.muted,
    required this.subtleBorder,
    required this.rowHover,
    required this.rowSelected,
  });

  /// Outer frame, top header, and navigation rail background (`--color-header`).
  final Color frame;

  /// Rounded-[28px] main page sheet (`--color-sheet-solid` / `--color-card`).
  final Color sheet;

  /// Inner grouped section surface (`--color-grouped-card`).
  final Color groupedCard;

  /// Bottom navigation bar container surface.
  final Color navBar;

  /// Pill indicator behind the active tab icon.
  final Color navIndicator;

  final Color navSelected;
  final Color navUnselected;

  /// Royal blue primary action (`#1B4ED8` light / `#346BF1` dark).
  final Color primaryAccent;

  final Color ink;
  final Color muted;
  final Color subtleBorder;
  final Color rowHover;
  final Color rowSelected;

  static const light = IceShellColors(
    frame: Color(0xFFF3F4F6),
    sheet: Color(0xFFFFFFFF),
    groupedCard: Color(0xFFF4F4F6),
    navBar: Color(0xFFECEEF2),
    navIndicator: Color(0xFFD5D9E2),
    navSelected: Color(0xFF18181B),
    navUnselected: Color(0xFF52525B),
    primaryAccent: Color(0xFF1B4ED8),
    ink: Color(0xFF27272A),
    muted: Color(0xFF6F6F79),
    subtleBorder: Color(0xFFE4E4E7),
    rowHover: Color(0xFFF4F4F5),
    rowSelected: Color(0xFFEEF2FF),
  );

  static const dark = IceShellColors(
    frame: Color(0xFF121316),
    sheet: Color(0xFF0A0A0C),
    groupedCard: Color(0xFF18191D),
    navBar: Color(0xFF16171B),
    navIndicator: Color(0xFF2A2D36),
    navSelected: Color(0xFFF4F4F6),
    navUnselected: Color(0xFF8E9099),
    primaryAccent: Color(0xFF346BF1),
    ink: Color(0xFFF5F5F5),
    muted: Color(0xFF8A8A93),
    subtleBorder: Color(0xFF222328),
    rowHover: Color(0xFF15161A),
    rowSelected: Color(0xFF1A2238),
  );

  static IceShellColors of(BuildContext context) =>
      Theme.of(context).extension<IceShellColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  IceShellColors copyWith({
    Color? frame,
    Color? sheet,
    Color? groupedCard,
    Color? navBar,
    Color? navIndicator,
    Color? navSelected,
    Color? navUnselected,
    Color? primaryAccent,
    Color? ink,
    Color? muted,
    Color? subtleBorder,
    Color? rowHover,
    Color? rowSelected,
  }) => IceShellColors(
    frame: frame ?? this.frame,
    sheet: sheet ?? this.sheet,
    groupedCard: groupedCard ?? this.groupedCard,
    navBar: navBar ?? this.navBar,
    navIndicator: navIndicator ?? this.navIndicator,
    navSelected: navSelected ?? this.navSelected,
    navUnselected: navUnselected ?? this.navUnselected,
    primaryAccent: primaryAccent ?? this.primaryAccent,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    subtleBorder: subtleBorder ?? this.subtleBorder,
    rowHover: rowHover ?? this.rowHover,
    rowSelected: rowSelected ?? this.rowSelected,
  );

  @override
  IceShellColors lerp(ThemeExtension<IceShellColors>? other, double t) {
    if (other is! IceShellColors) return this;
    return IceShellColors(
      frame: Color.lerp(frame, other.frame, t)!,
      sheet: Color.lerp(sheet, other.sheet, t)!,
      groupedCard: Color.lerp(groupedCard, other.groupedCard, t)!,
      navBar: Color.lerp(navBar, other.navBar, t)!,
      navIndicator: Color.lerp(navIndicator, other.navIndicator, t)!,
      navSelected: Color.lerp(navSelected, other.navSelected, t)!,
      navUnselected: Color.lerp(navUnselected, other.navUnselected, t)!,
      primaryAccent: Color.lerp(primaryAccent, other.primaryAccent, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      subtleBorder: Color.lerp(subtleBorder, other.subtleBorder, t)!,
      rowHover: Color.lerp(rowHover, other.rowHover, t)!,
      rowSelected: Color.lerp(rowSelected, other.rowSelected, t)!,
    );
  }
}

const List<String> kCjkFontFallback = [
  'PingFang SC',
  'Microsoft YaHei UI',
  'Microsoft YaHei',
  'Heiti SC',
  'Noto Sans CJK SC',
  'Noto Sans SC',
  'sans-serif',
];

ThemeData iceTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final shell = dark ? IceShellColors.dark : IceShellColors.light;
  final palette = ColorScheme.fromSeed(
    brightness: brightness,
    seedColor: shell.primaryAccent,
    surface: shell.sheet,
    onSurface: shell.ink,
    onSurfaceVariant: shell.muted,
    primary: shell.primaryAccent,
    onPrimary: Colors.white,
    primaryContainer: shell.rowSelected,
    onPrimaryContainer: shell.ink,
    surfaceContainer: shell.groupedCard,
    outlineVariant: shell.subtleBorder,
  );
  final baseText = ThemeData(brightness: brightness).textTheme.apply(
    bodyColor: shell.ink,
    displayColor: shell.ink,
    fontFamilyFallback: kCjkFontFallback,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: palette,
    textTheme: baseText,
    scaffoldBackgroundColor: shell.sheet,
    extensions: <ThemeExtension<dynamic>>[shell],
    appBarTheme: AppBarTheme(
      backgroundColor: shell.frame,
      foregroundColor: shell.ink,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: shell.ink,
        fontWeight: FontWeight.w600,
        fontSize: 18,
        fontFamilyFallback: kCjkFontFallback,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: shell.subtleBorder,
      thickness: 0.6,
      space: 1,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: shell.primaryAccent,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        textStyle: const TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
          fontFamilyFallback: kCjkFontFallback,
        ),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? const Color(0xFF141519) : Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: shell.sheet,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: shell.subtleBorder),
      ),
      textStyle: TextStyle(
        fontSize: 14,
        color: shell.ink,
        fontFamilyFallback: kCjkFontFallback,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: shell.sheet,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: shell.subtleBorder),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF27272A) : const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        fontFamilyFallback: kCjkFontFallback,
      ),
    ),
  );
}

/// Signature 28px top-rounded content card drawn under a workspace pane header.
class ScreenSheetCard extends StatelessWidget {
  const ScreenSheetCard({
    super.key,
    required this.child,
    this.insetHorizontal = false,
  });

  final Widget child;
  final bool insetHorizontal;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return Container(
      margin: insetHorizontal
          ? const EdgeInsets.symmetric(horizontal: 4)
          : EdgeInsets.zero,
      decoration: BoxDecoration(
        color: shell.sheet,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// Pastel 2-letter rounded-square project monogram badge (`AP`, `DE`, `EN`, `IC`…).
class ProjectMonogramBadge extends StatelessWidget {
  const ProjectMonogramBadge({
    super.key,
    required this.projectTitle,
    this.size = 28,
  });

  final String projectTitle;
  final double size;

  static String initialsOf(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'PR';
    final parts = trimmed
        .split(RegExp(r'[\s\-_./]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.length >= 2) {
      final a = String.fromCharCode(parts[0].runes.first).toUpperCase();
      final b = String.fromCharCode(parts[1].runes.first).toUpperCase();
      return '$a$b';
    }
    final runes = trimmed.runes.toList();
    if (runes.length == 1) {
      return String.fromCharCode(runes.first).toUpperCase();
    }
    // Single CJK word takes 1 character or first 2 ASCII characters
    if (runes.first > 0x7f) {
      return String.fromCharCode(runes.first);
    }
    return String.fromCharCodes(runes.take(2)).toUpperCase();
  }

  static (Color bg, Color fg) paletteFor(String seed, bool dark) {
    const lightPairs = <(Color, Color)>[
      (Color(0xFFFDECE2), Color(0xFFD47233)), // Soft Peach (AP)
      (Color(0xFFEEF6DF), Color(0xFF6B9B2B)), // Soft Lime (DE)
      (Color(0xFFE3F5EC), Color(0xFF289864)), // Soft Mint (EN)
      (Color(0xFFE3F0FB), Color(0xFF2D76C4)), // Soft Sky (AR)
      (Color(0xFFEFE9FB), Color(0xFF7650C6)), // Soft Lavender (NC)
      (Color(0xFFE1F4F7), Color(0xFF1F8799)), // Soft Cyan (CG)
      (Color(0xFFFCE8EE), Color(0xFFC44266)), // Soft Rose (IM/RT)
    ];
    const darkPairs = <(Color, Color)>[
      (Color(0xFF342218), Color(0xFFF5A36C)),
      (Color(0xFF242E18), Color(0xFFA7D468)),
      (Color(0xFF172D23), Color(0xFF5DD39B)),
      (Color(0xFF182736), Color(0xFF70B2F8)),
      (Color(0xFF261E38), Color(0xFFB394F8)),
      (Color(0xFF162C31), Color(0xFF63CEE0)),
      (Color(0xFF351B23), Color(0xFFF582A1)),
    ];
    var hash = 0;
    for (final code in seed.codeUnits) {
      hash = ((hash * 31) + code) & 0x7fffffff;
    }
    final list = dark ? darkPairs : lightPairs;
    return list[hash % list.length];
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (bg, fg) = paletteFor(projectTitle, dark);
    final label = initialsOf(projectTitle);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: label.runes.first > 0x7f ? size * 0.44 : size * 0.39,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: fg,
          height: 1.0,
          fontFamilyFallback: kCjkFontFallback,
        ),
      ),
    );
  }
}

/// Official desktop-identical provider brand glyph loaded directly from the
/// assets copied from `t3coder/assets/providers/*`, following `crates/ui/src/brand.rs`.
class ProviderBrandGlyph extends StatelessWidget {
  const ProviderBrandGlyph({
    super.key,
    required this.provider,
    this.size = 18,
  });

  final String provider;
  final double size;

  static _ProviderAssetKind _resolveKind(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.contains('antigravity') || lower.contains('gemini')) {
      return _ProviderAssetKind.antigravity;
    }
    if (lower.contains('claude') || lower.contains('anthropic')) {
      return _ProviderAssetKind.claude;
    }
    if (lower == 'pi' ||
        lower.startsWith('pi-') ||
        lower.startsWith('pi_') ||
        lower.contains('deepseek')) {
      return _ProviderAssetKind.pi;
    }
    if (lower.contains('opencode')) {
      return _ProviderAssetKind.opencode;
    }
    if (lower.contains('cursor')) {
      return _ProviderAssetKind.cursor;
    }
    if (lower.contains('grok')) {
      return _ProviderAssetKind.grok;
    }
    if (lower.contains('muse')) {
      return _ProviderAssetKind.muse;
    }
    if (lower.contains('freehand') || lower == 'acp' || lower.startsWith('acp-')) {
      return _ProviderAssetKind.bot;
    }
    if (lower.isEmpty ||
        lower.contains('codex') ||
        lower.contains('openai') ||
        lower.startsWith('gpt-') ||
        lower.startsWith('o1') ||
        lower.startsWith('o3') ||
        lower.startsWith('o4')) {
      return _ProviderAssetKind.codex;
    }
    return _ProviderAssetKind.bot;
  }

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = shell.ink;
    final tint = ColorFilter.mode(ink, BlendMode.srcIn);
    final kind = _resolveKind(provider);

    return SizedBox(
      width: size,
      height: size,
      child: switch (kind) {
        _ProviderAssetKind.codex => SvgPicture.asset(
          'assets/providers/codex.svg',
          width: size,
          height: size,
          colorFilter: tint,
        ),
        _ProviderAssetKind.claude => SvgPicture.asset(
          'assets/providers/claude.svg',
          width: size,
          height: size,
        ),
        _ProviderAssetKind.antigravity => Image.asset(
          'assets/providers/antigravity.png',
          width: size,
          height: size,
          filterQuality: FilterQuality.medium,
        ),
        _ProviderAssetKind.pi => SvgPicture.asset(
          'assets/providers/pi.svg',
          width: size,
          height: size,
          colorFilter: tint,
        ),
        _ProviderAssetKind.opencode => SvgPicture.asset(
          dark
              ? 'assets/providers/opencode-dark.svg'
              : 'assets/providers/opencode.svg',
          width: size,
          height: size,
        ),
        _ProviderAssetKind.cursor => SvgPicture.asset(
          'assets/providers/cursor.svg',
          width: size,
          height: size,
          colorFilter: tint,
        ),
        _ProviderAssetKind.grok => SvgPicture.asset(
          'assets/providers/grok.svg',
          width: size,
          height: size,
          colorFilter: tint,
        ),
        _ProviderAssetKind.muse => SvgPicture.asset(
          'assets/providers/muse.svg',
          width: size,
          height: size,
        ),
        _ProviderAssetKind.bot => CustomPaint(
          painter: _LucideBotPainter(color: ink),
        ),
      },
    );
  }
}

enum _ProviderAssetKind {
  codex,
  claude,
  antigravity,
  pi,
  opencode,
  cursor,
  grok,
  muse,
  bot,
}

/// Exact Lucide `bot` glyph (`crates/ui/src/brand.rs:205` fallback for ACP / FreeHand).
class _LucideBotPainter extends CustomPainter {
  const _LucideBotPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (1.9 * s).clamp(1.1, 2.2)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Antenna: M12 8V4H8
    final antenna = Path()
      ..moveTo(12 * s, 8 * s)
      ..lineTo(12 * s, 4 * s)
      ..lineTo(8 * s, 4 * s);
    canvas.drawPath(antenna, paint);

    // Head: rect x=4 y=8 width=16 height=12 rx=2
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(4 * s, 8 * s, 16 * s, 12 * s),
        Radius.circular(2.2 * s),
      ),
      paint,
    );

    // Side ears: M2 14h2, M20 14h2
    canvas.drawLine(Offset(2 * s, 14 * s), Offset(4 * s, 14 * s), paint);
    canvas.drawLine(Offset(20 * s, 14 * s), Offset(22 * s, 14 * s), paint);

    // Eyes: M9 13v2, M15 13v2
    canvas.drawLine(Offset(9 * s, 13 * s), Offset(9 * s, 15 * s), paint);
    canvas.drawLine(Offset(15 * s, 13 * s), Offset(15 * s, 15 * s), paint);
  }

  @override
  bool shouldRepaint(covariant _LucideBotPainter oldDelegate) =>
      oldDelegate.color != color;
}
