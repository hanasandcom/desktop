import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
  test('Recent groups mixed media by upload date and counts filtered files',
      () async {
    final session = _Session((_) async => [
          {
            ..._photo(1),
            'uploaded_at': '2026-04-10',
            'photo_taken_at': '2024-01-01'
          },
          {..._photo(2), 'type': 'video/mp4'},
          {..._photo(3), 'type': 'application/pdf'},
        ]);
    final page = await GalleryLibrary(session).page(0, '', recent: true);
    expect(session.pages.single['sort'], 'uploaded');
    expect(session.pages.single.containsKey('media'), isFalse);
    expect(page.photos.first.date?.year, 2026);
    expect(page.photos.last.image, isFalse);
    expect(page.photos.length, 2);
    expect(page.consumed, 3);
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

  test('reuses the bounded session thumbnail bytes while scrolling back',
      () async {
    final session = _Session((_) async => [_photo(1)])..returnBytes = true;
    final library = GalleryLibrary(session);
    addTearDown(library.dispose);
    final photo = (await library.load(0, '', false)).single;

    final first =
        await library.read(photo, original: false, current: () => true);
    final second =
        await library.read(photo, original: false, current: () => true);

    expect(identical(first, second), isTrue);
    expect(session.files, ['files/photo-1?thumbnail']);
  });

  testWidgets(
      'wide Gallery uses Swift action sizes and refreshes the current library',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1340, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = _Session((_) async => [_photo(0)]);
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    for (final label in ['Upload', 'Refresh']) {
      final button = find.widgetWithText(TextButton, label);
      expect(tester.getSize(button).height, 34);
    }
    expect(tester.getSize(find.byType(TextField)).width, 380);
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(session.pages.map((q) => q['offset']), ['0', '0']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('month groups display chronologically with native tile geometry',
      (tester) async {
    final session = _Session((_) async => [
          {..._photo(0), 'photo_taken_at': '2026-10-20'},
          {..._photo(1), 'photo_taken_at': '2026-10-10'},
          {..._photo(2), 'photo_taken_at': '2026-09-15'},
        ]);
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    final september = tester.getTopLeft(find.text('September 2026'));
    final october = tester.getTopLeft(find.text('October 2026'));
    expect(september.dy, lessThan(october.dy));
    Finder tile(String id) => find.byWidgetPredicate(
        (widget) => widget is GalleryImage && widget.photo?.id == id);
    final early = tester.getRect(tile('photo-1'));
    final late = tester.getRect(tile('photo-0'));
    expect(early.height, 184);
    expect(late.left - early.right, closeTo(12, .01));
    expect(early.top, greaterThan(october.dy));
    await tester.tapAt(early.center);
    await tester.pumpAndSettle();
    expect(session.files.last, 'files/photo-1');
  });

  testWidgets('review reaches the actual oldest row across month boundaries',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(812, 704));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = _Session((offset) async => [
          for (var index = offset; index < (offset == 0 ? 60 : 61); index++)
            {
              ..._photo(index),
              'uploaded_at': DateTime.utc(2026, 11, 30)
                  .subtract(Duration(days: index))
                  .toIso8601String()
            }
        ]);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: GalleryPane(session: session, reviewScrollToOlder: true))));
    await tester.pumpAndSettle();
    final position = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!
        .position;
    expect(session.pages.map((page) => page['offset']), ['0', '60']);
    expect(position.extentAfter, lessThan(1));
    expect(find.text('October 2026').hitTestable(), findsOneWidget);
    final oldest = find.byWidgetPredicate(
        (w) => w is GalleryImage && w.photo?.id == 'photo-60');
    final rect = tester.getRect(oldest);
    final viewport = tester.getRect(find.byType(CustomScrollView));
    expect(viewport.contains(rect.center), isTrue);
    await tester.tapAt(rect.center);
    await tester.pumpAndSettle();
    expect(session.files.last, 'files/photo-60');
  });

  testWidgets(
      'Swift Gallery jumps use reversed distances and independent controls',
      (tester) async {
    final session = _Session((_) async => List.generate(55, _photo));
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    final view = find.byType(CustomScrollView);
    final controller = tester.widget<CustomScrollView>(view).controller!;
    final oldest = find.byTooltip('Go to oldest photos');
    final newest = find.byTooltip('Go to newest photos');
    controller.jumpTo(1099);
    await tester.pumpAndSettle();
    expect(newest, findsNothing);
    controller.jumpTo(1100);
    await tester.pumpAndSettle();
    expect(newest, findsOneWidget);
    expect(oldest, findsNothing);
    controller.jumpTo(2200);
    await tester.pumpAndSettle();
    expect(tester.getSize(oldest), const Size.square(42));
    final bounds = tester.getRect(view);
    final down = tester.getRect(newest);
    expect(bounds.right - down.right, 16);
    expect(bounds.bottom - down.bottom, 16);
    expect(down.top - tester.getRect(oldest).bottom, 8);
    await tester.tap(oldest);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    expect(controller.offset, greaterThan(2200));
    await tester.pumpAndSettle();
    expect(controller.position.extentAfter, lessThanOrEqualTo(1));
    expect(oldest, findsNothing);
    await tester.tap(newest);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    expect(newest, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion jumps across month headers without animation',
      (tester) async {
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final session = _Session((_) async => [
          for (var i = 0; i < 55; i++)
            {
              ..._photo(i),
              'uploaded_at': DateTime.utc(2026, 11, 30)
                  .subtract(Duration(days: 3 * i))
                  .toIso8601String()
            }
        ]);
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();
    final controller = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    controller.jumpTo(2350);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Go to oldest photos'));
    expect(controller.position.isScrollingNotifier.value, isFalse);
    await tester.pumpAndSettle();
    expect(controller.position.extentAfter, lessThanOrEqualTo(1));
    Finder tile(String id) => find.byWidgetPredicate(
        (widget) => widget is GalleryImage && widget.photo?.id == id);
    final viewport = tester.getRect(find.byType(CustomScrollView));
    expect(viewport.contains(tester.getCenter(tile('photo-54'))), isTrue);
    await tester.tap(find.byTooltip('Go to newest photos'));
    expect(controller.offset, 0);
    await tester.pumpAndSettle();
    expect(viewport.contains(tester.getCenter(tile('photo-0'))), isTrue);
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

  testWidgets('automatically fills a tall viewport without a load-more action',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final session = _Session((offset) async =>
        offset == 0 ? List.generate(60, _photo) : [_photo(60)]);
    await tester.pumpWidget(_app(session));
    await tester.pumpAndSettle();

    expect(session.pages.map((page) => page['offset']), ['0', '60']);
    expect(find.textContaining('Load older photos'), findsNothing);
    expect(find.textContaining('Load more photos'), findsNothing);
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
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Loading files'), findsOneWidget);
    expect(find.text('Searching the signed-in account’s private CDN library.'),
        findsOneWidget);
    expect(find.text('No photos yet'), findsNothing);
    await tester.pumpWidget(_app(other, lang: 'nb'));
    old.complete([_photo(1)]);
    await tester.pumpAndSettle();
    expect(first.files, isEmpty);
    expect(find.text('Loading files'), findsNothing);
    expect(find.text('Ingen bilder ennå'), findsOneWidget);
    expect(find.byType(GalleryImage), findsNothing);
    await tester.pumpWidget(_app(other, lang: 'es'));
    await tester.pumpAndSettle();
    expect(find.text('Aún no hay fotos'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nieve');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(other.pages.last['search'], 'nieve');
    expect(find.text('No hay fotos coincidentes'), findsOneWidget);
  });
}
