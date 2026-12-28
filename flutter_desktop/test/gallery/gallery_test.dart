import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hanasand_desktop/desktop_sidebar.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/desktop_icon.dart';
import 'package:hanasand_desktop/gallery/gallery_image.dart';
import 'package:hanasand_desktop/gallery/gallery_library.dart';
import 'package:hanasand_desktop/gallery/gallery_pane.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:material_ui/material_ui.dart';

class _Session extends Fake implements DesktopSession {
  _Session(this.rows, {this.userId = 'demo'});

  final Future<Object?> Function(int offset) rows;
  @override
  final String userId;
  final pages = <Map<String, String>>[];
  final files = <String>[];
  int? thumbnailFailure;
  bool returnBytes = false;

  @override
  Future<Object?> getCdnJson(String path,
      {Map<String, String> query = const {}}) {
    if (path == 'albums') return Future.value([]);
    expect(path, 'files/user/$userId');
    pages.add(query);
    return rows(int.parse(query['offset']!));
  }

  @override
  Future<Uint8List> getCdnBytes(String path,
      {Map<String, String> query = const {}}) async {
    files.add([path, if (query.isNotEmpty) query['variant']].join('?'));
    if (query.isNotEmpty && thumbnailFailure != null)
      throw SessionFailure(thumbnailFailure!);
    if (!returnBytes) throw const SessionFailure(503);
    return Uint8List.fromList([1, 2, 3]);
  }
}

Map<String, String> _photo(int n) => {
      'id': 'photo-$n',
      'type': 'image/jpeg',
      'name': 'Image $n',
      'path': 'https://untrusted.invalid/not-used.jpg',
    };

