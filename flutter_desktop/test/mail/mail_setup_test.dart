import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/mail/mail_pane.dart';
import 'mail_pane_test.dart';

class SetupFixture extends MailFixture {
  bool mismatch = false;
  bool timeout = false;
  final deletes = <(String, Map<String, String>)>[];
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    final result = await super.getJson(path, query: query) as Json;
    return {
      ...result,
      if (mismatch) 'actor': {'id': 'other'},
      'mailboxAddress': 'demo@example.invalid',
      'settings': {
        'host': 'mail.example.invalid',
        'imapPort': 993,
        'smtpPort': 465
      },
      'health': {
        'status': 'online',
        'queueDepth': 0,
        'smtpBannerLatencyMs': 24,
        'checkedAt': '2026-12-23T12:00:00',
        'checks': [
          {'label': 'IMAP', 'status': 'online'}
        ]
      },
      'filters': [
        {
          'user_id': 'demo',
          'id': 7,
          'name': 'Receipts',
          'enabled': true,
          'criteria': {'field': 'subject', 'contains': 'Invoice'},
          'action': {'type': 'move', 'mailboxName': 'Finance'}
        },
        {'user_id': 'other', 'id': 8, 'name': 'Do not display'}
      ]
    };
  }

  @override
  Future<Object?> postJson(String path, Json body,
      {String? idempotencyKey}) async {
    posts.add((path, body, idempotencyKey));
    if (timeout) throw StateError('unknown outcome');
    return {...body, 'id': 9, 'user_id': userId};
  }

  @override
  Future<Object?> deleteJson(String path,
      {Map<String, String> query = const {}}) async {
    deletes.add((path, query));
    return {'ok': true};
  }
}

Future<void> click(WidgetTester t, Finder target) async {
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<SetupFixture> openSetup(WidgetTester t, {bool mismatch = false}) async {
  final f = SetupFixture();
  await t.pumpWidget(MaterialApp(home: Scaffold(body: MailPane(session: f))));
  await t.pumpAndSettle();
  f.mismatch = mismatch;
  await click(t, find.byTooltip('Mailboxes'));
  await click(t, find.text('Mail setup'));
  return f;
}

Future<void> fill(WidgetTester t) async {
  await click(t, find.byTooltip('Add rule'));
  expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  for (final entry in ['News', 'Digest', 'Reading'].indexed) {
    await t.enterText(find.byType(TextField).at(entry.$1), entry.$2);
  }
  await t.pumpAndSettle();
}

void main() {
  testWidgets('mail settings and explicit removal stay scoped', (t) async {
    final f = await openSetup(t);
    expect(find.text('mail.example.invalid:993'), findsOneWidget);
    expect(find.text('Do not display'), findsNothing);
    await click(t, find.byTooltip('Delete rule'));
    expect(f.deletes, isEmpty);
    await click(t, find.text('Delete rule'));
    expect(f.deletes.single.$1, 'mail/filters/7');
    expect(f.deletes.single.$2, {'mailboxUser': 'demo'});
    expect(find.text('Receipts'), findsNothing);
    await click(t, find.byTooltip('Back'));
    expect(find.text('First demo'), findsOneWidget);
  });
  testWidgets('create a move rule only with complete input', (t) async {
    final f = await openSetup(t);
    await fill(t);
    await click(t, find.byType(FilledButton));
    expect(f.posts.single.$1, 'mail/filters');
    expect(f.posts.single.$2, {
      'mailboxUser': 'demo',
      'enabled': true,
      'name': 'News',
      'criteria': {'field': 'subject', 'contains': 'Digest'},
      'action': {'type': 'move', 'mailboxName': 'Reading', 'markRead': false}
    });
    expect(find.text('News'), findsOneWidget);
  });
  testWidgets('wrong account cannot expose rules or connection details',
      (t) async {
    final f = await openSetup(t, mismatch: true);
    expect(find.text('Receipts'), findsNothing);
    expect(find.byTooltip('Add rule'), findsNothing);
    f.mismatch = false;
    await click(t, find.text('Reload rules'));
    expect(find.text('Receipts'), findsOneWidget);
  });
  testWidgets(
      'uncertain write requires explicit refresh and preserves the draft',
      (t) async {
    final f = await openSetup(t);
    f.timeout = true;
    await fill(t);
    await click(t, find.byType(FilledButton));
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await click(t, find.text('Reload rules'));
    expect(find.text('Digest'), findsOneWidget);
    expect(f.posts, hasLength(1));
  });
}
