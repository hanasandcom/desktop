import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../gallery/gallery_library.dart';
import 'chat_images.dart';
import 'shared_draft.dart';
import 'chat_power.dart';

import '../session.dart';
import 'chat_data.dart';
import 'chat_browser.dart';

class FollowUp {
  FollowUp(this.text);
  String text;
}

// The shortcut and main pane share one connection per authenticated session.
class ChatStore extends ChangeNotifier {
  ChatStore._(this.session) {
    draft.addListener(_draftChanged);
  }
  final _sync = <String, SharedDraft>{};
  final _warnings = <String, DraftWarning>{};
  bool _sendingDraft = false;
  String get _key => selected?.id ?? '';
  DraftWarning? get draftWarning => _warnings[_key];
  bool get unsupportedDraft =>
      uploads.any((f) => !f.sendable) ||
      uploads.length > 25 ||
      uploads.fold<int>(0, (n, f) => n + f.jpeg.length) > imageBudget;

  SharedDraft _shared(String key) => _sync.putIfAbsent(key, () {
        final chat = key.isEmpty ? 'new' : key;
        return SharedDraft(
            (query, body) => session.draftRequest(chat, query, body),
            DraftCache(session.userId, chat), (text, files) {
          if (_ended || _key == key && _sendingDraft) return;
          _drafts[key] = text;
          _uploads[key] = files;
          if (_key == key) {
            if (draft.text != text) draft.text = text;
            notifyListeners();
          }
        }, (warning) {
          if (_ended || _warnings[key] == warning) return;
          if (warning == null) {
            _warnings.remove(key);
          } else {
            _warnings[key] = warning;
          }
          if (_key == key) notifyListeners();
        });
      });

  void _draftChanged({bool filesChanged = false}) {
    if (session.isVisualReview ||
        _ended ||
        _sendingDraft ||
        (_drafts[_key] ?? '') == draft.text && !filesChanged) return;
    _drafts[_key] = draft.text;
    _shared(_key).edit(draft.text, uploads);
  }

  void _startDraft() {
    if (!_ended && _users > 0 && selected?.writable != false)
      _shared(_key).activate();
  }

  void _finishDraft(String key, {required bool sent}) {
    if (!_sendingDraft) return;
    _sendingDraft = false;
    if (sent && key != _key) {
      _drafts.remove(key);
      _shared(key).edit('', [], explicit: false);
      _shared(key).pause();
    }
    _drafts[_key] = draft.text;
    if (!sent || key == _key || draft.text.isNotEmpty || uploads.isNotEmpty) {
      _shared(_key).edit(draft.text, uploads, explicit: false);
    }
    _startDraft();
  }

  static const _appParityPrimer = '''
You are running inside the Hanasand Desktop app, not a standalone script. If the user asks for website-to-app parity, native app work, Hanasand desktop app work, or share functionality, first ground yourself in this repository:
- Read README.md and Package.swift.
- Start from Sources/Hanasand/Hanasand.swift and trace the relevant native views, model methods, API helpers, and current authentication/session handling.
- Trace the website implementation, API helpers, backend endpoints, native app footholds, auth/session handling, and existing tests before proposing or editing.
- Prefer implementing in the real desktop and web surfaces the user uses, then verify through those surfaces. Do not ask the user to provide endpoint names or file paths that can be discovered locally.
''';
  final DesktopSession session;
  double visualReviewTargetScrollOffset = 0;
  final historyChanges = ChangeNotifier();
  final paneChanges = ChangeNotifier();
  final _lineChanges = <String, ValueNotifier<int>>{};
  final _pendingLineNotifications = <String>{};
  ChatThread? _transcriptThread;
  int _transcriptLength = -1;
  List<ChatLine>? _transcriptOrder;

  List<ChatLine> transcriptLines(ChatThread? thread) {
    if (thread == null) return const [];
    if (_transcriptThread != thread ||
        _transcriptLength != thread.lines.length ||
        _transcriptOrder == null) {
      _transcriptThread = thread;
      _transcriptLength = thread.lines.length;
      _transcriptOrder = thread.lines.values.toList(growable: false);
    }
    return _transcriptOrder!;
  }

  Listenable lineChanges(String lineID) =>
      _lineChanges.putIfAbsent(lineID, () => ValueNotifier<int>(0));

  @override
  void notifyListeners() {
    _transcriptThread = null;
    _transcriptLength = -1;
    _transcriptOrder = null;
    super.notifyListeners();
    paneChanges.notifyListeners();
  }

  void notifyHistoryListeners() => historyChanges.notifyListeners();

  final powerRequests = PowerRequests();
  bool canRequestPower(String thread, String line, String host, String action) {
    final current = selected;
    return !_ended &&
        current != null &&
        current.id == thread &&
        current.writable &&
        current.lines[line]?.power[host]?['data']['action'] == action;
  }

