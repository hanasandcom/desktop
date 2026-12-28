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
      required this.save});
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
  late double width = widget.initialWidth.clamp(210.0, 380.0);
  double get target => widget.expanded ? width + handle : collapsed;
  late final motion = AnimationController.unbounded(vsync: this, value: target);
  bool hover = false;
  double? start;
  double saved = 0;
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
            color: theme.sidebar,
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
                            onHorizontalDragUpdate: (event) {
                              if (start == null) return;
                              setState(() {
                                width =
                                    (saved + event.globalPosition.dx - start!)
                                        .clamp(210.0, 380.0);
                                motion.value = target;
                              });
                            },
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
