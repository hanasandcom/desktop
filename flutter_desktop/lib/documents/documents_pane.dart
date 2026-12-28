import '../desktop_icon.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:url_launcher/url_launcher.dart';
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter/services.dart';
import '../destinations.dart';
import '../desktop_style.dart';
import 'document_files.dart';
import 'scan_camera.dart';
part 'document_review.dart';

Future<bool> openDocumentFolder(Uri folder) async {
  if (folder.scheme != 'file' ||
      folder.host.isNotEmpty ||
      !await Directory.fromUri(folder).exists()) return false;
  return launchUrl(folder, mode: LaunchMode.externalApplication);
}

class DocumentsPane extends StatefulWidget {
  const DocumentsPane({
    super.key,
    this.pick = chooseDocuments,
    this.read = readDocument,
    this.save = saveDocument,
    this.openFolder = openDocumentFolder,
  });

  final Future<List<XFile>> Function() pick;
  final Future<List<DocumentPage>> Function(XFile file) read;
  final Future<String?> Function(List<DocumentPage> pages) save;
  final Future<bool> Function(Uri) openFolder;

  @override
  State<DocumentsPane> createState() => _DocumentsPaneState();
}

class _DocumentsPaneState extends State<DocumentsPane> {
  final _pages = <DocumentPage>[];
  bool _busy = false;
  bool _hover = false;

  String _text(String en, String nb, String es) =>
      switch (Localizations.localeOf(context).languageCode) {
        'nb' || 'no' => nb,
        'es' => es,
        _ => en,
      };

  @override
  void dispose() {
    unawaited(releaseDocuments(_pages));
    super.dispose();
  }

  Future<void> _open(Uri folder) async {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return;
    try {
      if (await widget.openFolder(folder)) return;
    } catch (_) {/* A moved folder or denied system access is recoverable. */}
    if (mounted)
      _notify(_text('Folder unavailable', 'Mappen er utilgjengelig',
          'Carpeta no disponible'));
  }

