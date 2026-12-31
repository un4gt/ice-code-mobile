import 'package:flutter/widgets.dart';

/// Top-level workspace destinations matching T3 Mobile's 3 core tabs.
enum WorkspaceTab {
  chats('Chats'),
  usage('Usage'),
  settings('Settings');

  const WorkspaceTab(this.label);
  final String label;
}

/// Responsive navigation chrome & column topology across portrait phones,
/// landscape phones, and portrait/landscape tablets & desktop windows.
enum WorkspaceNavigationMode {
  /// Portrait / compact viewport (`width < 600 && height >= 460`):
  /// Bottom 3-tab bar (`Chats / Usage / Settings`) + single 28px rounded sheet
  /// + scroll-aware `New thread` FAB on `Chats`.
  bottomBar,

  /// Landscape phone or compact wide viewport (`600 <= width < 760` or
  /// `width >= 600 && height < 480`, e.g. `844 × 390` horizontal phone):
  /// Left `76 dp` Navigation Rail (`New thread` action in rail + 3 tabs) +
  /// single full-width 28px rounded sheet so vertical height isn't squeezed.
  railSingle,

  /// Tablet / wide window (`width >= 760 && height >= 480`):
  /// Left `76 dp` Navigation Rail + Dual-pane split on `Chats` tab
  /// (sidebar thread list + embedded conversation pane) and centered wide
  /// workspace sheet on `Usage` & `Settings` tabs.
  railSplit,
}

@immutable
class WorkspaceLayoutSpec {
  const WorkspaceLayoutSpec({
    required this.mode,
    required this.railWidth,
    required this.listPaneWidth,
    required this.viewportSize,
  });

  static const double kRailWidth = 76.0;
  static const double kCompactMaxWidth = 600.0;
  static const double kSplitMinWidth = 760.0;
  static const double kSplitMinHeight = 480.0;
  static const double kSplitListMinWidth = 260.0;
  static const double kSplitListMaxCap = 560.0;
  static const double kSplitDetailMinWidth = 340.0;

  final WorkspaceNavigationMode mode;
  final double railWidth;
  final double? listPaneWidth;
  final Size viewportSize;

  bool get usesBottomBar => mode == WorkspaceNavigationMode.bottomBar;
  bool get usesNavigationRail => mode != WorkspaceNavigationMode.bottomBar;
  bool get usesSplitChats => mode == WorkspaceNavigationMode.railSplit;

  /// Dynamic upper bound for the resizable split-pane thread list so the right
  /// conversation pane always retains comfortable reading width.
  double get maxListPaneWidth {
    final usable = viewportSize.width - railWidth;
    return (usable - kSplitDetailMinWidth).clamp(280.0, kSplitListMaxCap);
  }

  double clampListPaneWidth(double candidate) =>
      candidate.clamp(kSplitListMinWidth, maxListPaneWidth);

  factory WorkspaceLayoutSpec.fromSize(Size size) {
    final w = size.width;
    final h = size.height;

    if (w < kCompactMaxWidth && h >= 440) {
      return WorkspaceLayoutSpec(
        mode: WorkspaceNavigationMode.bottomBar,
        railWidth: 0,
        listPaneWidth: null,
        viewportSize: size,
      );
    }

    if (w >= kSplitMinWidth && h >= kSplitMinHeight) {
      final usable = w - kRailWidth;
      final sidebarWidth = (usable * 0.34).clamp(300.0, 380.0);
      return WorkspaceLayoutSpec(
        mode: WorkspaceNavigationMode.railSplit,
        railWidth: kRailWidth,
        listPaneWidth: sidebarWidth,
        viewportSize: size,
      );
    }

    // Landscape phone (`w >= 600, h < 480` or `440 > h`) or medium width (`600..759`)
    return WorkspaceLayoutSpec(
      mode: WorkspaceNavigationMode.railSingle,
      railWidth: kRailWidth,
      listPaneWidth: null,
      viewportSize: size,
    );
  }
}
