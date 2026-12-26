import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/chat/chat_data.dart';
import 'package:hanasand_desktop/chat/chat_pane.dart';
import 'package:hanasand_desktop/chat/chat_store.dart';
import 'package:hanasand_desktop/session.dart';

class _Socket extends Fake implements WebSocket {
  final frames = StreamController<dynamic>();
  final sent = <ChatJson>[];
  bool closed = false;
  void emit(ChatJson frame) => frames.add(jsonEncode(frame));
  @override
  StreamSubscription<dynamic> listen(void Function(dynamic)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      frames.stream.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  void add(dynamic value) {
    sent.add(jsonDecode(value) as ChatJson);
  }

  @override
  Future<void> close([int? code, String? reason]) {
    closed = true;
    return frames.close();
  }
}

class _Session extends Fake implements DesktopSession {
  @override
  final userId = 'demo';
  final sockets = <_Socket>[];
  final writes = <ChatJson>[];
  @override
  Future<WebSocket> openChatSocket() async {
    final socket = _Socket();
    sockets.add(socket);
    return socket;
  }

  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    expect(path, 'ai/workspace');
    return {
      'conversations': [
        {
          'id': 'read',
          'title': 'Saved thread',
          'ownerId': 'other',
          'collaboration': {'role': 'viewer'},
          'messages': [
            {'id': 'a', 'role': 'assistant', 'content': 'Hello'},
            {'id': 'b', 'role': 'tool', 'content': 'private'},
          ]
        }
      ]
    };
  }

  @override
  Future<Object?> postJson(String path, ChatJson body,
      {String? idempotencyKey}) async {
    expect(path, 'ai/conversations');
    return null;
  }

  @override
  Future<Object?> putJson(String path, ChatJson body) async {
    expect(path, endsWith('/messages'));
    writes.add(body);
    return null;
  }
}

Future<void> _connect(WidgetTester tester, _Session session) async {
  await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ChatPane(session: session))));
  await tester.pump();
  session.sockets.single.emit({
    'type': 'snapshot',
    'clients': [
      {'name': 'model'}
    ]
  });
  await tester.pump();
  expect(ChatStore.of(session).ready, isFalse);
  session.sockets.single.emit({'type': 'auth_ok'});
  await tester.pump();
}

void main() {
  testWidgets(
      'Live metadata updates preserve the selected conversation and reject stale titles',
      (tester) async {
    final session = _Session();
    await _connect(tester, session);
    final store = ChatStore.of(session);
    final thread = store.threads['read']!;
    store.select(thread);
    final event = {
      'type': 'conversation_updated',
      'conversationId': 'read',
      'title': 'New title',
      'updatedAt': '2026-01-02T00:00:00Z',
      'archived': false,
      'pinned': true,
      'sidebarPinnedAt': '2026-01-02T00:00:00Z'
    };
    session.sockets.single.emit(event);
    await tester.pump();
    expect(store.selected, same(thread));
    expect(thread.title, 'New title');
    expect(thread.pinned, isTrue);
    session.sockets.single.emit(
        {...event, 'title': 'Stale', 'updatedAt': '2026-01-01T00:00:00Z'});
    await tester.pump();
    expect(thread.title, 'New title');
    session.sockets.single.emit({
      ...event,
      'archived': true,
      'archivedAt': '2026-01-03T00:00:00Z',
      'updatedAt': '2026-01-03T00:00:00Z'
    });
    await tester.pump();
    expect(store.threads, isEmpty);
    expect(store.selected, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('Only public prose survives stream cuts, history and malformed tools',
      () {
    const trace = '<tool_call>{"name":"private"}</tool_call>';
    for (int i = 0; i <= trace.length; i++) {
      expect(publicAnswer('Answer ' + trace.substring(0, i)), 'Answer');
    }
    expect(publicAnswer('Hello $trace world'), 'Hello  world');
    expect(publicAnswer('{"kind":"visualization","data":{}}'), '');
    expect(publicAnswer('Safe\n**Tool Call: private**\nStatus: done'), 'Safe');
    expect(progressText('curl https://private'), '');
    expect(progressText('Checking access'), 'Checking access');
    expect(ChatLine.read({'id': 'a', 'role': 'system', 'content': 'private'}),
        isNull);
    expect(
        ChatLine.read({
          'id': 'b',
          'role': 'assistant',
          'error': true,
          'content': 'private'
        })!
            .content,
        isEmpty);
  });

  testWidgets('History honors viewer permissions and hides tool messages',
      (tester) async {
    final session = _Session();
    await _connect(tester, session);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved thread'));
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('private'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Single owner across shortcut dismissal, safe activity and ordered final upsert',
      (tester) async {
    final session = _Session();
    await _connect(tester, session);
    final store = ChatStore.of(session);
    final socket = session.sockets.single;
    store.draft.text = 'test';
    await store.send();
    final request = socket.sent.single;
    final base = {
      'conversationId': request['conversationId'],
      'assistantMessageId': request['assistantMessageId']
    };
    socket.emit({
      ...base,
      'type': 'prompt_tool',
      'toolId': 'abc',
      'toolState': 'running',
      'toolProgressLabel': 'Checking access',
      'toolDetail': 'private',
      'toolLabel': 'private'
    });
    await tester.pump();
    await tester.pump();
    expect(find.text('Checking access'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    expect(socket.closed, isFalse);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ChatPane(session: session, autofocus: true))));
    expect(session.sockets.length, 1);
    socket.emit({
      ...base,
      'type': 'prompt_delta',
      'conversationId': 'other',
      'delta': 'private'
    });
    socket.emit({
      ...base,
      'type': 'prompt_delta',
      'assistantMessageId': 'wrong',
      'delta': 'private'
    });
    socket.emit({...base, 'type': 'prompt_delta', 'delta': 'Good'});
    await tester.pump();
    await tester.pump();
    expect(find.text('Good'), findsOneWidget);
    socket.emit({...base, 'type': 'prompt_complete', 'content': 'Done'});
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(session.writes.last['pending'], false);
    expect(session.writes.last['metadata']['toolProgressLabel'], isNull);
    expect(session.writes.last['metadata']['toolActivities'].single['label'],
        'Checking access');
    expect(jsonEncode(session.writes), isNot(contains('private')));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Stop closes requester and never resubmits the turn',
      (tester) async {
    final session = _Session();
    await _connect(tester, session);
    final store = ChatStore.of(session);
    final requester = session.sockets.single;
    store.draft.text = 'test';
    await store.send();
    await store.stop();
    await tester.pump();
    expect(requester.closed, true);
    expect(session.writes.last['pending'], false);
    expect(session.writes.last['content'], 'Stopped');
    expect(session.sockets.last.sent, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
