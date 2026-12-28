import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/chat/chat_data.dart';
import 'package:hanasand_desktop/chat/chat_store.dart';
import 'package:hanasand_desktop/session.dart';

class _Connection extends Fake implements WebSocket {
  final frames = StreamController<dynamic>();
  final sent = <ChatJson>[];

  void emit(String type, [ChatJson data = const {}]) =>
      frames.add(jsonEncode({'type': type, 'conversationId': 'chat', ...data}));

  @override
  StreamSubscription<dynamic> listen(void Function(dynamic)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      frames.stream.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  void add(dynamic value) => sent.add(jsonDecode(value) as ChatJson);
  @override
  Future<void> close([int? code, String? reason]) => frames.close();
}

class _Session extends Fake implements DesktopSession {
  @override
  bool get isVisualReview => false;

  @override
  final userId = 'demo';
  final sockets = <_Connection>[];
  final writes = <ChatJson>[];
  final messages = <ChatJson>[];

  @override
  Future<WebSocket> openChatSocket() async {
    final socket = _Connection();
    sockets.add(socket);
    return socket;
  }

  @override
  Future<Object?> getJson(String path,
          {Map<String, String> query = const {}}) async =>
      {
        'conversations': [
          {
            'id': 'chat',
            'ownerId': userId,
            'title': 'Demo',
            'messages': messages
          }
        ]
      };

  @override
  Future<Object?> putJson(String path, ChatJson body) async {
    writes.add(body);
    messages.removeWhere((m) => m['id'] == body['id']);
    messages.add(body);
    return null;
  }

