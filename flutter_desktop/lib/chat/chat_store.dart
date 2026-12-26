import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../session.dart';
import 'chat_data.dart';

// The shortcut and main pane share one connection per authenticated session.
class ChatStore extends ChangeNotifier {
  ChatStore._(this.session);
  final DesktopSession session;
  static final _stores = Expando<ChatStore>();
  static ChatStore of(DesktopSession session) =>
      _stores[session] ??= ChatStore._(session);
  static void endSession(DesktopSession session) {
    final store = _stores[session];
    _stores[session] = null;
    if (store == null) return;
    store._ended = true;
    store._disconnect();
    store._deadline?.cancel();
  }

  final draft = TextEditingController();
  final _drafts = <String, String>{};
  final _buffers = <String, String>{};
  final threads = <String, ChatThread>{};
  ChatThread? selected;
  ChatLine? pending;
  bool loading = false, loadFailed = false, saveFailed = false;
  bool _ended = false, _authenticated = false, _connecting = false;
  int _users = 0, _generation = 0, _revision = 0;
  String _model = '';
  WebSocket? _socket;
  Timer? _retry, _deadline, _handshake;
  Future<void> _writes = Future.value();

  bool get ready => _authenticated && _model.isNotEmpty;
  bool get connected => _authenticated;
  bool get busy =>
      pending != null || selected?.lines.values.lastOrNull?.pending == true;
  bool get _needed => !_ended && (_users > 0 || pending != null);

  void attach() {
    _users++;
    if (_users == 1 && !_ended) {
      scheduleMicrotask(() {
        if (!_needed) return;
        _connect();
        if (pending == null) reload();
      });
    }
  }

  void detach() {
    _users--;
    scheduleMicrotask(() {
      if (!_needed) _disconnect();
    });
  }

  Future<void> reload() async {
    if (_ended || loading || pending != null) return;
    final revision = _revision;
    loading = true;
    notifyListeners();
    try {
      await _writes;
      if (_ended) return;
      final data = ChatThread.history(
          await session.getJson('ai/workspace'), session.userId);
      if (_ended || revision != _revision || pending != null) return;
      threads
        ..clear()
        ..addEntries(data.map((c) => MapEntry(c.id, c)));
      if (selected != null) {
        final current = threads[selected!.id];
        if (current == null) draft.clear();
        selected = current;
      }
      loadFailed = false;
    } catch (_) {
      loadFailed = true;
    } finally {
      loading = false;
      if (!_ended) notifyListeners();
    }
  }

  void select(ChatThread? thread) {
    if (pending != null || selected == thread) return;
    _drafts[selected?.id ?? ''] = draft.text;
    selected = thread;
    draft.text = _drafts[thread?.id ?? ''] ?? '';
    _buffers.clear();
    notifyListeners();
  }

  Future<void> _connect() async {
    if (!_needed || _socket != null || _connecting) return;
    final epoch = ++_generation;
    _connecting = true;
    try {
      final socket = await session.openChatSocket();
      if (!_needed || epoch != _generation) {
        socket.close();
        return;
      }
      _socket = socket;
      _connecting = false;
      _handshake = Timer(const Duration(seconds: 15), () => _lost(epoch));
      socket.listen((frame) {
        if (epoch != _generation) return;
        try {
          final raw = frame is String ? frame : utf8.decode(frame as List<int>);
          if (raw.length > 2097152) return;
          final data = jsonDecode(raw);
          if (data is ChatJson) _event(data, epoch);
        } on FormatException {
          return;
        }
      },
          onError: (_) => _lost(epoch),
          onDone: () => _lost(epoch),
          cancelOnError: true);
    } catch (_) {
      _lost(epoch);
    }
  }

  void _disconnect() {
    ++_generation;
    _connecting = false;
    _retry?.cancel();
    _handshake?.cancel();
    _authenticated = false;
    _model = '';
    _socket?.close();
    _socket = null;
  }

  void _lost(int epoch) {
    if (_generation != epoch) return;
    _disconnect();
    if (pending != null) _finish(failed: true);
    if (_needed) {
      _retry = Timer(const Duration(seconds: 4), () {
        _connect();
        reload();
      });
    }
    if (!_ended) notifyListeners();
  }

