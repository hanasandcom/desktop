import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/desktop_sidebar.dart';
import 'package:hanasand_desktop/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('sign-in exits the public shell and opens its standalone card',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Browse public tools'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSidebar), findsOneWidget);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.byType(DesktopSidebar), findsNothing);
    expect(find.byKey(const ValueKey('sign-in-card')), findsOneWidget);
  });
}