  static final _stores = Expando<ChatStore>();
  static ChatStore of(DesktopSession session) =>
      _stores[session] ??= ChatStore._(session);
  static void endSession(DesktopSession session) {
    final store = _stores[session];
    _stores[session] = null;
    if (store == null) return;
    for (final shared in store._sync.values) {
      shared.close();
    }
    store.draft.removeListener(store._draftChanged);
    store._clearSlots();
    store._uploads.clear();
    store._queues.clear();
    store._ended = true;
    store._disconnect();
    store._deadline?.cancel();
    store._observer?.cancel();
    store._deltaNotification?.cancel();
    for (final notifier in store._lineChanges.values) {
      notifier.dispose();
    }
    store._lineChanges.clear();
    store._pendingLineNotifications.clear();
  }

  late final library = GalleryLibrary(session);
  final _slots = <String, Timer>{};
  final _uploads = <String, List<ChatUpload>>{};
  List<ChatUpload> get uploads =>
      _uploads.putIfAbsent(selected?.id ?? '', () => []);
  bool preparingImages = false, imageError = false;
  void Function()? _cancelUpload;

  final draft = TextEditingController();
  final _queues = <String, List<FollowUp>>{};
  final _editing = <FollowUp>{};
  List<FollowUp> get queue =>
      List.unmodifiable(_queues[selected?.id] ?? const <FollowUp>[]);
  bool get canQueue =>
      pending != null &&
      selected?.writable == true &&
      !preparingImages &&
      uploads.isEmpty &&
      !_ended;

  void removeFollowUp(FollowUp item) {
    if (_queues[selected?.id]?.remove(item) == true) notifyListeners();
  }

  void moveFollowUp(FollowUp item, int to) {
    final items = _queues[selected?.id];
    if (items == null || to < 0 || to >= items.length || !items.remove(item))
      return;
    items.insert(to, item);
    notifyListeners();
  }

  bool beginEdit(FollowUp item) => queue.contains(item) && _editing.add(item);
  void endEdit(FollowUp item, String? value) {
    if (!_editing.remove(item) || _ended || !queue.contains(item)) return;
    final next = value?.trim();
    if (next != null && next.isNotEmpty && next.length <= 16384)
      item.text = next;
    notifyListeners();
  }

  Future<void> sendNext() async {
    final items = _queues[selected?.id];
    if (items == null ||
        items.isEmpty ||
        busy ||
        !ready ||
        _ended ||
        preparingImages ||
        selected?.writable != true ||
        _editing.isNotEmpty ||
        threads[selected?.id] != selected) return;
    await _send(items.removeAt(0));
  }

  final _drafts = <String, String>{};
  final _buffers = <String, String>{};
  final threads = <String, ChatThread>{};
  ChatThread? selected;
  ChatLine? pending;
  bool loading = false, loadFailed = false, saveFailed = false;
  bool _ended = false, _authenticated = false, _connecting = false;
  int _users = 0, _generation = 0, _revision = 0;
  String _model = '';
  final _availableModels = <String, num>{};
  String _availability = '';
  bool get modelUnavailable => _availability == 'unavailable';
  bool get modelStarting => _availability == 'starting';
  WebSocket? _socket;
  Timer? _retry, _deadline, _handshake, _deltaNotification;
  Future<void> _writes = Future.value();

  void _scheduleLineNotification(String lineID) {
    _pendingLineNotifications.add(lineID);
    if (_deltaNotification != null) return;
    _deltaNotification = Timer(const Duration(milliseconds: 32), () {
      _deltaNotification = null;
      if (_ended) return;
      final changed = _pendingLineNotifications.toList(growable: false);
      _pendingLineNotifications.clear();
      for (final id in changed) {
        final notifier = _lineChanges[id];
        if (notifier != null) notifier.value++;
      }
    });
  }

  // The gateway renews a 12-minute idle lease on tool, browser and text events.
  // Allow its terminal event to arrive before inferring a local interruption.
  static const _idle = Duration(minutes: 13);
  final _activity = <(String, String), DateTime>{};
  final _interrupted = <(String, String)>{};
  Timer? _observer;

  void _watchObserver() {
    _observer?.cancel();
    final thread = selected;
    if (thread == null || !_needed || pending != null) return;
    final now = DateTime.now();
    DateTime? first;
    for (final line in thread.lines.values) {
      if (!line.pending) continue;
      final key = (thread.id, line.id);
      final seen = _activity.putIfAbsent(key, () => now);
      if (first == null || seen.isBefore(first)) first = seen;
    }
    if (first == null) return;
    final cutoff = first.add(_idle);
    _observer = Timer(cutoff.difference(now), () {
      if (selected != thread || !_needed || pending != null) return;
      for (final line in thread.lines.values) {
        if (!line.pending) continue;
        final key = (thread.id, line.id);
        final seen = _activity[key];
        if (seen == null || seen.add(_idle).isAfter(cutoff)) continue;
        _clearBrowsers(line.id);
        _interrupted.add(key);
        _buffers.remove(line.id);
        line
          ..pending = false
          ..label = ''
          ..failed = true;
      }
      _watchObserver();
      notifyListeners();
      reload();
    });
  }