  void _event(ChatJson event, int epoch) {
    final type = event['type'];
    if (type == 'auth_error') {
      _lost(epoch);
      return;
    }
    if (type == 'auth_ok') {
      _authenticated = true;
      _handshake?.cancel();
      notifyListeners();
      return;
    }
    if (type == 'snapshot' || type == 'update') {
      if (type == 'snapshot') _model = '';
      final clients =
          type == 'snapshot' ? rows(event['clients']) : rows([event['client']]);
      num best = -1;
      for (final client in clients) {
        final name = text(client['name']);
        final rate = client['model'] is Map ? client['model']['tps'] : null;
        final speed = rate is num ? rate : 0;
        if (name.isNotEmpty && speed > best) {
          _model = name;
          best = speed;
        }
      }
      notifyListeners();
      return;
    }
    if (!_authenticated) return;
    final thread = selected;
    if (type == 'conversation_updated') {
      _updateHistory(event);
      return;
    }
    if (thread == null ||
        thread.id != chatId(event['conversationId']) ||
        !const {
          'prompt_started',
          'prompt_tool',
          'prompt_delta',
          'prompt_complete',
          'prompt_error'
        }.contains(type)) return;
    final id = chatId(event['assistantMessageId'] ??
        event['turnId'] ??
        (type == 'prompt_error' ? pending?.id : null));
    if (id.isEmpty) return;
    if (type == 'prompt_started') {
      final user = event['userMessage'];
      if (user is ChatJson) {
        final line = ChatLine.read({...user, 'role': 'user'});
        if (line != null) thread.lines.putIfAbsent(line.id, () => line);
      }
      thread.lines.putIfAbsent(
          id,
          () => ChatLine(
              id, false, '', DateTime.now().toUtc().toIso8601String(),
              pending: true));
    }
    final line = thread.lines[id];
    if (line == null || !line.pending || line.user) return;
    ++_revision;
    final mine = pending == line;
    if (mine) _resetDeadline();
    if (type == 'prompt_tool') {
      line.tool(event);
      if (mine) _persist(thread, line);
    }
    if (type == 'prompt_delta') {
      final value = (_buffers[id] ?? line.content) + text(event['delta']);
      if (value.length > 2097152) return;
      _buffers[id] = value;
      line.content = publicAnswer(value);
      line.label = '';
    }
    if (type == 'prompt_complete' || type == 'prompt_error') {
      if (type == 'prompt_complete' && text(event['content']).isNotEmpty) {
        line.content = publicAnswer(event['content']);
      }
      _buffers.remove(id);
      if (mine) {
        _finish(failed: type == 'prompt_error');
        return;
      }
      line
        ..pending = false
        ..label = ''
        ..failed = type == 'prompt_error';
    }
    notifyListeners();
  }

  void _updateHistory(ChatJson event) {
    final id = chatId(event['conversationId']);
    final updatedAt = DateTime.tryParse(text(event['updatedAt']));
    final pinned = event['pinned'];
    final archived = event['archived'];
    final title = event['title'];
    if (id.isEmpty ||
        updatedAt == null ||
        title is! String ||
        pinned is! bool ||
        archived is! bool) return;
    bool consistent(bool enabled, Object? date) =>
        enabled ? DateTime.tryParse(text(date)) != null : date == null;
    if (!consistent(pinned, event['sidebarPinnedAt']) ||
        !consistent(archived, event['archivedAt'])) return;
    final thread = threads[id];
    if (thread == null) {
      if (!archived && pending == null) reload();
      return;
    }
    if (thread.updatedAt?.isAfter(updatedAt) == true) return;
    // Reject older workspace responses without replacing the active turn.
    ++_revision;
    thread
      ..title = title
      ..pinned = pinned
      ..updatedAt = updatedAt;
    if (archived) {
      threads.remove(id);
      if (selected == thread && pending == null) select(null);
    } else {
      final ordered = threads.values.toList()
        ..sort((a, b) {
          if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
          return (b.updatedAt?.microsecondsSinceEpoch ?? 0)
              .compareTo(a.updatedAt?.microsecondsSinceEpoch ?? 0);
        });
      threads
        ..clear()
        ..addEntries(ordered.map((t) => MapEntry(t.id, t)));
    }
    notifyListeners();
  }

