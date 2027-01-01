import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'i18n.dart';
import 'layout.dart';
import 'theme.dart';

/// Adaptive 3-tab workspace foundation (`Chats` / `Usage` / `Settings`).
///
/// - Portrait phones (`bottomBar`): Bottom 3-tab navigation bar with soft pill
///   indicator, `28px` top-rounded content sheet, and scroll-collapsing
///   royal-blue `New thread` button on `Chats`.
/// - Landscape phones (`railSingle`): Left `76 dp` Navigation Rail with
///   integrated `New thread` square button so horizontal viewports retain full
///   vertical reading height.
/// - Tablets & wide windows (`railSplit`): Left `76 dp` Navigation Rail +
///   side-by-side `28px` rounded sheets on `Chats` (with collapsible sidebar
///   and zero FAB overlap over the chat composer!) and centered full workspace
///   sheets on `Usage` and `Settings`.
class WorkspaceShell extends StatefulWidget {
  const WorkspaceShell({
    super.key,
    required this.selectedTab,
    required this.onSelectTab,
    required this.chatsHeaderBuilder,
    required this.chatsListBuilder,
    required this.chatsDetailBuilder,
    required this.hasSelectedChat,
    required this.usageHeaderBuilder,
    required this.usageBodyBuilder,
    required this.settingsHeaderBuilder,
    required this.settingsBodyBuilder,
    this.settingsSplitDetailBuilder,
    this.canPopSettingsSubPage = false,
    this.onPopSettingsSubPage,
    this.preferredListPaneWidth,
    this.onListPaneWidthChanged,
    this.enableSplitResizeHandle = true,
    this.canCreateThread = true,
    this.onNewThread,
    this.topBanner,
    this.railFooter,
  });

  final WorkspaceTab selectedTab;
  final ValueChanged<WorkspaceTab> onSelectTab;

  final Widget Function(
    BuildContext context,
    WorkspaceLayoutSpec layout,
    bool sidebarCollapsed,
    VoidCallback onToggleSidebar,
  )
  chatsHeaderBuilder;

  final Widget Function(BuildContext context, WorkspaceLayoutSpec layout)
  chatsListBuilder;

  final Widget Function(
    BuildContext context,
    WorkspaceLayoutSpec layout,
    bool sidebarCollapsed,
    VoidCallback onToggleSidebar,
  )
  chatsDetailBuilder;

  final bool hasSelectedChat;

  final WidgetBuilder usageHeaderBuilder;
  final WidgetBuilder usageBodyBuilder;

  final WidgetBuilder settingsHeaderBuilder;
  final WidgetBuilder settingsBodyBuilder;
  final Widget Function(BuildContext context, WorkspaceLayoutSpec layout)?
  settingsSplitDetailBuilder;
  final bool canPopSettingsSubPage;
  final bool Function()? onPopSettingsSubPage;

  /// Optional persisted custom width for the split-pane thread list sidebar.
  final double? preferredListPaneWidth;
  final ValueChanged<double?>? onListPaneWidthChanged;
  final bool enableSplitResizeHandle;

  final bool canCreateThread;
  final VoidCallback? onNewThread;
  final Widget? topBanner;
  final Widget? railFooter;

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> {
  bool _fabExpanded = true;
  bool _splitSidebarCollapsed = false;
  double? _liveListPaneWidth;
  bool _draggingSplitDivider = false;
  double _dragStartWidth = 340.0;
  double _dragAccumulatedDx = 0.0;

  @override
  void initState() {
    super.initState();
    _liveListPaneWidth = widget.preferredListPaneWidth;
  }

  @override
  void didUpdateWidget(covariant WorkspaceShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedTab != widget.selectedTab) {
      _fabExpanded = true;
    }
    if (!_draggingSplitDivider &&
        oldWidget.preferredListPaneWidth != widget.preferredListPaneWidth) {
      _liveListPaneWidth = widget.preferredListPaneWidth;
    }
  }

