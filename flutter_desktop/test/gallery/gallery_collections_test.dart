import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/gallery/gallery_library.dart';
import 'package:hanasand_desktop/gallery/gallery_pane.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:material_ui/material_ui.dart';

const album = {
  'id': 'a1',
  'owner': 'artist',
  'name': 'Coast',
  'member_role': 'viewer'
};
const photo = {
  'id': 'f1',
  'owner': 'me',
  'name': 'Pier',
  'type': 'image/jpeg',
  'is_favorite': true
};

class _Cdn extends Fake implements DesktopSession {
  @override
  String get userId => 'me';
  final writes = <String>[];
  final reads = <Map<String, String>>[];
  Map<String, String> last = {};
  bool mismatch = false;
  @override
  Future<Object?> getCdnJson(String path,
      {Map<String, String> query = const {}}) async {
    if (path == 'albums') return [album];
    last = query;
    if (path == 'albums/a1')
      return {
        ...album,
        'id': mismatch ? 'different' : 'a1',
        'role': 'viewer',
        'total': 1,
        'offset': 0,
        'limit': 60,
        'month': query['month'] ?? '',
        'items': [
          {...photo, 'owner': 'artist'}
        ],
        'timeline': [
          {'month_key': '2025-06'}
        ],
        'public_token': 'private',
      };
    if (path == 'files/trash')
      return [
        photo,
        {...photo, 'id': 'f2', 'name': 'Notes', 'type': 'text/plain'}
      ];
    if (path == 'files/user/me') return [photo];
    throw StateError('Wrong route');
  }

  @override
  Future<Uint8List> getCdnBytes(String path,
      {Map<String, String> query = const {}}) async {
    reads.add(query);
    throw const SessionFailure(404);
  }

  @override
  Future<Object?> patchCdnJson(String path, Map<String, dynamic> body) async {
    writes.add(path);
    return {'id': 'f1', 'favorite': mismatch ? true : body['favorite']};
  }

  @override
  Future<Object?> postCdnJson(String path, Map<String, dynamic> body) async {
    writes.add(path);
    return {'restored': mismatch ? 'f2' : 'f1'};
  }
}

Widget _app(_Cdn session) =>
    MaterialApp(home: Scaffold(body: GalleryPane(session: session)));

void main() {
  testWidgets('compact album menu selects a month and clears the filter',
      (tester) async {
    final session = _Cdn();
    await tester.binding.setSurfaceSize(const Size(420, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.folder_open));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coast'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('All months'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('June 2025'));
    await tester.pumpAndSettle();
    expect(session.last['month'], '2025-06');
    await tester.tap(find.byTooltip('2025-06'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All months'));
    await tester.pumpAndSettle();
    expect(session.last.containsKey('month'), isFalse);
    expect(tester.takeException(), isNull);
  });

  test('validates album identity and month, keeps other owners read only',
      () async {
    final session = _Cdn();
    final library = GalleryLibrary(session);
    final selected = (await library.albums()).single;
    final page =
        await library.page(0, ' surf ', album: selected, month: '2025-06');
    expect(page.months, ['2025-06']);
    expect(session.last['search'], 'surf');
    expect(session.last['month'], '2025-06');
    expect(page.photos.single.favorite, isFalse);
    await expectLater(
        library.toggleFavorite(page.photos.single), throwsFormatException);
    await expectLater(
        library.restore(page.photos.single), throwsFormatException);
    expect(session.writes, isEmpty);
    session.mismatch = true;
    await expectLater(
        library.page(0, '', album: selected), throwsFormatException);
    await expectLater(library.page(0, '', album: selected, month: '2025-13'),
        throwsFormatException);
    expect(() => GalleryAlbum.decode({...album, 'id': '../files'}, 'me'),
        throwsFormatException);
    expect(() => GalleryAlbum.decode({...album, 'member_role': 'owner'}, 'me'),
        throwsFormatException);
  });

  test('rejects failed mutation receipts and never reads originals in trash',
      () async {
    final session = _Cdn()..mismatch = true;
    final library = GalleryLibrary(session);
    final item = (await library.page(0, '', trash: true)).photos.first;
    await expectLater(library.read(item, original: true, current: () => true),
        throwsFormatException);
    await expectLater(library.read(item, original: false, current: () => true),
        throwsA(isA<SessionFailure>()));
    expect(session.reads.single, {'variant': 'thumbnail', 'trash': '1'});
    await expectLater(library.restore(item), throwsFormatException);
    await expectLater(
        library.toggleFavorite((await library.load(0, '', true)).single),
        throwsFormatException);
    expect(session.writes, ['files/f1/restore', 'files/f1/favorite']);
  });

  testWidgets('trash requires confirmation and only removes restored file',
      (tester) async {
    final session = _Cdn();
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trash'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(session.writes, isEmpty);
    await tester.tap(find.byTooltip('Restore').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Confirm restore'));
    await tester.pumpAndSettle();
    expect(session.writes, ['files/f1/restore']);
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Pier'), findsNothing);
  });

  testWidgets(
      'album navigation and favorite removal update the active collection',
      (tester) async {
    final session = _Cdn();
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coast'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('All months'), findsOneWidget);
    expect(find.text('private'), findsNothing);
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(session.last['favorites'], 'true');
    await tester.tap(find.byTooltip('Pier'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from favorites'));
    await tester.pumpAndSettle();
    expect(session.writes, ['files/f1/favorite']);
    expect(find.byTooltip('Pier'), findsNothing);
  });
}
