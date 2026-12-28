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
      this.onBack,
      this.get = fetchCdn});
  final bool album;
  final FileIntent? intent;
  final VoidCallback? onBack;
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
  String applied = '', appliedMonth = '', month = '';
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
    month = appliedMonth = applied = '';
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
        appliedMonth = filter;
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

  Future<void> requestLink() async {
    input.clear();
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: Text(widget.album
                  ? context.tr('Open shared album', 'Åpne delt album',
                      'Abrir álbum compartido')
                  : context.tr('Open file', 'Åpne fil', 'Abrir archivo')),
              content: SizedBox(
                  width: 420,
                  child: TextField(
                      controller: input,
                      autofocus: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: InputDecoration(
                          hintText: widget.album
                              ? context.tr(
                                  'Paste album link',
                                  'Lim inn albumlenke',
                                  'Pegar enlace del álbum')
                              : context.tr(
                                  'Paste file link or ID',
                                  'Lim inn fillenke eller ID',
                                  'Pegar enlace o ID del archivo')),
                      onSubmitted: (_) => Navigator.pop(dialogContext, true))),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(context.tr('Cancel', 'Avbryt', 'Cancelar'))),
                FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(context.tr('Open', 'Åpne', 'Abrir')))
              ],
            ));
    if (accepted == true && mounted) open();
  }

  Widget _albumControls(
      BuildContext context, DesktopTheme palette, DesktopStyle style) {
    final tr = context.tr;
    final pending = search.text.trim() != applied || month != appliedMonth;
    final monthFilter = PopupMenuButton<String>(
        tooltip: tr('Month', 'Måned', 'Mes'),
        initialValue: month,
        enabled: !busy,
        child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
                color: palette.field,
                border: Border.all(color: palette.divider),
                borderRadius: BorderRadius.circular(8)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(
                  month.isEmpty
                      ? tr('All months', 'Alle måneder', 'Todos los meses')
                      : month,
                  style: style.secondary),
              const SizedBox(width: 4),
              const DesktopIcon(Icons.expand_more, size: 14)
            ])),
        onSelected: (value) => loadPage(0, search.text.trim(), value),
        itemBuilder: (_) => [
              PopupMenuItem(
                  value: '',
                  child: Text(
                      tr('All months', 'Alle måneder', 'Todos los meses'))),
              for (final entry in page!.months.entries)
                PopupMenuItem(
                    value: entry.key,
                    child: Text('${entry.key} · ${entry.value}'))
            ]);
    final searchButton = IconButton(
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.standard,
        style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: Size.zero),
        tooltip: tr(pending ? 'Search' : 'Refresh',
            pending ? 'Søk' : 'Oppdater', pending ? 'Buscar' : 'Actualizar'),
        onPressed: busy ? null : () => loadPage(0, search.text.trim(), month),
        icon: DesktopIcon(pending ? Icons.search : Icons.refresh, size: 16));
    final linkButton = IconButton(
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.standard,
        style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: Size.zero),
        tooltip: tr('Open shared album link', 'Åpne albumlenke',
            'Abrir enlace del álbum'),
        onPressed: busy ? null : requestLink,
        icon: const DesktopIcon(Icons.link, size: 16));
    final searchField = TextField(
        controller: search,
        style: DesktopStyle.label.copyWith(fontSize: 13),
        decoration:
            style.search(tr('Search photos', 'Søk i bilder', 'Buscar fotos')),
        onChanged: (_) => setState(() {}),
        onSubmitted: (value) => loadPage(0, value.trim(), month));
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 520) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              searchField,
              const SizedBox(height: 8),
              Row(children: [
                monthFilter,
                const Spacer(),
                searchButton,
                linkButton,
              ])
            ]);
      }
      return Row(children: [
        Expanded(child: searchField),
        const SizedBox(width: 8),
        monthFilter,
        searchButton,
        linkButton,
      ]);
    });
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
    return ListView(
        padding: const EdgeInsets.fromLTRB(28, 28, 28, 32),
        children: [
          Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1040),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                            alignment: Alignment.centerLeft,
                            child: IconButton(
                                tooltip: tr('Back', 'Tilbake', 'Atrás'),
                                onPressed: widget.onBack,
                                icon: const DesktopIcon(Icons.chevron_left,
                                    size: 18))),
                        const SizedBox(height: 12),
                        desktopGroup(
                            context,
                            title,
                            Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (!widget.album)
                                    Row(children: [
                                      Expanded(
                                          child: Text(title,
                                              style: TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w900,
                                                  color: palette.text))),
                                      if (current != null ||
                                          preview != null ||
                                          busy)
                                        IconButton(
                                            onPressed: () => setState(clear),
                                            tooltip:
                                                tr('Close', 'Lukk', 'Cerrar'),
                                            icon: const DesktopIcon(Icons.close,
                                                size: 16))
                                    ]),
                                  if (!widget.album) const SizedBox(height: 12),
                                  if (widget.album) ...[
                                    if (current != null)
                                      _albumControls(context, palette, style)
                                    else
                                      Align(
                                          alignment: Alignment.centerRight,
                                          child: IconButton(
                                              tooltip: tr(
                                                  'Open shared album link',
                                                  'Åpne albumlenke',
                                                  'Abrir enlace del álbum'),
                                              onPressed:
                                                  busy ? null : requestLink,
                                              icon: const DesktopIcon(
                                                  Icons.link,
                                                  size: 16))),
                                    const SizedBox(height: 8),
                                    if (current == null && !busy && !failed)
                                      Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                              color: palette.cardRaised,
                                              borderRadius:
                                                  BorderRadius.circular(10)),
                                          child: Row(children: [
                                            DesktopIcon(Icons.inbox_outlined,
                                                size: 20, color: style.muted),
                                            const SizedBox(width: 10),
                                            Expanded(
                                                child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                  Text(
                                                      tr(
                                                          'No album selected',
                                                          'Ingen album valgt',
                                                          'Ningún álbum seleccionado'),
                                                      style: DesktopStyle.label
                                                          .copyWith(
                                                              color:
                                                                  palette.text,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600)),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                      tr(
                                                          'Open a shared album link to view photos.',
                                                          'Åpne en delt albumlenke for å se bilder.',
                                                          'Abre un enlace de álbum compartido para ver fotos.'),
                                                      style: style.secondary)
                                                ]))
                                          ])),
                                  ],
                                  if (!widget.album &&
                                      current == null &&
                                      preview == null &&
                                      !busy)
                                    Row(children: [
                                      Expanded(
                                          child: TextField(
                                              controller: input,
                                              obscureText: widget.album,
                                              enableSuggestions: false,
                                              autocorrect: false,
                                              decoration: InputDecoration(
                                                  labelText: widget.album
                                                      ? tr(
                                                          'Album link',
                                                          'Albumlenke',
                                                          'Enlace del álbum')
                                                      : tr(
                                                          'File link or ID',
                                                          'Fillenke eller ID',
                                                          'Enlace o ID de archivo')),
                                              onSubmitted: (_) => open())),
                                      const SizedBox(width: 8),
                                      TextButton(
                                          onPressed: open,
                                          child:
                                              Text(tr('Open', 'Åpne', 'Abrir')))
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
                                    Text(current.name,
                                        style: DesktopStyle.label),
                                    if (!widget.album)
                                      Row(children: [
                                        Expanded(
                                            child: TextField(
                                                controller: search,
                                                decoration: InputDecoration(
                                                    labelText: tr(
                                                        'Search album',
                                                        'Søk i album',
                                                        'Buscar en álbum')),
                                                onSubmitted: (v) => loadPage(
                                                    0, v.trim(), month))),
                                        if (current.months.isNotEmpty)
                                          PopupMenuButton<String>(
                                              tooltip:
                                                  tr('Month', 'Måned', 'Mes'),
                                              initialValue: month,
                                              icon: const DesktopIcon(
                                                  Icons.calendar_today_outlined,
                                                  size: 16),
                                              onSelected: (v) => loadPage(
                                                  0, search.text.trim(), v),
                                              itemBuilder: (_) => [
                                                    PopupMenuItem(
                                                        value: '',
                                                        child: Text(tr(
                                                            'All months',
                                                            'Alle måneder',
                                                            'Todos los meses'))),
                                                    for (final entry in current
                                                        .months.entries)
                                                      PopupMenuItem(
                                                          value: entry.key,
                                                          child: Text(
                                                              '${entry.key} · ${entry.value}'))
                                                  ]),
                                        IconButton(
                                            tooltip:
                                                tr('Search', 'Søk', 'Buscar'),
                                            onPressed: () => loadPage(
                                                0, search.text.trim(), month),
                                            icon: const DesktopIcon(
                                                Icons.search,
                                                size: 16))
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
                                            onPressed: () => loadPage(
                                                (offset - 24).clamp(0, 1000000),
                                                applied,
                                                month),
                                            tooltip: tr('Previous', 'Forrige',
                                                'Anterior'),
                                            icon: const DesktopIcon(
                                                Icons.chevron_left,
                                                size: 16)),
                                      if (current.items.isNotEmpty &&
                                          offset + current.items.length <
                                              current.total)
                                        IconButton(
                                            onPressed: () => loadPage(
                                                offset + current.items.length,
                                                applied,
                                                month),
                                            tooltip: tr(
                                                'Next', 'Neste', 'Siguiente'),
                                            icon: const DesktopIcon(
                                                Icons.chevron_right,
                                                size: 16))
                                    ]),
                                  ],
                                  if (preview != null) ...[
                                    Wrap(
                                        spacing: 10,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(preview.name,
                                              style: DesktopStyle.label),
                                          Text(
                                              '${preview.type} · ${preview.bytes.length} bytes',
                                              style: style.secondary),
                                          TextButton.icon(
                                              onPressed: () => save(preview),
                                              icon: const DesktopIcon(
                                                  Icons.save_alt,
                                                  size: 14),
                                              label: Text(tr(
                                                  'Save copy',
                                                  'Lagre kopi',
                                                  'Guardar copia'))),
                                          if (current != null)
                                            IconButton(
                                                onPressed: () =>
                                                    setState(release),
                                                tooltip: tr(
                                                    'Close preview',
                                                    'Lukk visning',
                                                    'Cerrar vista'),
                                                icon: const DesktopIcon(
                                                    Icons.close,
                                                    size: 16))
                                        ]),
                                    if (pdf != null) ...[
                                      if (pdf!.pages.length > 1)
                                        Row(children: [
                                          IconButton(
                                              onPressed: number > 1
                                                  ? () =>
                                                      setState(() => number--)
                                                  : null,
                                              tooltip: tr(
                                                  'Previous page',
                                                  'Forrige side',
                                                  'Página anterior'),
                                              icon: const DesktopIcon(
                                                  Icons.chevron_left,
                                                  size: 16)),
                                          Text(
                                              '$number / ${pdf!.pages.length}'),
                                          IconButton(
                                              onPressed: number <
                                                      pdf!.pages.length
                                                  ? () =>
                                                      setState(() => number++)
                                                  : null,
                                              tooltip: tr(
                                                  'Next page',
                                                  'Neste side',
                                                  'Página siguiente'),
                                              icon: const DesktopIcon(
                                                  Icons.chevron_right,
                                                  size: 16))
                                        ]),
                                      SizedBox(
                                          height: 480,
                                          child: PdfPageView(
                                              key: ObjectKey(pdf),
                                              document: pdf,
                                              pageNumber: number))
                                    ] else if (preview.type
                                        .startsWith('image/'))
                                      SizedBox(
                                          height: 380,
                                          child: InteractiveViewer(
                                              maxScale: 6,
                                              child: GalleryImage.fromBytes(
                                                  key: ObjectKey(preview),
                                                  original: true,
                                                  source: () async =>
                                                      preview.bytes)))
                                    else if (preview.type.startsWith('video/'))
                                      SizedBox(
                                          height: 380,
                                          child: VideoPreview(
                                              key: ObjectKey(preview),
                                              file: preview,
                                              canSave: true))
                                    else if (preview.text
                                        case final String content)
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
                                      Text(
                                          tr(
                                              applied.isEmpty && month.isEmpty
                                                  ? 'No shared photos'
                                                  : 'No media matches these filters.',
                                              applied.isEmpty && month.isEmpty
                                                  ? 'Ingen delte bilder'
                                                  : 'Ingen medier samsvarer med filtrene.',
                                              applied.isEmpty && month.isEmpty
                                                  ? 'Sin fotos compartidas'
                                                  : 'Ningún medio coincide con estos filtros.'),
                                          style: style.secondary),
                                    GridView.builder(
                                        shrinkWrap: true,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        itemCount: current.items.length,
                                        gridDelegate:
                                            const SliverGridDelegateWithMaxCrossAxisExtent(
                                                maxCrossAxisExtent: 180,
                                                mainAxisSpacing: 10,
                                                crossAxisSpacing: 10,
                                                mainAxisExtent: 148),
                                        itemBuilder: (_, i) {
                                          final item = current.items[i];
                                          final api = client!;
                                          return Material(
                                              color: palette.card,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              clipBehavior: Clip.antiAlias,
                                              child: InkWell(
                                                  onTap: () => run(
                                                      (active) async => display(
                                                          await api.media(item),
                                                          active)),
                                                  child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .stretch,
                                                      children: [
                                                        Expanded(
                                                            child: item.type
                                                                    .startsWith(
                                                                        'image/')
                                                                ? GalleryImage.fromBytes(
                                                                    key:
                                                                        ValueKey((
                                                                      api,
                                                                      item.id
                                                                    )),
                                                                    source: () async =>
                                                                        (await api.media(item, thumbnail: true))
                                                                            .bytes)
                                                                : const Center(
                                                                    child: DesktopIcon(
                                                                        Icons.videocam_outlined,
                                                                        size: 22))),
                                                        Padding(
                                                            padding:
                                                                const EdgeInsets
                                                                    .all(6),
                                                            child: Text(
                                                                item.name,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style: style
                                                                    .secondary))
                                                      ])));
                                        })
                                  ]
                                ]))
                      ])))
        ]);
  }
}