  bool _onScrollNotification(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification.direction == ScrollDirection.reverse && _fabExpanded) {
      setState(() => _fabExpanded = false);
    } else if (notification.direction == ScrollDirection.forward &&
        !_fabExpanded) {
      setState(() => _fabExpanded = true);
    }
    return false;
  }

  void _toggleSidebar() {
    setState(() => _splitSidebarCollapsed = !_splitSidebarCollapsed);
  }

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final size = MediaQuery.sizeOf(context);
    final layout = WorkspaceLayoutSpec.fromSize(size);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 80;

    final settingsSubPageOpen =
        widget.selectedTab == WorkspaceTab.settings &&
        !layout.usesSplitChats &&
        widget.canPopSettingsSubPage;

    return PopScope(
      canPop: widget.selectedTab == WorkspaceTab.chats,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (settingsSubPageOpen &&
            widget.onPopSettingsSubPage != null &&
            widget.onPopSettingsSubPage!()) {
          return;
        }
        if (widget.selectedTab != WorkspaceTab.chats) {
          widget.onSelectTab(WorkspaceTab.chats);
        }
      },
      child: Scaffold(
        backgroundColor: shell.frame,
        body: SafeArea(
          bottom: false,
          child: layout.usesNavigationRail
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _WorkspaceNavigationRail(
                      width: layout.railWidth,
                      selectedTab: widget.selectedTab,
                      onSelectTab: widget.onSelectTab,
                      canCreateThread: widget.canCreateThread,
                      onNewThread: widget.onNewThread,
                      footer: widget.railFooter,
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          if (widget.topBanner != null) widget.topBanner!,
                          Expanded(child: _buildMainStage(context, layout)),
                        ],
                      ),
                    ),
                  ],
                )
              : Stack(
                  children: [
                    Column(
                      children: [
                        if (widget.topBanner != null) widget.topBanner!,
                        Expanded(
                          child: NotificationListener<UserScrollNotification>(
                            onNotification: _onScrollNotification,
                            child: _buildMainStage(context, layout),
                          ),
                        ),
                      ],
                    ),
                    if (widget.canCreateThread &&
                        widget.onNewThread != null &&
                        !keyboardOpen &&
                        !settingsSubPageOpen)
                      Positioned(
                        right: 18,
                        bottom: 16,
                        child: ScrollComposeFab(
                          key: const ValueKey('new-thread-fab'),
                          expanded: _fabExpanded,
                          onPressed: widget.onNewThread!,
                        ),
                      ),
                  ],
                ),
        ),
        bottomNavigationBar: layout.usesBottomBar && !keyboardOpen
            ? WorkspaceBottomTabBar(
                selectedTab: widget.selectedTab,
                onSelectTab: widget.onSelectTab,
              )
            : null,
      ),
    );
  }

  Widget _buildMainStage(BuildContext context, WorkspaceLayoutSpec layout) {
    // Keep all 3 tabs mounted in an IndexedStack so scroll positions and cached
    // queries survive tab switches with zero flicker.
    return IndexedStack(
      index: widget.selectedTab.index,
      children: [
        _buildChatsWorkspace(context, layout),
        _buildCenteredWorkspacePage(
          context: context,
          layout: layout,
          header: widget.usageHeaderBuilder(context),
          body: widget.usageBodyBuilder(context),
        ),
        _buildSettingsWorkspace(context, layout),
      ],
    );
  }

  Widget _buildSettingsWorkspace(
    BuildContext context,
    WorkspaceLayoutSpec layout,
  ) {
    if (!layout.usesSplitChats || widget.settingsSplitDetailBuilder == null) {
      return _buildCenteredWorkspacePage(
        context: context,
        layout: layout,
        header: widget.settingsHeaderBuilder(context),
        body: widget.settingsBodyBuilder(context),
      );
    }

    final defaultWidth = layout.listPaneWidth ?? 336.0;
    final listWidth = layout.clampListPaneWidth(
      _liveListPaneWidth ?? widget.preferredListPaneWidth ?? defaultWidth,
    );
    const dividerGutter = 4.0;
    const hitWidth = 28.0;

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: listWidth,
                child: Column(
                  children: [
                    widget.settingsHeaderBuilder(context),
                    Expanded(
                      child: ScreenSheetCard(
                        insetHorizontal: true,
                        child: widget.settingsBodyBuilder(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: dividerGutter),
              Expanded(
                child: widget.settingsSplitDetailBuilder!(context, layout),
              ),
            ],
          ),
          if (widget.enableSplitResizeHandle)
            Positioned(
              left: listWidth + (dividerGutter / 2) - (hitWidth / 2),
              top: 54,
              bottom: 0,
              width: hitWidth,
              child: _SplitPaneResizeHandle(
                currentWidth: listWidth,
                dragging: _draggingSplitDivider,
                onDragStart: () {
                  setState(() {
                    _draggingSplitDivider = true;
                    _dragStartWidth = listWidth;
                    _dragAccumulatedDx = 0.0;
                  });
                },
                onDragDelta: (dx) {
                  _dragAccumulatedDx += dx;
                  final clamped = layout.clampListPaneWidth(
                    _dragStartWidth + _dragAccumulatedDx,
                  );
                  if (_liveListPaneWidth != clamped) {
                    setState(() => _liveListPaneWidth = clamped);
                  }
                },
                onDragEnd: () {
                  final settled = layout.clampListPaneWidth(
                    _liveListPaneWidth ?? listWidth,
                  );
                  setState(() {
                    _draggingSplitDivider = false;
                    _liveListPaneWidth = settled;
                  });
                  widget.onListPaneWidthChanged?.call(settled);
                },
                onDoubleTapReset: () {
                  setState(() {
                    _draggingSplitDivider = false;
                    _liveListPaneWidth = null;
                  });
                  widget.onListPaneWidthChanged?.call(null);
                },
                onStepAdjust: (delta) {
                  final next = layout.clampListPaneWidth(listWidth + delta);
                  setState(() => _liveListPaneWidth = next);
                  widget.onListPaneWidthChanged?.call(next);
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChatsWorkspace(BuildContext context, WorkspaceLayoutSpec layout) {
    if (!layout.usesSplitChats) {
      return Column(
        children: [
          widget.chatsHeaderBuilder(context, layout, false, _toggleSidebar),
          Expanded(
            child: ScreenSheetCard(
              insetHorizontal: layout.usesNavigationRail,
              child: widget.chatsListBuilder(context, layout),
            ),
          ),
        ],
      );
    }

    // Split-pane tablet / wide desktop mode (`railSplit`):
    // Left rounded-[28px] thread list card + draggable resize handle + Right rounded-[28px] detail card.
    final showSidebar = !_splitSidebarCollapsed || !widget.hasSelectedChat;
    final defaultWidth = layout.listPaneWidth ?? 340.0;
    final listWidth = layout.clampListPaneWidth(
      _liveListPaneWidth ?? widget.preferredListPaneWidth ?? defaultWidth,
    );
    const dividerGutter = 4.0;
    const hitWidth = 28.0;

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedContainer(
                key: const ValueKey('chats-split-list-pane'),
                duration: _draggingSplitDivider
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: showSidebar ? listWidth : 0,
                clipBehavior: Clip.hardEdge,
                decoration: const BoxDecoration(),
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: listWidth,
                  maxWidth: listWidth,
                  child: Column(
                    children: [
                      widget.chatsHeaderBuilder(
                        context,
                        layout,
                        !showSidebar,
                        _toggleSidebar,
                      ),
                      Expanded(
                        child: ScreenSheetCard(
                          insetHorizontal: true,
                          child: widget.chatsListBuilder(context, layout),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (showSidebar) const SizedBox(width: dividerGutter),
              Expanded(
                child: widget.chatsDetailBuilder(
                  context,
                  layout,
                  !showSidebar,
                  _toggleSidebar,
                ),
              ),
            ],
          ),
          if (showSidebar && widget.enableSplitResizeHandle)
            Positioned(
              left: listWidth + (dividerGutter / 2) - (hitWidth / 2),
              top: 54,
              bottom: 0,
              width: hitWidth,
              child: _SplitPaneResizeHandle(
                key: const ValueKey('chats-split-resize-handle'),
                currentWidth: listWidth,
                dragging: _draggingSplitDivider,
                onDragStart: () {
                  setState(() {
                    _draggingSplitDivider = true;
                    _dragStartWidth = listWidth;
                    _dragAccumulatedDx = 0.0;
                  });
                },
                onDragDelta: (dx) {
                  _dragAccumulatedDx += dx;
                  final raw = _dragStartWidth + _dragAccumulatedDx;
                  final clamped = layout.clampListPaneWidth(raw);
                  if (_liveListPaneWidth != clamped) {
                    setState(() => _liveListPaneWidth = clamped);
                  }
                },
                onDragEnd: () {
                  final raw = _dragStartWidth + _dragAccumulatedDx;
                  final shouldCollapse =
                      widget.hasSelectedChat &&
                      raw < WorkspaceLayoutSpec.kSplitListMinWidth - 90;
                  final settled = layout.clampListPaneWidth(
                    _liveListPaneWidth ?? listWidth,
                  );
                  setState(() {
                    _draggingSplitDivider = false;
                    if (shouldCollapse) {
                      _liveListPaneWidth = _dragStartWidth;
                      _splitSidebarCollapsed = true;
                    } else {
                      _liveListPaneWidth = settled;
                    }
                  });
                  if (!shouldCollapse) {
                    widget.onListPaneWidthChanged?.call(settled);
                  }
                },
                onDoubleTapReset: () {
                  setState(() {
                    _draggingSplitDivider = false;
                    _liveListPaneWidth = null;
                  });
                  widget.onListPaneWidthChanged?.call(null);
                },
                onStepAdjust: (delta) {
                  final next = layout.clampListPaneWidth(listWidth + delta);
                  setState(() => _liveListPaneWidth = next);
                  widget.onListPaneWidthChanged?.call(next);
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCenteredWorkspacePage({
    required BuildContext context,
    required WorkspaceLayoutSpec layout,
    required Widget header,
    required Widget body,
  }) {
    final inset = layout.usesNavigationRail;
    return Padding(
      padding: EdgeInsets.only(right: inset ? 6 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: ScreenSheetCard(
              insetHorizontal: inset,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: body,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Touch- & pointer-friendly split-pane resize divider between the tablet
/// thread list card and conversation card.
class _SplitPaneResizeHandle extends StatefulWidget {
  const _SplitPaneResizeHandle({
    super.key,
    required this.currentWidth,
    required this.dragging,
    required this.onDragStart,
    required this.onDragDelta,
    required this.onDragEnd,
    required this.onDoubleTapReset,
    required this.onStepAdjust,
  });

  final double currentWidth;
  final bool dragging;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragDelta;
  final VoidCallback onDragEnd;
  final VoidCallback onDoubleTapReset;
  final ValueChanged<double> onStepAdjust;

  @override
  State<_SplitPaneResizeHandle> createState() => _SplitPaneResizeHandleState();
}

class _SplitPaneResizeHandleState extends State<_SplitPaneResizeHandle> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final active = widget.dragging || _hovered;
    final pillColor = widget.dragging
        ? shell.primaryAccent
        : _hovered
        ? shell.primaryAccent.withValues(alpha: 0.78)
        : shell.muted.withValues(alpha: 0.34);

    return Semantics(
      container: true,
      label: s.resizeSidebarTooltip,
      value: '${widget.currentWidth.round()} dp',
      increasedValue: '${(widget.currentWidth + 24).round()} dp',
      decreasedValue: '${(widget.currentWidth - 24).round()} dp',
      onIncrease: () => widget.onStepAdjust(24),
      onDecrease: () => widget.onStepAdjust(-24),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (_) => widget.onDragStart(),
          onHorizontalDragUpdate: (details) =>
              widget.onDragDelta(details.delta.dx),
          onHorizontalDragEnd: (_) => widget.onDragEnd(),
          onHorizontalDragCancel: widget.onDragEnd,
          onDoubleTap: widget.onDoubleTapReset,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (active)
                Positioned(
                  top: 24,
                  bottom: 18,
                  child: Container(
                    width: 1.5,
                    decoration: BoxDecoration(
                      color: shell.primaryAccent.withValues(
                        alpha: widget.dragging ? 0.28 : 0.14,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                width: widget.dragging ? 5.0 : (_hovered ? 4.5 : 3.5),
                height: widget.dragging ? 52.0 : (_hovered ? 44.0 : 36.0),
                decoration: BoxDecoration(
                  color: pillColor,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Portrait bottom navigation bar (`Chats` / `Usage` / `Settings`).
class WorkspaceBottomTabBar extends StatelessWidget {
  const WorkspaceBottomTabBar({
    super.key,
    required this.selectedTab,
    required this.onSelectTab,
  });

  final WorkspaceTab selectedTab;
  final ValueChanged<WorkspaceTab> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    return Container(
      key: const ValueKey('workspace-bottom-tabs'),
      decoration: BoxDecoration(
        color: shell.navBar,
        border: Border(
          top: BorderSide(color: shell.subtleBorder.withValues(alpha: 0.65)),
        ),
      ),
      padding: EdgeInsets.only(top: 8, bottom: bottomPad > 0 ? bottomPad : 10),
      child: Row(
        children: [
          for (final tab in WorkspaceTab.values)
            Expanded(
              child: _TabDestinationItem(
                key: ValueKey('nav-tab-${tab.name}'),
                tab: tab,
                selected: selectedTab == tab,
                rail: false,
                onTap: () => onSelectTab(tab),
              ),
            ),
        ],
      ),
    );
  }
}

/// Landscape & tablet left navigation rail (`Chats` / `Usage` / `Settings` +
/// integrated `New thread` action button so it never overlaps chat input).
class _WorkspaceNavigationRail extends StatelessWidget {
  const _WorkspaceNavigationRail({
    required this.width,
    required this.selectedTab,
    required this.onSelectTab,
    required this.canCreateThread,
    this.onNewThread,
    this.footer,
  });

  final double width;
  final WorkspaceTab selectedTab;
  final ValueChanged<WorkspaceTab> onSelectTab;
  final bool canCreateThread;
  final VoidCallback? onNewThread;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final rail = Column(
      children: [
        // Brand mark
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset('assets/ice.png', width: 32, height: 32),
        ),
        const SizedBox(height: 14),
        if (canCreateThread && onNewThread != null) ...[
          Tooltip(
            message: s.newThread,
            child: Material(
              key: const ValueKey('new-thread-fab'),
              color: shell.primaryAccent,
              borderRadius: BorderRadius.circular(15),
              elevation: 1.5,
              shadowColor: shell.primaryAccent.withValues(alpha: 0.35),
              child: InkWell(
                borderRadius: BorderRadius.circular(15),
                onTap: onNewThread,
                child: const SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(child: _ComposeSquareIcon(size: 21)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
        ],
        for (final tab in WorkspaceTab.values) ...[
          _TabDestinationItem(
            key: ValueKey('nav-tab-${tab.name}'),
            tab: tab,
            selected: selectedTab == tab,
            rail: true,
            onTap: () => onSelectTab(tab),
          ),
          const SizedBox(height: 8),
        ],
        const Spacer(),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: footer!,
          ),
      ],
    );
    return Container(
      key: const ValueKey('workspace-navigation-rail'),
      width: width,
      color: shell.frame,
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: CustomScrollView(
        primary: false,
        slivers: [
          // Pin the footer on tall screens and let the rail scroll above the keyboard.
          SliverFillRemaining(hasScrollBody: false, child: rail),
        ],
      ),
    );
  }
}

class _TabDestinationItem extends StatelessWidget {
  const _TabDestinationItem({
    super.key,
    required this.tab,
    required this.selected,
    required this.rail,
    required this.onTap,
  });

  final WorkspaceTab tab;
  final bool selected;
  final bool rail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    final title = s.tabLabel(tab);
    final fg = selected ? shell.navSelected : shell.navUnselected;
    return Semantics(
      selected: selected,
      button: true,
      label: title,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: rail ? 3 : 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: rail ? 52 : 62,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? shell.navIndicator : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: _WorkspaceTabGlyph(
                  tab: tab,
                  selected: selected,
                  color: fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Custom vector tab glyphs matching T3 Mobile's `Chats`, `Usage`, `Settings`.
class _WorkspaceTabGlyph extends StatelessWidget {
  const _WorkspaceTabGlyph({
    required this.tab,
    required this.selected,
    required this.color,
  });

  final WorkspaceTab tab;
  final bool selected;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return switch (tab) {
      WorkspaceTab.chats => SizedBox(
        width: 22,
        height: 22,
        child: CustomPaint(
          painter: _ChatsGlyphPainter(color: color, filled: false),
        ),
      ),
      WorkspaceTab.usage => SizedBox(
        width: 22,
        height: 22,
        child: CustomPaint(painter: _UsageBarsPainter(color: color)),
      ),
      WorkspaceTab.settings => Icon(
        selected ? Icons.settings_rounded : Icons.settings_outlined,
        size: 22,
        color: color,
      ),
    };
  }
}

class _ChatsGlyphPainter extends CustomPainter {
  const _ChatsGlyphPainter({required this.color, required this.filled});
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final bubble = Path()
      ..moveTo(w * 0.16, h * 0.16)
      ..lineTo(w * 0.84, h * 0.16)
      ..quadraticBezierTo(w * 0.90, h * 0.16, w * 0.90, h * 0.22)
      ..lineTo(w * 0.90, h * 0.66)
      ..quadraticBezierTo(w * 0.90, h * 0.72, w * 0.84, h * 0.72)
      ..lineTo(w * 0.36, h * 0.72)
      ..lineTo(w * 0.14, h * 0.88)
      ..lineTo(w * 0.14, h * 0.22)
      ..quadraticBezierTo(w * 0.14, h * 0.16, w * 0.16, h * 0.16);
    canvas.drawPath(bubble, stroke);
    canvas.drawLine(
      Offset(w * 0.30, h * 0.36),
      Offset(w * 0.74, h * 0.36),
      stroke,
    );
    canvas.drawLine(
      Offset(w * 0.30, h * 0.52),
      Offset(w * 0.60, h * 0.52),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _ChatsGlyphPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.filled != filled;
}

class _UsageBarsPainter extends CustomPainter {
  const _UsageBarsPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final barW = w * 0.17;
    const radius = Radius.circular(1.8);
    // Left medium bar, center tall bar, right short bar (matches T3 Usage icon)
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.16, h * 0.42, barW, h * 0.42),
        radius,
      ),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.415, h * 0.18, barW, h * 0.66),
        radius,
      ),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.67, h * 0.54, barW, h * 0.30),
        radius,
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _UsageBarsPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Royal-blue `New thread` button on portrait `Chats` that collapses into a
/// compact `56×56` rounded square when scrolling down.
class ScrollComposeFab extends StatelessWidget {
  const ScrollComposeFab({
    super.key,
    required this.expanded,
    required this.onPressed,
    this.label,
  });

  final bool expanded;
  final VoidCallback onPressed;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final effectiveLabel = label ?? IceStrings.of(context).newThread;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: shell.primaryAccent.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: shell.primaryAccent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onPressed,
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: SizedBox(
              height: 54,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: expanded ? 20 : 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _ComposeSquareIcon(size: 22),
                    if (expanded) ...[
                      const SizedBox(width: 10),
                      Text(
                        effectiveLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ComposeSquareIcon extends StatelessWidget {
  const _ComposeSquareIcon({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: const _ComposeSquarePainter()),
    );
  }
}

class _ComposeSquarePainter extends CustomPainter {
  const _ComposeSquarePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Rounded square with open top-right corner
    final box = Path()
      ..moveTo(w * 0.52, h * 0.16)
      ..lineTo(w * 0.24, h * 0.16)
      ..quadraticBezierTo(w * 0.14, h * 0.16, w * 0.14, h * 0.26)
      ..lineTo(w * 0.14, h * 0.76)
      ..quadraticBezierTo(w * 0.14, h * 0.86, w * 0.24, h * 0.86)
      ..lineTo(w * 0.74, h * 0.86)
      ..quadraticBezierTo(w * 0.84, h * 0.86, w * 0.84, h * 0.76)
      ..lineTo(w * 0.84, h * 0.48);
    canvas.drawPath(box, paint);

    // Diagonal pen nib
    canvas.drawLine(
      Offset(w * 0.45, h * 0.55),
      Offset(w * 0.86, h * 0.14),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Split-pane right-column empty detail view (`WorkspaceEmptyDetail.tsx`).
class WorkspaceEmptyDetail extends StatelessWidget {
  const WorkspaceEmptyDetail({
    super.key,
    this.sidebarCollapsed = false,
    this.onToggleSidebar,
    this.onNewThread,
  });

  final bool sidebarCollapsed;
  final VoidCallback? onToggleSidebar;
  final VoidCallback? onNewThread;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    final s = IceStrings.of(context);
    return Column(
      children: [
        SizedBox(
          height: 54,
          child: Row(
            children: [
              if (onToggleSidebar != null)
                IconButton(
                  tooltip: sidebarCollapsed
                      ? s.expandSidebar
                      : s.collapseSidebar,
                  onPressed: onToggleSidebar,
                  icon: Icon(
                    sidebarCollapsed
                        ? Icons.view_sidebar_outlined
                        : Icons.menu_open_rounded,
                    size: 21,
                    color: shell.ink,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ScreenSheetCard(
            insetHorizontal: true,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.vertical_split_outlined,
                        size: 36,
                        color: shell.muted,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        s.selectThreadTitle,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: shell.ink,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.selectThreadSubtitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.5,
                          color: shell.muted,
                          height: 1.45,
                        ),
                      ),
                      if (onNewThread != null) ...[
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: onNewThread,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: Text(s.newThread),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