  void _resetDeadline() {
    _deadline?.cancel();
    _deadline = Timer(const Duration(minutes: 12), () => _lost(_generation));
  }

  String _path(ChatThread thread) =>
      'ai/conversations/' + thread.id + '/messages';

  void _persist(ChatThread thread, ChatLine line) {
    final json = line.toJson();
    _writes = _writes.then((_) async {
      if (_ended) return;
      try {
        await session.putJson(_path(thread), json);
      } catch (_) {
        saveFailed = true;
        if (!_ended) notifyListeners();
      }
    });
  }

  void _finish({bool failed = false}) {
    final line = pending!;
    _deadline?.cancel();
    line
      ..pending = false
      ..failed = failed
      ..label = '';
    _buffers.remove(line.id);
    _persist(selected!, line);
    pending = null;
    ++_revision;
    if (!_needed) _disconnect();
    notifyListeners();
  }

  Future<void> stop() async {
    if (pending == null) return;
    // Closing the requester revokes the gateway's outstanding tool tickets.
    _disconnect();
    if (pending!.content.isEmpty) pending!.content = 'Stopped';
    _finish();
    _connect();
    await _writes;
  }

  Future<void> send() async {
    final prompt = draft.text.trim();
    if (_ended ||
        busy ||
        !ready ||
        selected?.writable == false ||
        prompt.isEmpty ||
        prompt.length > 16384) return;
    final now = DateTime.now().toUtc();
    final user = ChatLine(freshId(), true, prompt, now.toIso8601String());
    final answer = ChatLine(freshId(), false, '',
        now.add(const Duration(milliseconds: 1)).toIso8601String(),
        pending: true);
    final creating = selected == null;
    final thread = selected ??
        ChatThread(freshId(), String.fromCharCodes(prompt.runes.take(72)));
    final context = thread.lines.values
        .where((m) => !m.pending && !m.failed && m.content.isNotEmpty)
        .toList();
    selected = thread;
    pending = answer;
    saveFailed = false;
    _revision++;
    threads[thread.id] = thread;
    thread.lines[user.id] = user;
    thread.lines[answer.id] = answer;
    draft.clear();
    if (creating) _drafts.remove('');
    notifyListeners();
    final prepared = _writes.then((_) async {
      if (_ended) return;
      if (creating)
        await session.postJson('ai/conversations',
            {'id': thread.id, 'title': thread.title, 'modelStrategy': 'auto'});
      if (_ended) return;
      await session.putJson(_path(thread), user.toJson());
      if (!_ended) await session.putJson(_path(thread), answer.toJson());
    });
    _writes = prepared.catchError((_) {});
    try {
      await prepared;
    } catch (_) {
      if (_ended || pending != answer) return;
      saveFailed = true;
      pending = null;
      thread.lines.remove(user.id);
      thread.lines.remove(answer.id);
      if (draft.text.isEmpty) draft.text = prompt;
      if (creating) {
        threads.remove(thread.id);
        selected = null;
      }
      if (!_needed) _disconnect();
      notifyListeners();
      return;
    }
    if (_ended || pending != answer) return;
    if (!ready) {
      _lost(_generation);
      return;
    }
    try {
      _socket!.add(jsonEncode({
        'type': 'prompt_request',
        'conversationId': thread.id,
        'assistantMessageId': answer.id,
        'clientName': _model,
        'temperature': 0.35,
        'userMessage': {
          'id': user.id,
          'content': prompt,
          'createdAt': user.createdAt,
          'files': []
        },
        'messages': [
          for (final line
              in context.skip(context.length > 30 ? context.length - 30 : 0))
            {'role': line.user ? 'user' : 'assistant', 'content': line.content},
          {'role': 'user', 'content': prompt}
        ]
      }));
      _resetDeadline();
    } catch (_) {
      _lost(_generation);
    }
  }
}
