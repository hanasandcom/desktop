import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/mail/mail_pane.dart';
import 'package:hanasand_desktop/session.dart';

typedef Json = Map<String, dynamic>;

Json message(String id, String subject) => {
      'id': id,
      'subject': subject,
      'preview': 'Short preview',
      'from': [
        {'email': 'alex@example.invalid', 'name': 'Alex'}
      ],
      'to': [
        {'email': 'demo@example.invalid'}
      ],
      'isRead': false,
      'receivedAt': '2026-01-01T10:20:00Z',
    };

class MailFixture extends Fake implements DesktopSession {
  @override
  final String userId;
  @override
  String get organization => 'personal';
  final bool allowSend;
  final calls = <(String, Map<String, String>)>[];
  final posts = <(String, Json, String?)>[];
  Completer<Object?>? pendingSend;
  Completer<Object?>? pendingReader;
  Completer<Object?>? pendingSearch;
  bool wrongScope = false;

  MailFixture({this.userId = 'demo', this.allowSend = true});

  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    calls.add((path, query));
    if (path == 'mail/search') {
      if (pendingSearch != null) return pendingSearch!.future;
      return {
        'messages': [message('c', 'Search result')]
      };
    }
    if (path == 'mail/message/a/reputation')
      return {
        'messageId': 'a',
        'attachments': [
          {
            'blobId': 'blob',
            'reputation': {
              'provider': 'virustotal',
              'status': 'known',
              'flagged': 1
            }
          }
        ]
      };
    if (path != 'mail/overview') throw StateError('Unexpected fixture path');
    if (query['after'] == 'page2')
      return {
        'messages': [message('a', 'Duplicate'), message('b', 'Older message')]
      };
    final folder = query['mailboxId'] ?? 'inbox';
    final id = query['messageId'];
    if (id != null && pendingReader != null) return pendingReader!.future;
    return {
      'actor': {'id': userId, 'canSend': allowSend},
      'mailboxUser': wrongScope ? 'other' : userId,
      'selectedMailboxId': folder,
      'mailboxes': [
        {'id': 'inbox', 'name': 'Inbox', 'role': 'inbox'},
        {'id': 'sent', 'name': 'Sent folder', 'role': 'sent'}
      ],
      'messages': folder == 'sent'
          ? [message('sent', 'Sent example')]
          : [message('a', 'First $userId')],
      if (folder == 'inbox') 'nextCursor': 'page2',
      if (id != null)
        'selectedMessage': {
          ...message(id, 'Full message'),
          'htmlBody':
              '<script>hidden()</script><p>Safe text</p><img src="https://example.invalid/pixel">',
          'attachments': [
            {'name': 'fixture.txt', 'blobId': 'blob', 'size': 1}
          ],
        },
    };
  }

  @override
  Future<Object?> postJson(String path, Json body,
      {String? idempotencyKey}) async {
    posts.add((path, body, idempotencyKey));
    if (path == 'mail/send' && pendingSend != null) return pendingSend!.future;
    return {'ok': true};
  }
}

