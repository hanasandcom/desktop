import 'workspace_tasks.dart';
import 'editor_tabs.dart';
import '../desktop_style.dart';
import '../desktop_theme.dart';
import '../desktop_icon.dart';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'project_files.dart';
import 'project_tab.dart';
import 'editor_actions.dart';
import 'project_search.dart';
import 'project_terminal.dart';
import 'disk_review.dart';

String? _relativePath(String? path, String root) {
  final prefix = root.endsWith(Platform.pathSeparator)
      ? root
      : '$root${Platform.pathSeparator}';
  return path != null && path.startsWith(prefix)
      ? path.substring(prefix.length)
      : null;
}

class ProjectsPane extends StatefulWidget {
  const ProjectsPane(
      {super.key, this.pickFolder, this.pickFile, this.pickTarget});
  final Future<String?> Function()? pickFolder, pickFile;
  final Future<String?> Function(String name)? pickTarget;
  @override
  State<ProjectsPane> createState() => _ProjectsPaneState();
}

class _ProjectsPaneState extends State<ProjectsPane> {
  final tabs = <ProjectTab>[];
  ProjectTab? current;
  String? root;
  ProjectIndex? index;
  final search = TextEditingController(),
      find = TextEditingController(),
      replacement = TextEditingController();
  final focus = FocusNode();
  bool showFiles = true, searching = false, busy = false;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  void message(String text) {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    for (final t in tabs) {
      t.dispose();
    }
    search.dispose();
    find.dispose();
    replacement.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> guard(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
    } on FileChanged {
      if (mounted)
        message(tr(
            'File changed or already exists. Save a copy under a new name.',
            'Filen er endret eller finnes allerede. Lagre en kopi med nytt navn.',
            'El archivo cambió o ya existe. Guarda una copia con otro nombre.'));
    } on FormatException {
      if (mounted)
        message(tr(
            'Choose UTF-8 text up to 2 MB.',
            'Velg UTF-8-tekst på opptil 2 MB.',
            'Elige texto UTF-8 de hasta 2 MB.'));
    } catch (_) {
      if (mounted)
        message(tr(
            'File operation failed. Check permissions and disk space.',
            'Sjekk tilgang og diskplass.',
            'Comprueba los permisos y el espacio en disco.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> folder({bool refresh = false}) => guard(() async {
        final path = refresh
            ? root
            : await (widget.pickFolder?.call() ?? getDirectoryPath());
        if (path == null || !mounted) return;
        final resolved = await Directory(path).resolveSymbolicLinks();
        final files = await ProjectIndex.scan(resolved);
        if (!mounted) return;
        index = files;
        root = resolved;
        showFiles = true;
        search.clear();
      });

  void select(ProjectTab t) {
    setState(() {
      current = t;
      searching = false;
    });
    focus.requestFocus();
  }

  void add(ProjectFile file) {
    final tab = ProjectTab(file);
    tabs.add(tab);
    select(tab);
  }

  Future<void> open([String? relative]) => guard(() async {
        final path = relative == null
            ? (widget.pickFile != null
                ? await widget.pickFile!()
                : (await openFile())?.path)
            : '${root!}${Platform.pathSeparator}$relative';
        if (path == null || !mounted) return;
        final file =
            await ProjectFile.read(path, root: relative == null ? null : root);
        if (!mounted) return;
        final existing =
            tabs.where((t) => t.file.path == file.path).firstOrNull;
        if (existing != null) {
          select(existing);
        } else {
          add(file);
        }
      });

  Future<void> projectSearch() async {
    if (busy || index == null) return;
    final base = root!;
    final hit = await showDialog<ProjectHit>(
        context: context,
        builder: (_) => ProjectSearch(root: base, index: index!, buffers: {
              for (final tab in tabs)
                if (tab.file.path != null) tab.file.path!: tab.editor.text
            }));
    if (!mounted || root != base || hit == null) return;
    final path = Directory(base)
        .uri
        .resolveUri(Uri(pathSegments: hit.path.split(Platform.pathSeparator)))
        .toFilePath();
    final tab = tabs.where((t) => t.file.path == path).firstOrNull;
    if (tab == null) {
      await open(hit.path);
    } else {
      select(tab);
    }
    if (!mounted || current?.file.path != path) return;
    final editor = current!.editor;
    if (hit.offset > editor.text.length ||
        !editor.text.startsWith(hit.match, hit.offset)) {
      message(tr(
          'Match changed. Search again.',
          'Treffet er endret. Søk igjen.',
          'El resultado cambió. Busca de nuevo.'));
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          current?.editor != editor ||
          !editor.text.startsWith(hit.match, hit.offset)) return;
      focus.requestFocus();
      editor.selection = TextSelection(
          baseOffset: hit.offset, extentOffset: hit.offset + hit.match.length);
    });
  }

