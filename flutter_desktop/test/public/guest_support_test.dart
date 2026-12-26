import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/public/guest_support.dart';
import 'package:hanasand_desktop/public/guest_support_pane.dart';
import 'package:hanasand_desktop/public/support.dart';

Map payload(String id) => {
      'id': id,
      'channel': 'ai',
      'status': 'open',
      'messages': [],
      'tickets': [
        {'id': id, 'subject': 'Previous'}
      ]
    };
void main() {
  test('guest identity rolls after 30 days without activity', () {
    final now = DateTime.utc(2026, 1, 1);
    final first = GuestSupport.renew(null, now);
    String token(String raw) => jsonDecode(raw)['token'];
    expect(token(first), matches(RegExp('^[a-f0-9]{64}\$')));
    final next = GuestSupport.renew(first, now.add(const Duration(days: 29)));
    expect(token(next), token(first));
    expect(token(GuestSupport.renew(next, now.add(const Duration(days: 31)))),
        token(first));
    expect(token(GuestSupport.renew(next, now.add(const Duration(days: 60)))),
        isNot(token(first)));
  });
  test('reject cross-thread reads, unconfirmed sends and invalid live tickets',
      () async {
    final id = submissionId();
    final client =
        GuestSupport((_, __) async => {...payload(id), 'accepted': false});
    await expectLater(client.load(submissionId()), throwsFormatException);
    await expectLater(
        client.send(id, 'hello', submissionId()), throwsFormatException);
    await expectLater(client.ticket(), throwsFormatException);
  });
  test('guest feedback includes version and four-star comment', () async {
    final id = submissionId();
    final client = GuestSupport((_, body) async {
      if (body == null)
        return {...payload(id), 'status': 'closed', 'resolution_version': 2};
      expect(body, {
        'action': 'feedback',
        'conversationId': id,
        'resolutionVersion': 2,
        'rating': 4,
        'comment': 'example'
      });
      return {'ok': true};
    });
    await client.feedback(await client.load(), ' example ', stars: 4);
  });
  for (final width in [320.0, 860.0, 1340.0]) {
    testWidgets('new guest chat isolates history and retries exactly at $width',
        (t) async {
      await t.binding.setSurfaceSize(Size(width, 720));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final old = submissionId();
      final writes = <Map>[];
      final client = GuestSupport((_, body) async {
        if (body == null) return payload(old);
        writes.add(body);
        return {
          ...payload(body['conversationId'] as String),
          'accepted': writes.length > 1
        };
      });
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: GuestSupportPane(open: () async => client, live: false))));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('New conversation'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'hello');
      await t.pumpAndSettle();
      await t.tap(find.text('Send message'));
      await t.pumpAndSettle();
      expect(find.text('hello'), findsOneWidget);
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(writes, hasLength(2));
      expect(writes.last, writes.first);
      expect(writes.first['conversationId'], isNot(old));
      expect(find.text('hello'), findsNothing);
    });
  }
}
