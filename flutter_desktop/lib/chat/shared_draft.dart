import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'chat_data.dart';
import 'chat_images.dart';

typedef DraftRequest = Future<Object?> Function(
    Map<String, String> query, ChatJson? body);

enum DraftWarning { conflict, local, offline, tooLarge }

/// Keeps one user's drafts separate on shared computers. Atomically replace the
/// snapshot only after all file bytes are on disk.
class DraftCache {
  DraftCache(this.owner, this.chat);
  final String owner, chat;
  Future<File> file() async {
    final dir = await getApplicationSupportDirectory();
    final key = sha256.convert(utf8.encode(jsonEncode([owner, chat])));
    return File('${dir.path}/drafts-v1/$key.json');
  }

  Future<ChatJson?> read() async {
    final target = await file();
    if (!await target.exists()) return null;
    return jsonDecode(await target.readAsString()) as ChatJson;
  }

  Future<void> write(ChatJson data) async {
    final target = await file();
    await target.parent.create(recursive: true);
    final temp = File('${target.path}.${freshId()}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(target.path);
  }
}

class SharedDraft {
  SharedDraft(this.request, this.cache, this.apply, this.warn);
  final DraftRequest request;
  final DraftCache cache;
  final void Function(String, List<ChatUpload>) apply;
  final void Function(DraftWarning?) warn;
  static const chunk = 393216;
  static const budget = 100 * 1024 * 1024;
  String _base = '', _revision = '', _text = '';
  String? _conflict;
  List<ChatUpload> _files = [];
  bool _dirty = false,
      _loaded = false,
      _busy = false,
      _active = false,
      _closed = false;
  Timer? _timer, _save;
  Future<void> _writes = Future.value();
  bool _localFailure = false, _flushOnPause = false;
  bool get dirty => _dirty;
  final _references = Expando<ChatJson>();

  Future<void> activate() async {
    _active = true;
    await sync();
  }

  void pause() {
    _active = false;
    _timer?.cancel();
    if (_save?.isActive == true) _persist();
    if (_dirty) {
      if (_busy) {
        _flushOnPause = true;
      } else {
        unawaited(sync());
      }
    }
  }

  void close() {
    _active = false;
    _closed = true;
    _timer?.cancel();
    if (_save?.isActive == true) _persist();
  }

  void edit(String text, List<ChatUpload> files, {bool explicit = true}) {
    if (_closed) return;
    _text = text;
    _files = List.of(files);
    _revision = freshId();
    _dirty = true;
    if (_conflict != null && explicit) {
      for (final file in _files) {
        _references[file] = null;
      }
      _base = _conflict!;
      _conflict = null;
      warn(null);
    }
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 100), _persist);
    _schedule(350);
  }

  void _schedule(int delay) {
    _timer?.cancel();
    if (!_closed && _active) {
      _timer = Timer(Duration(milliseconds: delay), sync);
    }
  }

  void _persist() {
    _save?.cancel();
    final snapshot = <String, dynamic>{
      'revision': _revision,
      'base': _base,
      'text': _text,
      'dirty': _dirty,
      'files': [
        for (final f in _files)
          {
            'name': f.name,
            'type': f.draftType,
            'data': base64Encode(f.draftBytes)
          }
      ]
    };
    _writes = _writes.then((_) => cache.write(snapshot)).then((_) {
      _localFailure = false;
    }).catchError((Object _) {
      _localFailure = true;
      if (!_closed) warn(DraftWarning.local);
    });
  }

  Future<void> _restore() async {
    _loaded = true;
    try {
      final snapshot = await cache.read();
      if (snapshot == null || _closed || _dirty) return;
      final files = <ChatUpload>[];
      for (final f in snapshot['files'] as List) {
        files.add(await ChatUpload.fromDraft(
            f['name'], f['type'], base64Decode(f['data'])));
      }
      if (_closed || _dirty) return;
      _text = snapshot['text'];
      _base = snapshot['base'];
      _revision = snapshot['revision'];
      _dirty = snapshot['dirty'];
      _files = files;
      apply(_text, List.of(files));
    } catch (_) {
      if (!_closed) warn(DraftWarning.local);
    }
  }

  Future<void> sync() async {
    if (_closed || _busy) return;
    _busy = true;
    _timer?.cancel();
    try {
      if (!_loaded) await _restore();
      if (_closed || (!_active && !_dirty)) return;
      final revision = _revision;
      final remote = await request({'since': _base}, null) as ChatJson;
      if (_closed || revision != _revision) return;
      final remoteId = remote['revision'] as String;
      if (_dirty) {
        if (remoteId != _base && remoteId != revision) {
          _conflict = remoteId;
          warn(DraftWarning.conflict);
          return;
        }
        if (remoteId != revision) {
          final refs = <ChatJson>[];
          final current = _files;
          for (final (i, file) in current.indexed) {
            final ref = _references[file];
            if (ref != null && _conflict == null) {
              refs.add(ref);
              continue;
            }
            final id = '$revision-$i';
            final bytes = file.draftBytes;
            const width = chunk ~/ 4 * 3;
            final parts =
                bytes.isEmpty ? 1 : (bytes.length + width - 1) ~/ width;
            for (var part = 0; part < parts; part++) {
              if (_closed || revision != _revision) return;
              final offset = part * width;
              final data = Uint8List.sublistView(
                  bytes, offset, (offset + width).clamp(0, bytes.length));
              await request(
                  {'file': id, 'part': '$part'}, {'data': base64Encode(data)});
            }
            refs.add({
              'id': id,
              'name': file.name,
              'type': file.draftType,
              'parts': parts
            });
          }
          if (_closed || revision != _revision) return;
          final receipt = await request({}, {
            'base': _base,
            'revision': revision,
            'text': _text,
            'files': refs
          }) as ChatJson;
          if (receipt['revision'] != revision) throw const FormatException();
          for (final (i, file) in current.indexed) {
            _references[file] = refs[i];
          }
        }
        _base = revision;
        _conflict = null;
        if (revision == _revision) _dirty = false;
        _persist();
      } else if (_active && remote['body'] != null && remoteId != _base) {
        final body = remote['body'] as ChatJson;
        final files = <ChatUpload>[];
        var remaining = budget;
        for (final ref in body['files'] as List) {
          final parts = ref['parts'] as int;
          if (parts < 1 || parts > 512) throw const FormatException();
          final bytes = BytesBuilder(copy: false);
          for (var i = 0; i < parts; i++) {
            if (_closed || revision != _revision) return;
            final row = await request({'file': ref['id'], 'part': '$i'}, null)
                as ChatJson;
            final part = base64Decode(row['data']);
            remaining -= part.length;
            if (remaining < 0) {
              warn(DraftWarning.tooLarge);
              return;
            }
            bytes.add(part);
          }
          files.add(await ChatUpload.fromDraft(
              ref['name'], ref['type'], bytes.takeBytes()));
          _references[files.last] = ref as ChatJson;
        }
        if (_closed || !_active || revision != _revision) return;
        _text = body['text'];
        _base = _revision = remoteId;
        _files = files;
        _persist();
        apply(_text, List.of(files));
      }
      if (!_closed) warn(_localFailure ? DraftWarning.local : null);
    } catch (_) {
      if (!_closed && _dirty)
        warn(_localFailure ? DraftWarning.local : DraftWarning.offline);
    } finally {
      _busy = false;
      final flush = _flushOnPause;
      _flushOnPause = false;
      if (flush && _dirty && _conflict == null) {
        unawaited(sync());
      } else {
        _schedule(_dirty ? 1500 : 3500);
      }
    }
  }
}
