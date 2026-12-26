import 'gallery_actions.dart';
import 'gallery_library.dart';

final _member = RegExp(r'^[a-zA-Z0-9._-]{3,80}$');
const roles = {'contributor', 'viewer'};

class AlbumAccess {
  const AlbumAccess(this.members, this.link);
  final Map<String, String> members;
  final Uri? link;

  static AlbumAccess decode(Map data) {
    final members = <String, String>{};
    final rows = data['members'];
    if (rows is! List || data['is_public'] is! bool)
      throw const FormatException();
    for (final row in rows) {
      if (row is! Map ||
          row['user_id'] is! String ||
          !_member.hasMatch(row['user_id']) ||
          members.containsKey(row['user_id']) ||
          !roles.contains(row['role'])) throw const FormatException();
      members[row['user_id']] = row['role'];
    }
    final token = data['public_token'];
    if (data['is_public'] == false && token == null)
      return AlbumAccess(members, null);
    if (data['is_public'] != true ||
        token is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(token))
      throw const FormatException();
    return AlbumAccess(
        members, Uri.https('cdn.hanasand.com', '/shared/$token'));
  }
}

extension AlbumMemberships on GalleryActions {
  Future<AlbumAccess> access(GalleryAlbum a) async =>
      AlbumAccess.decode(await detail(a, owner: true));

  Future<void> changeMember(
      GalleryAlbum a, AlbumAccess? before, String id, String? role) async {
    if (!RegExp(r'^[a-zA-Z0-9._-]{1,128}$').hasMatch(id) ||
        id == '.' ||
        id == '..' ||
        (id != account && !_member.hasMatch(id)) ||
        (role != null && !roles.contains(role))) throw const FormatException();
    if (id == account) {
      if (a.role == 'owner' || role != null) throw const FormatException();
      await detail(a);
    } else {
      final fresh = await access(a);
      if (before == null ||
          fresh.members[id] != before.members[id] ||
          (role == null && !fresh.members.containsKey(id)))
        throw const FormatException();
    }
    check();
    final path = 'albums/${a.id}/members';
    if (role == null) {
      final result = await session.deleteCdn('$path/$id');
      if (result is! Map || result['removed'] != id)
        throw const FormatException();
    } else {
      final result =
          await session.postCdnJson(path, {'userId': id, 'role': role});
      if (result is! Map || result['user_id'] != id || result['role'] != role)
        throw const FormatException();
    }
  }

  Future<void> toggleLink(GalleryAlbum a, AlbumAccess before) async {
    final fresh = await access(a);
    if (fresh.link != before.link) throw const FormatException();
    check();
    final enable = before.link == null;
    final result =
        await session.patchCdnJson('albums/${a.id}', {'isPublic': enable});
    if (result is! Map ||
        result['id'] != a.id ||
        result['owner'] != account ||
        result['is_public'] != enable) throw const FormatException();
    AlbumAccess.decode({...result, 'members': []});
  }
}
