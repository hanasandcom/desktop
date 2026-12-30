import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:hanasand_desktop/main.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/chat/chat_data.dart';
import 'package:hanasand_desktop/chat/chat_images.dart';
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
  bool get isVisualReview => false;

  @override
  final userId = 'demo';
  String profileId = 'demo';
  @override
  final organization = 'personal';
  final sockets = <_Socket>[];
  final writes = <ChatJson>[];
  final aiRequests = <ChatJson>[];
  ChatJson aiResponse = {
    'status': 'completed',
    'message': 'HTTP fallback answer'
  };
  final reads = <String>[];
  final uploads = <String>[];
  bool failUpload = false;
  List<ChatJson> inventory = [];
  final vmWrites = <String>[];
  final hostWrites = <ChatJson>[];
  final impact = Completer<Object?>();
  int hostReads = 0;
  @override
  Future<String> uploadPrivateChatImage(String name, Uint8List jpeg) async {
    uploads.add(name);
    if (failUpload) throw const SessionFailure(413);
    return 'private-' + name.split('.').first;
  }

  @override
  Future<Uint8List> getCdnBytes(String path,
      {Map<String, String> query = const {}}) async {
    reads.add(path + ':' + (query['variant'] ?? 'original'));
    throw const SessionFailure(404);
  }

  @override
  Future<WebSocket> openChatSocket() async {
    final socket = _Socket();
    sockets.add(socket);
    return socket;
  }

  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    if (path == 'user/$userId')
      return {'id': profileId, 'name': 'Alex Example'};
    if (path == 'host-overview/ovh') {
      hostReads++;
      return impact.future;
    }
    if (path == 'host-overview') return {};
    if (path == 'vms') return inventory;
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
    if (path == 'tools/ai') {
      aiRequests.add(body);
      return aiResponse;
    }
    if (path.startsWith('vm/')) {
      vmWrites.add(path);
      return {};
    }
    if (path == 'host-overview/ovh/power') {
      hostWrites.add(body);
      return {
        'host': 'ovh',
        'action': 'reboot',
        'status': 'requested',
        'requestedAt': '2026-01-01T10:00:00Z'
      };
    }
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

class _HistorySession extends _Session {
  final response = Completer<ChatJson>();
  @override
  Future<Object?> putJson(String path, ChatJson body) async {
    expect(path, 'ai/conversations/owned');
    writes.add(body);
    return response.future;
  }
}

Future<_Session> signIn(WidgetTester t, double width,
    {String profileId = "demo"}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 620);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final session = _Session()..profileId = profileId;
  SharedPreferences.setMockInitialValues({});
  await t.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
  await t.pumpAndSettle();
  t.widget<Preferences>(find.byType(Preferences)).authenticate(session);
  await t.pumpAndSettle();
  session.sockets.single.emit({
    'type': 'snapshot',
    'clients': [
      {'name': 'model'}
    ]
  });
  session.sockets.single.emit({'type': 'auth_ok'});
  await t.pumpAndSettle();
  return session;
}

