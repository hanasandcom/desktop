import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/gallery/album_access.dart';
import 'package:hanasand_desktop/gallery/album_dialog.dart';
import 'package:hanasand_desktop/gallery/gallery_actions.dart';
import 'package:hanasand_desktop/gallery/gallery_library.dart';
import 'package:hanasand_desktop/session.dart';
import 'gallery_actions_test.dart' show Cdn;

class Sharing extends Cdn {
  String member = 'viewer';
  String? token;
  @override
  Map get row => {
        ...super.row,
        'is_public': token != null,
        'public_token': token,
        'members': [
          {'user_id': 'co.artist', 'role': member}
        ]
      };
  @override
  Future<Object?> patchCdnJson(String path, Map<String, dynamic> body) async {
    writes.add(path);
    token = body['isPublic'] ? 'a' * 32 : null;
    return row;
  }

  @override
  Future<Object?> postCdnJson(String path, Map<String, dynamic> body) async {
    writes.add(path);
    return {'user_id': body['userId'], 'role': body['role']};
  }

  @override
  Future<Object?> deleteCdn(String path) async {
    writes.add(path);
    return {'removed': path.split('/').last};
  }
}

void main() {
  late Sharing cdn;
  late GalleryActions actions;
  late GalleryAlbum album;
  setUp(() {
    cdn = Sharing();
    actions = GalleryActions(cdn, () => true);
    album = GalleryAlbum.decode(cdn.row, 'me');
  });
  test('member writes recheck role and reject unexpected permissions',
      () async {
    final before = await actions.access(album);
    await actions.changeMember(album, before, 'co.artist', 'contributor');
    await expectLater(actions.changeMember(album, before, 'another', 'owner'),
        throwsFormatException);
    cdn.member = 'contributor';
    await expectLater(actions.changeMember(album, before, 'co.artist', null),
        throwsFormatException);
    cdn.role = 'viewer';
    await expectLater(actions.changeMember(album, before, 'another', 'viewer'),
        throwsFormatException);
    expect(cdn.writes, ['albums/one/members']);
    expect(
        needsCdnCookie(
            Uri.https('cdn.hanasand.com', '/api/albums/one/members/co.artist')),
        isTrue);
  });
  test('owner cannot leave, viewer can only leave as self', () async {
    await expectLater(
        actions.changeMember(album, null, 'me', null), throwsFormatException);
    cdn.owner = 'artist';
    cdn.role = 'viewer';
    final shared = GalleryAlbum.decode(cdn.row, 'me');
    await actions.changeMember(shared, null, 'me', null);
    await expectLater(actions.changeMember(shared, null, 'co.artist', null),
        throwsFormatException);
    expect(cdn.writes, ['albums/one/members/me']);
  });
  test('public links stay on CDN and stale links cannot be toggled', () async {
    final original = await actions.access(album);
    await actions.toggleLink(album, original);
    final fresh = await actions.access(album);
    expect(
        fresh.link.toString(), 'https://cdn.hanasand.com/shared/${"a" * 32}');
    await expectLater(
        actions.toggleLink(album, original), throwsFormatException);
    await actions.toggleLink(album, fresh);
    expect((await actions.access(album)).link, isNull);
    cdn.token = 'https://example.org';
    await expectLater(actions.access(album), throwsFormatException);
    expect(cdn.writes.length, 2);
  });
  testWidgets('requires explicit confirmation to turn on sharing', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: AlbumDialog(actions: actions, album: album))));
    await t.pumpAndSettle();
    await t.tap(find.text('Create public link'));
    await t.pumpAndSettle();
    expect(cdn.writes, isEmpty);
    await t.tap(find.text('Confirm'));
    await t.pumpAndSettle();
    expect(cdn.writes, ['albums/one']);
    expect(find.text('Copy link'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
