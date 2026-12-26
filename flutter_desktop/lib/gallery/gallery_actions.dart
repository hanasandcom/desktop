import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import '../session.dart';
import 'gallery_library.dart';

const photoTypes = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'avif': 'image/avif',
  'heic': 'image/heic',
  'heif': 'image/heif'
};
const photoLimit = 50 * 1024 * 1024;

Uint8List photoBody(String boundary, String name, Uint8List bytes) {
  final type = photoTypes[name.split('.').last.toLowerCase()];
  if (type == null ||
      !name.contains('.') ||
      name.length > 255 ||
      RegExp(r'[\x00-\x1f\x7f/\\"]').hasMatch(name) ||
      bytes.isEmpty ||
      bytes.length > photoLimit) throw const FormatException();
  final body = BytesBuilder(copy: false);
  void line(String value) => body.add(utf8.encode('$value\r\n'));
  for (final pair
      in {'name': name, 'type': type, 'restorePrivate': 'true'}.entries) {
    line('--$boundary');
    line('Content-Disposition: form-data; name="${pair.key}"');
    line('');
    line(pair.value);
  }
  line('--$boundary');
  line('Content-Disposition: form-data; name="file"; filename="$name"');
  line('Content-Type: $type');
  line('');
  body.add(bytes);
  line('\r\n--$boundary--');
  return body.takeBytes();
}

class GalleryActions {
  GalleryActions(this.session, this.active) : account = session.userId;
  final DesktopSession session;
  final bool Function() active;
  final String account;

  void check() {
    if (!active() || account.isEmpty || session.userId != account)
      throw StateError('Gallery changed');
  }

  Future<String> upload(XFile file) async {
    check();
    if (await file.length() > photoLimit) throw const FormatException();
    final data = await file.readAsBytes();
    check();
    final auth = await session.getCdnJson('auth/session');
    check();
    if (auth is! Map || auth['id'] != account) throw const FormatException();
    return session
        .uploadCdnFile((boundary) => photoBody(boundary, file.name, data));
  }

  Future<Map> detail(GalleryAlbum album, {bool owner = false}) async {
    check();
    if (owner && album.role != 'owner') throw const FormatException();
    final data = await session
        .getCdnJson('albums/${album.id}', query: {'limit': '1', 'offset': '0'});
    check();
    if (data is! Map ||
        data['id'] != album.id ||
        data['owner'] != album.owner ||
        data['role'] != album.role ||
        (data['owner'] == account) != (album.role == 'owner'))
      throw const FormatException();
    return data;
  }

  Future<String> saveName(String raw, [GalleryAlbum? album]) async {
    check();
    final name = raw.trim();
    if (name.isEmpty || name.length > 120 || name.contains('\x00'))
      throw const FormatException();
    if (album != null) await detail(album, owner: true);
    check();
    final data = album == null
        ? await session.postCdnJson('albums', {'name': name})
        : await session.patchCdnJson('albums/${album.id}', {'name': name});
    if (data is! Map ||
        data['owner'] != account ||
        data['name'] != name ||
        (album == null ? data['is_public'] != false : data['id'] != album.id))
      throw const FormatException();
    return GalleryAlbum.decode({...data, 'member_role': 'owner'}, account).id;
  }

  Future<void> pin(GalleryAlbum album) async {
    check();
    final data = await session
        .putCdnJson('albums/${album.id}/pin', {'isPinned': !album.pinned});
    if (data is! Map ||
        data['id'] != album.id ||
        data['is_pinned'] != !album.pinned) throw const FormatException();
  }

  Future<void> delete(GalleryAlbum album) async {
    final fresh = await detail(album, owner: true);
    check();
    if (fresh['name'] != album.name) throw const FormatException();
    final data = await session.deleteCdn('albums/${album.id}');
    if (data is! Map || data['deleted'] != album.id)
      throw const FormatException();
  }

  Future<int> add(GalleryAlbum album, Set<String> ids) async {
    if (album.role == 'viewer' || ids.isEmpty || ids.length > 500)
      throw const FormatException();
    final files = ids.toList();
    await detail(album);
    check();
    final data = await session
        .postCdnJson('albums/${album.id}/items', {'fileIds': files});
    if (data is! Map || data['requested'] != files.length)
      throw const FormatException();
    final count = data['added'];
    if (count is! int || count < 0 || count > files.length)
      throw const FormatException();
    return count;
  }

  Future<void> remove(GalleryAlbum album, GalleryPhoto photo) async {
    if (album.role != 'owner' &&
        !(album.role == 'contributor' && photo.addedBy == account))
      throw const FormatException();
    await detail(album);
    check();
    final data =
        await session.deleteCdn('albums/${album.id}/items/${photo.id}');
    if (data is! Map || data['removed'] != photo.id)
      throw const FormatException();
  }
}
