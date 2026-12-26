import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:hanasand_desktop/public/support_discord.dart';

const code = '1234567890ABCDEF';

class FakeSession extends Fake implements DesktopSession {
  final response = Completer<Object?>();
  int calls = 0;
  @override
  Future<Object?> postJson(String path, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    expect(path, 'support/discord/link-code');
    expect(body, isEmpty);
    calls++;
    return response.future;
  }
}

void main() {
  test('accept only current short-lived codes from Support', () {
    expect(desktopApiHost('support/discord/link-code', cdn: false),
        'support.hanasand.com');
    final now = DateTime.utc(2026);
    Object read(String value, int seconds) => parseDiscordCode({
          'code': value,
          'expiresAt': now.add(Duration(seconds: seconds)).toIso8601String()
        }, now);
    expect(read(code, 600), isNotNull);
    for (final seconds in [0, 601]) {
      expect(() => read(code, seconds), throwsFormatException);
    }
    for (final invalid in [code.toLowerCase(), 'X$code', code.substring(1)]) {
      expect(() => read(invalid, 60), throwsFormatException);
    }
  });
  for (final switchAccount in [false, true]) {
    testWidgets(
        'expire the link and ignore stale responses, switch=$switchAccount',
        (t) async {
      final session = FakeSession();
      Future<void> show(FakeSession s) => t.pumpWidget(MaterialApp(
          home: Scaffold(body: DiscordLink(key: ObjectKey(s), session: s))));
      await show(session);
      expect(session.calls, 0);
      await t.tap(find.text('Connect Discord'));
      await t.pump();
      expect(session.calls, 1);
      if (switchAccount) await show(FakeSession());
      session.response.complete({
        'code': code,
        'expiresAt': DateTime.now()
            .toUtc()
            .add(const Duration(minutes: 1))
            .toIso8601String()
      });
      await t.pumpAndSettle();
      expect(find.text(code), switchAccount ? findsNothing : findsOneWidget);
      await t.pump(const Duration(minutes: 2));
      expect(find.text(code), findsNothing);
    });
  }
}
