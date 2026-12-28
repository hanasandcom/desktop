import 'package:flutter/services.dart';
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
  Completer<Object?>? translation;
  Completer<Object?>? pendingSend;
  Completer<Object?>? pendingReader;
  Completer<Object?>? pendingSearch;
  final reminders = <Json>[];
  final completed = <String>[];
  final mine = <String>[];
  Completer<Object?>? pendingReaction;
  bool wrongScope = false, rejectAction = false;
  List<String> messageIds = ['<fixture@example.invalid>'];
  List<Json> replyTo = [];
  String mailboxAddress = 'demo@example.invalid';
  Json extraHeaders = {};

  MailFixture({this.userId = 'demo', this.allowSend = true});

  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    calls.add((path, query));
    if (path == 'mail/reminders') return {'reminders': reminders};
    if (path == 'mail/message/a/reactions') return {'counts': {}, 'mine': mine};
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
        if (wrongScope) 'mailboxUser': 'other',
        'messages': [message('a', 'Duplicate'), message('b', 'Older message')]
      };
    final folder = query['mailboxId'] ?? 'inbox';
    final id = query['messageId'];
    if (id != null && pendingReader != null) return pendingReader!.future;
    return {
      'actor': {'id': userId, 'canSend': allowSend},
      'mailboxAddress': mailboxAddress,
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
          'messageId': messageIds,
          'replyTo': replyTo,
          ...extraHeaders,
          'htmlBody':
              '<script>hidden()</script><p>Safe text</p><img src="https://example.invalid/pixel">',
          'attachments': [
            {'name': 'fixture.txt', 'blobId': 'blob', 'size': 1}
          ],
        },
    };
  }

  @override
  Future<Object?> deleteJson(String path,
      {Map<String, String> query = const {}}) async {
    completed.add(path);
    reminders.removeWhere((row) => path == 'mail/reminders/${row["id"]}');
    return {'ok': true};
  }

  @override
  Future<Object?> postJson(String path, Json body,
      {String? idempotencyKey}) async {
    posts.add((path, body, idempotencyKey));
    if (path == 'mail/message/a/translate') {
      return translation?.future ?? {'translated': 'Texto seguro'};
    }
    if (path == 'mail/reminders') {
      reminders.add({
        'id': '13',
        'messageId': body['messageId'],
        'subject': 'Remember this',
        'sender': 'Alex'
      });
      return {'reminder': reminders.last};
    }
    if (path == 'mail/message/a/reactions') {
      if (pendingReaction != null) return pendingReaction!.future;
      return {'ok': true, 'sent': true, 'emoji': body['emoji']};
    }
    if (path == 'mail/send') {
      if (pendingSend != null) return pendingSend!.future;
      return {
        'ok': true,
        'mailboxUser': body['mailboxUser'],
        'sentMailboxId': null,
        'sentMessageId': null,
      };
    }
    if (path.endsWith('/action')) return {'ok': !rejectAction};
    return {'ok': true};
  }
}

