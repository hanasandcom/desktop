import '../desktop_style.dart';
import '../desktop_icon.dart';
import '../desktop_theme.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import '../session.dart';
import 'notes_client.dart';

class NotesPane extends StatelessWidget {
  const NotesPane({super.key, required this.session});
  final DesktopSession session;
  @override
  Widget build(BuildContext context) => TickerMode.valuesOf(context).enabled
      ? _WorkspaceNotes(key: ObjectKey(session), session: session)
      : const SizedBox.shrink();
}

class _WorkspaceNotes extends StatefulWidget {
  const _WorkspaceNotes({super.key, required this.session});
  final DesktopSession session;
  @override
  State<_WorkspaceNotes> createState() => _NotesPaneState();
}

class _NotesPaneState extends State<_WorkspaceNotes> {
  late final client = NotesClient(
      widget.session, () => mounted && TickerMode.valuesOf(context).enabled);
  late final store =
      NoteDrafts(widget.session, memoryOnly: widget.session.isVisualReview);
  final title = TextEditingController(),
      body = TextEditingController(),
      query = TextEditingController();
  final titleFocus = FocusNode();
  static const blank = Note('', '', '', '');
  List<Note> remote = [];
  Map<String, Note> drafts = {};
  Note current = blank;
  NoteConflict? conflict;
  bool busy = true,
      failed = false,
      storageError = false,
      ready = false,
      browse = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (timer?.isActive == true) {
      timer!.cancel();
      _persist();
    }
    title.dispose();
    body.dispose();
    query.dispose();
    titleFocus.dispose();
    super.dispose();
  }

  Future<void> _persist() async {
    try {
      await store.write(drafts.values);
      if (mounted && storageError) setState(() => storageError = false);
    } catch (_) {
      if (mounted) setState(() => storageError = true);
    }
  }

  Future<void> _load() async {
    setState(() {
      busy = true;
      // Keep private content hidden until a retry succeeds.
    });
    try {
      final rows = await client.list();
      if (!mounted) return;
      if (!ready) drafts = await store.read();
      if (!mounted) return;
      failed = false;
      remote = rows;
      _select(
          ready
              ? drafts[current.id] ??
                  rows.where((n) => n.id == current.id).firstOrNull ??
                  blank
              : drafts.values.lastOrNull ?? rows.firstOrNull ?? blank,
          open: false);
      ready = true;
    } catch (_) {
      if (mounted) failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _select(Note n, {bool open = true}) {
    current = drafts[n.id] ?? n;
    final server = remote.where((v) => v.id == n.id).firstOrNull;
    conflict = current.id.isNotEmpty && current.updated != server?.updated
        ? NoteConflict(server)
        : null;
    title.text = current.title;
    body.text = current.content;
    if (open) browse = false;
    setState(() {});
  }

  void _edit(String _) {
    final n = Note(current.id, title.text, body.text, current.updated);
    final original = remote.where((r) => r.id == n.id).firstOrNull ?? blank;
    drafts.remove(n.id);
    if (conflict != null ||
        original.title != n.title ||
        original.content != n.content) drafts[n.id] = n;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 350), _persist);
    setState(() => current = n);
  }

  void _replace(String id, Note? next) {
    remote.removeWhere((n) => n.id == id);
    if (next != null) remote.insert(0, next);
  }

  void _discard() {
    drafts.remove(current.id);
    timer?.cancel();
    _persist();
  }

  Future<void> _write({bool remove = false, bool copy = false}) async {
    if (busy || !ready) return;
    if (!remove) setState(() => busy = true);
    try {
      final n = current;
      if (remove) {
        final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: Text(context.tr(
                        'Delete note?', 'Slette notat?', '¿Eliminar nota?')),
                    content: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(n.title,
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 8),
                          Text(context.tr(
                              'This permanently deletes the note and any local draft.',
                              'Notatet og eventuelle lokale utkast slettes permanent.',
                              'Se eliminarán permanentemente la nota y su borrador local.'))
                        ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(ctx.tr('Cancel', 'Avbryt', 'Cancelar'))),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(ctx.tr('Delete', 'Slett', 'Eliminar')))
                    ]));
        if (!mounted || ok != true) return;
        setState(() => busy = true);
        await client.delete(n);
        if (!mounted) return;
        _replace(n.id, null);
        _discard();
        _select(remote.firstOrNull ?? blank);
        browse = false;
      } else {
        final saved =
            await client.save(copy ? Note('', n.title, n.content, '') : n);
        if (!mounted) return;
        if (copy) _replace(n.id, conflict?.remote);
        _replace(saved.id, saved);
        _discard();
        _select(saved);
      }
    } on NoteConflict catch (e) {
      if (mounted) {
        conflict = e;
        _replace(current.id, e.remote);
        drafts[current.id] = current;
        _persist();
      }
    } catch (error) {
      if (mounted &&
          error is SessionFailure &&
          (error.status == 401 || error.status == 403)) {
        failed = true;
        return;
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(context.tr(
                'Change not confirmed. Refresh to check.',
                'Endringen er ubekreftet. Oppdater for å sjekke.',
                'Cambio sin confirmar. Actualiza para comprobarlo.'))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Note> _recent() {
    final rows = remote.where((n) => n.matches(query.text)).toList()
      ..sort((a, b) =>
          DateTime.parse(b.updated).compareTo(DateTime.parse(a.updated)));
    return rows.take(4).toList();
  }

  Widget _list({bool compact = false}) {
    final rows = {
      for (final n in drafts.values.toList().reversed) n.id: n,
      for (final n in remote) n.id: drafts[n.id] ?? n
    }.values.where((n) => n.matches(query.text)).toList();
    return Column(children: [
      Row(children: [
        Expanded(
            child: TextField(
                controller: query,
                onChanged: (_) => setState(() {}),
                style: DesktopStyle.label,
                decoration: DesktopStyle(context).search(context.tr(
                    'Search notes', 'Søk i notater', 'Buscar notas')))),
        if (_recent().isNotEmpty)
          PopupMenuButton<Note>(
              enabled: !busy,
              tooltip: context.tr(
                  'Recent notes', 'Nylige notater', 'Notas recientes'),
              icon: const DesktopIcon(Icons.history, size: 16),
              onSelected: (n) => _select(n),
              itemBuilder: (_) => [
                    PopupMenuItem<Note>(
                      enabled: false,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.tr('Note analytics', 'Notatanalyse',
                                'Análisis de notas')),
                            Text(
                                '${context.tr("Notes", "Notater", "Notas")} · ${remote.length}'),
                            Text(_wordCount()),
                            if (current.updated.isNotEmpty)
                              Text(
                                  '${context.tr("Updated", "Oppdatert", "Actualizado")} · ${MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(current.updated).toLocal())}'),
                          ]),
                    ),
                    const PopupMenuDivider(),
                    for (final n in _recent())
                      PopupMenuItem(
                          value: n,
                          child: Text(
                              n.title.trim().isEmpty
                                  ? context.tr(
                                      'Untitled', 'Uten tittel', 'Sin título')
                                  : n.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis))
                  ]),
        IconButton(
            tooltip: context.tr('Refresh', 'Oppdater', 'Actualizar'),
            onPressed: busy ? null : _load,
            icon: const DesktopIcon(Icons.refresh, size: 16)),
        if (!compact)
          IconButton(
              tooltip: context.tr('New note', 'Nytt notat', 'Nueva nota'),
              onPressed: busy
                  ? null
                  : () {
                      _select(blank);
                      titleFocus.requestFocus();
                    },
              icon: const DesktopIcon(Icons.edit_note, size: 16))
      ]),
      const Divider(height: 1),
      Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                      context.tr('No notes', 'Ingen notater', 'Sin notas')))
              : ListView.builder(
                  itemCount: rows.length,
                  padding: const EdgeInsets.all(6),
                  itemBuilder: (_, i) {
                    final n = rows[i];
                    final date = DateTime.tryParse(n.updated)?.toLocal();
                    // 151-NotesNativePanel.notesSidebar. Keep draft previews.
                    final palette = DesktopTheme.of(context);
                    return ListTile(
                        enabled: !busy,
                        dense: true,
                        minVerticalPadding: 8,
                        minTileHeight: 0,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                        selected: n.id == current.id,
                        selectedColor: palette.text,
                        selectedTileColor: palette.sidebarSelected,
                        onTap: () => _select(n),
                        title: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 3,
                            children: [
                              Text(
                                  n.title.trim().isEmpty
                                      ? context.tr('Untitled', 'Uten tittel',
                                          'Sin título')
                                      : n.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: palette.text,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700)),
                              Text(
                                  [
                                    if (drafts.containsKey(n.id))
                                      context.tr('Draft', 'Utkast', 'Borrador')
                                    else if (date != null)
                                      MaterialLocalizations.of(context)
                                          .formatShortDate(date),
                                    n.sidebarPreview
                                  ].join(' · '),
                                  style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w400,
                                      color: palette.textSecondary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis)
                            ]));
                  }))
    ]);
  }

  String _wordCount() {
    final count = RegExp(r'\S+').allMatches(body.text).length;
    return count == 1
        ? context.tr('1 word', '1 ord', '1 palabra')
        : context.tr('$count words', '$count ord', '$count palabras');
  }

  Widget _editor(bool narrow) {
    final dirty = drafts.containsKey(current.id);
    final words = _wordCount();
    final canSave = !busy &&
        dirty &&
        (title.text.trim().isNotEmpty || body.text.trim().isNotEmpty);
    return CallbackShortcuts(
        bindings: {
          for (final meta in [true, false])
            SingleActivator(LogicalKeyboardKey.keyS,
                meta: meta, control: !meta): () {
              if (canSave && conflict == null) _write();
            }
        },
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(children: [
              Row(children: [
                if (narrow)
                  IconButton(
                      tooltip: context.tr(
                          'Browse notes', 'Vis notater', 'Ver notas'),
                      onPressed: () => setState(() => browse = true),
                      icon: DesktopIcon(Icons.view_sidebar_outlined,
                          size: 13,
                          color: DesktopTheme.of(context).textSecondary)),
                if (narrow)
                  IconButton(
                      tooltip:
                          context.tr('New note', 'Nytt notat', 'Nueva nota'),
                      onPressed: busy
                          ? null
                          : () {
                              _select(blank);
                              titleFocus.requestFocus();
                            },
                      icon: const DesktopIcon(Icons.edit_note, size: 16)),
                Expanded(child: LayoutBuilder(builder: (_, box) {
                  final status = dirty
                      ? context.tr('Draft', 'Utkast', 'Borrador')
                      : current.id.isEmpty
                          ? context.tr('New note', 'Nytt notat', 'Nueva nota')
                          : MaterialLocalizations.of(context).formatMediumDate(
                              DateTime.parse(current.updated).toLocal());
                  final style = DesktopStyle(context).secondary;
                  final state = Text(status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style);
                  final countLabel = Text(words,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style);
                  if (box.maxWidth < 180)
                    return Tooltip(
                        message: '$status · $words',
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [state, countLabel]));
                  return Row(children: [
                    Expanded(child: state),
                    Flexible(
                        child: Align(
                            alignment: Alignment.centerRight,
                            child: countLabel))
                  ]);
                })),
                if (current.id.isNotEmpty && conflict == null)
                  IconButton(
                      tooltip: context.tr(
                          'Delete note', 'Slett notat', 'Eliminar nota'),
                      icon: const DesktopIcon(Icons.delete_outline, size: 16),
                      onPressed: busy ? null : () => _write(remove: true)),
                if (conflict == null)
                  TextButton.icon(
                      onPressed: canSave ? () => _write() : null,
                      icon: const DesktopIcon(Icons.check, size: 16),
                      label: Text(context.tr('Save', 'Lagre', 'Guardar')))
              ]),
              if (conflict != null) ...[
                Text(context.tr(
                    'This note changed elsewhere.',
                    'Notatet er endret et annet sted.',
                    'La nota cambió en otro dispositivo.')),
                Wrap(children: [
                  TextButton(
                      onPressed: busy
                          ? null
                          : () {
                              final next = conflict!.remote;
                              _discard();
                              _select(next ?? blank);
                            },
                      child: Text(conflict!.remote == null
                          ? context.tr('Discard draft', 'Forkast utkast',
                              'Descartar borrador')
                          : context.tr(
                              'Use server version',
                              'Bruk serverversjon',
                              'Usar versión del servidor'))),
                  TextButton(
                      onPressed: canSave ? () => _write(copy: true) : null,
                      child: Text(context.tr('Save as new note',
                          'Lagre som nytt notat', 'Guardar como nueva')))
                ])
              ],
              TextField(
                  controller: title,
                  focusNode: titleFocus,
                  readOnly: busy,
                  onChanged: _edit,
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                      hintText: context.tr('Title', 'Tittel', 'Título'),
                      border: InputBorder.none)),
              Expanded(
                  child: TextField(
                      controller: body,
                      readOnly: busy,
                      onChanged: _edit,
                      expands: true,
                      maxLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: InputDecoration(
                          hintText: context.tr('Write a note…',
                              'Skriv et notat…', 'Escribe una nota…'),
                          border: InputBorder.none)))
            ])));
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        if (busy) const LinearProgressIndicator(minHeight: 2),
        if (failed)
          TextButton.icon(
              icon: const DesktopIcon(Icons.refresh, size: 16),
              onPressed: busy ? null : _load,
              label: Text(context.tr(
                  'Could not load notes. Retry',
                  'Kunne ikke laste notater. Prøv igjen',
                  'Error al cargar. Reintentar'))),
        if (storageError)
          Text(context.tr('Local draft storage failed',
              'Lokal lagring mislyktes', 'Error al guardar el borrador local')),
        if (ready && !failed)
          Expanded(child: LayoutBuilder(builder: (_, box) {
            final compact = box.maxWidth < 720;
            if (!compact)
              return Row(children: [
                SizedBox(
                    width: (box.maxWidth * .32).clamp(200.0, 260.0),
                    child: _list()),
                const VerticalDivider(width: 1),
                Expanded(child: _editor(false))
              ]);
            final palette = DesktopTheme.of(context);
            return Stack(fit: StackFit.expand, children: [
              ExcludeFocus(excluding: browse, child: _editor(true)),
              if (browse) ...[
                ModalBarrier(
                    dismissible: true,
                    onDismiss: _closeBrowser,
                    semanticsLabel: MaterialLocalizations.of(context)
                        .modalBarrierDismissLabel),
                Positioned(
                    left: 12,
                    top: 42,
                    right: 12,
                    bottom: 8,
                    child: Align(
                        alignment: Alignment.topLeft,
                        child: CallbackShortcuts(
                            bindings: {
                              const SingleActivator(LogicalKeyboardKey.escape):
                                  _closeBrowser
                            },
                            child: Focus(
                                autofocus: true,
                                child: Material(
                                    color: palette.card,
                                    elevation: 6,
                                    clipBehavior: Clip.antiAlias,
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        side: BorderSide(
                                            color: palette.surfaceBorder)),
                                    child: SizedBox(
                                        width: 300,
                                        height: 380,
                                        child: Padding(
                                            padding: const EdgeInsets.all(8),
                                            child: _list(compact: true))))))))
              ]
            ]);
          }))
      ]);

  void _closeBrowser() => setState(() => browse = false);
}