  Future<ChatStore> connect(WidgetTester tester) async {
    final store = ChatStore.of(this)..attach();
    await tester.pump();
    sockets.single.emit('auth_ok');
    sockets.single.emit('snapshot', {
      'clients': [
        {'name': 'model'}
      ]
    });
    await tester.pump();
    store.select(store.threads['chat']!);
    return store;
  }
}

void main() {
  const row = {'id': 'answer', 'role': 'assistant', 'pending': true};
  const turn = {'assistantMessageId': 'answer'};

  testWidgets(
      'old observer workspace rows unblock locally and accept a late final',
      (tester) async {
    final session = _Session();
    session.messages.add({...row, 'createdAt': '2020-01-01T00:00:00Z'});
    final store = await session.connect(tester);
    expect(store.busy, isFalse);
    expect(store.selected!.lines['answer']!.failed, isTrue);
    expect(session.writes, isEmpty);
    final socket = session.sockets.single;
    socket.emit('prompt_complete', {...turn, 'content': 'Recovered'});
    await tester.pump();
    await store.reload();
    expect(store.selected!.lines['answer']!.content, 'Recovered');
    expect(store.busy, isFalse);
    expect(session.writes, isEmpty);
    store.draft.text = 'New question';
    await store.send();
    expect(socket.sent.single['type'], 'prompt_request');
    ChatStore.endSession(session);
  });

  testWidgets('recently updated old turns stay busy until observer inactivity',
      (tester) async {
    final session = _Session();
    session.messages.add({
      ...row,
      'createdAt': '2020-01-01T00:00:00Z',
      'updatedAt': DateTime.now().toUtc().toIso8601String()
    });
    final store = await session.connect(tester);
    expect(store.busy, isTrue);
    await tester.pump(const Duration(minutes: 11));
    session.sockets.single.emit('prompt_delta', {...turn, 'delta': 'Partial'});
    await tester.pump();
    await store.reload();
    await tester.pump(const Duration(minutes: 4));
    expect(store.busy, isTrue);
    expect(store.selected!.lines['answer']!.content, 'Partial');
    await tester.pump(const Duration(minutes: 10));
    expect(store.busy, isFalse);
    expect(session.writes, isEmpty);
    expect(session.sockets.single.sent, isEmpty);
    ChatStore.endSession(session);
  });

  testWidgets(
      'duplicate starts cannot alter history or resurrect completed turns',
      (tester) async {
    final session = _Session();
    final store = await session.connect(tester);
    final socket = session.sockets.single;
    void start(String id) => socket.emit('prompt_started', {
          ...turn,
          'userMessage': {'id': id, 'content': id}
        });
    start('first');
    start('second');
    for (var i = 0; i < 2; i++) {
      socket.emit('prompt_delta', {...turn, 'delta': 'ha'});
    }
    socket.emit('prompt_complete', turn);
    start('third');
    socket.emit('prompt_complete', {...turn, 'content': 'duplicate'});
    await tester.pump();
    expect(store.selected!.lines.keys, ['first', 'answer']);
    expect(store.selected!.lines['answer']!.content, 'haha');
    expect(session.writes, isEmpty);
    ChatStore.endSession(session);
  });

  testWidgets('terminal tool state survives duplicates without repeat upserts',
      (tester) async {
    final session = _Session();
    final store = await session.connect(tester);
    store.draft.text = 'Look up';
    await store.send();
    final socket = session.sockets.single;
    for (final state in [
      'running',
      'running',
      'completed',
      'completed',
      'running'
    ]) {
      socket.emit('prompt_tool', {
        'assistantMessageId': store.pending!.id,
        'toolId': 'lookup',
        'toolState': state,
        'toolProgressLabel': 'Looking up'
      });
    }
    await tester.pump();
    expect(store.pending!.label, isEmpty);
    expect(store.pending!.activities['lookup']!['state'], 'completed');
    expect(session.writes, hasLength(4));
    ChatStore.endSession(session);
  });

  testWidgets('requester loss reads history without a write or resubmission',
      (tester) async {
    final session = _Session();
    final store = await session.connect(tester);
    store.draft.text = 'Do once';
    await store.send();
    final id = store.pending!.id;
    session.sockets.single.close();
    await tester.pump();
    expect(store.busy, isFalse);
    expect(session.writes, hasLength(2));
    await tester.pump(const Duration(seconds: 4));
    expect(store.busy, isFalse);
    expect(session.sockets.last.sent, isEmpty);
    session.messages.last = {
      ...row,
      'id': id,
      'pending': false,
      'content': 'Saved'
    };
    await store.reload();
    expect(store.selected!.lines[id]!.content, 'Saved');
    expect(session.writes, hasLength(2));
    ChatStore.endSession(session);
  });

  testWidgets(
      'browser activity renews requester and stale errors cannot stop it',
      (tester) async {
    final session = _Session();
    final store = await session.connect(tester);
    store.draft.text = 'Browse';
    await store.send();
    final socket = session.sockets.single;
    final id = store.pending!.id;
    expect(socket.sent.single['requestId'], id);
    await tester.pump(const Duration(minutes: 11));
    socket.emit('prompt_browser', {'assistantMessageId': id});
    socket.emit('prompt_error', {'requestId': 'different'});
    await tester.pump();
    await tester.pump(const Duration(minutes: 4));
    expect(store.busy, isTrue);
    await tester.pump(const Duration(minutes: 10));
    expect(store.busy, isFalse);
    expect(session.writes, hasLength(2));
    expect(socket.sent, hasLength(1));
    ChatStore.endSession(session);
  });

  testWidgets(
      'parallel live previews stay scoped and only validated cards survive replay',
      (t) async {
    final session = _Session();
    final store = await session.connect(t);
    store.draft.text = 'Compare';
    await store.send();
    final socket = session.sockets.single, answer = store.pending!;
    void frame(String id, {String? conversation, bool close = false}) =>
        socket.emit('prompt_browser', {
          if (conversation != null) 'conversationId': conversation,
          'assistantMessageId': answer.id,
          'toolId': 'tool.1',
          'browser': {
            'id': id,
            'state': close ? 'closed' : 'live',
            if (!close)
              'frame': {
                'encoding': 'jpeg',
                'image': '/9j/2Q==',
                'width': 4,
                'height': 5
              }
          }
        });
    frame('other', conversation: 'outside');
    frame('page:1');
    frame('page:2');
    await t.pump();
    final pages = store.previews(answer).toList();
    expect(pages, hasLength(2));
    final (key, frames) = pages.last;
    final input = {'type': 'click', 'x': 2, 'y': 2};
    store.sendInput(key, frames, input);
    expect(socket.sent.last, {
      'type': 'browser_input',
      'conversationId': 'chat',
      'assistantMessageId': answer.id,
      'toolId': 'tool.1',
      'browserId': 'page:2',
      'input': input
    });
    frame('page:2', close: true);
    await t.pump();
    expect(frames.value.live, isFalse);
    store.sendInput(key, frames, input);
    expect(socket.sent, hasLength(2));
    const card = {
      'kind': 'visualization',
      'title': 'Sample',
      'data': {
        'version': 1,
        'sections': [
          {
            'type': 'metrics',
            'items': [
              {'label': 'Count', 'value': 45}
            ]
          }
        ]
      }
    };
    socket.emit('prompt_complete', {
      'assistantMessageId': answer.id,
      'artifacts': [
        card,
        {...card, 'stdout': 'private'}
      ]
    });
    await t.pump();
    expect(store.previews(answer), isEmpty);
    expect(pages.first.$2.value.live, isFalse);
    expect(answer.visuals, [card]);
    final saved = session.writes.last;
    expect(ChatLine.read(saved)!.visuals, [card]);
    expect(jsonEncode(session.writes), isNot(contains('/9j/')));
    expect(jsonEncode(session.writes), isNot(contains('stdout')));
    ChatStore.endSession(session);
  });
}