  void _reconcile(Object? workspace, List<ChatThread> history) {
    final now = DateTime.now();
    final stamps = <(String, String), DateTime>{};
    for (final thread in rows((workspace as Map)['conversations'])) {
      for (final message in rows(thread['messages'])) {
        if (message['pending'] != true) continue;
        final key = (chatId(thread['id']), chatId(message['id']));
        final meta = message['metadata'];
        final progress = meta is Map ? meta['lastProgressAt'] : null;
        final stamp = DateTime.tryParse(text(message['updatedAt'])) ??
            DateTime.tryParse(text(message['createdAt']));
        if (stamp != null) stamps[key] = stamp;
        if (progress is int &&
            progress > (stamp?.millisecondsSinceEpoch ?? 0) &&
            progress <= now.millisecondsSinceEpoch) {
          stamps[key] = DateTime.fromMillisecondsSinceEpoch(progress);
        }
      }
    }
    final active = <(String, String)>{};
    for (final thread in history) {
      final previous = threads[thread.id];
      for (final entry in thread.lines.entries) {
        final line = entry.value;
        if (!line.pending) continue;
        final key = (thread.id, line.id);
        final old = previous?.lines[line.id];
        // A pending workspace snapshot can lag behind the terminal frame.
        if (old != null &&
            !old.user &&
            !old.pending &&
            !_interrupted.contains(key)) {
          thread.lines[line.id] = old;
          continue;
        }
        active.add(key);
        final saved = stamps[key];
        final seen = _activity[key];
        if (seen == null ||
            (saved != null && !saved.isAfter(now) && saved.isAfter(seen))) {
          _activity[key] = saved != null && saved.isBefore(now) ? saved : now;
        }
        if (_interrupted.contains(key) ||
            now.difference(_activity[key]!) >= _idle) {
          _interrupted.add(key);
          line
            ..pending = false
            ..failed = true
            ..label = ''
            ..content = old?.content ?? line.content;
        } else if (old != null &&
            old.pending &&
            (saved == null || seen != null && !saved.isAfter(seen))) {
          thread.lines[line.id] = old;
        }
      }
    }
    _activity.removeWhere((key, _) => !active.contains(key));
    _interrupted.removeWhere((key) => !active.contains(key));
    _buffers.removeWhere((id, _) => !active.contains((selected?.id, id)));
  }

  bool get ready => _authenticated && _model.isNotEmpty;
  bool get connected => _authenticated;
  bool get busy =>
      pending != null ||
      selected?.lines.values.any((line) => line.pending) == true;
  // Keep the requester alive while the previous answer is being saved,
  // even if its last view (for example Cmd+K) was just dismissed.
  Object? _handoff;
  bool get _needed =>
      !_ended && (_users > 0 || pending != null || _handoff != null);

  void attach() {
    _users++;
    if (_users == 1 && !_ended) {
      scheduleMicrotask(() {
        if (!_needed) return;
        if (!session.isVisualReview) {
          _connect();
          _startDraft();
        }
        _watchObserver();
        if (pending == null) reload();
      });
    }
  }

  void detach() {
    _users--;
    if (_users == 0) _sync[_key]?.pause();
    scheduleMicrotask(() {
      if (!_needed) _disconnect();
    });
  }

  final _saving = <String>{};
  bool canEdit(ChatThread thread) =>
      !_ended &&
      thread.writable &&
      threads[thread.id] == thread &&
      chatId(thread.id).isNotEmpty &&
      !_saving.contains(thread.id) &&
      pending == null;

  Future<bool> edit(ChatThread thread, HistoryAction action,
      {String? name}) async {
    if (!canEdit(thread)) return false;
    final title = name?.trim() ?? '';
    if (action == HistoryAction.rename && (title.isEmpty || title.length > 160))
      return false;
    final before = thread.updatedAt;
    final original = thread.title;
    final now = DateTime.now().toUtc().toIso8601String();
    final fields = switch (action) {
      HistoryAction.rename => {'title': title},
      HistoryAction.archive => {'archivedAt': now},
      HistoryAction.pin => {
          'workspaceMeta': {
            ...thread.workspaceMeta,
            'sidebarPinnedAt': thread.pinned ? null : now
          }
        },
    };
    ++_revision;
    _saving.add(thread.id);
    if (action == HistoryAction.rename) thread.title = title;
    notifyListeners();
    bool current() =>
        !_ended && threads[thread.id] == thread && thread.updatedAt == before;
    try {
      final result =
          await session.putJson('ai/conversations/${thread.id}', fields);
      if (!current()) return true;
      if (result is! ChatJson || result['id'] != thread.id)
        throw const FormatException();
      final meta = result['workspaceMeta'];
      final archive = result['archivedAt'];
      final stamp = meta is Map ? meta['sidebarPinnedAt'] : null;
      if (result['title'] is! String ||
          DateTime.tryParse(text(result['updatedAt'])) == null ||
          (action == HistoryAction.archive && archive == null) ||
          (action == HistoryAction.pin && meta is! ChatJson))
        throw const FormatException();
      if (meta is ChatJson) thread.workspaceMeta.addAll(meta);
      _updateHistory({
        'conversationId': thread.id,
        'updatedAt': result['updatedAt'],
        'title': result['title'],
        'archived': archive != null,
        'archivedAt': archive,
        'pinned': stamp != null,
        'sidebarPinnedAt': stamp
      });
      return true;
    } catch (_) {
      if (current() && action == HistoryAction.rename) thread.title = original;
      return false;
    } finally {
      _saving.remove(thread.id);
      if (!_ended) {
        notifyListeners();
        notifyHistoryListeners();
      }
    }
  }

