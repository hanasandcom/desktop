import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/chat/chat_mail.dart';

typedef Json = Map<String, dynamic>;

void main() {
  const target = {
    'mailboxUser': 'demo',
    'mailboxId': 'inbox',
    'messageId': 'second'
  };
  const row = <String, dynamic>{
    ...target,
    'subject': 'Project update',
    'from': [
      {'name': 'Alex', 'email': 'alex@example.invalid', 'extra': 'private'}
    ],
    'receivedAt': '2026-01-01T10:20:00Z',
    'hasAttachment': true,
    'preview': 'Here is the file',
    'openTarget': {'pathname': 'https://private.invalid'},
    'toolDetail': 'private',
    'text': 'Dear team,\n\nPlease review.',
    'html': '<script>private</script>',
    'attachments': [
      {'name': 'project.pdf', 'size': -100, 'content': 'private'}
    ],
  };
  const message = {'kind': 'mail_message', 'data': row};
  final search = {
    'kind': 'mail_search_results',
    'data': {
      'results': [
        {...row, 'subject': 'Earlier update', 'messageId': 'first'},
        row
      ],
      'query': 'Project',
      'searchTruncated': true,
    }
  };

  test('mail replay rebuilds allowed fields and rejects malformed targets', () {
    for (final input in [search, message]) {
      final safe = safeMailArtifact(input);
      expect(safe, isNotNull);
      final saved = jsonEncode(safe);
      expect(saved, isNot(contains('private')));
      expect(saved, isNot(contains('openTarget')));
      expect(safeMailArtifact(jsonDecode(saved)), safe);
    }
    final data =
        safeMailArtifact({'type': 'mail_message', 'data': row})!['data'];
    expect(data['attachments'].first['size'], 0);
    expect(data['text'], row['text']);
    for (final bad in ['', null, 'a\nb', 'x' * 201, 42]) {
      expect(
          safeMailArtifact({
            'kind': 'mail_message',
            'data': {...row, 'mailboxUser': bad}
          }),
          isNull);
      final clean = safeMailArtifact({
        'kind': 'mail_search_results',
        'data': {
          'results': [
            {...row, 'mailboxId': bad}
          ]
        }
      })!;
      expect(clean['data']['results'], isEmpty);
    }
    expect(safeMailArtifact({'kind': 'tool', 'data': row}), isNull);
  });

  test('mail limits match the gateway', () {
    final data = safeMailArtifact({
      'kind': 'mail_message',
      'data': {
        ...row,
        'text': 'z' * 25000,
        'subject': 'x' * 500,
        'from': List.filled(12, {'name': 'a'}),
        'attachments': List.filled(38, {'name': 'demo', 'size': 1e12}),
      }
    })!['data'];
    expect(data['text'].length, 20000);
    expect(data['subject'].length, 300);
    expect(data['from'].length, 10);
    expect(data['attachments'].length, 30);
    expect(data['attachments'].first['size'], 1000000000);
    expect(
        safeMailArtifact({
          'kind': 'mail_search_results',
          'data': {'results': List.filled(30, row)}
        })!['data']['results']
            .length,
        20);
  });

  testWidgets(
      'search and full mail send just the selected target at compact width',
      (t) async {
    final events = <Json>[];
    for (final entry in [search, message]) {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SizedBox(width: 290, child: ChatMail(entry, events.add)))));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      if (entry == search) {
        expect(find.text('Here is the file'), findsNWidgets(2));
        await t.tap(find.text('Project update'));
      } else {
        expect(find.text('project.pdf'), findsOneWidget);
        expect(find.text('Dear team,\n\nPlease review.'), findsOneWidget);
        await t.tap(find.text('Open in Mail'));
      }
      expect(events.single, target);
      events.clear();
    }
  });

  testWidgets('read-only messages cannot navigate', (t) async {
    await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: ChatMail(message, null))));
    expect(find.text('Open in Mail'), findsNothing);
    expect(find.text('Project update'), findsOneWidget);
  });
}