Widget inbox(MailFixture session,
        {String language = 'en', double width = 640, Json? target}) =>
    MaterialApp(
      supportedLocales: const [Locale('en'), Locale('nb'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      locale: Locale(language),
      home: Scaffold(
          body: SizedBox(
              width: width, child: MailPane(session: session, target: target))),
    );

void main() {
  testWidgets(
      'Inbox navigation takes focus from sidebar but leaves search editing alone',
      (t) async {
    final s = MailFixture();
    bool opened = false;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (context, set) => Row(children: [
                      TextButton(
                          autofocus: true,
                          onPressed: () => set(() => opened = true),
                          child: const Text('Mail')),
                      if (opened) Expanded(child: MailPane(session: s))
                    ])))));
    await t.pumpAndSettle();
    await t.tap(find.text('Mail'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(find.byTooltip('Clear selection'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Search mail'));
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(TextField)).height, closeTo(20, 1));
    expect(find.byTooltip('Clear'), findsNothing);
    expect(find.byTooltip('Close search'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'test');
    await t.pump();
    expect(find.byTooltip('Clear'), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.byTooltip('Clear selection'), findsNothing);
    expect(s.posts, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('List keys move, select visible mail, open and return',
      (t) async {
    final s = MailFixture();
    await t.pumpWidget(inbox(s));
    await t.pumpAndSettle();
    await t.tap(find.text('Load older messages'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(s.calls.any((call) => call.$2['messageId'] == 'b'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(find.byTooltip('Deselect message'), findsOneWidget);
    expect(find.byTooltip('Select message'), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.byTooltip('Deselect message'), findsNWidgets(2));
    expect(find.byTooltip('Select message'), findsNothing);
    expect(s.posts, isEmpty);
  });

  testWidgets(
      'pending and unmatched search stay distinct from an empty mailbox',
      (t) async {
    final session = MailFixture()..pendingSearch = Completer<Object?>();
    await t.pumpWidget(inbox(session, width: 320));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Search mail'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'Receipt');
    await t.pump(const Duration(milliseconds: 350));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('No messages'), findsNothing);
    session.pendingSearch!.complete({'messages': []});
    await t.pumpAndSettle();
    expect(find.text('No matching mail'), findsOneWidget);
    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
    await t.enterText(find.byType(TextField), '');
    await t.pumpAndSettle();
    expect(find.text('First demo'), findsOneWidget);
    expect(find.text('No matching mail'), findsNothing);
  });

  testWidgets(
      'chat opens only the requested mailbox and message, including on retry',
      (t) async {
    final session = MailFixture()..wrongScope = true;
    const target = {
      'mailboxUser': 'demo',
      'mailboxId': 'inbox',
      'messageId': 'a'
    };
    await t.pumpWidget(inbox(session, target: target));
    await t.pumpAndSettle();
    expect(session.calls.single.$1, 'mail/overview');
    expect(session.calls.single.$2, target);
    expect(find.text('Safe text'), findsNothing);
    session.wrongScope = false;
    await t.tap(find.text('Could not load mail. Retry'));
    await t.pumpAndSettle();
    expect(session.calls[1].$2, target);
    expect(find.text('Safe text'), findsOneWidget);
    expect(session.posts, isEmpty);
  });

  Future<void> translate(WidgetTester t, MailFixture session) async {
    await t.pumpWidget(inbox(session, width: 330));
    await t.pumpAndSettle();
    await t.tap(find.text('First demo'));
    await t.pumpAndSettle();
    expect(session.posts, isEmpty);
    await t.tap(find.byTooltip('Translate with AI'));
    await t.pumpAndSettle();
    await t.tap(find.text('Español'));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    expect(session.posts.single.$1, 'mail/message/a/translate');
    expect(session.posts.single.$2, {'mailboxUser': 'demo', 'language': 'es'});
  }

  testWidgets('translation is scoped, opt-in and reversible', (t) async {
    await translate(t, MailFixture());
    expect(find.text('Texto seguro'), findsOneWidget);
    await t.tap(find.text('Show original'));
    await t.pumpAndSettle();
    expect(find.text('Safe text'), findsOneWidget);
  });
  testWidgets('translation error keeps the source available and permits retry',
      (t) async {
    final session = MailFixture()..translation = Completer<Object?>();
    await translate(t, session);
    session.translation!.completeError(const SessionFailure(413));
    await t.pumpAndSettle();
    expect(find.text('Message too long to translate.'), findsOneWidget);
    expect(find.text('Safe text'), findsOneWidget);
    session.translation = null;
    await t.tap(find.byTooltip('Translate with AI'));
    await t.pumpAndSettle();
    await t.tap(find.text('Español'));
    await t.pumpAndSettle();
    expect(find.text('Texto seguro'), findsOneWidget);
  });
  testWidgets('late translation cannot replace another message', (t) async {
    final session = MailFixture()..translation = Completer<Object?>();
    await translate(t, session);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await t.tap(find.text('First demo'));
    await t.pumpAndSettle();
    session.translation!.complete({'translated': 'Stale'});
    await t.pumpAndSettle();
    expect(find.text('Stale'), findsNothing);
    expect(find.text('Safe text'), findsOneWidget);
  });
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
    await tester.tap(find.byTooltip('Select message').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Archive'));
    await tester.pumpAndSettle();
    expect(session.posts.single.$1, 'mail/message/a/action');
    expect(
        session.posts.single.$2, {'action': 'archive', 'mailboxUser': 'demo'});
    expect(find.text('Older message'), findsOneWidget);
    expect(find.text('First demo'), findsNothing);
  });

  for (final width in [320.0, 760.0]) {
    testWidgets('Mail filters at $width switch without refetching',
        (tester) async {
      final session = MailFixture();
      await tester.pumpWidget(inbox(session, width: width));
      await tester.pumpAndSettle();
      expect(find.text('Alex <alex@example.invalid>'), findsWidgets);
      final before = session.calls.length;
      for (final label in ['Starred', 'Unread', 'All']) {
        if (width == 320) {
          await tester.tap(find.byTooltip('Filter'));
          await tester.pumpAndSettle();
        } else {
          expect(find.byTooltip('Filter'), findsNothing);
        }
        final target = width == 320
            ? find.ancestor(
                of: find.text(label),
                matching: find.byWidgetPredicate(
                    (widget) => widget is CheckedPopupMenuItem))
            : find.widgetWithText(TextButton, label);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(find.text('First demo'),
            label == 'Starred' ? findsNothing : findsOneWidget);
        expect(find.text('No matching mail'),
            label == 'Starred' ? findsOneWidget : findsNothing);
        expect(session.calls.length, before);
      }
    });
  }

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

  Future<void> reader(WidgetTester tester, MailFixture session) async {
    await tester.pumpWidget(inbox(session, width: 330));
    await tester.pumpAndSettle();
    await tester.tap(find.text('First demo'));
    await tester.pumpAndSettle();
  }

  Future<void> action(WidgetTester tester, String tooltip) async {
    await tester.tap(find.byTooltip(tooltip));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Reply all honors the selected mailbox and only visible recipients',
      (t) async {
    final session = MailFixture()
      ..mailboxAddress = 'team@example.invalid'
      ..replyTo = [
        {'email': 'reply@example.invalid'}
      ]
      ..extraHeaders = {
        'to': [
          {'email': 'TEAM@example.invalid'},
          {'email': 'demo@example.invalid'}
        ],
        'cc': [
          {'email': 'Demo@example.invalid'},
          {'email': 'copy@example.invalid'},
          {'email': 'bad@example.invalid,secret@example.invalid'}
        ],
        'bcc': [
          {'email': 'hidden@example.invalid'}
        ],
        'subject': 'RE: Meeting'
      };
    await reader(t, session);
    await action(t, 'Reply all');
    String field(String name) =>
        t.widget<TextField>(find.byKey(ValueKey(name))).controller!.text;
    expect(field('to'),
        'reply@example.invalid, demo@example.invalid, copy@example.invalid');
    expect(field('subject'), 'RE: Meeting');
    expect(field('bcc'), isEmpty);
    expect(field('cc'), isEmpty);
    await action(t, 'Save draft');
    await action(t, 'Reply all');
    expect(find.text('Finish your draft first'), findsOneWidget);
    expect(session.posts, isEmpty);
    expect(t.takeException(), isNull);
  });
  testWidgets('Missing mailbox address leaves individual replies available',
      (t) async {
    final session = MailFixture()..mailboxAddress = '';
    await reader(t, session);
    expect(find.byTooltip('Reply all'), findsNothing);
    await action(t, 'Reply');
    expect(
        t.widget<TextField>(find.byKey(const ValueKey('to'))).controller!.text,
        'alex@example.invalid');
    expect(session.posts, isEmpty);
  });
  testWidgets('reminders open their scoped message and complete by safe ID',
      (tester) async {
    final session = MailFixture();
    session.reminders
        .add({'id': '../bad', 'messageId': 'b', 'subject': 'Bad row'});
    await reader(tester, session);
    await action(tester, 'Add reminder');
    expect(session.posts.single.$1, 'mail/reminders');
    expect(session.posts.single.$2, {'mailboxUser': 'demo', 'messageId': 'a'});
    await action(tester, 'Back');
    await action(tester, 'Reminders');
    expect(session.calls.last.$2, {'mailboxUser': 'demo'});
    expect(find.text('Bad row'), findsNothing);
    await tester.tap(find.text('Remember this'));
    await tester.pumpAndSettle();
    expect(session.calls.last.$2,
        {'mailboxUser': 'demo', 'mailboxId': 'inbox', 'messageId': 'a'});
    await action(tester, 'Back');
    await action(tester, 'Done');
    expect(session.completed, ['mail/reminders/13']);
    expect(find.text('No reminders'), findsOneWidget);
  });

  testWidgets(
      'an explicit reaction makes one threaded request even on double click',
      (tester) async {
    final session = MailFixture()..pendingReaction = Completer<Object?>();
    await reader(tester, session);
    await action(tester, 'React by email');
    expect(
        find.text(
            'Choosing an emoji sends an email reply to alex@example.invalid.'),
        findsOneWidget);
    expect(session.posts, isEmpty);
    final thumb = find.byKey(const ValueKey('reaction-👍'));
    await tester.tap(thumb);
    await tester.tap(thumb);
    expect(session.posts.single.$1, 'mail/message/a/reactions');
    expect(session.posts.single.$2, {'mailboxUser': 'demo', 'emoji': '👍'});
    expect(session.posts.single.$3, '2e19abb5-5da9-8b7d-9b57-968670d04c16');
    session.pendingReaction!
        .complete({'ok': true, 'sent': true, 'emoji': '👍'});
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(thumb).onPressed, isNull);
  });

  testWidgets(
      'previous replies disabled, ambiguous receipt retries reuse the same key',
      (tester) async {
    final session = MailFixture()
      ..pendingReaction = Completer<Object?>()
      ..mine.add('🙏');
    await reader(tester, session);
    await action(tester, 'React by email');
    expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('reaction-🙏')))
            .onPressed,
        isNull);
    final thumb = find.byKey(const ValueKey('reaction-👍'));
    await tester.tap(thumb);
    session.pendingReaction!
        .complete({'ok': true, 'sent': false, 'emoji': '👍'});
    await tester.pumpAndSettle();
    expect(find.textContaining('Reply not confirmed'), findsOneWidget);
    session.pendingReaction = null;
    await tester.tap(thumb);
    await tester.pumpAndSettle();
    expect(session.posts.length, 2);
    expect(session.posts.first.$3, session.posts.last.$3);
    expect(find.textContaining('Reply not confirmed'), findsNothing);
  });

  testWidgets('read-only mailbox cannot send a reaction', (tester) async {
    final session = MailFixture(allowSend: false);
    await reader(tester, session);
    await action(tester, 'React by email');
    expect(find.byKey(const ValueKey('reaction-👍')), findsNothing);
    expect(session.posts, isEmpty);
  });

  testWidgets('initial and paged responses must match the requested owner',
      (tester) async {
    final session = MailFixture()..wrongScope = true;
    await tester.pumpWidget(inbox(session));
    await tester.pumpAndSettle();
    expect(find.text('First demo'), findsNothing);
    session.wrongScope = false;
    await tester.tap(find.text('Could not load mail. Retry'));
    await tester.pumpAndSettle();
    expect(find.text('First demo'), findsOneWidget);
    session.wrongScope = true;
    await tester.tap(find.text('Load older messages'));
    await tester.pumpAndSettle();
    expect(find.text('Older message'), findsNothing);
    expect(find.text('First demo'), findsOneWidget);
    expect(find.text('Could not load mail. Retry'), findsOneWidget);
  });

  testWidgets('failed archive receipt retains the message and selection',
      (tester) async {
    final session = MailFixture()..rejectAction = true;
    await tester.pumpWidget(inbox(session));
    await tester.pumpAndSettle();
    await action(tester, 'Select message');
    await action(tester, 'Archive');
    expect(find.text('Mail action failed'), findsOneWidget);
    expect(find.text('First demo'), findsOneWidget);
    expect(find.byTooltip('Clear selection'), findsOneWidget);
  });

  testWidgets('send requires an affirmative receipt for this mailbox',
      (tester) async {
    final session = MailFixture()..pendingSend = Completer<Object?>();
    await tester.pumpWidget(inbox(session));
    await tester.pumpAndSettle();
    await action(tester, 'Compose');
    await tester.enterText(
        find.byKey(const ValueKey('to')), 'qa@example.invalid');
    await tester.enterText(find.byKey(const ValueKey('subject')), 'Keep me');
    for (final receipt in [
      {'ok': true, 'mailboxUser': 'other'},
      {'ok': false, 'mailboxUser': 'demo'},
    ]) {
      await tester.tap(find.text('Send'));
      session.pendingSend!.complete(receipt);
      await tester.pumpAndSettle();
      expect(find.textContaining('Delivery not confirmed'), findsOneWidget);
      expect(find.text('Keep me'), findsOneWidget);
      session.pendingSend = Completer<Object?>();
    }
    expect(session.posts.first.$3, session.posts.last.$3);
    expect(session.posts.first.$2, {
      'mailboxUser': 'demo',
      'to': 'qa@example.invalid',
      'subject': 'Keep me',
      'cc': '',
      'bcc': '',
      'textBody': '',
      'attachments': [],
    });
  });

  testWidgets('a reaction needs the original Internet Message-ID',
      (tester) async {
    final session = MailFixture()..messageIds = [];
    await reader(tester, session);
    await action(tester, 'React by email');
    expect(find.byKey(const ValueKey('reaction-👍')), findsNothing);
    expect(session.calls.last.$1, 'mail/overview');
    expect(session.posts, isEmpty);
  });

  testWidgets('reply disclosure uses only the first server reply destination',
      (tester) async {
    final session = MailFixture()
      ..messageIds = ['bare@example.invalid']
      ..replyTo = [
        {'email': 'first@example.invalid'},
        {'email': 'second@example.invalid'},
      ];
    await reader(tester, session);
    await action(tester, 'React by email');
    expect(
        find.text(
            'Choosing an emoji sends an email reply to first@example.invalid.'),
        findsOneWidget);
    expect(find.textContaining('second@example.invalid'), findsNothing);
    expect(session.posts, isEmpty);
  });
}
