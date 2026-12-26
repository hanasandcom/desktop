import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/gallery/review_swipe.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Swift threshold is strictly over 110 and primarily horizontal', () {
    expect(reviewDecision(const Offset(110, 0)), isNull);
    expect(reviewDecision(const Offset(-111, 111)), isNull);
    expect(reviewDecision(const Offset(-111, 110)), isFalse);
    expect(reviewDecision(const Offset(111, 0)), isTrue);
  });
  for (final reduced in [true, false]) {
    testWidgets(
        'Review returns to center and ignores cancelled swipes, reduced motion $reduced',
        (t) async {
      final result = <bool>[];
      const photo = Key('photo');
      await t.pumpWidget(MaterialApp(
          home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Center(
                  child: ReviewSwipe(
                      onDecision: result.add,
                      child: const SizedBox(
                          key: photo, width: 300, height: 240))))));
      final center = t.getCenter(find.byKey(photo));
      final gesture = await t.startGesture(center);
      await gesture.moveBy(const Offset(90, 0));
      await t.pump();
      expect(t.getCenter(find.byKey(photo)).dx, greaterThan(center.dx + 80));
      await gesture.cancel();
      await t.pump();
      if (reduced) expect(t.getCenter(find.byKey(photo)), center);
      await t.pumpAndSettle();
      expect((t.getCenter(find.byKey(photo)) - center).distance, lessThan(.1));
      expect(result, isEmpty);
      await t.dragFrom(center, const Offset(140, 0));
      await t.pumpAndSettle();
      await t.dragFrom(center, const Offset(-140, 0));
      await t.pumpAndSettle();
      expect(result, [true, false]);
      final viewer =
          t.widget<InteractiveViewer>(find.byType(InteractiveViewer));
      viewer.transformationController!.value = Matrix4.diagonal3Values(2, 2, 1);
      await t.pump();
      await t.dragFrom(center, const Offset(-160, 0));
      await t.pumpAndSettle();
      expect(result, [true, false],
          reason: 'Panning a zoomed preview must not discard it');
    });
  }
}