  Future<void> reload() async {
    if (_saving.isNotEmpty) return;
    if (_ended || loading || pending != null || _slots.isNotEmpty) return;
    final revision = _revision;
    loading = true;
    notifyListeners();
    try {
      await _writes;
      if (_ended) return;
      final workspace = await session.getJson('ai/workspace');
      final data = ChatThread.history(workspace, session.userId);
      if (_ended || revision != _revision || pending != null) return;
      _reconcile(workspace, data);
      threads
        ..clear()
        ..addEntries(data.map((c) => MapEntry(c.id, c)));
      if (selected != null) {
        final current = threads[selected!.id];
        if (current == null) {
          _queues.remove(selected!.id);
          _drafts[selected!.id] = draft.text;
          _sync[_key]?.pause();
        }
        for (final id in _browsers.keys.map((key) => key.$1).toSet()) {
          if (current?.lines[id]?.pending != true) _clearBrowsers(id);
        }
        selected = current;
        if (current == null) {
          draft.text = _drafts[''] ?? '';
          _startDraft();
        }
      }
      _watchObserver();
      loadFailed = false;
    } catch (_) {
      loadFailed = true;
    } finally {
      loading = false;
      if (!_ended) {
        notifyListeners();
        notifyHistoryListeners();
      }
    }
  }

