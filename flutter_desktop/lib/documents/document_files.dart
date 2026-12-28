import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show MemoryImage, ResizeImage;
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

const _types = XTypeGroup(
  label: 'PDF, JPEG, PNG',
  extensions: ['pdf', 'jpg', 'jpeg', 'png'],
  uniformTypeIdentifiers: ['com.adobe.pdf', 'public.jpeg', 'public.png'],
);

/// Source documents stay alive until their final page leaves the draft.
class DocumentPage {
  DocumentPage(this.name, this.source, this.index,
      {this.sourceFolder, this.thumbnailRenderer});
  final Uri? sourceFolder;
  @visibleForTesting
  final Future<Uint8List?> Function()? thumbnailRenderer;

  final String name;
  final PdfDocument source;
  final int index;
  int turns = 0;
  bool _thumbnailReleased = false;

  PdfPage get original => source.pages[index];
  PdfPage get output => original.rotatedBy(PdfPageRotation.values[turns]);

  Future<Uint8List?> thumbnailBytes() =>
      _DocumentThumbnailCache.read(this, _renderThumbnailBytes);

  Future<Uint8List?> _renderThumbnailBytes() async {
    final renderer = thumbnailRenderer;
    if (renderer != null) return renderer();
    final image = await _render(440);
    if (image == null) return null;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  }

  void releaseThumbnail() => _DocumentThumbnailCache.release(this);

  Future<ui.Image?> preview() => _render(2400);

  Future<ui.Image?> _render(double extent) {
    final page = original;
    final scale = extent / math.max(page.width, page.height);
    return page.renderForDisplay(
      fullWidth: math.max(1.0, page.width * scale),
      fullHeight: math.max(1.0, page.height * scale),
      backgroundColor: 0xffffffff,
    );
  }
}

/// Keep rendered preview bytes across lazy-grid remounts with a fixed budget.
class _DocumentThumbnailCache {
  static const _maxBytes = 16 * 1024 * 1024;
  static final _items = LinkedHashMap<DocumentPage, Uint8List>();
  static final _pending = <DocumentPage, Future<Uint8List?>>{};
  static int _bytes = 0;

  static Future<Uint8List?> read(
      DocumentPage page, Future<Uint8List?> Function() render) async {
    if (page._thumbnailReleased) return null;
    final cached = _items.remove(page);
    if (cached != null) {
      _items[page] = cached;
      return cached;
    }
    final existing = _pending[page];
    if (existing != null) return existing;

    final future = render();
    _pending[page] = future;
    try {
      final bytes = await future;
      if (bytes != null &&
          !page._thumbnailReleased &&
          bytes.lengthInBytes <= _maxBytes) {
        _items[page] = bytes;
        _bytes += bytes.lengthInBytes;
        while (_bytes > _maxBytes && _items.isNotEmpty) {
          final oldest = _items.keys.first;
          final removed = _items.remove(oldest)!;
          _bytes -= removed.lengthInBytes;
          unawaited(_evict(removed));
        }
      }
      return page._thumbnailReleased ? null : bytes;
    } finally {
      if (identical(_pending[page], future)) _pending.remove(page);
    }
  }

  static void release(DocumentPage page) {
    page._thumbnailReleased = true;
    final bytes = _items.remove(page);
    if (bytes != null) {
      _bytes -= bytes.lengthInBytes;
      unawaited(_evict(bytes));
    }
  }

  static Future<void> _evict(Uint8List bytes) =>
      ResizeImage.resizeIfNeeded(440, null, MemoryImage(bytes)).evict();
}

Future<List<XFile>> chooseDocuments() =>
    openFiles(acceptedTypeGroups: [_types]);

Future<Uint8List> _read(XFile file) async {
  final bookmark = file is DropItem ? file.extraAppleBookmark : null;
  final scoped = bookmark != null &&
      bookmark.isNotEmpty &&
      Platform.isMacOS &&
      await DesktopDrop.instance
          .startAccessingSecurityScopedResource(bookmark: bookmark);
  try {
    return await file.readAsBytes();
  } finally {
    if (scoped) {
      await DesktopDrop.instance
          .stopAccessingSecurityScopedResource(bookmark: bookmark);
    }
  }
}

/// Embed original pixels on a proportional page with an A4-length long edge.
Future<Uint8List> imageToPdf(Uint8List bytes) async {
  final image = pw.MemoryImage(bytes);
  final width = image.width!;
  final height = image.height!;
  final scale = PdfPageFormat.a4.height / math.max(width, height);
  final pdf = pw.Document();
  pdf.addPage(pw.Page(
    pageFormat: PdfPageFormat(width * scale, height * scale),
    margin: pw.EdgeInsets.zero,
    build: (_) => pw.Image(image, fit: pw.BoxFit.contain),
  ));
  return pdf.save();
}

// Camera captures have display names only. Never turn a relative label or
// a network share into a file-manager action.
Uri? documentFolder(String path) {
  final file = File(path);
  if (!file.isAbsolute || path.startsWith('//') || path.startsWith(r'\\'))
    return null;
  final uri = file.parent.uri;
  return uri.scheme == 'file' && uri.host.isEmpty ? uri : null;
}

Future<List<DocumentPage>> readDocument(XFile file) async {
  final extension = file.name.split('.').last.toLowerCase();
  if (!_types.extensions!.contains(extension)) throw const FormatException();
  await pdfrxFlutterInitialize();
  final bytes = await _read(file);
  final source = await PdfDocument.openData(
    extension == 'pdf' ? bytes : await compute(imageToPdf, bytes),
  );
  try {
    if (source.isEncrypted ||
        source.pages.isEmpty ||
        source.permissions?.allowsDocumentAssembly == false) {
      throw const FormatException();
    }
    return List.generate(
        source.pages.length,
        (i) => DocumentPage(file.name, source, i,
            sourceFolder: documentFolder(file.path)));
  } catch (_) {
    await source.dispose();
    rethrow;
  }
}

Future<void> releaseDocuments(Iterable<DocumentPage> pages) async {
  final releasedPages = pages.toList();
  for (final page in releasedPages) {
    page.releaseThumbnail();
  }
  final sources = releasedPages.map((page) => page.source).toSet();
  await Future.wait(sources.map((source) => source.dispose()));
}

Future<Uint8List> assemblePdf(List<DocumentPage> pages) async {
  if (pages.isEmpty) throw StateError('Empty document');
  final output = await PdfDocument.createNew(
      sourceName: 'draft-${DateTime.now().microsecondsSinceEpoch}');
  try {
    output.pages = [for (final page in pages) page.output];
    final bytes = await output.encodePdf();
    if (bytes.isEmpty || output.pages.length != pages.length)
      throw const FormatException();
    return bytes;
  } finally {
    await output.dispose();
  }
}

Future<String?> saveDocument(List<DocumentPage> pages) async {
  final destination = await getSaveLocation(
    suggestedName: 'Hanasand.pdf',
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'PDF',
        extensions: ['pdf'],
        uniformTypeIdentifiers: ['com.adobe.pdf'],
      )
    ],
  );
  if (destination == null) return null;
  final bytes = await assemblePdf(pages);
  final file = File(destination.path);
  // Do not truncate an existing file before a replacement has been written.
  if (await file.exists()) {
    final folder = await file.parent.createTemp('.hanasand-');
    try {
      final temp = File('${folder.path}${Platform.pathSeparator}draft.pdf');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } finally {
      await folder.delete(recursive: true);
    }
  } else {
    await file.create(exclusive: true);
    await file.writeAsBytes(bytes, flush: true);
  }
  return file.path;
}
