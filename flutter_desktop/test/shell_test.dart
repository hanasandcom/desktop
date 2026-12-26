import 'package:flutter/services.dart';
import 'package:hanasand_desktop/documents/documents_pane.dart';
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
  testWidgets(
      'Navigate opens only available sections and leaves modal focus intact',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Browse public tools'));
    await tester.pumpAndSettle();
    final mac = Theme.of(tester.element(find.byType(DesktopShell))).platform ==
        TargetPlatform.macOS;
    final modifier =
        mac ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    Future<void> navigate(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    await navigate(LogicalKeyboardKey.digit7);
    expect(find.byType(Preferences), findsOneWidget);
    await navigate(LogicalKeyboardKey.digit8);
    expect(find.byType(DocumentsPane), findsOneWidget);
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    await navigate(LogicalKeyboardKey.comma);
    expect(find.byType(CommandPalette), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(DocumentsPane), findsOneWidget);
    await navigate(LogicalKeyboardKey.comma);
    expect(find.byType(Preferences), findsOneWidget);
  });

  for (final width in [860.0, 1340.0]) {
    testWidgets('signed out form stays aligned at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      await tester
          .pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
      await tester.pumpAndSettle();
      final user = tester.getRect(find.byType(TextField).first);
      final password = tester.getRect(find.byType(TextField).last);
      final submit = tester.getRect(find.byType(FilledButton));
      expect(user.width, 408);
      expect(password.left, user.left);
      expect(submit.left, user.left);
      expect(submit.right, user.right);
      expect(find.text('Settings'), findsNothing);
      expect(find.text('Hanasand'), findsOneWidget);
      expect(submit.bottom, lessThan(720));
    });
  }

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
    expect(find.text('Documents'), findsNothing);
    expect(find.text('Mail'), findsNothing);
    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Norsk'));
    await tester.pumpAndSettle();
    expect(find.text('Dokumenter'), findsNothing);
    await tester.tap(find.text('Utseende og språk'));
    await tester.pumpAndSettle();
    expect(find.text('Logg inn'), findsOneWidget);
    await tester.tap(find.text('Lys'));
    await tester.pumpAndSettle();
    expect(prefs.getString('theme'), 'Light');
    await tester.tap(find.text('Utseende og språk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver herramientas públicas'));
    await tester.pumpAndSettle();
    expect(find.text('Documentos'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(prefs.getString('language'), 'es');
  });
}
