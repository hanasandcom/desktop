import 'video_preview.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import '../desktop_icon.dart';
import '../desktop_theme.dart';
import '../desktop_style.dart';
import '../destinations.dart';
import '../session.dart';
import 'cdn_preview.dart';
import 'gallery_image.dart';

String parseLink(String input, {required bool album}) {
  final text = input.trim();
  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isNotEmpty ||
      uri.hasAuthority &&
          (!uri.isScheme('https') ||
              uri.host != 'cdn.hanasand.com' ||
              uri.port != 443) ||
      !uri.hasAuthority && uri.hasScheme ||
      text.contains('%') ||
      text.contains('..') ||
      text.contains('\\')) throw const FormatException();
  final path = uri.pathSegments;
  if (path.length == 1 && !uri.hasAuthority) {
    if (album) {
      PublicAlbum(text);
    } else {
      fileUri(text);
    }
    return text;
  }
  final prefix = path.take(path.length - 1).join('/');
  if (album) {
    if (!{'shared', 'shared/album', 'api/albums/public'}.contains(prefix))
      throw const FormatException();
    PublicAlbum(path.last);
  } else {
    if (!{'files', 'api/files', 'cdn/files'}.contains(prefix))
      throw const FormatException();
    fileUri(path.last);
  }
  return path.last;
}

// A pasted private link is consumed once and never used as a widget key or title.
class FileIntent {
  String? _value;
  final bool album;
  FileIntent._(this._value, this.album);
  static FileIntent? parse(String text) {
    if (!text.contains('/')) return null;
    for (final album in [true, false]) {
      try {
        return FileIntent._(parseLink(text, album: album), album);
      } catch (_) {}
    }
    return null;
  }

  String? take() {
    final value = _value;
    _value = null;
    return value;
  }
}

class LinkedFiles extends StatefulWidget {
  const LinkedFiles(
      {super.key,
      required this.album,
      this.session,
      this.intent,
      this.get = fetchCdn});
  final bool album;
  final FileIntent? intent;
  final DesktopSession? session;
  final PublicGet get;
  @override
  State<LinkedFiles> createState() => _LinkedFilesState();
}

class _LinkedFilesState extends State<LinkedFiles> {
  final input = TextEditingController(), search = TextEditingController();
  int epoch = 0, offset = 0;
  bool busy = false, failed = false, visible = false;
  PublicAlbum? client;
  AlbumPage? page;
  String applied = '', month = '';
  CdnPreview? file;
  PdfDocument? pdf;
  int number = 1;

  void release() {
    file = null;
    pdf?.dispose();
    pdf = null;
    number = 1;
  }

  void clear() {
    epoch++;
    release();
    client = null;
    page = null;
    offset = 0;
    month = applied = '';
    input.clear();
    search.clear();
    busy = failed = false;
  }