  void select(ChatThread? thread) {
    if (pending != null || selected == thread) return;
    _handoff = null;
    _clearBrowsers();
    _clearSlots();
    imageError = false;
    _drafts[selected?.id ?? ''] = draft.text;
    _sync[_key]?.pause();
    selected = thread;
    _startDraft();
    draft.text = _drafts[thread?.id ?? ''] ?? '';
    _buffers.clear();
    _watchObserver();
    notifyListeners();
    notifyHistoryListeners();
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

  // Only the selected conversation may hold frames. Never serialize them
  // into ChatLine or send them back with conversation upserts.
  final _browsers = <(String, String, String), ValueNotifier<BrowserFrame>>{};

  Iterable<((String, String, String), ValueNotifier<BrowserFrame>)> previews(
      ChatLine line) sync* {
    for (final entry in _browsers.entries) {
      if (entry.key.$1 == line.id) yield (entry.key, entry.value);
    }
  }

  void sendInput((String, String, String) key,
      ValueNotifier<BrowserFrame> frames, ChatJson input) {
    final thread = selected;
    if (!connected ||
        _ended ||
        thread == null ||
        !thread.writable ||
        thread.lines[key.$1]?.pending != true ||
        _browsers[key] != frames ||
        !frames.value.live) return;
    try {
      _socket?.add(jsonEncode({
        'type': 'browser_input',
        'conversationId': thread.id,
        'assistantMessageId': key.$1,
        'toolId': key.$2,
        'browserId': key.$3,
        'input': input
      }));
    } on StateError {
      _lost(_generation);
    }
  }

  void _clearBrowsers([String? message]) {
    for (final key in _browsers.keys.toList()) {
      if (message == null || key.$1 == message) {
        _browsers.remove(key)!.value = BrowserFrame.closed(key.$3);
      }
    }
  }

  void _receiveBrowser(String id, ChatJson event) {
    final tool = text(event['toolId']);
    if (!RegExp(r'^[\w.:-]{1,160}$').hasMatch(tool)) return;
    final frame = readBrowserFrame(event['browser']);
    if (frame == null) return;
    final key = (id, tool, frame.id);
    final current = _browsers[key];
    if (!frame.live) {
      if (current == null) return;
      _browsers.remove(key);
      current.value = frame;
    } else if (current != null) {
      current.value = frame;
      return;
    } else {
      if (_browsers.length >= 8) return;
      _browsers[key] = ValueNotifier(frame);
    }
    notifyListeners();
  }

  void _disconnect() {
    _handoff = null;
    _clearBrowsers();
    ++_generation;
    _connecting = false;
    _retry?.cancel();
    if (!_needed) _observer?.cancel();
    _handshake?.cancel();
    _authenticated = false;
    _model = '';
    _availableModels.clear();
    _availability = '';
    _socket?.close();
    _socket = null;
  }

  void _lost(int epoch) {
    if (_generation != epoch) return;
    _cancelUpload?.call();
    _disconnect();
    if (pending != null) _finish(failed: true, persist: false);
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
      // The gateway sends a complete roster before auth_ok, followed by
      // single-client updates. Only a snapshot replaces the entire roster.
      final wasReady = ready;
      final previous = _availability;
      final previousModel = _model;
      if (type == 'snapshot') _availableModels.clear();
      final clients =
          type == 'snapshot' ? rows(event['clients']) : rows([event['client']]);
      for (final client in clients) {
        final name = text(client['name']).trim();
        if (name.isEmpty) continue;
        final model = client['model'];
        final status = model is Map
            ? text(model['status']).trim().toLowerCase()
            : '';
        // Match AIConnectedClient.readyForRuntime in Swift. A client that is
        // still starting, failed, or unavailable must never win auto-select
        // just because its last reported throughput was high.
        if (const {'preparing', 'error', 'unavailable'}.contains(status)) {
          _availableModels.remove(name);
          continue;
        }
        final rate = model is Map ? model['tps'] : null;
        _availableModels[name] =
            rate is num && rate.isFinite && rate > 0 ? rate : 0;
      }
      final availability = event['availability'];
      _availability = availability is Map ? text(availability['state']) : '';
      _model = '';
      if (!modelStarting && !modelUnavailable) {
        final ranked = _availableModels.entries.toList()
          ..sort((left, right) {
            final rateOrder = right.value.compareTo(left.value);
            if (rateOrder != 0) return rateOrder;
            // Swift's sortedForRuntime breaks equal-throughput ties by
            // localized case-insensitive client name. Use a stable
            // case-insensitive ordering here so snapshot/map insertion order
            // cannot change which backend receives the prompt.
            final nameOrder =
                left.key.toLowerCase().compareTo(right.key.toLowerCase());
            return nameOrder != 0 ? nameOrder : left.key.compareTo(right.key);
          });
        if (ranked.isNotEmpty) {
          _model = ranked.first.key;
        }
      }
      // Throughput updates alone must not rebuild the conversation, but a
      // changed selected client must reach the composer and connection UI even
      // when both snapshots remain ready.
      if (wasReady != ready ||
          previous != _availability ||
          previousModel != _model) {
        notifyListeners();
      }
      return;
    }
    if (!_authenticated) return;
    final thread = selected;
    if (thread != null &&
        thread.id == chatId(event['conversationId']) &&
        const {'image_slots', 'image_preview', 'image_ready'}.contains(type)) {
      _imageEvent(thread, event);
      return;
    }
    if (type == 'conversation_updated') {
      _updateHistory(event);
      return;
    }
    if (thread == null ||
        thread.id != chatId(event['conversationId']) ||
        !const {
          'prompt_started',
          'prompt_tool',
          'prompt_browser',
          'prompt_delta',
          'prompt_complete',
          'prompt_error'
        }.contains(type)) return;
    final id = chatId(event['assistantMessageId'] ??
        event['turnId'] ??
        (type == 'prompt_error' ? pending?.id : null));
    if (id.isEmpty) return;
    if (type == 'prompt_started') {
      if (thread.lines.containsKey(id)) return;
      _promote(thread);
      final user = event['userMessage'];
      if (user is ChatJson) {
        final line =
            ChatLine.read({...user, 'role': 'user'}, owner: session.userId);
        if (line != null && line.id != id) {
          final slot = _slots.remove(line.id);
          slot?.cancel();
          final prior = thread.lines[line.id];
          if (prior == null || (prior.user && slot != null)) {
            if (line.images.isEmpty && prior != null) {
              line.images
                  .addAll(prior.images.where((image) => image.photo != null));
            }
            thread.lines[line.id] = line;
          }
        }
      }
      thread.lines[id] = ChatLine(
          id, false, '', DateTime.now().toUtc().toIso8601String(),
          pending: true);
    }
    final line = thread.lines[id];
    if (line == null || line.user) return;
    final key = (thread.id, id);
    final mine = pending == line;
    if (mine && event['requestId'] != null && event['requestId'] != id) return;
    if (!line.pending) {
      if (type == 'prompt_error' || !_interrupted.remove(key)) return;
      line
        ..failed = false
        ..pending = true;
    }
    if (mine) {
      _resetDeadline();
    } else {
      _activity[key] = DateTime.now();
      _watchObserver();
    }
    if (type == 'prompt_browser') {
      _receiveBrowser(id, event);
      return;
    }
    if (type == 'prompt_tool') {
      final last = line.activities[text(event['toolId'])];
      if (last != null &&
          (last['state'] != 'running' ||
              (event['toolTargets'] == null &&
                  last['state'] == event['toolState'] &&
                  last['label'] == progressText(event['toolProgressLabel']))))
        return;
    }
    ++_revision;
    if (type != 'prompt_delta') {
      _deltaNotification?.cancel();
      _deltaNotification = null;
    }
    if (type == 'prompt_tool') {
      line.tool(event);
      if (mine) _persist(thread, line);
      // Tool progress belongs to this transcript row. Rebuilding the chat
      // history for every progress event makes both sidebar and transcript
      // scrolling do unnecessary work during a streamed response.
      _scheduleLineNotification(id);
      return;
    }
    if (type == 'prompt_delta') {
      final value = (_buffers[id] ?? line.content) + text(event['delta']);
      if (value.length > 2097152) return;
      _buffers[id] = value;
      line.content = publicAnswer(value);
      line.label = '';
      _scheduleLineNotification(id);
      return;
    }
    if (type == 'prompt_complete' || type == 'prompt_error') {
      _clearBrowsers(id);
      if (type == 'prompt_complete' && text(event['content']).isNotEmpty) {
        line.content = publicAnswer(event['content']);
      }
      _buffers.remove(id);
      if (type == 'prompt_complete') {
        line.pending = false;
        line.readArtifacts(event['artifacts']);
      }
      if (mine) {
        final next =
            type == 'prompt_complete' && queue.isNotEmpty ? Object() : null;
        _handoff = next;
        _finish(failed: type == 'prompt_error');
        if (next != null) {
          unawaited(_writes.then((_) async {
            if (_handoff != next) return;
            _handoff = null;
            if (!_ended && !saveFailed && selected == thread) await sendNext();
            if (!_needed && _socket != null) _disconnect();
          }));
        }
        return;
      }
      line
        ..pending = false
        ..label = ''
        ..failed = type == 'prompt_error';
      _activity.remove(key);
      _watchObserver();
    }
    notifyListeners();
    if (type == 'prompt_complete' || type == 'prompt_error') {
      notifyHistoryListeners();
    }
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
    thread.workspaceMeta['sidebarPinnedAt'] = event['sidebarPinnedAt'];
    if (archived) {
      _queues.remove(id);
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
    notifyHistoryListeners();
  }

  // Keep the latest conversation first within its pin group. Only the
  // server can advance updatedAt, which guards against stale metadata events.
  void _promote(ChatThread thread) {
    final others =
        threads.values.where((item) => item.id != thread.id).toList();
    final position =
        thread.pinned ? 0 : others.takeWhile((item) => item.pinned).length;
    others.insert(position, thread);
    threads
      ..clear()
      ..addEntries(others.map((item) => MapEntry(item.id, item)));
    notifyHistoryListeners();
  }

  void _clearSlots() {
    for (final id in _slots.keys.toList()) {
      _expire(id);
    }
  }

  void _expire(String id) {
    _slots.remove(id)?.cancel();
    final line = selected?.lines[id];
    if (line == null || !line.user) return;
    line.images.removeWhere((image) => image.photo == null);
    if (line.content.isEmpty && line.images.isEmpty) selected!.lines.remove(id);
  }

  void _imageEvent(ChatThread thread, ChatJson event) {
    final id = chatId(event['messageId']);
    if (id.isEmpty) return;
    if (event['type'] == 'image_slots') {
      final count = event['count'];
      if (count is! int || count < 0 || count > 25) return;
      if (count == 0) {
        if (!_slots.containsKey(id)) return;
        _expire(id);
      } else {
        if (_slots.length >= 50 ||
            _slots.containsKey(id) ||
            thread.lines.containsKey(id)) return;
        final line =
            ChatLine(id, true, '', DateTime.now().toUtc().toIso8601String());
        line.images.addAll(List.generate(count, (_) => ChatImage()));
        thread.lines[id] = line;
        _slots[id] = Timer(const Duration(minutes: 2), () {
          _expire(id);
          if (!_ended) notifyListeners();
        });
      }
    } else {
      final index = event['index'];
      final line = thread.lines[id];
      if (!_slots.containsKey(id) ||
          line == null ||
          index is! int ||
          index < 0 ||
          index >= line.images.length) return;
      final image = line.images[index];
      if (image.photo != null) return;
      if (event['type'] == 'image_ready') {
        image.photo = ChatImage.reference(event['file'], session.userId);
        if (image.photo != null) image.preview = null;
      } else {
        image.preview ??= ChatImage.decodePreview(event['preview']);
      }
    }
    ++_revision;
    notifyListeners();
  }

  void _resetDeadline() {
    _deadline?.cancel();
    _deadline = Timer(_idle, () => _lost(_generation));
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

  void _finish({bool failed = false, bool persist = true}) {
    final line = pending!;
    _deadline?.cancel();
    line
      ..pending = false
      ..failed = failed
      ..label = '';
    _buffers.remove(line.id);
    if (persist) {
      _persist(selected!, line);
    } else {
      _interrupted.add((selected!.id, line.id));
    }
    pending = null;
    _watchObserver();
    ++_revision;
    if (!_needed) _disconnect();
    notifyListeners();
    notifyHistoryListeners();
  }

  Future<void> stop() async {
    if (pending == null) return;
    _cancelUpload?.call();
    // Closing the requester revokes the gateway's outstanding tool tickets.
    _disconnect();
    if (pending != null) {
      if (pending!.content.isEmpty) pending!.content = 'Stopped';
      _finish();
    }
    _connect();
    await _writes;
  }

  Future<void> pickImages() async {
    if (preparingImages || _ended || busy) return;
    final target = uploads;
    preparingImages = true;
    imageError = false;
    notifyListeners();
    try {
      final files = await openFiles(acceptedTypeGroups: const [
        XTypeGroup(label: 'Images', extensions: ['jpg', 'jpeg', 'png', 'webp'])
      ]);
      if (target.length + files.length > 25) throw const FormatException();
      var remaining =
          imageBudget - target.fold<int>(0, (n, file) => n + file.inputBytes);
      for (final file in files) {
        if (_ended || target != uploads) return;
        final image = await ChatUpload.prepare(file, remaining);
        if (_ended || target != uploads) return;
        if (target.fold<int>(
                image.jpeg.length, (n, file) => n + file.jpeg.length) >
            imageBudget) {
          throw const FormatException();
        }
        target.add(image);
        _draftChanged(filesChanged: true);
        remaining -= image.inputBytes;
        notifyListeners();
      }
    } catch (_) {
      imageError = true;
    } finally {
      preparingImages = false;
      if (!_ended) notifyListeners();
    }
  }

  void removeImage(ChatUpload image) {
    uploads.remove(image);
    _draftChanged(filesChanged: true);
    imageError = false;
    notifyListeners();
  }

  Future<void> _upload(ChatThread thread, ChatLine user, ChatLine answer,
      List<ChatUpload> batch) async {
    final socket = _socket!;
    bool current() => !_ended && pending == answer && socket == _socket;
    void notice(String type, ChatJson fields) {
      if (current())
        socket.add(jsonEncode({
          'type': type,
          'conversationId': thread.id,
          'messageId': user.id,
          ...fields
        }));
    }

    notice('image_slots', {'count': batch.length});
    var next = 0;
    bool failed = false;
    try {
      for (var i = 0; i < batch.length; i++) {
        notice('image_preview', {
          'index': i,
          'preview': previewPrefix + base64Encode(batch[i].preview)
        });
      }
      Future<void> worker() async {
        while (!failed && current() && next < batch.length) {
          final index = next++;
          final image = batch[index];
          try {
            image.uploadedId ??=
                await session.uploadPrivateChatImage(image.name, image.jpeg);
            if (failed || !current()) return;
            final photo = ChatImage.reference(image.file, session.userId);
            if (photo == null) throw const FormatException();
            user.images[index] = ChatImage(photo: photo);
            notice('image_ready', {'index': index, 'file': image.file});
            notifyListeners();
          } catch (_) {
            failed = true;
            rethrow;
          }
        }
      }

      await Future.wait(batch.take(3).map((_) => worker()));
      if (current()) user.files.addAll(batch.map((image) => image.file));
    } catch (_) {
      notice('image_slots', {'count': 0});
      rethrow;
    }
  }

  Future<void> send() async {
    if (canQueue) {
      final value = draft.text.trim();
      if (value.isEmpty || value.length > 16384) return;
      (_queues[selected!.id] ??= []).add(FollowUp(value));
      draft.clear();
      notifyListeners();
      return;
    }
    await _send(null);
  }

  Future<void> _send(FollowUp? queued) async {
    final prompt = queued?.text ?? draft.text.trim();
    final batch = queued == null ? List.of(uploads) : <ChatUpload>[];
    if (_ended ||
        busy ||
        selected?.writable == false ||
        preparingImages ||
        (queued == null && unsupportedDraft) ||
        (prompt.isEmpty && batch.isEmpty) ||
        prompt.length > 16384) return;
    // The Swift app uses the authenticated HTTP AI endpoint when no live
    // model is connected. That endpoint accepts text only; keep image picks
    // intact until a model socket is available.
    if (!ready && batch.isNotEmpty) {
      imageError = true;
      notifyListeners();
      return;
    }
    if (!ready && session.isVisualReview) return;
    _handoff = null;
    final now = DateTime.now().toUtc();
    final user = ChatLine(freshId(), true, prompt, now.toIso8601String());
    user.images.addAll(batch.map((image) => ChatImage(preview: image.preview)));
    final answer = ChatLine(freshId(), false, '',
        now.add(const Duration(milliseconds: 1)).toIso8601String(),
        pending: true);
    final draftKey = _key;
    final creating = selected == null;
    final thread = selected ??
        ChatThread(
            freshId(),
            prompt.isEmpty
                ? 'Images'
                : String.fromCharCodes(prompt.runes.take(72)));
    final context = thread.lines.values
        .where((m) => !m.pending && !m.failed && m.content.isNotEmpty)
        .toList();
    if (queued == null) {
      _sendingDraft = true;
      _sync[draftKey]?.pause();
      uploads.clear();
      imageError = false;
    }
    selected = thread;
    pending = answer;
    saveFailed = false;
    _revision++;
    _promote(thread);
    thread.lines[user.id] = user;
    thread.lines[answer.id] = answer;
    if (queued == null) draft.clear();
    if (creating) _drafts.remove('');
    notifyListeners();
    if (batch.isNotEmpty) {
      _cancelUpload = () {
        _cancelUpload = null;
        try {
          _socket?.add(jsonEncode({
            'type': 'image_slots',
            'conversationId': thread.id,
            'messageId': user.id,
            'count': 0
          }));
        } catch (_) {/* The connection may already be closed. */}
        thread.lines.remove(user.id);
        thread.lines.remove(answer.id);
        pending = null;
        if (draft.text.isEmpty) draft.text = prompt;
        uploads.addAll(batch);
        _finishDraft(draftKey, sent: false);
        notifyListeners();
      };
    }
    final prepared = _writes.then((_) async {
      if (_ended) return;
      if (creating)
        await session.postJson('ai/conversations',
            {'id': thread.id, 'title': thread.title, 'modelStrategy': 'auto'});
      if (_ended) return;
      if (batch.isNotEmpty) {
        if (pending != answer) return;
        await _upload(thread, user, answer, batch);
        if (_ended || pending != answer) return;
        _cancelUpload = null;
      }
      await session.putJson(_path(thread), user.toJson());
      if (!_ended) await session.putJson(_path(thread), answer.toJson());
    });
    _writes = prepared.catchError((_) {});
    try {
      await prepared;
    } catch (_) {
      if (_ended || pending != answer) return;
      _cancelUpload = null;
      saveFailed = batch.isEmpty;
      pending = null;
      thread.lines.remove(user.id);
      thread.lines.remove(answer.id);
      if (queued != null) {
        (_queues[thread.id] ??= []).insert(0, queued);
      } else if (draft.text.isEmpty) {
        draft.text = prompt;
      } else if (!creating && prompt.isNotEmpty && batch.isEmpty) {
        (_queues[thread.id] ??= []).insert(0, FollowUp(prompt));
      }
      if (creating) {
        threads.remove(thread.id);
        final unsent = _queues.remove(thread.id);
        if (unsent != null && unsent.isNotEmpty) {
          draft.text = [
            prompt,
            ...unsent.map((q) => q.text),
            if (draft.text != prompt) draft.text
          ].where((s) => s.isNotEmpty).join('\n\n');
        }
        selected = null;
      }
      if (batch.isNotEmpty) {
        imageError = true;
        uploads.addAll(batch);
      }
      _finishDraft(draftKey, sent: false);
      if (!_needed) _disconnect();
      notifyListeners();
      return;
    }
    if (!ready) {
      if (_ended || pending != answer) return;
      try {
        final previous = context.skip(
          context.length > 7 ? context.length - 7 : 0,
        );
        final fallbackContext = [
          _appParityPrimer.trim(),
          ...previous.map(
            (line) => '${line.user ? 'user' : 'assistant'}: ${line.content}',
          ),
          'user: $prompt',
        ].join('\n\n');
        final raw = await session.postJson('tools/ai', {
          'prompt': prompt,
          'context': fallbackContext,
        });
        if (_ended || pending != answer) return;
        final payload = raw is Map ? raw : const <Object?, Object?>{};
        final response = publicAnswer(text(
            payload['message'] ?? payload['suggestion'] ?? payload['error']));
        final responseState = text(payload['status']);
        answer
          ..content = response.isEmpty ? 'No response.' : response
          ..pending = false
          ..failed =
              responseState == 'connecting' || responseState == 'retryable';
        if (answer.failed) draft.text = prompt;
        pending = null;
        try {
          await session.putJson(_path(thread), answer.toJson());
          saveFailed = false;
        } catch (_) {
          saveFailed = true;
        }
      } catch (error) {
        if (_ended || pending != answer) return;
        answer
          ..content = error is SessionFailure && error.status == 429
              ? 'Hanasand AI is rate limited. Please try again shortly.'
              : 'Hanasand AI could not respond. Check your connection and try again.'
          ..pending = false
          ..failed = true;
        draft.text = prompt;
        pending = null;
        try {
          await session.putJson(_path(thread), answer.toJson());
        } catch (_) {
          saveFailed = true;
        }
      }
      _finishDraft(draftKey, sent: !answer.failed);
      if (!_ended) notifyListeners();
      return;
    }
    if (_ended || pending != answer) return;
    _finishDraft(draftKey, sent: true);
    if (!ready) {
      _lost(_generation);
      return;
    }
    try {
      _socket!.add(jsonEncode({
        'type': 'prompt_request',
        'requestId': answer.id,
        'conversationId': thread.id,
        'assistantMessageId': answer.id,
        'clientName': _model,
        'temperature': 0.35,
        'userMessage': {
          'id': user.id,
          'content': prompt,
          'createdAt': user.createdAt,
          'files': user.files
        },
        'messages': [
          for (final line
              in context.skip(context.length > 30 ? context.length - 30 : 0))
            {'role': line.user ? 'user' : 'assistant', 'content': line.content},
          {
            'role': 'user',
            'content': batch.isEmpty
                ? prompt
                : [
                    {
                      'type': 'text',
                      'text': prompt.isEmpty
                          ? 'Please describe these images.'
                          : prompt
                    },
                    for (final image in batch)
                      {
                        'type': 'image_url',
                        'image_url': {
                          'url': previewPrefix + base64Encode(image.jpeg)
                        }
                      },
                  ]
          }
        ]
      }));
      _resetDeadline();
    } catch (_) {
      _lost(_generation);
    }
  }
}

enum HistoryAction { rename, pin, archive }
