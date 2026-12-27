import 'package:hanasand_desktop/gallery/video_preview.dart';
import 'package:hanasand_desktop/main.dart' show CommandPalette;
import 'package:hanasand_desktop/destinations.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/gallery/cdn_preview.dart';
import 'package:hanasand_desktop/gallery/linked_files.dart';
import 'package:hanasand_desktop/session.dart';

const token = '0123456789abcdef0123456789abcdef';
CdnResponse data(String body,
        {String type = 'application/json', String headers = ''}) =>
    (
      type: type,
      bytes: Uint8List.fromList(utf8.encode(body)),
      disposition: headers
    );
CdnResponse page({int offset = 0, String month = '', int total = 2}) =>
    data(jsonEncode({
      'id': 'sample',
      'name': 'Gallery',
      'limit': 24,
      'offset': offset,
      'month': month,
      'timeline': [
        {'month_key': '2026-02', 'photo_count': 2}
      ],
      'total': total,
      'items': [
        for (final id in ['first', 'second'])
          {'id': id, 'name': '$id.mp4', 'type': 'video/mp4', 'size_bytes': '12'}
      ]
    }));

class Account extends Fake implements DesktopSession {
  final result = Completer<CdnPreview>();
  @override
  Future<CdnPreview> previewFile(String id) => result.future;
}

