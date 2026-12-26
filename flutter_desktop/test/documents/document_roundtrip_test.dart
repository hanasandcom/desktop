import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/documents/document_files.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

void main() {
  // The engine is bundled with the desktop binary, not the Flutter test runner.
  final module = Platform.environment['PDFIUM_PATH'];
  test('native PDFium imports, reorders, rotates and reopens a two-page PDF',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final directory =
        await Directory.systemTemp.createTemp('hanasand-documents-');
    addTearDown(() => directory.delete(recursive: true));
    Pdfrx.cacheDirectoryPath = directory.path;
    Pdfrx.pdfiumModulePath = module;
    final input = pw.Document();
    for (final width in [200.0, 300.0]) {
      input.addPage(pw.Page(
        pageFormat: PdfPageFormat(width, 400),
        build: (_) => pw.Text('Synthetic page $width'),
      ));
    }
    final file = File('${directory.path}/input.pdf');
    await file.writeAsBytes(await input.save());
    final pages = await readDocument(XFile(file.path));
    addTearDown(() => releaseDocuments(pages));
    expect(pages.length, 2);
    pages.last.turns = 1;
    final bytes = await assemblePdf(pages.reversed.toList());
    final reopened = await PdfDocument.openData(bytes);
    addTearDown(reopened.dispose);
    expect(reopened.pages.length, 2);
    expect(reopened.pages.first.width, closeTo(400, 0.1));
    expect(reopened.pages.first.height, closeTo(300, 0.1));
    expect(reopened.pages.last.width, closeTo(200, 0.1));
    expect(reopened.pages.last.height, closeTo(400, 0.1));
  },
      skip: module == null
          ? 'Set PDFIUM_PATH to the bundled native library'
          : false);
}