  void _notify(String text, {Uri? folder}) {
    if (!TickerMode.valuesOf(context).enabled) return;
    final palette = DesktopStyle(context).theme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          width: MediaQuery.sizeOf(context).width > 400 ? 360 : null,
          backgroundColor: palette.cardRaised,
          shape: RoundedRectangleBorder(
              borderRadius: DesktopStyle.radius,
              side: BorderSide(color: palette.surfaceBorder)),
          content: Text(text,
              style: DesktopStyle.label.copyWith(color: palette.textSecondary)),
          action: folder == null
              ? null
              : SnackBarAction(
                  textColor: palette.text,
                  label: _text('Open folder', 'Åpne mappe', 'Abrir carpeta'),
                  onPressed: () => _open(folder))));
  }

  Future<void> _scan() async {
    if (_busy) return;
    final camera = DesktopCamera();
    final bytes = await showDialog<Uint8List>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ScanDialog(camera: camera));
    if (!mounted || bytes == null || !TickerMode.valuesOf(context).enabled)
      return;
    final name =
        '${_text("Scan", "Skanning", "Escaneo")} ${_pages.length + 1}.jpg';
    await _import([
      XFile.fromData(bytes, path: name, name: name, mimeType: 'image/jpeg')
    ]);
  }

  Future<void> _import([List<XFile>? dropped]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _hover = false;
    });
    bool failed = false;
    try {
      final files = dropped ?? await widget.pick();
      for (final file in files) {
        if (!mounted) break;
        try {
          final incoming = await widget.read(file);
          if (!mounted) {
            await releaseDocuments(incoming);
            break;
          }
          setState(() => _pages.addAll(incoming));
        } catch (_) {
          failed = true;
        }
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (failed) {
          _notify(_text(
            'Some files could not be opened. Choose unprotected PDFs, PNGs or JPEGs.',
            'Noen filer kunne ikke åpnes. Velg ubeskyttede PDF-, PNG- eller JPEG-filer.',
            'No se pudieron abrir algunos archivos. Elige PDF sin protección, PNG o JPEG.',
          ));
        }
      }
    }
  }

  Future<void> _export() async {
    if (_busy || _pages.isEmpty) return;
    setState(() => _busy = true);
    try {
      final saved = await widget.save(List.unmodifiable(_pages));
      if (mounted && saved != null)
        _notify(_text('PDF saved', 'PDF lagret', 'PDF guardado'),
            folder: documentFolder(saved));
    } catch (_) {
      if (mounted) {
        _notify(_text('Could not save the PDF.', 'Kunne ikke lagre PDF-filen.',
            'No se pudo guardar el PDF.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear([DocumentPage? page]) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(page != null
            ? _text(
                'Remove page ${_pages.indexOf(page) + 1}?',
                'Fjern side ${_pages.indexOf(page) + 1}?',
                '¿Quitar página ${_pages.indexOf(page) + 1}?')
            : _text('Clear all pages?', 'Fjerne alle sidene?',
                '¿Quitar todas las páginas?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(page != null
                ? _text('Remove', 'Fjern', 'Quitar')
                : _text('Clear', 'Fjern', 'Quitar')),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    if (page != null) {
      if (_pages.contains(page)) _remove(page);
      return;
    }
    final old = List.of(_pages);
    setState(_pages.clear);
    await releaseDocuments(old);
  }

  void _remove(DocumentPage page) {
    setState(() => _pages.remove(page));
    page.releaseThumbnail();
    if (!_pages.any((other) => identical(other.source, page.source))) {
      unawaited(page.source.dispose());
    }
  }

  void _move(DocumentPage page, int delta) {
    final from = _pages.indexOf(page);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= _pages.length) return;
    setState(() => _pages.insert(to, _pages.removeAt(from)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final active = TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    return DropTarget(
      enable: active && !_busy,
      onDragEntered: (_) => setState(() => _hover = true),
      onDragExited: (_) => setState(() => _hover = false),
      onDragDone: (details) => _import(details.files),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: _hover ? Border.all(width: 2, color: colors.primary) : null,
        ),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(children: [
              IconButton(
                tooltip: _text(
                    'Import files', 'Importer filer', 'Importar archivos'),
                icon: const DesktopIcon(Icons.file_download_outlined, size: 16),
                onPressed: _busy ? null : () => _import(),
              ),
              IconButton(
                  tooltip: _text('Scan page', 'Skann side', 'Escanear página'),
                  icon: const DesktopIcon(Icons.document_scanner_outlined,
                      size: 16),
                  onPressed: _busy ? null : _scan),
              const Spacer(),
              if (_pages.isNotEmpty) ...[
                IconButton(
                  tooltip: _text('Clear pages', 'Fjern alle sider',
                      'Quitar todas las páginas'),
                  icon: const DesktopIcon(Icons.delete_outline, size: 16),
                  onPressed: _busy ? null : () => _clear(),
                ),
                IconButton(
                  tooltip: _text('Export PDF', 'Eksporter PDF', 'Exportar PDF'),
                  icon: const DesktopIcon(Icons.picture_as_pdf_outlined,
                      size: 16),
                  onPressed: _busy ? null : _export,
                ),
              ],
            ]),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
              child: _pages.isEmpty
                  ? Center(
                      child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _text(
                            'Drop PDF, JPEG or PNG files here',
                            'Slipp PDF-, JPEG- eller PNG-filer her',
                            'Suelta archivos PDF, JPEG o PNG aquí'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ))
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 306,
                        mainAxisExtent: 294,
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 12,
                      ),
                      itemCount: _pages.length,
                      findChildIndexCallback: (key) {
                        final index = _pages
                            .indexOf((key as ObjectKey).value as DocumentPage);
                        return index < 0 ? null : index;
                      },
                      itemBuilder: (_, i) => _tile(_pages[i], i),
                    )),
        ]),
      ),
    );
  }

  Widget _tile(DocumentPage page, int i) {
    final number = i + 1;
    final label = _text('Page $number', 'Side $number', 'Página $number');
    final many = _pages.length > 1;
    final uiStyle = DesktopStyle(context);
    return Column(key: ObjectKey(page), children: [
      Expanded(
          child: Tooltip(
              message: _text('Review page', 'Vis side', 'Ver página'),
              child: InkWell(
                  onTap: _busy
                      ? null
                      : () async {
                          await showDialog<void>(
                              context: context,
                              builder: (_) => _Review(pages: _pages, index: i));
                          if (mounted) setState(() {});
                        },
                  child: RotatedBox(
                    quarterTurns: page.turns,
                    child: _Thumbnail(
                        page: page,
                        unavailable: _text(
                          'Preview unavailable',
                          'Forhåndsvisning utilgjengelig',
                          'Vista previa no disponible',
                        )),
                  )))),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
            child: Tooltip(
                message: page.name,
                child: Text(many ? '$label · ${page.name}' : page.name,
                    style: DesktopStyle.label,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1))),
        PopupMenuButton<String>(
            position: PopupMenuPosition.under,
            color: uiStyle.theme.cardRaised,
            surfaceTintColor: Colors.transparent,
            elevation: 4,
            shape: RoundedRectangleBorder(
                borderRadius: DesktopStyle.radius,
                side: BorderSide(color: uiStyle.theme.surfaceBorder)),
            enabled: !_busy,
            tooltip: _text('Page actions', 'Sidevalg', 'Acciones de página'),
            icon: const DesktopIcon(Icons.more_horiz, size: 16),
            constraints: const BoxConstraints(minWidth: 140),
            onSelected: (choice) async {
              if (choice == 'folder' && page.sourceFolder != null)
                await _open(page.sourceFolder!);
              if (choice == 'copy')
                await Clipboard.setData(ClipboardData(text: page.name));
            },
            itemBuilder: (_) => [
                  PopupMenuItem(
                      value: 'copy',
                      height: 34,
                      child: Text(_text(
                          'Copy title', 'Kopier tittel', 'Copiar título'))),
                  if (page.sourceFolder != null)
                    PopupMenuItem(
                        value: 'folder',
                        height: 34,
                        child: Text(_text('Open source folder',
                            'Åpne kildemappe', 'Abrir carpeta de origen')))
                ])
      ]),
      Wrap(alignment: WrapAlignment.center, children: [
        if (many)
          _action(
              Icons.arrow_back,
              _text('Move earlier', 'Flytt frem', 'Mover antes'),
              i > 0 ? () => _move(page, -1) : null),
        _action(
            Icons.rotate_right,
            _text('Rotate right', 'Roter til høyre', 'Girar a la derecha'),
            () => setState(() => page.turns = (page.turns + 1) % 4)),
        if (many) ...[
          _action(
              Icons.arrow_forward,
              _text('Move later', 'Flytt bakover', 'Mover después'),
              i < _pages.length - 1 ? () => _move(page, 1) : null),
          _action(
              Icons.delete_outline,
              _text('Remove page', 'Fjern side', 'Quitar página'),
              () => _clear(page)),
        ],
      ]),
    ]);
  }

  Widget _action(IconData icon, String label, VoidCallback? callback) =>
      IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: label,
        iconSize: 18,
        icon: DesktopIcon(icon, size: 16),
        onPressed: _busy ? null : callback,
      );
}

class _Thumbnail extends StatefulWidget {
  const _Thumbnail(
      {super.key,
      required this.page,
      required this.unavailable,
      this.full = false});
  final bool full;
  final DocumentPage page;
  final String unavailable;

  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  ui.Image? _image;
  Uint8List? _bytes;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _render();
  }

  Future<void> _render() async {
    if (!widget.full) {
      Uint8List? bytes;
      try {
        bytes = await widget.page.thumbnailBytes();
      } catch (_) {
        // A page with an unavailable preview can still be exported.
      }
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _bytes = bytes;
      });
      return;
    }

    ui.Image? image;
    try {
      image = await widget.page.preview();
    } catch (_) {
      // A page with an unavailable preview can still be exported.
    }
    if (!mounted) {
      image?.dispose();
      return;
    }
    setState(() {
      _loaded = true;
      _image = image;
    });
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded)
      return const Center(child: CircularProgressIndicator.adaptive());
    if (_bytes != null) {
      return Image.memory(_bytes!, fit: BoxFit.contain, cacheWidth: 440);
    }
    if (_image == null) return Center(child: Text(widget.unavailable));
    return RawImage(image: _image, fit: BoxFit.contain);
  }
}
