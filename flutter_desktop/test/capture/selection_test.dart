import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/capture/selection.dart';

void main() {
  test('selection starts empty and supports dragging from any corner', () {
    final selection = CaptureSelection(const Rect.fromLTWH(0, 0, 200, 150));
    expect(selection.region, isNull);
    selection.begin(const Offset(160, 100));
    selection.update(const Offset(30, 25));
    expect(selection.finish(), const Rect.fromLTRB(30, 25, 160, 100));
    selection.begin(const Offset(80, 60));
    selection.update(const Offset(200, 150));
    expect(selection.finish(), const Rect.fromLTRB(70, 75, 200, 150));
    selection.begin(const Offset(135, 75));
    selection.update(const Offset(135, 50));
    expect(selection.finish(), const Rect.fromLTRB(70, 50, 200, 150));
    selection.begin(const Offset(20, 20));
    expect(selection.finish(), isNull);
  });
}