Widget inbox(MailFixture session,
        {String language = 'en', double width = 640}) =>
    MaterialApp(
      supportedLocales: const [Locale('en'), Locale('nb'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      locale: Locale(language),
      home: Scaffold(
          body: SizedBox(width: width, child: MailPane(session: session))),
    );

void main() {
  testWidgets('older mail is deduplicated, scoped and retained after reading',
      (tester) async {
    final session = MailFixture();
    await tester.pumpWidget(inbox(session, width: 330));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load older messages'));
    await tester.pumpAndSettle();
    expect(session.calls.last.$2,
        {'mailboxUser': 'demo', 'mailboxId': 'inbox', 'after': 'page2'});
    expect(find.text('Duplicate'), findsNothing);
    expect(find.text('First demo'), findsOneWidget);
    await tester.tap(find.text('First demo'));
    await tester.pumpAndSettle();
    expect(find.text('Safe text'), findsOneWidget);
    expect(find.textContaining('hidden()'), findsNothing);
    expect(session.calls.last.$2['messageId'], 'a');
    await tester.tap(find.byTooltip('Download'));
    await tester.pumpAndSettle();
    expect(find.textContaining('safety checks'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Older message'), findsOneWidget);
    expect(session.posts, isEmpty);
  });

  testWidgets('switching folders cancels stale search results', (tester) async {
    final session = MailFixture()..pendingSearch = Completer<Object?>();
    await tester.pumpWidget(inbox(session));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search mail'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'weekly');
    await tester.pump(const Duration(milliseconds: 300));
    expect(session.calls.last.$1, 'mail/search');
    expect(session.calls.last.$2,
        {'query': 'weekly', 'mailboxUser': 'demo', 'mailboxId': 'inbox'});
    await tester.tap(find.byTooltip('Mailboxes'));
    // Start the menu transition before advancing its clock. The pending search
    // animates continuously, so settling here would never finish.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(
        CheckedPopupMenuItem<(bool, String)>, 'Sent folder'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(session.calls.last.$2['mailboxId'], 'sent');
    session.pendingSearch!.complete({
      'messages': [message('old', 'Stale result')]
    });
    await tester.pumpAndSettle();
    expect(find.text('Sent example'), findsOneWidget);
    expect(find.text('Stale result'), findsNothing);
  });

  testWidgets(
      'unmount discards old reader and draft and denied mailbox cannot send',
      (tester) async {
    final first = MailFixture()..pendingReader = Completer<Object?>();
    await tester.pumpWidget(inbox(first));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Compose'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('subject')), 'Hidden draft');
    await tester.tap(find.byTooltip('Save draft'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('First demo'));
    await tester.pump();
    final second = MailFixture(userId: 'other', allowSend: false);
    await tester.pumpWidget(inbox(second));
    first.pendingReader!
        .complete({'selectedMessage': message('a', 'Old account')});
    await tester.pumpAndSettle();
    expect(find.text('Old account'), findsNothing);
    expect(find.text('Hidden draft'), findsNothing);
    expect(find.text('First other'), findsOneWidget);
    await tester.tap(find.byTooltip('Compose'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('to')), findsNothing);
    expect(first.posts, isEmpty);
    expect(second.posts, isEmpty);
  });

  testWidgets(
      'fake send rejects duplicate clicks and preserves retry key for identical draft',
      (tester) async {
    final session = MailFixture()..pendingSend = Completer<Object?>();
    await tester.pumpWidget(inbox(session));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Compose'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('to')), 'qa@example.invalid');
    await tester.enterText(find.byKey(const ValueKey('subject')), 'Synthetic');
    await tester.tap(find.text('Send'));
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(session.posts, hasLength(1));
    session.pendingSend!.completeError(const SessionFailure(503));
    await tester.pumpAndSettle();
    expect(find.textContaining('Delivery not confirmed'), findsOneWidget);
    session.pendingSend = null;
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(session.posts, hasLength(2));
    expect(session.posts.first.$1, 'mail/send');
    expect(session.posts.first.$2['mailboxUser'], 'demo');
    expect(session.posts.first.$3!.length, greaterThanOrEqualTo(16));
    expect(session.posts.last.$3, session.posts.first.$3);
    expect(find.text('Sent'), findsOneWidget);
  });

  testWidgets('reader ignores a mismatched mailbox response', (tester) async {
    final session = MailFixture();
    await tester.pumpWidget(inbox(session));
    await tester.pumpAndSettle();
    session.wrongScope = true;
    await tester.tap(find.text('First demo'));
    await tester.pumpAndSettle();
    expect(find.text('Safe text'), findsNothing);
    expect(find.text('Could not load mail. Retry'), findsOneWidget);
    expect(session.posts, isEmpty);
  });

  testWidgets('bulk archive only acts on selected message IDs', (tester) async {
    final session = MailFixture();
    await tester.pumpWidget(inbox(session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load older messages'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Select').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Archive'));
    await tester.pumpAndSettle();
    expect(session.posts.single.$1, 'mail/message/a/action');
    expect(
        session.posts.single.$2, {'action': 'archive', 'mailboxUser': 'demo'});
    expect(find.text('Older message'), findsOneWidget);
    expect(find.text('First demo'), findsNothing);
  });

  for (final language in ['nb', 'es']) {
    testWidgets('localized narrow inbox $language', (tester) async {
      final session = MailFixture();
      await tester.pumpWidget(inbox(session, language: language, width: 320));
      await tester.pumpAndSettle();
      expect(find.text(language == 'nb' ? 'Innboks' : 'Recibidos'),
          findsOneWidget);
      expect(find.byTooltip(language == 'nb' ? 'Skriv e-post' : 'Redactar'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
