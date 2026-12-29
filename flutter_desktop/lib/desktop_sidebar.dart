import 'dart:math' as math;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'desktop_theme.dart';
import 'destinations.dart';

// 117-SidebarResizeHandle.swift and 118-Sidebar.swift.
class DesktopSidebar extends StatefulWidget {
  const DesktopSidebar(
      {super.key,
      required this.expanded,
      required this.child,
      this.initialWidth = 260,
      required this.save})
      : images = false;
  const DesktopSidebar.images(
      {super.key,
      required this.child,
      this.initialWidth = 220,
      required this.save})
      : images = true,
        expanded = true;
  final bool images;
  static const imagesStorageKey = 'hanasand.desktop.imagesSidebarWidth';
  double bounded(double value) =>
      images ? value.clamp(170.0, 320.0) : value.clamp(210.0, 380.0);
  final bool expanded;
  final Widget child;
  final double initialWidth;
  final ValueChanged<double> save;
  static const storageKey = 'hanasand.desktop.sidebarWidth';
  @override
  State<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends State<DesktopSidebar>
    with SingleTickerProviderStateMixin {
  static const collapsed = 68.0;
  static const handle = 9.0;
  static final spring = SpringDescription.withDampingRatio(
      mass: 1, stiffness: math.pow(2 * math.pi / .24, 2).toDouble(), ratio: .9);
  late double width = widget.bounded(widget.initialWidth);
  double get target => widget.expanded ? width + handle : collapsed;
  late final motion = AnimationController.unbounded(vsync: this, value: target);
  bool hover = false;
  double? start;
  double saved = 0;
  void _resize(double x) {
    final origin = start;
    if (origin == null) return;
    final next = widget.bounded(saved + x - origin);
    if (next == width) return;
    setState(() {
      width = next;
      motion.value = target;
    });
  }

  @override
  void didUpdateWidget(DesktopSidebar old) {
    super.didUpdateWidget(old);
    if (old.expanded == widget.expanded) return;
    if (start != null) width = saved;
    start = null;
    hover = false;
    if (MediaQuery.disableAnimationsOf(context)) {
      motion.value = target;
    } else {
      motion.animateWith(SpringSimulation(
          spring, motion.value, target, motion.velocity,
          snapToEnd: true));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) motion.value = target;
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    return AnimatedBuilder(
        animation: motion,
        builder: (context, child) => SizedBox(
            width: motion.value.clamp(collapsed, 390.0),
            child: ClipRect(
                child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: target,
                    maxWidth: target,
                    child: child))),
        child: ColoredBox(
            color: widget.images ? Colors.transparent : theme.sidebar,
            child: Row(children: [
              // Keep disclosure-row ink and hover repaints in the sidebar.
              // Otherwise InkWell paints on the shared page Scaffold.
              Expanded(
                  child: RepaintBoundary(
                      child: Material(
                          type: MaterialType.transparency,
                          child: widget.child))),
              if (widget.expanded)
                MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    onEnter: (_) => setState(() => hover = true),
                    onExit: (_) => setState(() => hover = false),
                    child: Tooltip(
                        message: context.tr(
                            'Drag to resize sidebar',
                            'Dra for å endre bredden',
                            'Arrastra para ajustar el ancho'),
                        child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragDown: (event) {
                              saved = width;
                              start = event.globalPosition.dx;
                            },
                            onHorizontalDragStart: (event) =>
                                _resize(event.globalPosition.dx),
                            onHorizontalDragUpdate: (event) =>
                                _resize(event.globalPosition.dx),
                            onHorizontalDragCancel: () {
                              setState(() {
                                start = null;
                                width = saved;
                                motion.value = target;
                              });
                            },
                            onHorizontalDragEnd: (_) {
                              setState(() => start = null);
                              widget.save(width);
                            },
                            child: VerticalDivider(
                                width: handle,
                                thickness: 1,
                                color: hover || start != null
                                    ? theme.accent
                                    : theme.divider))))
            ])));
  }
}

// Swift 118 uses plain buttons. Moving a list beneath a stationary pointer
// should not start an ink animation or create physical layers for each row.
class SidebarAction extends StatefulWidget {
  const SidebarAction(
      {super.key, required this.onTap, required this.child, this.selected});
  final VoidCallback onTap;
  final Widget child;
  final bool? selected;

  @override
  State<SidebarAction> createState() => _SidebarActionState();
}

class _SidebarActionState extends State<SidebarAction> {
  bool focused = false;
  bool pressed = false;

  void _press(bool next) {
    if (pressed != next) setState(() => pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    return Semantics(
      button: true,
      selected: widget.selected,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (value) => setState(() => focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            widget.onTap();
            return null;
          }),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _press(true),
          onTapCancel: () => _press(false),
          onTapUp: (_) => _press(false),
          onTap: widget.onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: pressed
                  ? theme.accentSoft
                  : widget.selected == true
                      ? theme.sidebarSelected
                      : null,
              borderRadius: BorderRadius.circular(8),
              border: focused ? Border.all(color: theme.accent) : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

// A wheel moves rows under a stationary cursor. Restore mouse help only on
// deliberate pointer movement, so a previous row's label cannot follow it.
class SidebarTooltips extends StatefulWidget {
  const SidebarTooltips({super.key, required this.child});
  final Widget child;

  @override
  State<SidebarTooltips> createState() => _SidebarTooltipsState();
}

class _SidebarTooltipsState extends State<SidebarTooltips> {
  bool visible = true;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerHover: (event) {
          // MouseTracker sends a zero-delta hover when scrolling moves new
          // rows under a stationary pointer. Treat only real pointer motion as
          // deliberate hover; this avoids rebuilding the sidebar on wheel
          // frames and keeps the tooltip from following the stationary cursor.
          if (!visible && event.delta != Offset.zero) {
            setState(() => visible = true);
          }
        },
        child: NotificationListener<ScrollStartNotification>(
          onNotification: (notification) {
            if (visible && notification.depth == 0) {
              Tooltip.dismissAllToolTips();
              setState(() => visible = false);
            }
            return false;
          },
          child: TooltipVisibility(visible: visible, child: widget.child),
        ),
      );
}
