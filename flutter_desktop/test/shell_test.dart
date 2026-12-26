import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hanasand_desktop/main.dart';

void main() {
  testWidgets('Language and theme update the shell without signing in',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(DesktopApp(prefs));
    await tester.pumpAndSettle();
    expect(find.text('Documents'), findsOneWidget);
    expect(find.text('Mail'), findsNothing);
    await tester.tap(find.text('Norsk'));
    await tester.pumpAndSettle();
    expect(find.text('Dokumenter'), findsOneWidget);
    expect(find.text('Logg inn'), findsOneWidget);
    await tester.tap(find.text('Lys'));
    await tester.pumpAndSettle();
    expect(prefs.getString('theme'), 'Light');
    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();
    expect(find.text('Documentos'), findsOneWidget);
    expect(prefs.getString('language'), 'es');
  });
}
