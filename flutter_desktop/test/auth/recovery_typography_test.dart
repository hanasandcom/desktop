import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('recovery code digits use tabular figures', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Forgot password?'));
    await tester.pumpAndSettle();

    final usernameField = find.byType(TextField).first;
    expect(tester.getSize(usernameField).height, 48);
    expect(tester.widget<TextField>(usernameField).style?.fontSize, 10);
    expect(
        tester.widget<TextField>(usernameField).decoration?.hintStyle?.fontSize,
        10);
    expect(
        tester
            .getSize(find.descendant(
                of: usernameField, matching: find.byType(InputDecorator)))
            .height,
        48);

    final sendCode = find.widgetWithText(OutlinedButton, 'Send code');
    expect(tester.getSize(sendCode).height, 40);
    final editable = tester.element(find.descendant(
        of: usernameField, matching: find.byType(EditableText)));
    final box = InputDecorator.containerOf(editable)!;
    expect(box.size.height, 48);
    expect(box.localToGlobal(box.size.center(Offset.zero)).dy,
        closeTo(tester.getCenter(sendCode).dy, .5));

    await tester.enterText(find.byKey(const ValueKey('recovery-code')), '12');
    await tester.pump();

    final digits = tester.widgetList<Text>(find.byWidgetPredicate(
      (widget) => widget is Text && (widget.data == '1' || widget.data == '2'),
    ));
    expect(digits, hasLength(2));
    for (final digit in digits) {
      expect(
        digit.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    }
  });
}
