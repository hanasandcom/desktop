import 'dart:io';
import 'dart:convert';
import 'package:hanasand_desktop/destinations.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:hanasand_desktop/public/support.dart';
import 'package:hanasand_desktop/public/support_pane.dart';

class Fixture extends Fake implements DesktopSession {
  @override
  String userId = 'test';
  String owner = 'test', status = 'open';
  Map<String, dynamic>? feedback;
  final queries = <Map<String, String>>[];
  bool staff = false, queue = false, denied = false;
  final id = submissionId();
  Completer<void>? gate;
  final requests = <String>[];
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    if (path == 'support/tickets') {
      queries.add(query);
      if (denied) throw const SessionFailure(403);
      if (!queue) return {'isSupport': false};
    }
    if (path == 'support/my-tickets' || path == 'support/tickets') {
      await gate?.future;
      return {
        'isSupport': path == 'support/tickets' ? queue : staff,
        'tickets': [
          {
            'id': id,
            'user_id': owner,
            'subject': 'Example',
            'last_message': 'Preview',
            'status': status,
            'resolution_version': 4,
            'feedback_rating': feedback?['rating'],
            'updated_at': '2026-04-05'
          }
        ]
      };
    }
    expect(path, 'support/tickets/$id/messages');
    return {
      'messages': [
        {
          'id': submissionId(),
          'sender_name': 'Example',
          'body': 'Body',
          'created_at': '2026-04-05'
        }
      ]
    };
  }

  @override
  Future<Object?> postJson(String path, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    if (path == 'support/tickets/$id/status') {
      status = body['status'];
      return {'ok': true};
    }
    if (path == 'support/tickets/$id/feedback') {
      feedback = body;
      return {'ok': true};
    }
    requests.add(body['requestId']);
    if (requests.length == 1) throw TimeoutException('test');
    return {'ok': true, 'messageId': submissionId(), 'id': id};
  }
}

