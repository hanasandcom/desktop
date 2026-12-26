import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hanasand_desktop/main.dart';

class LogoutFixture extends Fake implements DesktopSession {
  @override
  String get userId => 'demo';
  final pending = Completer<void>();
  int calls = 0;
  @override
  Future<void> logout() {
    calls++;
    return pending.future;
  }
}

void main() {
  testWidgets('Sign out clears local state before remote confirmation',
      (tester) async {
    final fixture = LogoutFixture();
    DesktopSession? current = fixture;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (_, update) => Preferences('Light', (_, __) {},
                    current, (value) => update(() => current = value))))));
    await tester.tap(find.text('Log out'));
    await tester.pump();
    expect(current, isNull);
    expect(fixture.calls, 1);
    expect(find.text('demo'), findsNothing);
    fixture.pending.completeError(const SessionFailure(503));
    await tester.pumpAndSettle();
    expect(find.textContaining('Signed out locally'), findsOneWidget);
  });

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
