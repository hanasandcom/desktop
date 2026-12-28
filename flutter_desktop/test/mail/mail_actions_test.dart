import 'dart:ui' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'mail_pane_test.dart';
import 'mail_setup_test.dart' show click;

class Partial extends MailFixture {
  @override
  Future<Object?> postJson(String path, Json body,
      {String? idempotencyKey}) async {
    rejectAction = path.contains('/b/');
    return super.postJson(path, body, idempotencyKey: idempotencyKey);
  }
}

class Mixed extends MailFixture {
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    final data = await super.getJson(path, query: query) as Json;
    return {
      ...data,
      'messages': [
        message('a', 'First demo'),
        {...message('b', 'Second demo'), 'isFlagged': true, 'isRead': true}
      ]
    };
  }
}

void main() {
  testWidgets(
      'Three-line Mail rows follow the Swift 66pt pitch including divider',
      (t) async {
    await t.pumpWidget(inbox(Mixed()));
    await t.pumpAndSettle();
    final first = t.getTopLeft(find.text('First demo'));
    final second = t.getTopLeft(find.text('Second demo'));
    expect(second.dy - first.dy, closeTo(66, 0.5));
    expect(t.takeException(), isNull);
  });

  testWidgets('uniform and mixed selections show applicable actions',
      (t) async {
    await t.pumpWidget(inbox(Mixed(), width: 320));
    await t.pumpAndSettle();
    await click(t, find.byTooltip('Select message').first);
    expect(find.byTooltip('Mark read'), findsOneWidget);
    expect(find.byTooltip('Mark unread'), findsOneWidget);
    final labels = [
      'Select all visible',
      'Clear selection',
      'Archive',
      'Mark read',
      'Mark unread',
      'More actions',
      'Move to trash'
    ];
    final centers =
        labels.map((label) => t.getCenter(find.byTooltip(label)).dx).toList();
    expect(centers, orderedEquals([...centers]..sort()));
    expect(t.getSize(find.byTooltip('Archive')), const Size.square(24));
    await click(t, find.byTooltip('More actions'));
    expect(find.text('Star'), findsOneWidget);
    expect(find.text('Unstar'), findsNothing);
    await t.tapAt(const Offset(1, 500));
    await t.pumpAndSettle();
    await click(t, find.byTooltip('Select all visible'));
    expect(find.byTooltip('Mark read'), findsOneWidget);
    expect(find.byTooltip('Mark unread'), findsOneWidget);
    await click(t, find.byTooltip('More actions'));
    expect(find.text('Star'), findsOneWidget);
    expect(find.text('Unstar'), findsOneWidget);
  });
  testWidgets('select visible rows and keep failed move selected', (t) async {
    final f = Partial();
    await t.pumpWidget(inbox(f, width: 320));
    await t.pumpAndSettle();
    await click(t, find.text('Load older messages'));
    await click(t, find.byTooltip('Select message').first);
    await click(t, find.byTooltip('Select all visible'));
    await click(t, find.byTooltip('More actions'));
    expect(find.text('Move to Inbox'), findsNothing);
    await click(t, find.text('Move to Sent folder'));
    expect(f.posts.map((p) => p.$1),
        ['mail/message/a/action', 'mail/message/b/action']);
    for (final p in f.posts) {
      expect(p.$2,
          {'mailboxUser': 'demo', 'action': 'move', 'targetMailboxId': 'sent'});
    }
    expect(find.text('First demo'), findsNothing);
    expect(find.text('Older message'), findsOneWidget);
    expect(find.byTooltip('Deselect message'), findsOneWidget);
  });
  testWidgets('secondary click affects the clicked message outside a selection',
      (t) async {
    final f = MailFixture();
    await t.pumpWidget(inbox(f));
    await t.pumpAndSettle();
    await click(t, find.text('Load older messages'));
    await click(t, find.byTooltip('Select message').first);
    final g = await t.startGesture(t.getCenter(find.text('Older message')),
        buttons: 2);
    await g.up();
    await t.pumpAndSettle();
    await click(t, find.text('Move to junk'));
    expect(f.posts.single.$1, 'mail/message/b/action');
    expect(f.posts.single.$2, {'action': 'junk', 'mailboxUser': 'demo'});
    expect(find.text('First demo'), findsOneWidget);
    expect(find.text('Older message'), findsNothing);
  });
  testWidgets('reader move resolves the folder id and returns to inbox',
      (t) async {
    final f = MailFixture();
    await t.pumpWidget(inbox(f, width: 320));
    await t.pumpAndSettle();
    await click(t, find.text('First demo'));
    await click(t, find.byTooltip('More actions'));
    await click(t, find.text('Move to Sent folder'));
    expect(f.posts.last.$2['targetMailboxId'], 'sent');
    expect(find.text('No messages'), findsOneWidget);
  });
}
