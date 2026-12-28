import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../session.dart';

class Note {
  const Note(this.id, this.title, this.content, this.updated);
  final String id, title, content, updated;

  /// Sidebar text stays cheap even when a note contains a large document.
  String get sidebarPreview =>
      String.fromCharCodes(content.runes.take(256))
          .replaceAll('\n', ' ')
          .trim();

  static Note decode(Object? raw, String scope) {
    final org = scope.isEmpty || scope == 'personal' ? null : scope;
    if (raw is! Map ||
        !raw.containsKey('organization_id') ||
        raw['organization_id'] != org ||
        raw['id'] is! String ||
        !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(raw['id']) ||
        raw['title'] is! String ||
        raw['content'] is! String ||
        raw['updated_at'] is! String ||
        DateTime.tryParse(raw['updated_at']) == null)
      throw const FormatException();
    return Note(raw['id'], raw['title'], raw['content'], raw['updated_at']);
  }

  bool matches(String q) {
    final text = '$title\n$content'.toLowerCase();
    return q.toLowerCase().trim().split(RegExp(r'\s+')).every(text.contains);
  }
}

class NoteConflict implements Exception {
  const NoteConflict(this.remote);
  final Note? remote;
}

class NotesClient {
  NotesClient(this.session, this.active);
  final DesktopSession session;
  final bool Function() active;
  Note _decode(Object? row) => Note.decode(row, session.organization);
  Future<List<Note>> list() async {
    final data = await session.getJson('notes');
    if (data is! List) throw const FormatException();
    final notes = data.map(_decode).toList();
    if (notes.map((n) => n.id).toSet().length != notes.length)
      throw const FormatException();
    return notes;
  }

  Future<void> _check(Note note) async {
    try {
      final fresh = _decode(await session.getJson('notes/${note.id}'));
      if (fresh.id != note.id) throw const FormatException();
      if (fresh.updated != note.updated) throw NoteConflict(fresh);
    } on SessionFailure catch (e) {
      if (e.status == 404) throw const NoteConflict(null);
      rethrow;
    }
  }

  Future<Note> save(Note note) async {
    final title = note.title.trim(), content = note.content.trim();
    if (title.isEmpty && content.isEmpty) throw const FormatException();
    final body = {
      'title': title.isEmpty ? 'Untitled' : title,
      'content': content
    };
    if (note.id.isNotEmpty) await _check(note);
    if (!active()) throw StateError('Workspace changed');
    final result = _decode(note.id.isEmpty
        ? await session.postJson('notes', {...body, 'source': 'desktop'})
        : await session.putJson('notes/${note.id}', body));
    if ((note.id.isNotEmpty && note.id != result.id) ||
        result.title != body['title'] ||
        result.content != content) throw const FormatException();
    return result;
  }

  Future<void> delete(Note note) async {
    await _check(note);
    if (!active()) throw StateError('Workspace changed');
    final result = await session.deleteJson('notes/${note.id}');
    if (result is! Map || result['deleted'] != true || result['id'] != note.id)
      throw const FormatException();
  }
}

// Serialize changes across remounts so a late write cannot restore a cleared draft.
class NoteDrafts {
  NoteDrafts(DesktopSession session,
      {this.storage = const FlutterSecureStorage(), this.memoryOnly = false})
      : key = 'notes.v1.${sha256.convert(utf8.encode(jsonEncode([
              session.userId,
              session.organization
            ])))}';
  final String key;
  final FlutterSecureStorage storage;
  final bool memoryOnly;
  static final _pending = <String, Future<void>>{};
  Future<Map<String, Note>> read() async {
    if (memoryOnly) return {};
    await _pending[key];
    final data = await storage.read(key: key);
    if (data == null) return {};
    final result = <String, Note>{};
    for (final item in jsonDecode(data) as List) {
      final n =
          Note(item['id'], item['title'], item['content'], item['updated']);
      if (n.id.isNotEmpty && !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(n.id))
        throw const FormatException();
      result[n.id] = n;
    }
    return result;
  }

  Future<void> write(Iterable<Note> notes) {
    if (memoryOnly) return Future<void>.value();
    final data = jsonEncode([
      for (final n in notes)
        {
          'id': n.id,
          'title': n.title,
          'content': n.content,
          'updated': n.updated
        }
    ]);
    final task = (_pending[key] ?? Future<void>.value()).then((_) =>
        data == '[]'
            ? storage.delete(key: key)
            : storage.write(key: key, value: data));
    final settled = task.catchError((Object _) {});
    _pending[key] = settled;
    settled.then((_) {
      if (identical(_pending[key], settled)) _pending.remove(key);
    });
    return task;
  }
}
