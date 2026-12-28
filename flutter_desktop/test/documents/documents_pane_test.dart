import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:hanasand_desktop/documents/document_files.dart';
import 'package:hanasand_desktop/documents/documents_pane.dart';
import 'package:pdfrx/pdfrx.dart' show PdfDocument;

class _Source extends Fake implements PdfDocument {
  int releases = 0;
  @override
  Future<void> dispose() async {
    releases++;
  }
}

class _Page extends DocumentPage {
  _Page(String name, PdfDocument source, int index, {Uri? sourceFolder})
      : super(name, source, index,
            sourceFolder: sourceFolder, thumbnailRenderer: () async => null);
  @override
  Future<ui.Image?> preview() async => null;
}

Widget _app(DocumentsPane pane, {String language = 'en', bool active = true}) =>
    MaterialApp(
      locale: Locale(language),
      supportedLocales: const [Locale('en'), Locale('nb'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: TickerMode(enabled: active, child: pane)),
    );

Future<void> _tap(WidgetTester tester, String tooltip) async {
  await tester.tap(find.byTooltip(tooltip).first);
  await tester.pumpAndSettle();
}

void main() {
  test('synthetic PNG becomes a PDF', () async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final pdf = await imageToPdf(bytes);
    expect(ascii.decode(pdf.take(5).toList()), '%PDF-');
    expect(latin1.decode(pdf), contains('%%EOF'));
  });

  test('document thumbnails reuse one rendered image and release with pages',
      () async {
    final source = _Source();
    var renders = 0;
    final bytes = Uint8List.fromList([1, 2, 3]);
    final page = DocumentPage('one.pdf', source, 0, thumbnailRenderer: () async {
      renders++;
      return bytes;
    });

    expect(await page.thumbnailBytes(), same(bytes));
    expect(await page.thumbnailBytes(), same(bytes));
    expect(renders, 1);

    await releaseDocuments([page]);
    expect(await page.thumbnailBytes(), isNull);
    expect(source.releases, 1);
  });

  test('concurrent requests share one document thumbnail render', () async {
    final source = _Source();
    final render = Completer<Uint8List?>();
    var renders = 0;
    final page = DocumentPage('one.pdf', source, 0, thumbnailRenderer: () {
      renders++;
      return render.future;
    });
    final first = page.thumbnailBytes();
    final second = page.thumbnailBytes();
    expect(renders, 1);
    final bytes = Uint8List.fromList([4, 5, 6]);
    render.complete(bytes);
    expect(await first, same(bytes));
    expect(await second, same(bytes));
    await releaseDocuments([page]);
  });

  test('document thumbnail bytes stay within the shared cache budget',
      () async {
    final source = _Source();
    final renders = [0, 0, 0];
    final pages = List.generate(
        3,
        (index) => DocumentPage('page-$index.pdf', source, index,
            thumbnailRenderer: () async {
          renders[index]++;
          return Uint8List(6 * 1024 * 1024);
        }));
    for (final page in pages) {
      await page.thumbnailBytes();
    }
    await pages.first.thumbnailBytes();
    expect(renders, [2, 1, 1]);
    await releaseDocuments(pages);
  });

  testWidgets(
      'Source and PDF export open distinct local folders only on request',
      (t) async {
    final src = Directory('sample folder').absolute.uri;
    final dest = Directory('export').absolute.uri;
    final opened = <Uri>[];
    final file = _Page('one.pdf', _Source(), 0, sourceFolder: src);
    await t.pumpWidget(_app(DocumentsPane(
        pick: () async => [XFile('one.pdf')],
        read: (_) async => [file],
        save: (_) async => dest.resolve('result.pdf').toFilePath(),
        openFolder: (u) async {
          opened.add(u);
          return true;
        })));
    await _tap(t, 'Import files');
    await _tap(t, 'Page actions');
    await t.tap(find.text('Open source folder'));
    await t.pumpAndSettle();
    expect(opened, [src]);
    await _tap(t, 'Export PDF');
    expect(opened, [src]);
    await t.tap(find.text('Open folder'));
    await t.pumpAndSettle();
    expect(opened, [src, dest]);
    expect(documentFolder('Scan 1.jpg'), isNull);
    expect(documentFolder('//server/share/test.pdf'), isNull);
  });

  testWidgets('Scans copy only the title and cancelled exports stay silent',
      (t) async {
    final clipboard = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        clipboard.add(call.arguments['text'] as String);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    var saves = 0;
    await t.pumpWidget(_app(DocumentsPane(
      pick: () async => [XFile('Scan 1.jpg')],
      read: (_) async => [_Page('Scan 1.jpg', _Source(), 0)],
      save: (_) async {
        saves++;
        return null;
      },
    )));
    await _tap(t, 'Import files');
    await _tap(t, 'Page actions');
    expect(find.text('Open source folder'), findsNothing);
    expect(clipboard, isEmpty);
    await t.tap(find.text('Copy title'));
    await t.pumpAndSettle();
    expect(clipboard, ['Scan 1.jpg']);
    await _tap(t, 'Export PDF');
    expect(saves, 1);
    expect(find.text('PDF saved'), findsNothing);
    expect(find.text('Open folder'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byTooltip('Export PDF'), findsOneWidget);
  });

  testWidgets('compact empty state uses locale and ignores hidden drops',
      (tester) async {
    tester.view.physicalSize = const Size(340, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final label in {
      'en': 'Import files',
      'es': 'Importar archivos',
      'nb': 'Importer filer'
    }.entries) {
      await tester.pumpWidget(_app(const DocumentsPane(), language: label.key));
      await tester.pumpAndSettle();
      expect(find.byTooltip(label.value), findsOneWidget);
      expect(find.byIcon(Icons.picture_as_pdf_outlined), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(_app(const DocumentsPane(), active: false));
    await tester.pumpAndSettle();
    expect(tester.widget<DropTarget>(find.byType(DropTarget)).enable, isFalse);
  });

  testWidgets('single page keeps only rotate and confirmed clear',
      (tester) async {
    final source = _Source();
    final page = _Page('one.pdf', source, 0);
    await tester.pumpWidget(_app(DocumentsPane(
      pick: () async => [XFile('one.pdf')],
      read: (_) async => [page],
    )));
    await _tap(tester, 'Import files');
    expect(find.byTooltip('Move earlier'), findsNothing);
    expect(find.byTooltip('Move later'), findsNothing);
    expect(find.byTooltip('Remove page'), findsNothing);
    await _tap(tester, 'Rotate right');
    expect(page.turns, 1);
    await _tap(tester, 'Clear pages');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(source.releases, 0);
    await _tap(tester, 'Clear pages');
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(source.releases, 1);
    expect(find.byTooltip('Export PDF'), findsNothing);
  });

  testWidgets(
      'pages retain rotation when reordered and share one source lifetime',
      (tester) async {
    final source = _Source();
    final pages = [
      _Page('batch.pdf', source, 0),
      _Page('batch.pdf', source, 1)
    ];
    List<DocumentPage>? exported;
    await tester.pumpWidget(_app(DocumentsPane(
      pick: () async => [XFile('batch.pdf')],
      read: (_) async => pages,
      save: (draft) async {
        exported = draft;
        return null;
      },
    )));
    await _tap(tester, 'Import files');
    await _tap(tester, 'Rotate right');
    await _tap(tester, 'Move later');
    await _tap(tester, 'Export PDF');
    expect(exported!.map((page) => page.index), [1, 0]);
    expect(exported!.map((page) => page.turns), [0, 1]);
    await _tap(tester, 'Remove page');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove page'), findsNWidgets(2));
    await _tap(tester, 'Remove page');
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(source.releases, 0);
    expect(find.byTooltip('Remove page'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(source.releases, 1);
  });

  testWidgets(
      'full page review permits navigation and updates exported rotation',
      (t) async {
    final source = _Source();
    final pages = [_Page('one.pdf', source, 0), _Page('one.pdf', source, 1)];
    await t.pumpWidget(_app(DocumentsPane(
        pick: () async => [XFile('one.pdf')], read: (_) async => pages)));
    await _tap(t, 'Import files');
    await _tap(t, 'Review page');
    await _tap(t, 'Zoom in');
    expect(
        t
            .widget<InteractiveViewer>(find.byType(InteractiveViewer))
            .transformationController!
            .value
            .getMaxScaleOnAxis(),
        greaterThan(1));
    await _tap(t, 'Next page');
    expect(find.text('2 / 2'), findsOneWidget);
    await t.tap(find.descendant(
        of: find.byType(Dialog), matching: find.byTooltip('Rotate right')));
    await t.pumpAndSettle();
    await _tap(t, 'Close');
    expect(pages.last.turns, 1);
    expect(pages.first.turns, 0);
  });
}