void main() {
  testWidgets(
      'coalesced live refresh defers for drafts and denial clears private data',
      (t) async {
    final s = Fixture();
    final socket = _Socket();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SupportPane(session: s, live: (_) async => socket))));
    await t.pumpAndSettle();
    socket.emit('ready');
    socket.emit('changed');
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpAndSettle();
    expect(s.queries, hasLength(2));
    await t.tap(find.text('New ticket'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Private');
    socket.emit('changed');
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(s.queries, hasLength(2));
    expect(find.text('Private'), findsOneWidget);
    socket.closeCode = 1008;
    await socket.close();
    await t.pumpAndSettle();
    expect(find.text('Private'), findsNothing);
    expect(find.text('Example'), findsNothing);
    expect(find.textContaining('Retry'), findsOneWidget);
  });
  test('guest entry is public with separate explicit signed-in service paths',
      () {
    expect(Destination.support.requiresSession, isFalse);
    expect(Destination.support.wireId, isNull);
    for (final path in [
      'support/tickets/${submissionId()}/feedback',
      'support/my-tickets',
      'support/tickets',
      'support/tickets/${submissionId()}/messages'
    ]) {
      expect(desktopApiHost(path, cdn: false), 'support.hanasand.com');
    }
    expect(desktopApiHost('support/tickets/../messages', cdn: false),
        'api.hanasand.com');
  });
  test('staff queue requires explicit authorization on every refresh',
      () async {
    final s = Fixture()
      ..queue = true
      ..owner = 'other';
    final client = SupportClient(s, () => true);
    final ticket = (await client.current()).single;
    expect(client.staff, isTrue);
    await expectLater(
        client.send(null, 'test', 'hello', submissionId()), throwsStateError);
    await client.changeStatus(ticket);
    expect(s.status, 'closed');
    await expectLater(client.feedback(ticket, 5, ''), throwsFormatException);
    s.denied = true;
    await expectLater(client.current(), throwsFormatException);
    expect(client.staff, isFalse);
    await expectLater(client.changeStatus(ticket), throwsStateError);
    s.owner = 'test';
    final own = (await client.current()).single;
    await expectLater(client.changeStatus(own), throwsStateError);
    expect(s.status, 'closed');
  });
  test('staff, cross-account and stale personal tickets are rejected',
      () async {
    final s = Fixture();
    var active = true;
    final api = SupportClient(s, () => active);
    s.staff = true;
    await expectLater(api.list(), throwsFormatException);
    s.staff = false;
    s.owner = 'other';
    await expectLater(api.list(), throwsFormatException);
    s.owner = 'test';
    s.status = 'closed';
    final ticket = (await api.list()).single;
    await expectLater(
        api.send(ticket, '', 'example', submissionId()), throwsFormatException);
    active = false;
    await expectLater(api.messages(ticket), throwsStateError);
    expect(s.requests, isEmpty);
  });
  testWidgets('a late response cannot repopulate the pane after sign out',
      (t) async {
    final old = Fixture()..gate = Completer<void>();
    Future<void> mount(Fixture s) => t
        .pumpWidget(MaterialApp(home: Scaffold(body: SupportPane(session: s))));
    await mount(old);
    await mount(Fixture()..owner = 'other');
    old.gate!.complete();
    await t.pumpAndSettle();
    expect(find.text('Example'), findsNothing);
    expect(find.textContaining('Retry'), findsOneWidget);
  });
  testWidgets('switching accounts closes the previous private draft',
      (t) async {
    final old = Fixture(), next = Fixture();
    Future<void> mount(Fixture s) async {
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: SupportPane(session: s))));
      await t.pumpAndSettle();
    }

    await mount(old);
    await t.tap(find.text('New ticket'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Private draft');
    await mount(next);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Private draft'), findsNothing);
    expect([...old.requests, ...next.requests], isEmpty);
  });
  testWidgets('queue filters validate dates and never follow an account switch',
      (t) async {
    final s = Fixture()..queue = true;
    Future<void> mount(Fixture session) async {
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: SupportPane(session: session))));
      await t.pumpAndSettle();
    }

    await mount(s);
    await t.tap(find.byTooltip('Filters'));
    await t.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await t.enterText(fields.first, '  example  ');
    await t.enterText(fields.at(1), '2026-02-29');
    await t.tap(find.text('Apply filters'));
    await t.pumpAndSettle();
    expect(s.queries, hasLength(1));
    await t.enterText(fields.at(1), '2026-02-28');
    await t.tap(find.text('Apply filters'));
    await t.pumpAndSettle();
    expect(s.queries.last, {'search': 'example', 'from': '2026-02-28'});
    final next = Fixture();
    await mount(next);
    expect(next.queries.single, isEmpty);
    expect(find.byTooltip('Filters'), findsNothing);
  });
  testWidgets('staff can resolve and reopen until queue access is removed',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final s = Fixture()
      ..queue = true
      ..owner = 'other';
    await t
        .pumpWidget(MaterialApp(home: Scaffold(body: SupportPane(session: s))));
    await t.pumpAndSettle();
    expect(find.text('Support queue'), findsOneWidget);
    expect(find.text('New ticket'), findsNothing);
    await t.tap(find.text('Example'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Resolve'));
    await t.pumpAndSettle();
    expect(find.text('Send feedback'), findsNothing);
    expect(s.status, 'closed');
    await t.tap(find.byTooltip('Reopen'));
    await t.pumpAndSettle();
    expect(s.status, 'open');
    s.denied = true;
    await t.tap(find.byTooltip('Refresh'));
    await t.pumpAndSettle();
    expect(find.text('Body'), findsNothing);
    expect(find.byTooltip('Resolve'), findsNothing);
    expect(find.textContaining('Retry'), findsOneWidget);
  });
  testWidgets('feedback uses current resolution and hides after submission',
      (t) async {
    final s = Fixture()..status = 'closed';
    await t
        .pumpWidget(MaterialApp(home: Scaffold(body: SupportPane(session: s))));
    await t.pumpAndSettle();
    expect(find.text('Example'), findsNothing);
    await t.tap(find.text('Resolved'));
    await t.pumpAndSettle();
    expect(find.text('Preview'), findsOneWidget);
    await t.tap(find.text('Example'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('2 / 5'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'private note');
    await t.tap(find.byTooltip('5 / 5'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send feedback'));
    await t.pumpAndSettle();
    expect(s.feedback, {'rating': 5, 'comment': '', 'resolutionVersion': 4});
    expect(find.text('Send feedback'), findsNothing);
  });
  for (final width in [320.0, 860.0, 1340.0]) {
    testWidgets('reply retry preserves submission ID at $width', (t) async {
      await t.binding.setSurfaceSize(Size(width, 600));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final s = Fixture();
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: SupportPane(session: s))));
      await t.pumpAndSettle();
      Future<void> tap(String title) async {
        await t.tap(find.text(title).first);
        await t.pumpAndSettle();
      }

      await tap('Example');
      await tap('Reply');
      await t.enterText(find.byType(TextField), 'hello');
      await t.pumpAndSettle();
      await tap('Review');
      expect(s.requests, isEmpty);
      await tap('Edit');
      expect(find.text('hello'), findsOneWidget);
      await tap('Review');
      await tap('Send');
      await tap('Retry');
      expect(s.requests, hasLength(2));
      expect(s.requests.toSet(), hasLength(1));
      expect(find.text('Body'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}

class _Socket extends Fake implements WebSocket {
  @override
  int? closeCode;

  final frames = StreamController<dynamic>();
  final sent = <Map>[];
  bool closed = false;
  void emit(String type, [String? data]) =>
      frames.add(jsonEncode({'type': type, 'data': data}));
  @override
  StreamSubscription<dynamic> listen(void Function(dynamic)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      frames.stream.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  void add(dynamic value) {
    sent.add(jsonDecode(value));
  }

  @override
  Future<void> close([int? code, String? reason]) {
    closed = true;
    return frames.close();
  }
}
