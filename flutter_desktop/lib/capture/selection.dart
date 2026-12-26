import 'dart:ui';

/// Pointer coordinates are local to the screenshot as displayed on screen.
class CaptureSelection {
  CaptureSelection(this.bounds);

  final Rect bounds;
  Rect? region;
  Offset? _anchor;
  Rect? _initial;
  AlignmentHandle? _handle;

  void begin(Offset position, {double handleRadius = 7}) {
    _anchor = _clamp(position);
    _initial = region;
    final selected = region;
    _handle = selected == null
        ? null
        : AlignmentHandle.hit(selected, position, handleRadius);
    if (_handle == null && !(selected?.contains(position) ?? false)) {
      _initial = null;
      region = null;
    }
  }

  void update(Offset position) {
    final anchor = _anchor;
    if (anchor == null) return;
    final point = _clamp(position);
    final initial = _initial;
    final handle = _handle;
    if (initial == null) {
      region = Rect.fromPoints(anchor, point);
    } else if (handle == null) {
      final delta = point - anchor;
      region = initial.shift(Offset(
        delta.dx
            .clamp(bounds.left - initial.left, bounds.right - initial.right),
        delta.dy
            .clamp(bounds.top - initial.top, bounds.bottom - initial.bottom),
      ));
    } else {
      region = handle.resize(initial, point);
    }
  }

  Rect? finish({double minimumSide = 2}) {
    _anchor = null;
    _initial = null;
    _handle = null;
    final selected = region;
    if (selected == null ||
        selected.width < minimumSide ||
        selected.height < minimumSide) {
      region = null;
    }
    return region;
  }

  Offset _clamp(Offset point) => Offset(
        point.dx.clamp(bounds.left, bounds.right),
        point.dy.clamp(bounds.top, bounds.bottom),
      );
}

enum AlignmentHandle {
  topLeft(-1, -1),
  top(0, -1),
  topRight(1, -1),
  left(-1, 0),
  right(1, 0),
  bottomLeft(-1, 1),
  bottom(0, 1),
  bottomRight(1, 1);

  const AlignmentHandle(this.x, this.y);

  final int x;
  final int y;

  Offset center(Rect rect) => Offset(
        x < 0 ? rect.left : (x > 0 ? rect.right : rect.center.dx),
        y < 0 ? rect.top : (y > 0 ? rect.bottom : rect.center.dy),
      );

  static AlignmentHandle? hit(Rect rect, Offset point, double radius) {
    AlignmentHandle? result;
    var closest = radius * radius;
    for (final handle in values) {
      final distance = (handle.center(rect) - point).distanceSquared;
      if (distance <= closest) {
        closest = distance;
        result = handle;
      }
    }
    return result;
  }

  Rect resize(Rect initial, Offset point) => Rect.fromPoints(
        Offset(x < 0 ? point.dx : initial.left, y < 0 ? point.dy : initial.top),
        Offset(x > 0 ? point.dx : initial.right,
            y > 0 ? point.dy : initial.bottom),
      );
}