  Future<void> compare(ProjectTab tab) => guard(() async {
        final path = tab.file.path!;
        final disk = await ProjectFile.read(path);
        if (!mounted || disk.path != path) return;
        List<Change>? rows;
        try {
          rows = compareLines(disk.text, tab.editor.text);
        } on FormatException {
          rows = null;
        }
        final reload = await showDialog<bool>(
            context: context,
            builder: (_) => DiskReview(
                name: disk.name,
                changes: rows,
                external: disk.original != tab.file.original ||
                    disk.bom != tab.file.bom));
        if (!mounted || reload != true) return;
        if (tab.dirty) {
          final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                      title: Text(tr('Discard changes?', 'Forkaste endringer?',
                          '¿Descartar cambios?')),
                      content: Text(disk.name),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(MaterialLocalizations.of(ctx)
                                .cancelButtonLabel)),
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(tr('Discard', 'Forkast', 'Descartar')))
                      ]));
          if (ok != true || !mounted) return;
        }
        final latest = await ProjectFile.read(path);
        if (!mounted) return;
        if (latest.path != path ||
            latest.original != disk.original ||
            latest.bom != disk.bom) throw const FileChanged();
        tab.file = latest;
        tab.editor.value = TextEditingValue(
            text: latest.text,
            selection: const TextSelection.collapsed(offset: 0));
      });

  Future<void> save({bool copy = false}) => guard(() async {
        final tab = current;
        if (tab == null) return;
        var path = tab.file.path;
        if (path == null || copy) {
          path = widget.pickTarget != null
              ? await widget.pickTarget!(tab.file.name)
              : (await getSaveLocation(suggestedName: tab.file.name))?.path;
          if (path == null || !mounted) return;
          if (copy && path == tab.file.path) throw const FileChanged();
        }
        final result = await tab.file.save(tab.editor.text, path);
        if (!mounted) return;
        if (copy) {
          add(result);
        } else {
          tab.file = result;
        }
        message(tr('Saved ${result.name}', 'Lagret ${result.name}',
            'Se guardó ${result.name}'));
      });

  Future<void> close(ProjectTab t) async {
    if (t.dirty) {
      final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(tr('Discard changes?', 'Forkaste endringer?',
                      '¿Descartar cambios?')),
                  content: Text(t.file.name),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(tr('Cancel', 'Avbryt', 'Cancelar'))),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(tr('Discard', 'Forkast', 'Descartar')))
                  ]));
      if (!mounted || ok != true) return;
    }
    setState(() {
      tabs.remove(t);
      if (current == t) {
        current = tabs.lastOrNull;
        searching = false;
      }
    });
    t.dispose();
  }

  Widget button(IconData icon, String label, VoidCallback? f) => IconButton(
      tooltip: label,
      icon: DesktopIcon(icon, size: 16),
      onPressed: busy ? null : f);
  Widget files() {
    final filtered = index!.paths
        .where((p) => p.toLowerCase().contains(search.text.toLowerCase()))
        .toList();
    return Column(children: [
      Row(children: [
        const SizedBox(width: 12),
        Expanded(
            child: Tooltip(
                message: root!,
                child: Text(root!.split(Platform.pathSeparator).last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)))),
        button(
            Icons.search,
            tr('Find in project', 'Søk i prosjektet', 'Buscar en el proyecto'),
            projectSearch),
        button(Icons.refresh, tr('Refresh', 'Oppdater', 'Actualizar'),
            () => folder(refresh: true))
      ]),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              style: DesktopStyle.label,
              decoration: DesktopStyle(context).search(
                  tr('Filter files', 'Filtrer filer', 'Filtrar archivos')))),
      if (index!.limited)
        Text(tr('Partial list', 'Delvis liste', 'Lista parcial')),
      const SizedBox(height: 8),
      Expanded(
          child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (_, i) {
                final path = filtered[i],
                    name = path.split(Platform.pathSeparator).last;
                final parent = path.substring(0, path.length - name.length);
                return Tooltip(
                    message: path,
                    child: ListTile(
                        dense: true,
                        enabled: !busy,
                        selected: current?.file.path ==
                            '$root${Platform.pathSeparator}$path',
                        selectedColor: Theme.of(context).colorScheme.onSurface,
                        selectedTileColor:
                            DesktopTheme.of(context).sidebarSelected,
                        title: Text(name,
                            overflow: TextOverflow.ellipsis, maxLines: 1),
                        subtitle: parent.isEmpty
                            ? null
                            : Text(parent,
                                overflow: TextOverflow.ellipsis, maxLines: 1),
                        onTap: () => open(path)));
              }))
    ]);
  }

  Widget tabBar() => EditorTabs(
      tabs: [...tabs.where((t) => t.pinned), ...tabs.where((t) => !t.pinned)],
      active: current,
      select: select,
      close: close,
      pin: (t) => setState(() => t.pinned = !t.pinned),
      busy: busy);

  void nextMatch() {
    if (!current!.find(find.text)) {
      message(tr('No match', 'Ingen treff', 'Sin resultados'));
      return;
    }
    focus.requestFocus();
  }

  Widget findBar() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        Expanded(
            child: TextField(
                autofocus: true,
                controller: find,
                decoration: InputDecoration(
                    hintText: tr('Find', 'Finn', 'Buscar'), isDense: true),
                onSubmitted: (_) => nextMatch())),
        button(Icons.arrow_downward,
            tr('Next match', 'Neste treff', 'Siguiente'), nextMatch),
        Expanded(
            child: TextField(
                controller: replacement,
                decoration: InputDecoration(
                    hintText: tr('Replace', 'Erstatt', 'Reemplazar'),
                    isDense: true))),
        button(Icons.find_replace,
            tr('Replace all', 'Erstatt alle', 'Reemplazar todo'), () {
          try {
            final n = current!.replace(find.text, replacement.text);
            message(tr('$n replacements', '$n erstatninger', '$n reemplazos'));
          } on FormatException {
            message(tr('Result too large', 'For stort resultat',
                'Resultado demasiado grande'));
          }
        }),
        button(Icons.close, tr('Close search', 'Lukk søk', 'Cerrar búsqueda'),
            () => setState(() => searching = false))
      ]));
  Widget editor(ProjectTab t) => Column(children: [
        tabBar(),
        if (searching) findBar(),
        Expanded(
            child: Scrollbar(
                controller: t.scroll,
                child: TextField(
                    key: ObjectKey(t),
                    focusNode: focus,
                    controller: t.editor,
                    scrollController: t.scroll,
                    expands: true,
                    maxLines: null,
                    readOnly: busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    smartDashesType: SmartDashesType.disabled,
                    smartQuotesType: SmartQuotesType.disabled,
                    textAlignVertical: TextAlignVertical.top,
                    style: TextStyle(
                        fontFamily: Platform.isWindows
                            ? 'Consolas'
                            : Platform.isMacOS
                                ? 'Menlo'
                                : 'monospace',
                        height: 1.55,
                        fontSize: 14),
                    decoration: const InputDecoration(
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.all(16))))),
        const Divider(height: 1),
        ValueListenableBuilder(
            valueListenable: t.editor,
            builder: (_, value, child) {
              final cursor =
                  value.selection.extentOffset.clamp(0, value.text.length);
              final before = value.text.substring(0, cursor);
              final path = t.file.path ?? t.file.name;
              final shown = root == null
                  ? path
                  : _relativePath(path, root!) ?? t.file.name;
              final line = '\n'.allMatches(before).length + 1,
                  col = cursor - before.lastIndexOf('\n');
              return Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(children: [
                    Expanded(
                        child: Tooltip(
                            message: path,
                            child: Text(shown,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall))),
                    Text('  $line:$col  ·  UTF-8',
                        style: Theme.of(context).textTheme.bodySmall)
                  ]));
            })
      ]);

  String get _diagnosticsLabel =>
      tr('Diagnostics', 'Diagnostikk', 'Diagnósticos');
  String get _outlineLabel =>
      tr('File outline', 'Filoversikt', 'Esquema del archivo');
  String get _snippetLabel =>
      tr('Insert snippet', 'Sett inn kodebit', 'Insertar fragmento');

  Future<void> _chooseAction(ProjectTab tab,
      {bool snippets = false, bool diagnostics = false}) async {
    if (busy || current != tab || !TickerMode.valuesOf(context).enabled) return;
    final source = tab.editor.text;
    final entries = diagnostics
        ? fileDiagnostics(tab.file.name, source, tr)
        : snippets
            ? fileSnippets(tab.file.name)
            : fileOutline(source);
    if (diagnostics && entries.isEmpty) {
      message(tr('No diagnostics.', 'Ingen merknader.', 'Sin diagnósticos.'));
      return;
    }
    final choice = await showDialog<EditorAction>(
        context: context,
        builder: (_) => EditorActions(
            title: diagnostics
                ? _diagnosticsLabel
                : snippets
                    ? _snippetLabel
                    : _outlineLabel,
            entries: entries));
    if (!mounted ||
        choice == null ||
        current != tab ||
        busy ||
        !TickerMode.valuesOf(context).enabled ||
        tab.editor.text != source) return;
    _applyChoice(tab, choice);
  }

  void _applyChoice(ProjectTab tab, EditorAction choice) {
    final source = tab.editor.text;
    final snippet = choice.snippet;
    final separator = source.isEmpty || source.endsWith('\n') ? '' : '\n';
    final next = snippet == null ? source : '$source$separator$snippet';
    if (next.length > ProjectFile.limit) {
      message(tr(
          'File too large', 'Filen er for stor', 'Archivo demasiado grande'));
      return;
    }
    focus.requestFocus();
    tab.editor.value = TextEditingValue(
        text: next,
        selection:
            TextSelection.collapsed(offset: choice.offset ?? next.length));
    setState(() {});
  }

  void _editorAction(ProjectTab t, String key) {
    if (busy || current != t) return;
    switch (key) {
      case 'palette':
        _palette();
        break;
      case 'diagnostics':
        _chooseAction(t, diagnostics: true);
        break;
      case 'outline':
        _chooseAction(t);
        break;
      case 'snippet':
        _chooseAction(t, snippets: true);
        break;
      case 'review':
        compare(t);
        break;
      case 'copy':
        save(copy: true);
        break;
      case 'pin':
        setState(() => t.pinned = !t.pinned);
        break;
      case 'json':
        try {
          t.formatJson();
        } catch (_) {
          message(tr('Cannot format JSON', 'Kan ikke formatere JSON',
              'No se puede formatear JSON'));
        }
    }
  }

  String? get _selectedPath {
    final tab = current;
    return tab == null || tab.dirty || root == null
        ? null
        : _relativePath(tab.file.path, root!);
  }

  void _terminal([String? prefill]) {
    if (root == null || index == null || busy) return;
    showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ProjectTerminal(
            root: root!,
            paths: index!.paths,
            selected: _selectedPath,
            prefill: prefill));
  }

  String get _paletteTitle =>
      tr('Command palette', 'Kommandopalett', 'Paleta de comandos');

  Future<void> _palette() async {
    if (busy || !TickerMode.valuesOf(context).enabled) return;
    final tab = current;
    final base = root;
    final source = tab?.editor.text;
    final actions = <String, VoidCallback>{
      if (tab != null) ...{
        tr('Save', 'Lagre', 'Guardar'): () => save(),
        _outlineLabel: () => _editorAction(tab, 'outline'),
        _diagnosticsLabel: () => _editorAction(tab, 'diagnostics'),
        tr('Format JSON', 'Formater JSON', 'Formatear JSON'): () =>
            _editorAction(tab, 'json'),
        if (tab.file.path != null)
          tr('Compare with disk', 'Sammenlign med disk', 'Comparar con disco'):
              () => compare(tab),
      },
      tr('New scratch', 'Nytt utkast', 'Nuevo borrador'): () =>
          add(ProjectFile(null, '', false, false)),
      tr('Open file', 'Åpne fil', 'Abrir archivo'): () => open(),
      tr('Open folder', 'Åpne mappe', 'Abrir carpeta'): () => folder(),
      if (index != null) ...{
        tr('Refresh project', 'Oppdater prosjekt', 'Actualizar proyecto'): () =>
            folder(refresh: true),
        tr('Find in project', 'Søk i prosjektet', 'Buscar en el proyecto'):
            projectSearch,
        tr('Local terminal', 'Lokal terminal', 'Terminal local'): () =>
            _terminal(),
        for (final task in [
          ...currentFileTasks(index!.paths, _selectedPath,
              windows: Platform.isWindows),
          ...workspaceTasks(index!.paths)
        ])
          task: () => _terminal(task),
      },
      if (tab != null)
        for (final snippet in fileSnippets(tab.file.name))
          '${tr("Insert", "Sett inn", "Insertar")} ${snippet.title}': () =>
              _applyChoice(tab, snippet),
    };
    final choice = await showDialog<EditorAction>(
        context: context,
        builder: (_) => EditorActions(title: _paletteTitle, entries: [
              for (final title in actions.keys)
                (title: title, line: null, offset: null, snippet: null)
            ]));
    if (!mounted ||
        choice == null ||
        busy ||
        root != base ||
        current != tab ||
        !TickerMode.valuesOf(context).enabled ||
        tab?.editor.text != source) return;
    actions[choice.title]?.call();
  }

  Widget tools(bool narrow) {
    final t = current;
    return Row(children: [
      if (index != null && (!narrow || t != null))
        IconButton(
            tooltip: tr('Toggle files', 'Vis filer', 'Alternar archivos'),
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.standard,
            icon: DesktopIcon(Icons.view_sidebar_outlined,
                size: 13, color: DesktopTheme.of(context).textMuted),
            onPressed: busy
                ? null
                : () {
                    if (narrow) {
                      setState(() => current = null);
                    } else {
                      setState(() => showFiles = !showFiles);
                    }
                  }),
      button(Icons.folder_open,
          tr('Open folder', 'Åpne mappe', 'Abrir carpeta'), () => folder()),
      button(Icons.file_open_outlined,
          tr('Open file', 'Åpne fil', 'Abrir archivo'), () => open()),
      button(Icons.add, tr('New file', 'Ny fil', 'Nuevo archivo'),
          () => add(ProjectFile(null, '', false, false))),
      if (index != null)
        button(
            Icons.terminal,
            tr('Local terminal', 'Lokal terminal', 'Terminal local'),
            () => _terminal()),
      const Spacer(),
      if (t != null) ...[
        button(
            Icons.search,
            tr('Find and replace', 'Finn og erstatt', 'Buscar y reemplazar'),
            () => setState(() => searching = !searching)),
        button(
            Icons.save_outlined, tr('Save', 'Lagre', 'Guardar'), () => save()),
        PopupMenuButton<String>(
            icon: const DesktopIcon(Icons.more_horiz, size: 16),
            tooltip:
                tr('Editor actions', 'Redigeringsvalg', 'Acciones del editor'),
            enabled: !busy,
            onSelected: (key) {
              _editorAction(t, key);
            },
            itemBuilder: (_) => [
                  PopupMenuItem(value: 'palette', child: Text(_paletteTitle)),
                  PopupMenuItem(
                      value: 'diagnostics', child: Text(_diagnosticsLabel)),
                  PopupMenuItem(value: 'outline', child: Text(_outlineLabel)),
                  PopupMenuItem(value: 'snippet', child: Text(_snippetLabel)),
                  if (t.file.path != null)
                    PopupMenuItem(
                        value: 'review',
                        child: Text(tr('Compare with disk',
                            'Sammenlign med disk', 'Comparar con disco'))),
                  PopupMenuItem(
                      value: 'copy',
                      child: Text(tr('Save a copy', 'Lagre en kopi',
                          'Guardar una copia'))),
                  PopupMenuItem(
                      value: 'pin',
                      child: Text(t.pinned
                          ? tr('Unpin', 'Løsne', 'Desfijar')
                          : tr('Pin tab', 'Fest fane', 'Fijar pestaña'))),
                  PopupMenuItem(
                      value: 'json',
                      child: Text(
                          tr('Format JSON', 'Formater JSON', 'Formatear JSON')))
                ])
      ]
    ]);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final narrow = box.maxWidth < 660;
        final t = current;
        return CallbackShortcuts(
            bindings: {
              for (final meta in [true, false]) ...{
                SingleActivator(LogicalKeyboardKey.keyP,
                    shift: true, meta: meta, control: !meta): _palette,
                if (t != null)
                  SingleActivator(LogicalKeyboardKey.keyO,
                      shift: true,
                      meta: meta,
                      control: !meta): () => _chooseAction(t),
                SingleActivator(LogicalKeyboardKey.keyS,
                    meta: meta, control: !meta): () => save(),
                SingleActivator(LogicalKeyboardKey.keyO,
                    meta: meta, control: !meta): () => open(),
                SingleActivator(LogicalKeyboardKey.keyF,
                    shift: true, meta: meta, control: !meta): projectSearch,
                SingleActivator(LogicalKeyboardKey.keyF,
                    meta: meta, control: !meta): () {
                  if (t != null) setState(() => searching = true);
                },
              }
            },
            child: Column(children: [
              tools(narrow),
              if (busy)
                const LinearProgressIndicator(minHeight: 2)
              else
                const Divider(height: 1),
              Expanded(
                  child: Row(children: [
                if (index != null && (t == null || (!narrow && showFiles))) ...[
                  SizedBox(
                      width: narrow ? box.maxWidth : 272,
                      child: Column(children: [
                        if (narrow && tabs.isNotEmpty) tabBar(),
                        Expanded(child: files())
                      ])),
                  if (!narrow) const VerticalDivider(width: 1)
                ],
                if (t != null)
                  Expanded(child: editor(t))
                else if (!narrow || index == null)
                  Expanded(
                      child: Center(
                          child: TextButton.icon(
                              onPressed: busy ? null : () => folder(),
                              icon: const DesktopIcon(Icons.folder_open,
                                  size: 16),
                              label: Text(tr('Open project folder',
                                  'Åpne prosjektmappe', 'Abrir carpeta')))))
              ]))
            ]));
      });
}
