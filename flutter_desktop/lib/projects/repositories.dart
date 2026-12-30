import 'dart:convert';
import '../session.dart';

String _segment(Object? s) {
  if (s is! String ||
      s.length > 200 ||
      s.trim().isEmpty ||
      s == '.' ||
      s == '..' ||
      RegExp(r'[\\/\x00-\x1f]').hasMatch(s)) throw const FormatException();
  return s;
}

String _text(Object? s, [int max = 200]) {
  if (s is! String || s.length > max || s.isEmpty)
    throw const FormatException();
  return s;
}

int _count(Object? n, int max) {
  if (n is! int || n < 0 || n > max) throw const FormatException();
  return n;
}

List _list(Object? value, int max) {
  if (value is! List || value.length > max) throw const FormatException();
  return value;
}

typedef Repository = ({
  String alias,
  String owner,
  String updated,
  int files,
  int size
});
typedef Entry = ({
  String id,
  String name,
  int depth,
  bool folder,
  String? parent
});
typedef RemoteFile = ({
  String id,
  String alias,
  String displayName,
  String owner,
  String text,
  bool locked,
  String? parent,
  String timestamp
});
typedef Snapshot = ({RemoteFile root, List<Entry> entries});

class Repositories {
  Repositories(this.session, this.active);
  final DesktopSession session;
  final bool Function() active;
  void check() {
    if (!active()) throw StateError('Inactive session');
  }

  Future<Object?> read(String path) async {
    check();
    final result = await session.getJson(path);
    check();
    return result;
  }

  RemoteFile file(Object? row) {
    if (row is! Map) throw const FormatException();
    final org = session.organization;
    final personal = org.isEmpty || org == 'personal';
    final owner = _text(row['owner']);
    if (personal
        ? (row['organization_id'] != null || owner != session.userId)
        : row['organization_id'] != org) throw const FormatException();
    final id = _segment(row['id']);
    final body = row['content'];
    if (body is! String || utf8.encode(body).length > 256 * 1024)
      throw const FormatException();
    final rawAlias = row['alias'];
    final rawPath = row['path'];
    if ((rawAlias != null && (rawAlias is! String || rawAlias.length > 200)) ||
        (rawPath != null && (rawPath is! String || rawPath.length > 2000))) {
      throw const FormatException();
    }
    final alias = rawAlias is String ? rawAlias : '';
    final path = rawPath is String ? rawPath : '';
    return (
      id: id,
      alias: _segment(alias.isEmpty ? id : alias),
      displayName: alias.isNotEmpty
          ? alias
          : path.isNotEmpty
              ? path
              : id,
      owner: owner,
      text: body,
      locked: row["locked"] == true,
      parent: row['parent'] == null || row['parent'] == ''
          ? null
          : _segment(row['parent']),
      timestamp: _text(row['timestamp'], 100)
    );
  }

  Future<List<Repository>> list() async {
    final data =
        _list(await read('projects/user/${_segment(session.userId)}'), 100);
    final seen = <String>{};
    return data.map((row) {
      if (row is! Map) throw const FormatException();
      final alias = _segment(row['alias']);
      final owner = _text(row['owner']);
      if (!seen.add(alias) ||
          ((session.organization.isEmpty ||
                  session.organization == 'personal') &&
              owner != session.userId)) throw const FormatException();
      return (
        alias: alias,
        owner: owner,
        updated: _text(row['last_updated'], 100),
        files: _count(row['file_count'], 100000),
        size: _count(row['total_size'], 1000000000000)
      );
    }).toList();
  }

  Future<List<RemoteFile>> listWorkspaceFiles() async {
    final data =
        _list(await read('share/user/${_segment(session.userId)}'), 100);
    final seen = <String>{};
    return data.map((row) {
      final value = file(row);
      if (!seen.add(value.id) || value.parent != null) {
        throw const FormatException();
      }
      return value;
    }).toList();
  }

  Future<Snapshot> open(Repository repo) async {
    final data = await read('project/${_segment(repo.alias)}');
    if (data is! Map) throw const FormatException();
    final root = file(data['share']);
    if (root.parent != null ||
        root.alias != repo.alias ||
        root.owner != repo.owner) throw const FormatException();
    final entries = <Entry>[];
    final ids = <String>{};
    void visit(Object? raw, String? parent, int depth) {
      if (raw is! Map || depth > 32 || entries.length >= 2000)
        throw const FormatException();
      final id = _segment(raw['id']);
      if (!ids.add(id) ||
          raw['parent'] != parent ||
          !['file', 'folder'].contains(raw['type']))
        throw const FormatException();
      final folder = raw['type'] == 'folder';
      entries.add((
        id: id,
        name: _text(raw['name'], 2000),
        depth: depth,
        folder: folder,
        parent: parent
      ));
      if (folder) {
        for (final child in _list(raw['children'], 2000)) {
          visit(child, id, depth + 1);
        }
      }
    }

    visit(_list(data['tree'], 1).single, null, 0);
    if (entries.first.id != root.id) throw const FormatException();
    return (root: root, entries: entries);
  }

  Future<RemoteFile> content(
      Repository repo, Snapshot tree, Entry entry) async {
    if (entry.folder || !tree.entries.contains(entry))
      throw const FormatException();
    final fresh = await open(repo);
    if (tree.root.id != fresh.root.id || !fresh.entries.contains(entry))
      throw const FormatException();
    final result = entry.depth == 0
        ? fresh.root
        : file(await read('share/${_segment(entry.id)}'));
    if (result.id != entry.id || result.parent != entry.parent)
      throw const FormatException();
    return result;
  }

  Future<void> remove(Repository repo, Snapshot tree) async {
    if (!RegExp(r'^[a-z0-9._-]{1,120}$').hasMatch(repo.alias) ||
        !(await list()).contains(repo)) throw const FormatException();
    final fresh = await open(repo);
    if (fresh.root != tree.root || fresh.entries.length != tree.entries.length)
      throw const FormatException();
    for (int i = 0; i < tree.entries.length; i++) {
      if (fresh.entries[i] != tree.entries[i]) throw const FormatException();
    }
    check();
    final result = await session.deleteJson('project/${_segment(repo.alias)}');
    check();
    if (result is! Map || result['deleted'] != repo.alias)
      throw const FormatException();
  }
}

int workspaceLineCount(String text) {
  if (text.isEmpty) return 0;
  final breaks = RegExp(r'\r\n?|\n').allMatches(text).length;
  return breaks + (text.endsWith('\r') || text.endsWith('\n') ? 0 : 1);
}
