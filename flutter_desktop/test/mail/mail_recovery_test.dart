import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/session.dart';
import 'mail_pane_test.dart';

class TemporaryFailure extends MailFixture {
  Object? issue;
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    final data = await super.getJson(path, query: query) as Json;
    if (issue == 'malformed')
      return {
        ...data,
        'messages': [<String, dynamic>{}]
      };
    if (issue == 'empty' || issue == 'admin' || issue == 'degraded')
      return {
        ...data,
        'selectedMailboxId': null,
        'mailboxes': [],
        'messages': [],
        'health': {
          'checks': [
            if (issue != 'empty')
              {'id': issue == 'admin' ? 'mail-admin' : 'mail-overview-timeout'}
          ]
        }
      };
    if (issue != null) throw issue!;
    return data;
  }
}

void main() {
  for (final issue in ['empty', 'admin', 'malformed']) {
    testWidgets('distinguishes mailbox response: $issue', (t) async {
      final f = TemporaryFailure()..issue = issue;
      await t.pumpWidget(inbox(f));
      await t.pumpAndSettle();
      expect(find.text('No messages'), findsNothing);
      expect(find.text('No mail folders'),
          issue == 'empty' ? findsOneWidget : findsNothing);
      expect(find.text('Could not load mail. Retry'),
          issue == 'empty' ? findsNothing : findsOneWidget);
    });
  }
  for (final failure in [
    'degraded',
    TimeoutException('simulated'),
    const SessionFailure(503)
  ]) {
    testWidgets('automatic inbox read recovery after $failure', (t) async {
      final f = TemporaryFailure()..issue = failure;
      await t.pumpWidget(inbox(f));
      await t.pumpAndSettle();
      expect(find.text('Could not load mail. Retry'), findsOneWidget);
      f.issue = null;
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.text('First demo'), findsOneWidget);
      expect(find.text('Could not load mail. Retry'), findsNothing);
      expect(f.calls, hasLength(2));
      expect(f.posts, isEmpty);
    });
  }
  testWidgets('suspended inbox pauses retry and resumes with the first page',
      (t) async {
    final f = TemporaryFailure();
    await t.pumpWidget(inbox(f));
    await t.pumpAndSettle();
    Future<void> focus(AppLifecycleState state) async {
      t.binding.handleAppLifecycleStateChanged(state);
      await t.pumpAndSettle();
    }

    f.issue = 'degraded';
    await focus(AppLifecycleState.inactive);
    await focus(AppLifecycleState.resumed);
    expect(find.text('First demo'), findsOneWidget);
    await focus(AppLifecycleState.inactive);
    final n = f.calls.length;
    await t.pump(const Duration(seconds: 60));
    expect(f.calls, hasLength(n));
    f.issue = null;
    await focus(AppLifecycleState.resumed);
    expect(f.calls.last.$2.containsKey('after'), isFalse);
    expect(find.text('Could not load mail. Retry'), findsNothing);
  });
  testWidgets('no automatic retry of access denial', (t) async {
    final f = TemporaryFailure()..issue = const SessionFailure(403);
    await t.pumpWidget(inbox(f));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 30));
    expect(f.calls, hasLength(1));
  });
}