void main() {
  testWidgets('AI composer text matches the Swift CommandDock', (tester) async {
    final session = _Session();
    await _connect(tester, session);
    final field = tester.widget<TextField>(find.byType(TextField).last);
    expect(field.style?.fontSize, 14);
    expect(field.style?.fontWeight, FontWeight.w500);
    expect(field.minLines, 2);
    expect(field.maxLines, 5);
    expect(tester.getTopLeft(find.byTooltip('Send')).dy,
        greaterThan(tester.getBottomLeft(find.byType(TextField).last).dy));
    expect(field.decoration?.hintStyle?.fontSize, 14);
    await tester.pumpWidget(const SizedBox());
  });

  test('chat history preserves more than 80 tool activities', () {
    final activities = [
      for (var index = 0; index < 120; index++)
        {
          'id': 'tool-$index',
          'state': 'completed',
          'label': 'Tool $index',
          'targets': [
            {
              'id': 'vm-$index',
              'name': 'VM $index',
              'type': 'vm',
              'state': 'running',
              'canManage': true,
            }
          ],
        },
    ];
    final line = ChatLine.read({
      'id': 'assistant',
      'role': 'assistant',
      'content': 'Found the VMs.',
      'createdAt': '2026-12-29T00:00:00Z',
      'metadata': {'toolActivities': activities},
    })!;

    expect(line.activities, hasLength(120));
    expect(line.targets, hasLength(120));
    expect(line.toJson()['metadata']['toolActivities'], hasLength(120));
  });

  testWidgets(
      'gateway updates do not replace a ready model with a preparing or failed client',
      (t) async {
    final session = await signIn(t, 860);
    final socket = session.sockets.single;
    final store = ChatStore.of(session);
    ChatJson client(String name, String status, int speed) => {
          'name': name,
          'model': {'status': status, 'tps': speed}
        };
    socket.emit({
      'type': 'snapshot',
      'availability': {'state': 'ready'},
      'clients': [
        client('working', 'generating', 7),
        client('warming', 'preparing', 99)
      ]
    });
    socket.emit({
      'type': 'update',
      'availability': {'state': 'ready'},
      'client': client('slow', 'idle', 1)
    });
    socket.emit({
      'type': 'update',
      'availability': {'state': 'ready'},
      'client': client('warming', 'error', 200)
    });
    await t.pump();
    expect(store.ready, isTrue);
    store.draft.text = 'Check status';
    await store.send();
    expect(socket.sent.last['clientName'], 'working');
    await store.stop();
    await t.pump();
  });

  testWidgets('model roster changes notify without throughput-only rebuilds',
      (t) async {
    final session = await signIn(t, 860);
    final store = ChatStore.of(session);
    final socket = session.sockets.single;
    var notifications = 0;
    void countNotification() => notifications++;
    store.addListener(countNotification);

    socket.emit({
      'type': 'snapshot',
      'availability': {'state': 'ready'},
      'clients': [
        {
          'name': 'alpha',
          'model': {'status': 'idle', 'tps': 8}
        }
      ]
    });
    await t.pump();
    expect(notifications, 1);

    socket.emit({
      'type': 'update',
      'availability': {'state': 'ready'},
      'client': {
        'name': 'alpha',
        'model': {'status': 'idle', 'tps': 12}
      }
    });
    await t.pump();
    expect(notifications, 1);

    socket.emit({
      'type': 'snapshot',
      'availability': {'state': 'ready'},
      'clients': [
        {
          'name': 'beta',
          'model': {'status': 'idle', 'tps': 8}
        }
      ]
    });
    await t.pump();
    expect(notifications, 2);
    store.removeListener(countNotification);
  });

  testWidgets(
      'text chat uses the authenticated HTTP fallback without a live model',
      (t) async {
    final session = _Session();
    await _connect(t, session);
    final store = ChatStore.of(session);
    session.sockets.single.emit({
      'type': 'snapshot',
      'availability': {'state': 'unavailable'},
      'clients': []
    });
    await t.pump();
    expect(store.ready, isFalse);
    store.draft.text = 'Check model connectivity';
    await t.pump();
    final sendButton = t.widget<IconButton>(find.ancestor(
        of: find.byTooltip('Send'), matching: find.byType(IconButton)));
    expect(sendButton.onPressed, isNotNull);

    await store.send();

    expect(session.aiRequests, hasLength(1));
    expect(session.aiRequests.single['prompt'], 'Check model connectivity');
    expect(session.aiRequests.single['context'], isA<String>());
    expect(store.selected!.lines.values.last.content, 'HTTP fallback answer');
    expect(store.pending, isNull);
  });

  testWidgets('HTTP fallback keeps a disconnected model response as a failure',
      (t) async {
    final session = _Session()
      ..aiResponse = {
        'status': 'connecting',
        'message': 'The model is connecting. Your request has not started.'
      };
    await _connect(t, session);
    session.sockets.single.emit({
      'type': 'snapshot',
      'availability': {'state': 'unavailable'},
      'clients': []
    });
    await t.pump();

    final store = ChatStore.of(session);
    store.draft.text = 'Check the model connection';
    await store.send();

    final response = store.selected!.lines.values.last;
    expect(response.content,
        'The model is connecting. Your request has not started.');
    expect(response.failed, isTrue);
  });

  testWidgets('equal speed models use the same name tie-break as Swift',
      (t) async {
    final session = await signIn(t, 860);
    final socket = session.sockets.single;
    final store = ChatStore.of(session);
    socket.emit({
      'type': 'snapshot',
      'availability': {'state': 'ready'},
      // Deliberately reverse the expected order to prove this is not based on
      // the gateway's map/list insertion order.
      'clients': [
        {
          'name': 'zeta',
          'model': {'status': 'idle', 'tps': 12}
        },
        {
          'name': 'Alpha',
          'model': {'status': 'idle', 'tps': 12}
        },
      ]
    });
    await t.pump();

    store.draft.text = 'Use the selected model';
    await store.send();
    expect(socket.sent.last['clientName'], 'Alpha');
    await store.stop();
    await t.pump();
  });

  testWidgets('auto-select skips unavailable models regardless of case',
      (t) async {
    final session = await signIn(t, 860);
    final socket = session.sockets.single;
    final store = ChatStore.of(session);
    socket.emit({
      'type': 'snapshot',
      'availability': {'state': 'ready'},
      'clients': [
        {
          'name': 'unavailable-fast',
          'model': {'status': 'UNAVAILABLE', 'tps': 999}
        },
        {
          'name': 'preparing-fast',
          'model': {'status': ' Preparing ', 'tps': 998}
        },
        {
          'name': 'ready-slower',
          'model': {'status': 'idle', 'tps': 12}
        },
      ]
    });
    await t.pump();

    store.draft.text = 'Use the available model';
    await store.send();
    expect(socket.sent.last['clientName'], 'ready-slower');
    await store.stop();
    await t.pump();
  });

  testWidgets(
      'empty and restarting model snapshots retain the HTTP fallback and recover without reauthentication',
      (t) async {
    final session = await signIn(t, 860);
    final socket = session.sockets.single;
    final store = ChatStore.of(session);
    socket.emit({
      'type': 'snapshot',
      'availability': {'state': 'unavailable'},
      'clients': [
        {
          'name': 'failed-model',
          'model': {'status': 'error'}
        }
      ]
    });
    await t.pumpAndSettle();
    expect(store.connected, isTrue);
    expect(store.ready, isFalse);
    expect(store.modelUnavailable, isTrue);
    expect(
        t.widget<TextField>(find.byType(TextField).last).decoration?.hintText,
        'Model unavailable');
    for (final state in ['unavailable', 'starting']) {
      socket.emit({
        'type': 'snapshot',
        'availability': {'state': state},
        'clients': []
      });
      await t.pumpAndSettle();
      expect(store.connected, isTrue);
      expect(store.ready, isFalse);
      final composer = t.widget<TextField>(find.byType(TextField).last);
      expect(composer.decoration?.hintText,
          state == 'starting' ? 'Starting model…' : 'Model unavailable');
    }
    socket.emit({
      'type': 'update',
      'client': {
        'name': 'online',
        'model': {'status': 'idle'}
      },
      'availability': {'state': 'ready'}
    });
    await t.pumpAndSettle();
    expect(store.ready, isTrue);
  });

  testWidgets(
      'streaming chat stays on progress state until the native final state',
      (t) async {
    final session = await signIn(t, 860);
    final store = ChatStore.of(session);
    store.draft.text = 'List my VMs';
    await store.send();
    final request = session.sockets.single.sent.single;
    final conversation = request['conversationId'] as String;
    final answer = request['assistantMessageId'] as String;

    session.sockets.single.emit({
      'type': 'prompt_delta',
      'conversationId': conversation,
      'assistantMessageId': answer,
      'delta': '**partial answer**'
    });
    await t.pump(const Duration(milliseconds: 40));
    expect(find.text('**partial answer**'), findsNothing);
    expect(find.textContaining('Thinking'), findsOneWidget);

    session.sockets.single.emit({
      'type': 'prompt_tool',
      'conversationId': conversation,
      'assistantMessageId': answer,
      'toolId': 'inventory-1',
      'toolState': 'completed',
      'toolProgressLabel': 'Checked VMs',
      'toolTargets': [
        {'type': 'vm', 'id': 'vm-1', 'name': 'Build VM', 'state': 'running'}
      ]
    });
    await t.pump(const Duration(milliseconds: 40));
    expect(find.text('Build VM'), findsNothing);

    session.sockets.single.emit({
      'type': 'prompt_complete',
      'conversationId': conversation,
      'assistantMessageId': answer,
      'content': '**Completed answer**'
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 40));
    expect(find.text('Completed answer'), findsOneWidget);
    expect(find.text('Build VM'), findsOneWidget);
    ChatStore.endSession(session);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
      'sidebar rejects another identity and keeps usage while collapsed',
      (t) async {
    final session = await signIn(t, 860, profileId: 'another');
    expect(find.text('Alex Example'), findsNothing);
    expect(find.text('demo'), findsOneWidget);
    await t.tap(find.byTooltip('Sidebar').first);
    await t.pumpAndSettle();
    expect(find.text('D'), findsOneWidget);
    await t.tap(find.byTooltip('Usage'));
    await t.pumpAndSettle();
    expect(
        find.text('Usage is unlimited during Beta testing.'), findsOneWidget);
    expect(
        t
            .getBottomLeft(find.text('Usage is unlimited during Beta testing.'))
            .dy,
        lessThan(t.getTopLeft(find.byTooltip('Usage')).dy));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Usage is unlimited during Beta testing.'), findsNothing);
    ChatStore.endSession(session);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Explore limits search to authorized routes and opens an exact alias',
      (t) async {
    final session = await signIn(t, 860);
    await t.tap(find.byTooltip('Home'));
    await t.pumpAndSettle();
    final toolsGroup = find.byKey(const ValueKey('sidebar-group-tools'));
    await t.ensureVisible(toolsGroup);
    await t.pumpAndSettle();
    await t.tap(toolsGroup);
    await t.pumpAndSettle();
    expect(find.text('Explore'), findsOneWidget);
    await t.tap(find.text('Explore'));
    await t.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'Find a tool');
    await t.enterText(search, 'logs');
    await t.pumpAndSettle();
    expect(find.text('No matching tools'), findsOneWidget);
    await t.enterText(search, 'ide');
    await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Projects'), findsNothing);
    expect(find.text('IDE').hitTestable(), findsNWidgets(2));
    ChatStore.endSession(session);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
      'Host paths open scoped inventory without remote navigation or writes',
      (t) async {
    final session = await signIn(t, 860);
    expect(Destination.fromWire('hosts'), isNull);
    expect(
        Destination.matches(Destination.values.where((d) => !d.requiresSession),
            'system/hosts'),
        isEmpty);
    for (final path in ['/dashboard/system/hosts', 'hosts', 'vms']) {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyK);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.enterText(
          find.descendant(
              of: find.byType(CommandPalette),
              matching: find.byType(TextField)),
          path);
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.byType(VmInventory), findsOneWidget);
      if (path != 'vms') {
        expect(find.text('Hosts'), findsOneWidget);
        Navigator.pop(t.element(find.text('Hosts')));
        await t.pumpAndSettle();
      } else {
        expect(find.text('Hosts'), findsNothing);
      }
    }
    expect(session.hostWrites, isEmpty);
    ChatStore.endSession(session);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('shortcut reveals a selected child in a collapsed group',
      (t) async {
    final session = await signIn(t, 860);
    await t.tap(find.byTooltip('Home'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Monitoring'));
    await t.pumpAndSettle();
    // Secondary groups start collapsed as in Swift's Sidebar.
    expect(find.text('Monitoring cases'), findsNothing);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    await t.enterText(
        find.descendant(
            of: find.byType(CommandPalette), matching: find.byType(TextField)),
        'cases/monitoring');
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.byType(CommandPalette), findsNothing);
    expect(find.text('Monitoring cases').first.hitTestable(), findsOneWidget);
    ChatStore.endSession(session);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
      'closing the last chat view drains only queued turns and releases the requester',
      (t) async {
    final session = _Session();
    await _connect(t, session);
    final store = ChatStore.of(session);
    final socket = session.sockets.single;
    store.draft.text = 'first';
    await store.send();
    store.draft.text = 'second';
    await t.pump();
    await t.tap(find.byTooltip('Queue follow-up'));
    await t.pump();
    expect(store.queue.single.text, 'second');
    await t.pumpWidget(const SizedBox());
    for (final prompt in ['first', 'second']) {
      expect(socket.closed, isFalse);
      final request = socket.sent.last;
      expect(request['userMessage']['content'], prompt);
      socket.emit({
        'type': 'prompt_complete',
        'conversationId': request['conversationId'],
        'assistantMessageId': request['assistantMessageId'],
        'content': 'Done'
      });
      await t.pump();
      await t.pump();
    }
    expect(socket.closed, isTrue);
    expect(socket.sent.length, 2);
    ChatStore.endSession(session);
  });

  testWidgets('send queued turns in edited order, retaining unsent input',
      (t) async {
    final session = _Session();
    await _connect(t, session);
    final store = ChatStore.of(session);
    final socket = session.sockets.single;
    for (final input in ['first', 'next', 'third', 'remove']) {
      store.draft.text = input;
      await store.send();
      await t.pump();
    }
    expect(socket.sent.length, 1);
    expect(find.byTooltip('Send now'), findsNothing);
    await t.tap(find.byTooltip('Remove follow-up').last);
    await t.pump();
    await t.tap(find.byTooltip('Move to front').last);
    await t.pump();
    expect(store.queue.first.text, 'third');
    await t.tap(find.byTooltip('Edit follow-up').first);
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(find.byType(TextFormField), 'edited');
    await t.tap(find.text('Save'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(store.queue.map((e) => e.text), ['edited', 'next']);
    expect(jsonEncode(session.writes), isNot(contains('edited')));
    store.draft.text = 'unfinished';
    for (final prompt in ['first', 'edited', 'next']) {
      final request = socket.sent.last;
      expect(request['userMessage']['content'], prompt);
      final event = {
        'type': 'prompt_complete',
        'conversationId': request['conversationId'],
        'assistantMessageId': request['assistantMessageId'],
        'content': 'Done'
      };
      socket.emit(event);
      socket.emit(event);
      await t.pump();
      await t.pump();
    }
    expect(socket.sent.length, 3);
    expect(store.draft.text, 'unfinished');
    expect(store.queue, isEmpty);
    expect(store.pending, isNull);
    await t.pumpWidget(const SizedBox());
    ChatStore.endSession(session);
  });

  for (final stop in [true, false]) {
    testWidgets('queue remains scoped and paused after stop=$stop', (t) async {
      final session = _Session();
      await _connect(t, session);
      final store = ChatStore.of(session);
      final socket = session.sockets.single;
      store.draft.text = 'first';
      await store.send();
      store.draft.text = 'second';
      await store.send();
      if (stop) {
        await store.stop();
      } else {
        socket.emit({
          'type': 'prompt_error',
          'conversationId': store.selected!.id,
          'assistantMessageId': store.pending!.id
        });
      }
      await t.pump();
      final thread = store.selected;
      expect(store.pending, isNull);
      expect(store.queue.single.text, 'second');
      store.select(null);
      expect(store.queue, isEmpty);
      store.select(thread);
      expect(store.queue.single.text, 'second');
      final current = session.sockets.last;
      current.emit({
        'type': 'snapshot',
        'clients': [
          {'name': 'model'}
        ]
      });
      current.emit({'type': 'auth_ok'});
      await t.pump();
      expect(current.sent.length, stop ? 0 : 1);
      await t.tap(find.byTooltip('Send now'));
      await t.pump();
      expect(current.sent.last['userMessage']['content'], 'second');
      expect(store.queue, isEmpty);
      await store.stop();
      await t.pumpWidget(const SizedBox());
      ChatStore.endSession(session);
    });
  }

  for (final mode in [
    'Start',
    'Stop',
    'Restart',
    'revoked',
    'stale',
    'viewer',
    'changed'
  ]) {
    testWidgets('VM result power control validates available actions: $mode',
        (t) async {
      final session = await signIn(t, 860);
      final store = ChatStore.of(session);
      final vm = {
        'name': 'vm-1',
        'display_name': 'Test node',
        'can_manage': mode != 'revoked',
        'status': mode == 'Start' ? 'offline' : 'running'
      };
      session.inventory = [vm];
      final thread = ChatThread('t', 'VMs', writable: mode != 'viewer');
      thread.lines['reply'] = ChatLine.read({
        'role': 'assistant',
        'id': 'reply',
        'content': 'Your VM',
        'metadata': {
          'toolActivities': [
            {
              'id': 'activity',
              'state': 'completed',
              'label': 'Checking VMs',
              'targets': [
                {
                  'id': 'vm-1',
                  'name': 'Old name',
                  'type': 'vm',
                  'state': 'stopped',
                  'canManage': true
                }
              ]
            }
          ]
        }
      })!;
      store.threads['t'] = thread;
      store.select(thread);
      await t.pumpAndSettle();
      final button = find.byTooltip('Power options for Old name');
      if (mode == 'viewer') {
        expect(button, findsNothing);
        await t.tap(find.byTooltip('Open Old name'));
        await t.pumpAndSettle();
        expect(find.byType(VmInventory), findsOneWidget);
        expect(find.text('Test node'), findsOneWidget);
      } else {
        await t.tap(button);
        await t.pumpAndSettle();
        if (mode == 'revoked') {
          expect(find.byType(SimpleDialog), findsNothing);
          expect(find.text('VM action unavailable. Check Infrastructure.'),
              findsOneWidget);
        } else {
          expect(find.byType(SimpleDialog), findsOneWidget);
          if (mode == 'Start') expect(find.text('Start'), findsOneWidget);
          if (mode == 'Stop') expect(find.text('Stop'), findsOneWidget);
          if (mode == 'Restart') expect(find.text('Restart'), findsOneWidget);
        }
        expect(session.vmWrites, isEmpty);
      }
      expect(session.vmWrites, isEmpty);
      await t.pumpWidget(const SizedBox());
      ChatStore.endSession(session);
    });
  }

  testWidgets('VM power control shows choices without writing', (tester) async {
    final session = await signIn(tester, 860);
    session.inventory = [
      {
        'name': 'vm-1',
        'display_name': 'Bakery',
        'can_manage': true,
        'status': 'running'
      }
    ];
    final store = ChatStore.of(session);
    final thread = ChatThread('manage-route', 'VMs');
    thread.lines['reply'] = ChatLine.read({
      'role': 'assistant',
      'id': 'reply',
      'content': 'Found the VM.',
      'metadata': {
        'toolActivities': [
          {
            'id': 'inventory',
            'state': 'completed',
            'label': 'VM inventory',
            'targets': [
              {
                'id': 'vm-1',
                'name': 'Bakery',
                'type': 'vm',
                'state': 'running',
                'canManage': true
              }
            ]
          }
        ]
      }
    })!;
    store.threads[thread.id] = thread;
    store.select(thread);
    var opened = '';
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ChatPane(
      session: session,
      active: true,
      destinations: const {Destination.infra},
      openVm: (id) => opened = id,
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Power options for Bakery'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(session.vmWrites, isEmpty);
    expect(find.byType(SimpleDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('terminal icon opens the exact VM by canonical ID',
      (tester) async {
    final session = await signIn(tester, 860);
    final store = ChatStore.of(session);
    final thread = ChatThread('manage-route', 'VMs');
    thread.lines['reply'] = ChatLine.read({
      'role': 'assistant',
      'id': 'reply',
      'content': 'Found the VM.',
      'metadata': {
        'toolActivities': [
          {
            'id': 'inventory',
            'state': 'completed',
            'label': 'VM inventory',
            'targets': [
              {
                'id': 'vm-1',
                'name': 'Bakery',
                'type': 'vm',
                'state': 'running',
                'canManage': true
              }
            ]
          }
        ]
      }
    })!;
    store.threads[thread.id] = thread;
    store.select(thread);
    var opened = '';
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ChatPane(
      session: session,
      active: true,
      destinations: const {Destination.infra},
      openVm: (id) => opened = id,
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open Bakery'));
    expect(opened, 'vm-1');
    expect(session.vmWrites, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  const proposal = {
    'kind': 'host_power_preview',
    'data': {
      'host': {'id': 'ovh', 'displayName': 'private'},
      'action': 'reboot',
      'runningVmCount': 0,
      'unverifiedVmCount': 0,
      'confirmation': 'private',
      'confirmedImpact': true
    }
  };
  test(
      'host replay rejects unsupported hosts, actions and malformed workload data',
      () {
    final data = proposal['data'] as Map;
    for (final patch in [
      {
        'host': {'id': 'other'}
      },
      {'action': 'start'},
      {'runningVmCount': -1},
      {'runningServiceCount': '1'},
      {'unverifiedVmCount': null},
    ]) {
      final line = ChatLine.read({
        'id': 'a',
        'role': 'assistant',
        'metadata': {
          'artifacts': [
            {
              ...proposal,
              'data': {...data, ...patch}
            }
          ]
        }
      })!;
      expect(line.power, isEmpty);
    }
    for (final extra in [
      {'role': 'user'},
      {'pending': true},
      {'error': true}
    ]) {
      final line = ChatLine.read({
        'id': 'a',
        'role': 'assistant',
        'metadata': {
          'artifacts': [proposal]
        },
        ...extra
      })!;
      expect(line.power, isEmpty);
    }
  });
  for (final mode in [
    'idle',
    'busy',
    'unverified',
    'switch',
    'offline',
    'missing'
  ]) {
    testWidgets('host proposal fresh impact and scope: $mode', (t) async {
      final session = await signIn(t, 860);
      final store = ChatStore.of(session);
      store.draft.text = 'Restart OVH.';
      await store.send();
      final socket = session.sockets.single;
      final request = socket.sent.single;
      socket.emit({
        'type': 'prompt_complete',
        'conversationId': request['conversationId'],
        'assistantMessageId': request['assistantMessageId'],
        'artifacts': [proposal]
      });
      await t.pumpAndSettle();
      expect(find.text('No text response'), findsNothing);
      expect(session.hostReads, 0);
      final saved = session.writes.last;
      expect(jsonEncode(saved), isNot(contains('private')));
      expect(ChatLine.read(saved)!.power.keys, ['ovh']);
      if (mode == 'busy') {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyK);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        await t.enterText(
            find.descendant(
                of: find.byType(CommandPalette),
                matching: find.byType(TextField)),
            'another question');
        await t.pump();
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
      }
      final action = find.text('Restart OVH').last;
      await t.tap(action);
      await t.tap(action);
      await t.pump();
      expect(session.hostReads, 1);
      if (mode == 'switch') store.select(null);
      final busy = mode == 'busy';
      session.impact.complete({
        'host': 'ovh',
        'displayName': 'OVH',
        'hostStatus': mode == 'offline' ? 'offline' : 'online',
        'runningVmCount': 0,
        if (mode != 'missing') 'runningServiceCount': busy ? 3 : 0,
        'unverifiedVmCount': mode == 'unverified' ? 1 : 0
      });
      await t.pumpAndSettle();
      if (busy) {
        expect(find.text('Checking…'), findsNothing);
        expect(
            find.text('This interrupts 0 VMs and 3 services.'), findsOneWidget);
        expect(session.hostWrites, isEmpty);
        await t.enterText(find.byType(TextField).last, 'ovh');
        await t.pump();
        expect(
            t
                .widget<FilledButton>(
                    find.widgetWithText(FilledButton, 'Restart'))
                .onPressed,
            isNull);
        await t.enterText(find.byType(TextField).last, 'OVH');
        await t.pump();
        await t.tap(find.widgetWithText(FilledButton, 'Restart'));
        await t.pumpAndSettle();
      }
      if (mode == 'idle' || busy) {
        expect(session.hostWrites, [
          {
            'action': 'reboot',
            'runningVmCount': 0,
            'unverifiedVmCount': 0,
            'runningServiceCount': busy ? 3 : 0,
            if (busy) 'confirmedImpact': true,
            if (busy) 'confirmation': 'OVH'
          }
        ]);
        expect(find.text('Request sent'), findsWidgets);
      } else {
        expect(session.hostWrites, isEmpty);
      }
      await t.pumpWidget(const SizedBox());
      ChatStore.endSession(session);
    });
  }

  const unsafeCard = {
    'kind': 'app_navigation',
    'data': {
      'destination': 'settings',
      'path': 'https://example.invalid/private',
      'label': 'private'
    },
    'arguments': 'private'
  };

  test('navigation replay accepts only supported assistant destinations', () {
    final record = {
      'id': 'abc',
      'role': 'assistant',
      'metadata': {
        'artifacts': [
          unsafeCard,
          unsafeCard,
          for (final id in [
            'logout',
            'dashboard',
            'ide',
            'vms',
            '/settings',
            'mail/../settings',
            'status',
            null
          ])
            {
              'kind': 'app_navigation',
              'data': {'destination': id}
            },
          {
            'kind': 'unknown',
            'data': {'destination': 'mail'}
          },
        ]
      }
    };
    final line = ChatLine.read(record)!;
    expect(line.destinations, {Destination.settings});
    final serialized = line.toJson();
    expect(jsonEncode(serialized), isNot(contains('private')));
    expect(serialized['metadata']['artifacts'].single['data']['path'],
        '/settings');
    expect(ChatLine.read(serialized)!.destinations, {Destination.settings});
    for (final change in [
      {'role': 'user'},
      {'error': true},
      {'pending': true}
    ]) {
      expect(ChatLine.read({...record, ...change})!.destinations, isEmpty);
    }
  });

  testWidgets(
      'visual-only completion appears in both the main chat and shortcut',
      (t) async {
    final session = await signIn(t, 860);
    final store = ChatStore.of(session);
    store.draft.text = 'Order report';
    await store.send();
    final socket = session.sockets.single;
    final request = socket.sent.single;
    socket.emit({
      'type': 'prompt_complete',
      'conversationId': request['conversationId'],
      'assistantMessageId': request['assistantMessageId'],
      'artifacts': [
        {
          'kind': 'visualization',
          'title': 'Weekly report',
          'data': {
            'version': 1,
            'sections': [
              {
                'type': 'metrics',
                'items': [
                  {'label': 'Total', 'value': 45}
                ]
              }
            ]
          }
        }
      ]
    });
    await t.pumpAndSettle();
    expect(find.text('Weekly report'), findsOneWidget);
    expect(find.text('No text response'), findsNothing);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    await t.enterText(
        find.descendant(
            of: find.byType(CommandPalette), matching: find.byType(TextField)),
        'What happened on Monday?');
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(CommandPalette),
            matching: find.text('Weekly report')),
        findsOneWidget);
    expect(find.text('No text response'), findsNothing);
    await t.pumpWidget(const SizedBox());
    ChatStore.endSession(session);
  }, variant: TargetPlatformVariant.desktop());

  for (final shortcut in [false, true]) {
    testWidgets(
        'safe action opens a permitted page only on click, shortcut=$shortcut',
        (tester) async {
      final session = await signIn(tester, 860);
      final store = ChatStore.of(session);
      store.draft.text = 'Find Settings';
      await store.send();
      final socket = session.sockets.single;
      final request = socket.sent.single;
      socket.emit({
        'type': 'prompt_complete',
        'conversationId': request['conversationId'],
        'assistantMessageId': request['assistantMessageId'],
        'artifacts': [unsafeCard],
      });
      await tester.pumpAndSettle();
      expect(find.text('Open Settings'), findsOneWidget);
      expect(find.text('No text response'), findsNothing);
      expect(find.text('Log out'), findsNothing);
      expect(jsonEncode(session.writes), isNot(contains('private')));
      expect(
          session.writes.last['metadata']['artifacts'].single['data']
              ['destination'],
          'settings');
      if (shortcut) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
        await tester.enterText(
            find.descendant(
                of: find.byType(CommandPalette),
                matching: find.byType(TextField)),
            'my next question');
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.byType(CommandPalette), findsOneWidget);
        await tester.tap(find.descendant(
            of: find.byType(CommandPalette),
            matching: find.text('Open Settings')));
      } else {
        await tester.tap(find.text('Open Settings'));
      }
      await tester.pumpAndSettle();
      expect(find.byType(CommandPalette), findsNothing);
      expect(find.text('Log out'), findsOneWidget);
      expect(socket.sent, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });
  }

  test(
      'every available destination round trips through localized titles and paths',
      () {
    for (final page in Destination.values) {
      for (final name in page.names) {
        expect(
            Destination.matches(Destination.values, ' /$name/ ').first, page);
      }
    }
    final guest = Destination.values.where((d) => !d.requiresSession);
    expect(Destination.matches(guest, 'vms'), isEmpty);
    expect(Destination.matches(guest, 'mail'), isEmpty);
    for (final q in [
      'vms',
      '/dashboard/system/vms',
      'MAQUINAS VIRTUALES',
      'virtuelle  maskiner'
    ]) {
      expect(
          Destination.matches(Destination.values, q).first, Destination.infra);
    }
    for (final q in [
      'start VM x',
      'open my most recent email',
      'which VMs are running?'
    ]) {
      expect(Destination.matches(Destination.values, q), isEmpty);
    }
  });

  for (final width in [860.0, 1340.0]) {
    testWidgets('Chat sidebar keeps draft and conversation at $width',
        (t) async {
      final session = await signIn(t, width);
      final store = ChatStore.of(session);
      expect(find.text('Alex Example'), findsOneWidget);
      expect(find.byIcon(Icons.history), findsNothing);
      expect(find.text('Saved thread'), findsOneWidget);
      store.draft.text = 'Here is my draft';
      await t.tap(find.byTooltip('Home'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Infrastructure'), findsOneWidget);
      expect(find.text('Saved thread'), findsNothing);
      await t.tap(find.byTooltip('Usage'));
      await t.pumpAndSettle();
      expect(
          find.text('Usage is unlimited during Beta testing.'), findsOneWidget);
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Previous chats'));
      await t.pumpAndSettle();
      await t.tap(find.text('Saved thread'));
      await t.pumpAndSettle();
      expect(store.selected?.id, 'read');
      expect(find.text('Read only'), findsOneWidget);
      await t.tap(find.text('New chat'));
      await t.pumpAndSettle();
      expect(store.draft.text, 'Here is my draft');
      expect(session.sockets, hasLength(1));
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.desktop());
  }

  testWidgets('narrow sidebar opens history in a dismissible chooser',
      (t) async {
    final session = await signIn(t, 660);
    await t.tap(find.byTooltip('Previous chats'));
    await t.pumpAndSettle();
    await t.tap(find.text('Saved thread'));
    await t.pumpAndSettle();
    expect(ChatStore.of(session).selected?.id, 'read');
    expect(find.byType(Dialog), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.desktop());

  testWidgets(
      'shortcut routes exact aliases and lets questions continue in place',
      (t) async {
    final session = await signIn(t, 860);
    Future<void> open(String input) async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyK);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.enterText(
          find.descendant(
              of: find.byType(CommandPalette),
              matching: find.byType(TextField)),
          input);
      await t.pump();
    }

    await open('vms');
    expect(find.widgetWithText(ListTile, 'Ask AI'), findsOneWidget);
    expect(
        t
            .widget<ListTile>(find.widgetWithText(ListTile, 'Infrastructure'))
            .selected,
        true);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(t.widget<ListTile>(find.widgetWithText(ListTile, 'Ask AI')).selected,
        true);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.byType(CommandPalette), findsNothing);
    expect(find.byType(VmInventory), findsOneWidget);
    expect(session.writes, isEmpty);
    await open('start VM x');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.byType(CommandPalette), findsOneWidget);
    expect(ChatStore.of(session).draft.text, 'start VM x');
    expect(session.writes, isEmpty);
    await t.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.desktop());

  testWidgets(
      'new threads appear above recent conversations and below pinned ones',
      (t) async {
    final session = _Session();
    await _connect(t, session);
    final store = ChatStore.of(session);
    store.threads['read']!.pinned = true;
    store.threads['other'] = ChatThread('other', 'Older');
    store.draft.text = 'new prompt';
    await store.send();
    expect(store.threads.keys, ['read', store.selected!.id, 'other']);
    await store.stop();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
      'workspace refresh restores the new chat draft if selected chat disappears',
      (t) async {
    final session = _Session();
    await _connect(t, session);
    final store = ChatStore.of(session);
    store.draft.text = 'unsent new chat';
    final thread = ChatThread('archived', 'Previous chat');
    store.threads[thread.id] = thread;
    store.select(thread);
    store.draft.text = 'keep separate';
    await store.reload();
    expect(store.selected, isNull);
    expect(store.draft.text, 'unsent new chat');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
      'history rows reserve the Swift action area and use compact previews',
      (t) async {
    final session = _Session();
    final store = ChatStore.of(session);
    final thread = ChatThread('one', 'First conversation');
    thread.lines['line'] = ChatLine('line', false, 'Last reply', '');
    store.threads[thread.id] = thread;
    store.threads['two'] = ChatThread('two', 'Next conversation');
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(width: 220, child: ChatHistory(session: session)))));
    await t.pumpAndSettle();
    final first = find.text('First conversation');
    final preview = find.text('Last reply');
    expect(t.widget<Text>(preview).style!.fontSize, 11);
    expect(t.getTopLeft(first).dx, 21);
    expect(t.getTopLeft(preview).dy - t.getBottomLeft(first).dy, 3);
    final actions = find.byTooltip('Chat actions').first;
    expect(t.getSize(actions), const Size.square(24));
    expect(t.getTopRight(first).dx,
        lessThanOrEqualTo(t.getTopLeft(actions).dx - 5));
    expect(
        t.getTopLeft(find.text('Next conversation')).dy -
            t.getTopLeft(first).dy,
        56);
    await t.tapAt(t.getCenter(first), buttons: kSecondaryMouseButton);
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    expect(find.text('Pin'), findsOneWidget);
    expect(find.text('Archive'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('hovering chat history only rebuilds its action affordance',
      (t) async {
    final session = _Session();
    final store = ChatStore.of(session);
    for (var index = 0; index < 8; index++) {
      final thread = ChatThread('thread-$index', 'Thread $index');
      store.threads[thread.id] = thread;
    }
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: ChatHistory(session: session))));
    await t.pumpAndSettle();

    final title = find.text('Thread 0');
    final originalTitle = t.widget<Text>(title);
    final menu = find
        .ancestor(
            of: find.byTooltip('Chat actions').first,
            matching: find.byType(Opacity))
        .first;
    expect(t.widget<Opacity>(menu).opacity, 0);

    final pointer = await t.createGesture(kind: PointerDeviceKind.mouse);
    await pointer.addPointer(location: Offset.zero);
    await pointer.moveTo(t.getCenter(title));
    await t.pump();

    expect(t.widget<Opacity>(menu).opacity, 1);
    expect(identical(t.widget<Text>(title), originalTitle), isTrue,
        reason: 'pointer movement should not rebuild row text or previews');
    await pointer.removePointer();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
      'chat history scroll keeps hover menus quiet until scrolling ends',
      (t) async {
    final session = _Session();
    final store = ChatStore.of(session);
    for (var index = 0; index < 32; index++) {
      final thread = ChatThread('scroll-$index', 'Scroll thread $index');
      store.threads[thread.id] = thread;
    }
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body:
                SizedBox(height: 220, child: ChatHistory(session: session)))));
    await t.pumpAndSettle();

    final firstRow = find.text('Scroll thread 0');
    final pointerPosition = t.getCenter(firstRow);
    final pointer = await t.createGesture(kind: PointerDeviceKind.mouse);
    await pointer.addPointer(location: pointerPosition);
    await pointer.moveTo(pointerPosition);
    await t.pump();
    expect(
        t
            .widget<Opacity>(find
                .ancestor(
                    of: find.byTooltip('Chat actions').first,
                    matching: find.byType(Opacity))
                .first)
            .opacity,
        1);

    await t.sendEventToBinding(PointerScrollEvent(
        position: pointerPosition, scrollDelta: const Offset(0, 180)));
    await t.pump(const Duration(milliseconds: 40));
    final menuOpacity = find.ancestor(
        of: find.byTooltip('Chat actions'), matching: find.byType(Opacity));
    expect(
        t.widgetList<Opacity>(menuOpacity).every((menu) => menu.opacity == 0),
        isTrue);
    await t.pump(const Duration(milliseconds: 100));
    expect(t.widgetList<Opacity>(menuOpacity).any((menu) => menu.opacity == 1),
        isTrue);

    await pointer.removePointer();
    await t.pumpWidget(const SizedBox());
  });

  test('rename updates immediately, sends only title and rolls back on error',
      () async {
    final session = _HistorySession();
    final store = ChatStore.of(session);
    final t = ChatThread('owned', 'Before');
    store.threads[t.id] = t;
    final save = store.edit(t, HistoryAction.rename, name: ' After ');
    expect(t.title, 'After');
    expect(session.writes.single, {'title': 'After'});
    expect(await store.edit(t, HistoryAction.archive), false);
    session.response.completeError(const SessionFailure(503));
    expect(await save, false);
    expect(t.title, 'Before');
    final viewer = ChatThread('read', 'Shared', writable: false);
    store.threads[viewer.id] = viewer;
    expect(await store.edit(viewer, HistoryAction.pin), false);
    expect(session.writes, hasLength(1));
  });
  test('pin preserves workspace metadata and moves chat to top', () async {
    final session = _HistorySession();
    final store = ChatStore.of(session);
    final t = ChatThread('owned', 'Chat');
    t.workspaceMeta['folder'] = 'saved';
    store.threads['first'] = ChatThread('first', 'Other');
    store.threads[t.id] = t;
    final save = store.edit(t, HistoryAction.pin);
    final meta = session.writes.single['workspaceMeta'];
    expect(meta['folder'], 'saved');
    session.response.complete({
      'id': t.id,
      'title': t.title,
      'updatedAt': '2026-12-30T00:00:00Z',
      'workspaceMeta': meta
    });
    expect(await save, true);
    expect(t.pinned, true);
    expect(store.threads.values.first, t);
  });
  testWidgets('secondary click and dots show the same editable chat actions',
      (tester) async {
    final session = _Session();
    await _connect(tester, session);
    await tester.tap(find.byIcon(Icons.history));
    await tester.pumpAndSettle();
    final store = ChatStore.of(session);
    final t = ChatThread('owned', 'My thread');
    store.threads[t.id] = t;
    store.select(t);
    await tester.pump();
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    await tester.tap(find.text('My thread'), buttons: 2);
    await tester.pumpAndSettle();
    for (final label in ['Rename', 'Pin', 'Archive']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  const file = {'id': 'photo1', 'name': 'saved.jpg', 'type': 'image/jpeg'};
  const preview = 'data:image/jpeg;base64,/9j/2Q==';
  final bytes = Uint8List.fromList([255, 216, 255, 217]);

  test('Private history accepts opaque image references only', () {
    final thread = ChatThread.history({
      'conversations': [
        {
          'id': 'thread',
          'messages': [
            {
              'id': 'a',
              'role': 'user',
              'metadata': {
                'files': [
                  file,
                  {...file, 'id': 'https://wrong.invalid'},
                  {...file, 'owner': 'someone'},
                  {...file, 'type': 'text/html'},
                  {...file, 'id': '../photo1'}
                ]
              },
            }
          ]
        }
      ]
    }, 'demo')
        .single;
    expect(thread.lines['a']!.images.single.photo!.id, 'photo1');
    expect(ChatImage.decodePreview('https://wrong.invalid'), isNull);
    expect(ChatImage.decodePreview(preview + 'a' * 12288), isNull);
  });

  testWidgets(
      'Live sibling images use slots, stable indices and one durable row',
      (tester) async {
    final session = _Session();
    await _connect(tester, session);
    final socket = session.sockets.single;
    final store = ChatStore.of(session);
    final thread = store.threads['read']!;
    store.select(thread);
    const base = {'conversationId': 'read', 'messageId': 'm'};
    socket.emit({
      ...base,
      'conversationId': 'other',
      'type': 'image_slots',
      'count': 1
    });
    socket.emit({...base, 'type': 'image_slots', 'count': 26});
    await tester.pump();
    expect(thread.lines.containsKey('m'), false);
    socket.emit({...base, 'type': 'image_slots', 'count': 2});
    socket.emit(
        {...base, 'type': 'image_preview', 'index': 1, 'preview': preview});
    await tester.pump();
    final images = thread.lines['m']!.images;
    expect(images[0].preview, isNull);
    expect(images[1].preview, bytes);
    socket.emit({...base, 'type': 'image_ready', 'index': 1, 'file': file});
    await tester.pump();
    await tester.pump();
    expect(images[1].photo!.id, 'photo1');
    expect(images[1].preview, isNull);
    expect(session.reads, contains('files/photo1:thumbnail'));
    expect(session.reads, contains('files/photo1:original'));
    socket.emit({
      ...base,
      'type': 'prompt_started',
      'assistantMessageId': 'assistant',
      'userMessage': {
        'id': 'm',
        'content': 'Question',
        'files': [file]
      }
    });
    await tester.pump();
    expect(thread.lines['m']!.content, 'Question');
    expect(thread.lines['m']!.images.single.photo!.id, 'photo1');
    expect(session.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Cancelled and expired image batches never create persisted rows',
      (tester) async {
    final session = _Session();
    await _connect(tester, session);
    final store = ChatStore.of(session);
    final thread = store.threads['read']!;
    store.select(thread);
    for (final count in [1, 0, 1]) {
      session.sockets.single.emit({
        'type': 'image_slots',
        'conversationId': 'read',
        'messageId': 'batch',
        'count': count
      });
      await tester.pump();
      expect(thread.lines.containsKey('batch'), count == 1);
    }
    await tester.pump(const Duration(minutes: 2));
    expect(thread.lines.containsKey('batch'), false);
    expect(session.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Private image sends preserve order and persist no base64',
      (tester) async {
    final session = _Session();
    await _connect(tester, session);
    final store = ChatStore.of(session);
    for (final name in ['a.jpg', 'b.jpg', 'c.jpg', 'd.jpg']) {
      store.uploads.add(ChatUpload(name, bytes, bytes, bytes.length));
    }
    await store.send();
    final events = session.sockets.single.sent;
    expect(events.first['count'], 4);
    expect(events.where((e) => e['type'] == 'image_preview').length, 4);
    expect(
        events.where((e) => e['type'] == 'image_ready').map((e) => e['index']),
        unorderedEquals([0, 1, 2, 3]));
    expect(events.last['type'], 'prompt_request');
    expect(events.last['userMessage']['files'].last['id'], 'private-d');
    expect(jsonEncode(events.last['userMessage']), isNot(contains('base64')));
    expect(session.writes.first['metadata']['files'].first['id'], 'private-a');
    expect(jsonEncode(session.writes), isNot(contains('base64')));
    await store.stop();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Private upload failure cancels live batch and restores draft',
      (tester) async {
    final session = _Session()..failUpload = true;
    await _connect(tester, session);
    final store = ChatStore.of(session);
    store.draft.text = 'question';
    store.uploads.add(ChatUpload('a.jpg', bytes, bytes, bytes.length));
    await store.send();
    expect(session.sockets.single.sent.last['count'], 0);
    expect(session.writes, isEmpty);
    expect(store.uploads.single.name, 'a.jpg');
    expect(store.draft.text, 'question');
    await tester.pumpWidget(const SizedBox());
  });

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
    var sidebarUpdates = 0;
    var paneUpdates = 0;
    var activeLineUpdates = 0;
    var unrelatedLineUpdates = 0;
    store.historyChanges.addListener(() => sidebarUpdates++);
    store.paneChanges.addListener(() => paneUpdates++);
    store
        .lineChanges(request['assistantMessageId'] as String)
        .addListener(() => activeLineUpdates++);
    final otherLine = store.selected!.lines.values
        .firstWhere((line) => line.id != request['assistantMessageId']);
    store.lineChanges(otherLine.id).addListener(() => unrelatedLineUpdates++);
    final sidebarBeforeGeneralUpdate = sidebarUpdates;
    store.notifyListeners();
    expect(paneUpdates, 1,
        reason: 'general chat state still updates the active pane');
    expect(sidebarUpdates, sidebarBeforeGeneralUpdate,
        reason: 'general chat state does not rebuild the history sidebar');
    final lineOrderBeforeStream = store.transcriptLines(store.selected);
    final sidebarBeforeTool = sidebarUpdates;
    final lineBeforeTool = activeLineUpdates;
    socket.emit({
      ...base,
      'type': 'prompt_tool',
      'toolId': 'abc',
      'toolState': 'running',
      'toolProgressLabel': 'Reading inventory'
    });
    await tester.pump(const Duration(milliseconds: 33));
    await tester.pump();
    expect(find.text('Reading inventory'), findsOneWidget);
    expect(sidebarUpdates, sidebarBeforeTool,
        reason: 'tool progress does not rebuild the history sidebar');
    expect(activeLineUpdates, greaterThan(lineBeforeTool),
        reason: 'tool progress rebuilds only its transcript row');
    final sidebarBeforeStream = sidebarUpdates;
    final lineBeforeStream = activeLineUpdates;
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
    await tester.pump(const Duration(milliseconds: 33));
    await tester.pump();
    expect(find.text('Good'), findsNothing,
        reason: 'the native transcript shows progress until completion');
    expect(sidebarUpdates, sidebarBeforeStream,
        reason:
            'stream chunks update the transcript without rebuilding history');
    expect(activeLineUpdates, greaterThan(lineBeforeStream),
        reason: 'stream chunks notify only the active transcript row');
    expect(unrelatedLineUpdates, 0,
        reason: 'stream chunks do not rebuild other transcript rows');
    expect(
        identical(store.transcriptLines(store.selected), lineOrderBeforeStream),
        isTrue,
        reason: 'stream deltas reuse the unchanged transcript line order');
    socket.emit({...base, 'type': 'prompt_complete', 'content': 'Done'});
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(sidebarUpdates, greaterThan(sidebarBeforeStream));
    expect(session.writes.last['pending'], false);
    expect(session.writes.last['metadata']['toolProgressLabel'], isNull);
    expect(session.writes.last['metadata']['toolActivities'].single['label'],
        'Reading inventory');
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

  test('chat history preview cache reuses rows and invalidates changed text',
      () {
    var computations = 0;
    final cache = ChatHistoryPreviewCache(onCompute: () => computations++);
    final line = ChatLine('line', false, '**A short answer**', 'now');

    expect(cache.preview(line), 'A short answer');
    expect(cache.preview(line), 'A short answer');
    expect(computations, 1);

    line.content = '**An updated answer**';
    expect(cache.preview(line), 'An updated answer');
    expect(computations, 2);
  });
}
