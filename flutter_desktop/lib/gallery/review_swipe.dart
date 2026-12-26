import 'dart:math' as math;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import '../desktop_theme.dart';

// 377-DevicePhotoReviewNativePanel.swift, DevicePhotoReviewSwipe.
bool? reviewDecision(Offset translation) {
  final distance = translation.dx.abs();
  if (distance <= 110 || distance <= translation.dy.abs()) return null;
  return translation.dx > 0;
}

class ReviewSwipe extends StatefulWidget {
  const ReviewSwipe({super.key, required this.child, required this.onDecision});
  final Widget child;
  final ValueChanged<bool> onDecision;
  @override
  State<ReviewSwipe> createState() => _ReviewSwipeState();
}

class _ReviewSwipeState extends State<ReviewSwipe>
    with SingleTickerProviderStateMixin {
  final zoom = TransformationController();
  final pointers = <int>{};
  Offset? origin;
  bool tracking = false;
  Offset delta = Offset.zero;
  late final snap = AnimationController.unbounded(vsync: this, value: 1);

  @override
  void dispose() {
    zoom.dispose();
    snap.dispose();
    super.dispose();
  }

  void reset() {
    origin = null;
    tracking = false;
    if (delta == Offset.zero) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      snap.value = 0;
    } else {
      snap.animateWith(SpringSimulation(
          SpringDescription.withDurationAndBounce(
              duration: const Duration(milliseconds: 180), bounce: 0.15),
          snap.value,
          0,
          0));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DesktopTheme.of(context);
    return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          pointers.add(e.pointer);
          if (pointers.length != 1 ||
              e.buttons != 1 ||
              zoom.value.getMaxScaleOnAxis() > 1) {
            reset();
            return;
          }
          origin = e.position;
        },
        onPointerMove: (e) {
          if (origin == null) return;
          if (zoom.value.getMaxScaleOnAxis() > 1 || e.buttons != 1) {
            reset();
            return;
          }
          final movement = e.position - origin!;
          if (!tracking && movement.distance < 12) return;
          tracking = true;
          delta = movement;
          snap.value = 1;
        },
        onPointerCancel: (e) {
          pointers.remove(e.pointer);
          reset();
        },
        onPointerUp: (e) {
          pointers.remove(e.pointer);
          if (origin == null) return;
          final decision =
              tracking ? reviewDecision(e.position - origin!) : null;
          reset();
          if (decision != null && zoom.value.getMaxScaleOnAxis() <= 1)
            widget.onDecision(decision);
        },
        child: AnimatedBuilder(
            animation: snap,
            builder: (_, child) {
              final d = delta * snap.value;
              return Transform.rotate(
                  angle: (d.dx / 22).clamp(-10, 10) * math.pi / 180,
                  child: Transform.translate(
                      offset: Offset(d.dx, d.dy * .15), child: child));
            },
            child: Container(
                padding: const EdgeInsets.all(12),
                decoration: ShapeDecoration(
                    color: palette.cardRaised,
                    shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: palette.divider))),
                child: InteractiveViewer(
                    transformationController: zoom,
                    maxScale: 6,
                    child: widget.child))));
  }
}