Widget _app(_Session session, {String lang = 'en'}) => MaterialApp(
      home: Scaffold(body: GalleryPane(session: session)),
      locale: Locale(lang),
      supportedLocales: const [Locale('en'), Locale('nb'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );

void main() {
  testWidgets(
      'Gallery keeps Swift toolbar geometry and keyboard search at desktop widths',
      (t) async {
    addTearDown(() => t.binding.setSurfaceSize(null));
    final session = _Session((_) async => []);
    for (final width in [820.0, 1340.0]) {
      await t.binding.setSurfaceSize(Size(width, 752));
      await t.pumpWidget(_app(session));
      await t.pumpAndSettle();
      final toolbar = t.getRect(find.byKey(const ValueKey('gallery-toolbar')));
      final field = find.byType(TextField);
      final all = t.getCenter(find.text('All photos'));
      expect(t.getCenter(find.text('Recent')).dy - all.dy, 35);
      expect(t.getCenter(find.text('Trash')).dy - all.dy, 211);
      expect(toolbar.height, 58);
      expect(t.getSize(field).width, lessThanOrEqualTo(380));
      expect(t.getSize(field).height, 20);
      expect(t.getSize(find.widgetWithText(TextButton, 'Upload')).height, 34);
      expect(t.getTopRight(find.widgetWithText(TextButton, 'Refresh')).dx,
          toolbar.right - 18);
      expect(t.getCenter(find.byTooltip('Photo actions')).dx,
          lessThan(toolbar.left));
      await t.enterText(field, 'mountains');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.text('No matching photos'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('No photos yet'), findsOneWidget);
      await t.tap(find.byTooltip('Photo actions'));
      await t.pumpAndSettle();
      expect(find.text('Review local photos'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  });
  testWidgets('Gallery collection rows expand with larger text', (t) async {
    await t.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
                body: GalleryPane(session: _Session((_) async => []))))));
    await t.pumpAndSettle();
    expect(
        t.getCenter(find.text('Recent')).dy -
            t.getCenter(find.text('All photos')).dy,
        greaterThan(35));
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'Images divider clamps, cancels and saves independently on release',
      (t) async {
    SharedPreferences.setMockInitialValues({DesktopSidebar.storageKey: 245.0});
    final prefs = await SharedPreferences.getInstance();
    Future<void> open() async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: GalleryPane(
                  session: _Session((_) async => []), preferences: prefs))));
      await t.pumpAndSettle();
    }

    await open();
    final bar = find.byType(ImagesSidebar);
    final divider =
        find.descendant(of: bar, matching: find.byType(VerticalDivider));
    double width() => t.getSize(bar).width;
    expect(width(), 229);
    expect(t.getSize(divider).width, 9);
    final drag = await t.startGesture(t.getCenter(divider));
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(110, 0));
    await t.pump();
    expect(width(), 329);
    expect(prefs.getDouble(ImagesSidebar.storageKey), isNull);
    await drag.cancel();
    await t.pumpAndSettle();
    expect(width(), 229);
    await t.drag(divider, const Offset(-125, 0));
    await t.pumpAndSettle();
    expect(width(), 179);
    expect(prefs.getDouble(ImagesSidebar.storageKey), 170);
    expect(prefs.getDouble(DesktopSidebar.storageKey), 245);
    await t.pumpWidget(const SizedBox());
    await open();
    expect(width(), 179);
    expect(t.takeException(), isNull);
  });

  testWidgets('Library keeps actions visible beside both desktop sidebars',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(816, 690);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final lang in ['en', 'nb', 'es']) {
      await tester.pumpWidget(_app(_Session((_) async => []), lang: lang));
      await tester.pumpAndSettle();
      expect(
          find.text({
            'en': 'No albums yet',
            'nb': 'Ingen album ennå',
            'es': 'Aún no hay álbumes'
          }[lang]!),
          findsOneWidget);
      expect(
          find.text({'en': 'Upload', 'nb': 'Last opp', 'es': 'Subir'}[lang]!),
          findsOneWidget);
      expect(
          find.text(
              {'en': 'Refresh', 'nb': 'Oppdater', 'es': 'Actualizar'}[lang]!),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Library separates upload order from image and video filters',
      (t) async {
    final session = _Session((_) async => []);
    await t.pumpWidget(_app(session));
    await t.pumpAndSettle();
    expect(find.text('All photos'), findsOneWidget);
    final tray = find.byWidgetPredicate(
        (w) => w is DesktopIcon && w.style == SymbolStyle.nativeEmpty);
    expect(t.getSize(tray), const Size.square(16));
    expect(DesktopIcon.requests, contains('16black:tray'));
    expect(t.getTopLeft(find.text('No photos yet')).dy, lessThan(160));
    expect(session.pages.single.containsKey('media'), isFalse);
    for (final label in ['Recent', 'Images', 'Videos', 'All photos']) {
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      final query = session.pages.last;
      expect(query['sort'], label == 'Recent' ? 'uploaded' : null);
      expect(query['media'], {'Images': 'images', 'Videos': 'videos'}[label]);
    }
    expect(session.pages.length, 5);
  });
  test('mixed library keeps video type and recent upload dates', () async {
    final session = _Session((_) async => [
          _photo(1),
          {
            ..._photo(2),
            'type': 'video/mp4',
            'uploaded_at': '2026-04-12',
            'photo_taken_at': '2024-05-10'
          }
        ]);
    final page =
        await GalleryLibrary(session).page(0, '', mixed: true, recent: true);
    expect(page.photos.map((e) => e.image), [true, false]);
    expect(page.photos.last.date?.year, 2026);
    final invalid = _Session((_) async => [
          {..._photo(1), 'type': 'application/pdf'}
        ]);
    await expectLater(GalleryLibrary(invalid).page(0, '', mixed: true),
        throwsFormatException);
  });

  test(
      'video filter is explicit and only accepts video rows for the current account',
      () async {
    final session = _Session((_) async => [
          {..._photo(1), 'type': 'video/mp4'}
        ]);
    final result = await GalleryLibrary(session).page(0, '', videos: true);
    expect(session.pages.single['media'], 'videos');
    expect(result.photos.single.image, isFalse);
    await expectLater(
        GalleryLibrary(session).page(0, ''), throwsFormatException);
    await expectLater(
        GalleryLibrary(_Session((_) async => [], userId: 'other'))
            .video(result.photos.single),
        throwsFormatException);
    expect(session.files, isEmpty);
    session.thumbnailFailure = 404;
    expect(
        await GalleryLibrary(session)
            .read(result.photos.single, original: false, current: () => true),
        isNull);
    expect(session.files, ['files/photo-1?thumbnail']);
  });
  test(
      'uses owner-scoped image list, default capture date order and native date fallback',
      () async {
    final session = _Session((_) async => [
          {
            ..._photo(1),
            'uploaded_at': '2026-10-12',
            'source_modified_at': '2025-04-10',
            'photo_taken_at': '2023-07-01'
          },
          {
            ..._photo(2),
            'uploadedAt': '2026-03-02',
            'sourceModifiedAt': '2024-06-01'
          },
          {..._photo(3), 'uploaded_at': '2026-10-12'},
        ]);
    final page = await GalleryLibrary(session).load(60, ' fjord ', true);
    expect(session.pages.single, {
      'media': 'images',
      'limit': '60',
      'offset': '60',
      'search': 'fjord',
      'favorites': 'true',
    });
    expect(page.map((photo) => photo.date?.year), [2023, 2024, 2026]);
  });

  test('rejects other owners, non-images and paths instead of file IDs',
      () async {
    for (final row in [
      {..._photo(1), 'owner': 'other'},
      {..._photo(1), 'type': 'text/html'},
      for (final id in [
        '..',
        'one/two',
        '%2f',
        'https://other.invalid',
        'abc?x=1'
      ])
        {..._photo(1), 'id': id},
    ]) {
      final session = _Session((_) async => [row]);
      await expectLater(
          GalleryLibrary(session).load(0, '', false), throwsFormatException);
      expect(session.files, isEmpty);
    }
  });

  test(
      'only a missing or oversized thumbnail retries the authenticated original',
      () async {
    final session = _Session((_) async => [_photo(1)])..returnBytes = true;
    final library = GalleryLibrary(session);
    final photo = (await library.load(0, '', false)).single;
    for (final status in [404, 413, 401, 403]) {
      session.files.clear();
      session.thumbnailFailure = status;
      final request = library.read(photo, original: false, current: () => true);
      if (status == 404 || status == 413) {
        expect(await request, [1, 2, 3]);
        expect(session.files, ['files/photo-1?thumbnail', 'files/photo-1']);
      } else {
        await expectLater(request, throwsA(isA<SessionFailure>()));
        expect(session.files, ['files/photo-1?thumbnail']);
      }
    }
    session.files.clear();
    expect(await library.read(photo, original: true, current: () => false),
        isNull);
    expect(session.files, isEmpty);
  });

  testWidgets(
      'month rows keep the newest below older files and open the selected file after resize',
      (tester) async {
    final session = _Session((_) async => [
          {..._photo(0), 'uploaded_at': '2026-10-27'},
          {..._photo(1), 'uploaded_at': '2026-09-08'},
          {..._photo(2), 'uploaded_at': '2026-10-03'},
        ]);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1340, 900));
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    expect(find.text('Upload'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(tester.getTopLeft(find.text('September 2026')).dy,
        lessThan(tester.getTopLeft(find.text('October 2026')).dy));
    Finder tile(int id) => find.byWidgetPredicate(
        (w) => w is Tooltip && (w.message ?? '').startsWith('Image $id'));
    expect(tester.getSize(tile(0)).height, 184);
    expect(tester.getTopLeft(tile(0)).dx - tester.getTopRight(tile(2)).dx,
        closeTo(12, .01));
    await tester.binding.setSurfaceSize(const Size(360, 900));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(tile(0)).dy - tester.getBottomLeft(tile(2)).dy,
        closeTo(12, .01));
    expect(session.pages.length, 1);
    await tester.tap(tile(2));
    await tester.pumpAndSettle();
    expect(session.files.last, 'files/photo-2');
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'Gallery jump controls follow the Swift thresholds and return to newest',
      (t) async {
    final session = _Session(
        (offset) async => offset == 0 ? List.generate(58, _photo) : []);
    await t.pumpWidget(_app(session));
    await t.pumpAndSettle();
    final scroll =
        t.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    final up = find.byTooltip('Go to oldest photos');
    final down = find.byTooltip('Go to newest photos');
    for (final d in [1099.0, 1100.0, 2199.0, 2200.0]) {
      scroll.jumpTo(d);
      await t.pumpAndSettle();
      expect(up, d >= 2200 ? findsOneWidget : findsNothing);
      expect(down, d >= 1100 ? findsOneWidget : findsNothing);
    }
    expect(t.getSize(up), const Size.square(42));
    await t.tap(up);
    await t.pumpAndSettle();
    expect(scroll.position.extentAfter, lessThan(1));
    expect(up, findsNothing);
    await t.tap(down);
    await t.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(down, findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('scrolling upward loads older pages without duplicates',
      (tester) async {
    final session = _Session((offset) async =>
        offset == 0 ? List.generate(60, _photo) : [_photo(59), _photo(60)]);
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    final scroll =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    expect(scroll.reverse, isTrue);
    expect(scroll.controller!.offset, 0);
    expect(session.pages.length, 1);
    expect(find.byTooltip('Image 0'), findsOneWidget);
    scroll.controller!.jumpTo(scroll.controller!.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(session.pages.map((q) => q['offset']), ['0', '60']);
    expect(find.byTooltip('Image 59'), findsOneWidget);
    expect(find.byTooltip('Image 60'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'inline thumbnail opens original with keyboard navigation and Escape',
      (tester) async {
    final session = _Session((_) async => [_photo(0), _photo(1)]);
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Image 0'));
    await tester.pumpAndSettle();
    expect(session.files.last, 'files/photo-0');
    expect(find.text('Image 0'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(session.files.last, 'files/photo-1');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(GalleryImage), findsNWidgets(2));
    expect(find.byTooltip('Close'), findsNothing);
  });

  testWidgets(
      'account replacement drops late private results and localizes empty states',
      (tester) async {
    final old = Completer<Object?>();
    final first = _Session((_) => old.future);
    final other = _Session((_) async => [], userId: 'second');
    await tester.pumpWidget(_app(first));
    await tester.pump();
    await tester.pumpWidget(_app(other, lang: 'nb'));
    old.complete([_photo(1)]);
    await tester.pumpAndSettle();
    expect(first.files, isEmpty);
    expect(find.text('Ingen bilder'), findsOneWidget);
    expect(find.byType(GalleryImage), findsNothing);
    await tester.pumpWidget(_app(other, lang: 'es'));
    await tester.pumpAndSettle();
    expect(find.text('Sin fotos'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nieve');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(other.pages.last['search'], 'nieve');
    expect(find.text('No hay fotos coincidentes'), findsOneWidget);
  });
}