void main() {
  test('native playback requires matching media container and MIME', () {
    String check(String type, String signature) =>
        containerExtension(CdnPreview.decode('sample', (
          type: type,
          bytes: Uint8List.fromList(signature.codeUnits),
          disposition: ''
        )));
    expect(check('video/mp4', '\x00\x00\x00\x18ftypisom'), 'mp4');
    expect(check('video/quicktime', '\x00\x00\x00\x18moov'), 'mov');
    expect(check('video/webm', '\x1a\x45\xdf\xa3'), 'webm');
    expect(check('video/ogg', 'OggS'), 'ogv');
    for (final invalid in [
      '#EXTM3U\nhttps://example.invalid/movie',
      'OggS',
      'ftp'
    ]) {
      expect(() => check('video/mp4', invalid), throwsFormatException);
    }
  });
  testWidgets('album link is local, masked and consumed only once', (t) async {
    FileIntent? result;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CommandPalette(
                labels: const {
          Destination.sharedAlbum: (Icons.photo_album_outlined, 'Shared album')
        },
                session: Account(),
                select: (_) => fail('generic route'),
                openFile: (intent) => result = intent))));
    await t.enterText(
        find.byType(TextField), 'https://cdn.hanasand.com/shared/$token');
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
    expect(find.text('Ask AI'), findsNothing);
    await t.tap(find.text('Shared album'));
    expect(result!.take(), token);
    expect(result!.take(), isNull);
  });
  testWidgets('shared album separates an absent link from an empty album',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: LinkedFiles(
                album: true, get: (uri, _) async => page(total: 0)))));
    expect(find.text('Shared album'), findsOneWidget);
    expect(find.text('Album'), findsNothing,
        reason: 'the shell already owns the page heading');
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Search photos'), findsNothing,
        reason: 'filters do not apply before an album is selected');
    expect(find.byTooltip('Month'), findsNothing);
    expect(find.text('No album selected'), findsOneWidget);
    expect(find.byTooltip('Open shared album link'), findsOneWidget);
    await t.tap(find.byTooltip('Open shared album link'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, token);
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(find.text('Search photos'), findsOneWidget);
    expect(find.byTooltip('Month'), findsOneWidget);
    expect(find.text('All months'), findsOneWidget);
    expect(find.text('first.mp4'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  test('four thumbnail reads at most, full preview skips the queue', () async {
    int active = 0, peak = 0;
    final gate = Completer<void>();
    final album = PublicAlbum(token, get: (uri, _) async {
      if (uri.hasQuery) {
        active++;
        if (active > peak) peak = active;
        await gate.future;
        active--;
      }
      return data('sample', type: 'image/jpeg');
    });
    const item =
        (id: 'public', name: 'sample.jpg', type: 'image/jpeg', size: 6);
    final tasks = List.generate(18, (_) => album.media(item, thumbnail: true));
    expect((await album.media(item)).type, 'image/jpeg');
    expect(active, 4);
    gate.complete();
    await Future.wait(tasks);
    expect(active, 0);
    expect(peak, 4);
  });
  test('only local CDN IDs and fixed origin links are accepted', () {
    expect(
        parseLink('https://cdn.hanasand.com/api/files/item.txt', album: false),
        'item.txt');
    expect(parseLink('https://cdn.hanasand.com/shared/$token', album: true),
        token);
    for (final value in [
      '..',
      'a/b',
      'https://wrong.test/files/item',
      'https://cdn.hanasand.com/files/a%2Fb',
      'https://user@cdn.hanasand.com/files/a',
      'https://cdn.hanasand.com/files/a?x=1'
    ]) {
      expect(() => parseLink(value, album: false), throwsFormatException);
    }
    expect(() => PublicAlbum('bad'), throwsFormatException);
    expect(
        () => CdnPreview.decode('a', data('not pdf', type: 'application/pdf')),
        throwsFormatException);
    expect(() => CdnPreview.decode('a', data('body', type: 'text/html')),
        throwsFormatException);
    final file = CdnPreview.decode(
        'a',
        data('sample',
            type: 'application/octet-stream',
            headers: "attachment; filename*=UTF-8''..%2Ftest%20file.txt"));
    expect(file.name, 'test file.txt');
    expect(file.text, 'sample');
  });
  test('scope search and month, reject wrong page and malformed dates',
      () async {
    final calls = <Uri>[];
    final client = PublicAlbum(token, get: (uri, limit) async {
      calls.add(uri);
      expect(limit, 2 * 1024 * 1024);
      return page(offset: 24, month: '2026-02', total: 26);
    });
    await client.load(offset: 24, search: 'hello world', month: '2026-02');
    expect(calls.single.path, '/api/albums/public/$token');
    expect(calls.single.queryParameters, {
      'offset': '24',
      'limit': '24',
      'month': '2026-02',
      'search': 'hello world'
    });
    await expectLater(client.load(month: '2026-13'), throwsFormatException);
    await expectLater(client.load(search: 'é' * 61), throwsFormatException);
    expect(calls, hasLength(1));
    await expectLater(client.load(), throwsFormatException);
  });
  testWidgets('old account response is never shown after session switch',
      (t) async {
    Future<void> show(Account s) => t.pumpWidget(MaterialApp(
        home: Scaffold(body: LinkedFiles(session: s, album: false))));
    final old = Account();
    await show(old);
    await t.enterText(find.byType(TextField), 'private.txt');
    await t.tap(find.text('Open'));
    await t.pump();
    await show(Account());
    old.result.complete(CdnPreview.decode('private.txt',
        data('private sample', type: 'application/octet-stream')));
    await t.pumpAndSettle();
    expect(find.text('private sample'), findsNothing);
    expect(find.text('Save copy'), findsNothing);
  });
  for (final width in [320.0, 860.0, 1340.0]) {
    testWidgets(
        'public requests ignore signed-in account and late selection at $width',
        (t) async {
      await t.binding.setSurfaceSize(Size(width, 720));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final slow = Completer<CdnResponse>();
      final account = Account();
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: LinkedFiles(
                  session: account,
                  album: true,
                  get: (uri, _) async {
                    if (uri.path.contains('/albums/')) return page();
                    if (uri.path.endsWith('first')) return slow.future;
                    return data('second sample', type: 'video/mp4');
                  }))));
      await t.tap(find.byTooltip('Open shared album link'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, token);
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expect(find.textContaining(token), findsNothing);
      await t.tap(find.text('first.mp4'));
      await t.pump();
      await t.tap(find.text('second.mp4'));
      await t.pumpAndSettle();
      slow.complete(data('first sample', type: 'video/mp4'));
      await t.pumpAndSettle();
      expect(find.text('second'), findsOneWidget);
      expect(find.text('first'), findsNothing);
      expect(find.text('Save copy'), findsOneWidget);
      expect(find.textContaining('You can save a local copy instead.'),
          findsOneWidget);
    });
  }
}
