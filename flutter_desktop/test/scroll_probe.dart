import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hanasand_desktop/main.dart';

// Run with both review defines and HANASAND_SCROLL_PROBE=navigation-sidebar.
// Keep these points synchronized with scripts/profile-scroll-linux.sh.
void main() {
  for (final (route, point) in [
    if (Platform.environment['HANASAND_SCROLL_PROBE'] == 'gallery-library')
      ('top-gallery', const Offset(720, 440))
    else
      ('top-mail', const Offset(180, 440)),
    ('chat-history-scrolled', const Offset(180, 440)),
    ('vm-inventory', const Offset(620, 440)),
    ('chat-vm-targets', const Offset(620, 500)),
  ]) {
    testWidgets('profile pointer reaches a scrolling viewport on $route',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1080, 752);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(DesktopApp(prefs, visualReviewRoute: route));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      final positions = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .map((s) => s.position)
          .where((s) => s.hasContentDimensions && s.axis == Axis.vertical);
      final before = {
        for (final position in positions) position: position.pixels
      };
      await tester.dragFrom(
          point, Offset(0, route == "top-gallery" ? 150 : -150));
      await tester.pump();
      expect(before.entries.any((e) => (e.key.pixels - e.value).abs() >= 50),
          isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