  @override
  void didUpdateWidget(LinkedFiles old) {
    super.didUpdateWidget(old);
    if (widget.session != old.session || widget.album != old.album) clear();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.valuesOf(context).enabled;
    if (!visible) {
      clear();
      return;
    }
    final intent = widget.intent;
    if (intent != null && intent.album == widget.album) {
      final value = intent.take();
      if (value != null) {
        final generation = epoch;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && visible && epoch == generation) {
            input.text = value;
            open();
          }
        });
      }
    }
  }

  @override
  void dispose() {
    epoch++;
    release();
    input.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function(bool Function()) operation) async {
    if (!visible) return;
    final generation = ++epoch;
    bool active() => mounted && epoch == generation && visible;
    setState(() {
      busy = true;
      failed = false;
      release();
    });
    try {
      await operation(active);
    } catch (_) {
      if (active()) failed = true;
    } finally {
      if (active()) setState(() => busy = false);
    }
  }

  void open() {
    final raw = input.text;
    clear();
    run((active) async {
      final id = parseLink(raw, album: widget.album);
      if (widget.album) {
        final api = PublicAlbum(id, get: widget.get);
        final result = await api.load();
        if (active()) {
          client = api;
          page = result;
        }
      } else {
        final session = widget.session;
        final result = session == null
            ? CdnPreview.decode(id, await widget.get(fileUri(id), fileLimit))
            : await session.previewFile(id);
        if (result.id != id) throw const FormatException();
        await display(result, active);
      }
    });
  }

  Future<void> display(CdnPreview result, bool Function() active) async {
    if (!active()) return;
    if (result.type == 'application/pdf') {
      await pdfrxFlutterInitialize();
      if (!active()) return;
      final doc = await PdfDocument.openData(result.bytes);
      if (!active() ||
          doc.isEncrypted ||
          doc.pages.isEmpty ||
          doc.pages.length > 1000) {
        await doc.dispose();
        throw const FormatException();
      }
      pdf = doc;
    }
    if (active()) file = result;
  }

  void loadPage(int next, String term, String filter) {
    final current = page!;
    final api = client!;
    run((active) async {
      final result = await api.load(offset: next, search: term, month: filter);
      if (result.id != current.id) throw const FormatException();
      if (active()) {
        page = result;
        offset = next;
        month = filter;
        applied = term;
        search.text = term;
      }
    });
  }

  Future<void> save(CdnPreview value) async {
    final generation = epoch;
    try {
      final location = await getSaveLocation(suggestedName: value.name);
      if (!mounted || epoch != generation || location == null || file != value)
        return;
      await XFile.fromData(value.bytes, name: value.name).saveTo(location.path);
    } catch (_) {
      if (mounted && epoch == generation) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final current = page, preview = file;
    final palette = DesktopTheme.of(context);
    final style = DesktopStyle(context);
    final title = widget.album
        ? tr('Shared album', 'Delt album', 'Álbum compartido')
        : tr('File preview', 'Filvisning', 'Vista de archivo');
    return ListView(padding: const EdgeInsets.all(14), children: [
      Row(children: [
        Expanded(
            child: Text(title,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: palette.text))),
        if (current != null || preview != null || busy)
          IconButton(
              onPressed: () => setState(clear),
              tooltip: tr('Close', 'Lukk', 'Cerrar'),
              icon: const DesktopIcon(Icons.close, size: 16))
      ]),
      const SizedBox(height: 12),
      if (current == null && preview == null && !busy)
        Row(children: [
          Expanded(
              child: TextField(
                  controller: input,
                  obscureText: widget.album,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                      labelText: widget.album
                          ? tr('Album link', 'Albumlenke', 'Enlace del álbum')
                          : tr('File link or ID', 'Fillenke eller ID',
                              'Enlace o ID de archivo')),
                  onSubmitted: (_) => open())),
          const SizedBox(width: 8),
          TextButton(onPressed: open, child: Text(tr('Open', 'Åpne', 'Abrir')))
        ]),
      if (failed)
        Text(
            tr(
                'Could not open or save this file or album.',
                'Kunne ikke åpne eller lagre filen eller albumet.',
                'No se pudo abrir o guardar el archivo o álbum.'),
            style: style.secondary),
      if (busy) const LinearProgressIndicator(),
      if (current != null) ...[
        Text(current.name, style: DesktopStyle.label),
        Row(children: [
          Expanded(
              child: TextField(
                  controller: search,
                  decoration: InputDecoration(
                      labelText:
                          tr('Search album', 'Søk i album', 'Buscar en álbum')),
                  onSubmitted: (v) => loadPage(0, v.trim(), month))),
          if (current.months.isNotEmpty)
            PopupMenuButton<String>(
                tooltip: tr('Month', 'Måned', 'Mes'),
                initialValue: month,
                icon:
                    const DesktopIcon(Icons.calendar_today_outlined, size: 16),
                onSelected: (v) => loadPage(0, search.text.trim(), v),
                itemBuilder: (_) => [
                      PopupMenuItem(
                          value: '',
                          child: Text(tr('All months', 'Alle måneder',
                              'Todos los meses'))),
                      for (final entry in current.months.entries)
                        PopupMenuItem(
                            value: entry.key,
                            child: Text('${entry.key} · ${entry.value}'))
                    ]),
          IconButton(
              tooltip: tr('Search', 'Søk', 'Buscar'),
              onPressed: () => loadPage(0, search.text.trim(), month),
              icon: const DesktopIcon(Icons.search, size: 16))
        ]),
        Row(children: [
          Expanded(
              child: Text(
                  [
                    if (month.isNotEmpty) month,
                    if (applied.isNotEmpty) applied,
                    '${current.total}'
                  ].join(' · '),
                  style: style.secondary,
                  overflow: TextOverflow.ellipsis)),
          if (offset > 0)
            IconButton(
                onPressed: () =>
                    loadPage((offset - 24).clamp(0, 1000000), applied, month),
                tooltip: tr('Previous', 'Forrige', 'Anterior'),
                icon: const DesktopIcon(Icons.chevron_left, size: 16)),
          if (current.items.isNotEmpty &&
              offset + current.items.length < current.total)
            IconButton(
                onPressed: () =>
                    loadPage(offset + current.items.length, applied, month),
                tooltip: tr('Next', 'Neste', 'Siguiente'),
                icon: const DesktopIcon(Icons.chevron_right, size: 16))
        ]),
      ],
      if (preview != null) ...[
        Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(preview.name, style: DesktopStyle.label),
              Text('${preview.type} · ${preview.bytes.length} bytes',
                  style: style.secondary),
              TextButton.icon(
                  onPressed: () => save(preview),
                  icon: const DesktopIcon(Icons.save_alt, size: 14),
                  label: Text(tr('Save copy', 'Lagre kopi', 'Guardar copia'))),
              if (current != null)
                IconButton(
                    onPressed: () => setState(release),
                    tooltip:
                        tr('Close preview', 'Lukk visning', 'Cerrar vista'),
                    icon: const DesktopIcon(Icons.close, size: 16))
            ]),
        if (pdf != null) ...[
          if (pdf!.pages.length > 1)
            Row(children: [
              IconButton(
                  onPressed: number > 1 ? () => setState(() => number--) : null,
                  tooltip:
                      tr('Previous page', 'Forrige side', 'Página anterior'),
                  icon: const DesktopIcon(Icons.chevron_left, size: 16)),
              Text('$number / ${pdf!.pages.length}'),
              IconButton(
                  onPressed: number < pdf!.pages.length
                      ? () => setState(() => number++)
                      : null,
                  tooltip: tr('Next page', 'Neste side', 'Página siguiente'),
                  icon: const DesktopIcon(Icons.chevron_right, size: 16))
            ]),
          SizedBox(
              height: 480,
              child: PdfPageView(
                  key: ObjectKey(pdf), document: pdf, pageNumber: number))
        ] else if (preview.type.startsWith('image/'))
          SizedBox(
              height: 380,
              child: InteractiveViewer(
                  maxScale: 6,
                  child: GalleryImage.fromBytes(
                      key: ObjectKey(preview),
                      original: true,
                      source: () async => preview.bytes)))
        else if (preview.type.startsWith('video/'))
          SizedBox(
              height: 380,
              child: VideoPreview(
                  key: ObjectKey(preview), file: preview, canSave: true))
        else if (preview.text case final String content)
          SelectableText(content,
              style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: palette.textSecondary))
        else
          Text(
              tr(
                  'Save a copy to open in another app.',
                  'Lagre en kopi for å åpne i en annen app.',
                  'Guarda una copia para abrirla en otra aplicación.'),
              style: style.secondary)
      ],
      if (current != null) ...[
        if (current.items.isEmpty)
          Text(tr('No matching media', 'Ingen treff', 'Sin resultados')),
        GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: current.items.length,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                mainAxisExtent: 148),
            itemBuilder: (_, i) {
              final item = current.items[i];
              final api = client!;
              return Material(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                      onTap: () => run((active) async =>
                          display(await api.media(item), active)),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                                child: item.type.startsWith('image/')
                                    ? GalleryImage.fromBytes(
                                        key: ValueKey((api, item.id)),
                                        source: () async => (await api
                                                .media(item, thumbnail: true))
                                            .bytes)
                                    : const Center(
                                        child: DesktopIcon(
                                            Icons.videocam_outlined,
                                            size: 22))),
                            Padding(
                                padding: const EdgeInsets.all(6),
                                child: Text(item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style.secondary))
                          ])));
            })
      ]
    ]);
  }
}
