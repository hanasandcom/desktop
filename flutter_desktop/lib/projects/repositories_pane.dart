import '../desktop_theme.dart';
import '../desktop_icon.dart';
import '../desktop_style.dart';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../session.dart';
import '../destinations.dart';
import 'repositories.dart';

class RepositoriesPane extends StatefulWidget {
  const RepositoriesPane({super.key, required this.session});
  final DesktopSession session;
  @override
  State<RepositoriesPane> createState() => _RepositoriesPaneState();
}

class _RepositoriesPaneState extends State<RepositoriesPane> {
  final filter = TextEditingController();
  List<Repository> projects = [];
  List<RemoteFile> workspaceFiles = [];
  Repository? selection;
  Snapshot? tree;
  RemoteFile? file;
  bool busy = false, failed = false;
  int version = 0;
  String tr(String a, String b, String c) => context.tr(a, b, c);
  bool visible = false;
  int? lineCount;
  void toggleStats() {
    final total = lineCount == null
        ? workspaceFiles.fold<int>(
            0, (sum, f) => sum + workspaceLineCount(f.text))
        : null;
    setState(() => lineCount = total);
  }

  Widget stats() {
    final locked = workspaceFiles.where((f) => f.locked).length;
    // share/user returns at most 100 roots ordered by updated_at descending.
    final latest = workspaceFiles.first;
    final count = workspaceFiles.length;
    return Padding(
        padding: const EdgeInsets.all(10),
        child: Wrap(spacing: 16, runSpacing: 6, children: [
          Text(
              "${tr('Loaded files', 'Innlastede filer', 'Archivos cargados')}  $count"),
          Text("${tr('Locked', 'Låst', 'Bloqueados')}  $locked"),
          Text(
              "${tr('Unlocked', 'Ulåst', 'Desbloqueados')}  ${count - locked}"),
          Text("${tr('Lines', 'Linjer', 'Líneas')}  $lineCount"),
          Text(
              "${tr('Latest file', 'Nyeste fil', 'Último archivo')}  ${latest.displayName} · ${date(latest.timestamp)}",
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ]));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (enabled == visible) return;
    visible = enabled;
    if (enabled) {
      refresh();
    } else {
      version++;
      projects = [];
      workspaceFiles = [];
      clear();
      busy = false;
    }
  }

  @override
  void didUpdateWidget(RepositoriesPane old) {
    super.didUpdateWidget(old);
    if (visible && old.session != widget.session) refresh();
  }

  @override
  void dispose() {
    filter.dispose();
    super.dispose();
  }

  void clear() {
    filter.clear();
    selection = null;
    tree = null;
    file = null;
  }

  Future<void> load(Future<void> Function(Repositories) run) async {
    final id = ++version;
    bool active() => mounted && version == id;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await run(Repositories(widget.session, active));
    } catch (_) {
      if (active()) {
        failed = true;
        projects = [];
        workspaceFiles = [];
        clear();
      }
    } finally {
      if (active()) setState(() => busy = false);
    }
  }

  Future<void> refresh({bool preserve = false}) => load((api) async {
        final previous = preserve ? selection : null;
        final rootId = tree?.root.id;
        final fileId = file?.id;
        final query = preserve ? filter.text : '';

        clear();
        projects = [];
        final projectRequest = api.list();
        final fileRequest = api.listWorkspaceFiles();
        final result = await projectRequest;
        final sharedFiles = await fileRequest;
        api.check();
        projects = result;
        lineCount = null;
        workspaceFiles = sharedFiles;
        if (previous == null) {
          filter.text = query;
          return;
        }
        final repo = result
            .where(
                (r) => r.owner == previous.owner && r.alias == previous.alias)
            .firstOrNull;
        if (repo == null) return;
        final snapshot = await api.open(repo);
        api.check();
        if (snapshot.root.id != rootId) return;
        final entry = snapshot.entries
            .where((e) => !e.folder && e.id == fileId)
            .firstOrNull;
        final reopened = entry == null
            ? null
            : entry.id == rootId
                ? snapshot.root
                : await api.content(repo, snapshot, entry);
        api.check();
        selection = repo;
        tree = snapshot;
        file = reopened;
        filter.text = query;
      });
  Future<void> select(Repository repo) => load((api) async {
        clear();
        selection = repo;
        final result = await api.open(repo);
        api.check();
        tree = result;
        if (!result.entries.first.folder) file = result.root;
      });
  Future<void> read(Entry e) => load((api) async {
        file = null;
        final result = await api.content(selection!, tree!, e);
        api.check();
        file = result;
      });
  Future<void> remove() async {
    final repo = selection!, snapshot = tree!, id = version;
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(tr('Delete repository?', 'Slette kodelager?',
                    '¿Eliminar repositorio?')),
                content: Text(tr(
                    'Permanently delete ${repo.alias} and all its files? This cannot be undone.',
                    'Slett ${repo.alias} og alle filene permanent? Dette kan ikke angres.',
                    '¿Eliminar ${repo.alias} y todos sus archivos? No se puede deshacer.')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(tr('Cancel', 'Avbryt', 'Cancelar'))),
                  FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(ctx).colorScheme.error,
                          foregroundColor: Theme.of(ctx).colorScheme.onError),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(tr('Delete', 'Slett', 'Eliminar')))
                ]));
    if (!mounted ||
        ok != true ||
        version != id ||
        !TickerMode.valuesOf(context).enabled) return;
    await load((api) async {
      await api.remove(repo, snapshot);
      api.check();
      projects.remove(repo);
      clear();
    });
  }

  Widget searchField() => Padding(
      padding: const EdgeInsets.all(8),
      child: TextField(
          controller: filter,
          onChanged: (_) => setState(() {}),
          style: DesktopStyle.label,
          decoration: DesktopStyle(context).search(selection == null
              ? tr('Search repositories', 'Søk i kodelagre',
                  'Buscar repositorios')
              : tr('Filter', 'Filtrer', 'Filtrar'))));

  Widget explorer() {
    final palette = DesktopTheme.of(context);
    final q = filter.text.toLowerCase();
    final roots = projects
        .where((p) => '${p.alias} ${p.owner}'.toLowerCase().contains(q))
        .toList();
    final sharedFiles = selection == null
        ? workspaceFiles
            .where((f) =>
                '${f.alias} ${f.id} ${f.owner}'.toLowerCase().contains(q))
            .toList()
        : const <RemoteFile>[];
    final entries =
        tree?.entries.where((e) => e.name.toLowerCase().contains(q)).toList();
    final rootRows = roots.isEmpty ? 1 : roots.length;
    final fileRows = sharedFiles.isEmpty ? 1 : sharedFiles.length;
    final count = entries?.length ??
        (q.isNotEmpty && roots.isEmpty && sharedFiles.isEmpty
            ? 0
            : rootRows + fileRows + 2);
    return Column(children: [
      if (selection != null) searchField(),
      Expanded(
          child: count == 0
              ? Center(
                  child:
                      Text(tr('No results', 'Ingen treff', 'Sin resultados')))
              : ListView.builder(
                  itemCount: count,
                  itemBuilder: (_, i) {
                    if (entries == null) {
                      if (i == 0) {
                        return Padding(
                            padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                            child: Text(
                                tr('Repository list', 'Kodelagerliste',
                                    'Lista de repositorios'),
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: palette.textSecondary)));
                      }
                      if (roots.isEmpty && i == 1) {
                        return Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text(
                                tr(
                                    'No repositories yet',
                                    'Ingen kodelagre ennå',
                                    'Todavía no hay repositorios'),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: palette.textSecondary)));
                      }
                      if (roots.isNotEmpty && i <= roots.length) {
                        final r = roots[i - 1];
                        // 302-RepositoryWorkspaceNativePanel.projectRowContent
                        return InkWell(
                            onTap: () => select(r),
                            child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Row(spacing: 10, children: [
                                  Container(
                                      width: 28,
                                      height: 28,
                                      decoration: ShapeDecoration(
                                          color: palette.cardRaised,
                                          shape:
                                              const ContinuousRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.all(
                                                          Radius.circular(8)))),
                                      child: DesktopIcon(Icons.folder,
                                          size: 13, color: palette.accent)),
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          spacing: 4,
                                          children: [
                                        Text(r.alias,
                                            style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: palette.text),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis),
                                        Text(
                                            '${r.owner}  ·  ${r.files} ${tr("items", "elementer", "elementos")}',
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w500,
                                                color: palette.textSecondary),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis),
                                      ])),
                                  DesktopIcon(Icons.arrow_outward,
                                      size: 13, color: palette.textSecondary),
                                ])));
                      }
                      final filesHeaderIndex = rootRows + 1;
                      if (i == filesHeaderIndex) {
                        return Padding(
                            padding: const EdgeInsets.fromLTRB(10, 18, 10, 4),
                            child: Text(tr('Files', 'Filer', 'Archivos'),
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: palette.textSecondary)));
                      }
                      if (sharedFiles.isEmpty) {
                        return Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text(
                                tr('No files yet', 'Ingen filer ennå',
                                    'Todavía no hay archivos'),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: palette.textSecondary)));
                      }
                      final f = sharedFiles[i - filesHeaderIndex - 1];
                      return InkWell(
                          onTap: () => setState(() => file = f),
                          child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Row(spacing: 10, children: [
                                Container(
                                    width: 28,
                                    height: 28,
                                    decoration: ShapeDecoration(
                                        color: palette.cardRaised,
                                        shape: const ContinuousRectangleBorder(
                                            borderRadius: BorderRadius.all(
                                                Radius.circular(8)))),
                                    child: DesktopIcon(
                                        Icons.insert_drive_file_outlined,
                                        size: 13,
                                        color: palette.accent)),
                                Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        spacing: 4,
                                        children: [
                                      Text(f.displayName,
                                          style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: palette.text),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                      Text(
                                          '${f.owner}  ·  ${date(f.timestamp)}',
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w500,
                                              color: palette.textSecondary),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis),
                                    ])),
                                DesktopIcon(Icons.arrow_outward,
                                    size: 13, color: palette.textSecondary),
                              ])));
                    }
                    final e = entries[i];
                    // 302-RepositoryWorkspaceNativePanel.treeRow
                    return LayoutBuilder(builder: (_, box) {
                      final indent = (14.0 * e.depth.clamp(0, 32))
                          .clamp(0.0, box.maxWidth * .55);
                      return Material(
                          color: e.id == file?.id
                              ? palette.accentSoft
                              : Colors.transparent,
                          child: InkWell(
                              onTap: e.folder ? null : () => read(e),
                              child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                      10 + indent, 6, 10, 6),
                                  child: Row(spacing: 6, children: [
                                    DesktopIcon(
                                        e.folder
                                            ? Icons.folder_outlined
                                            : Icons.insert_drive_file_outlined,
                                        size: 11,
                                        color: e.folder
                                            ? palette.accent
                                            : palette.textTertiary),
                                    Expanded(
                                        child: Tooltip(
                                            message: e.name,
                                            child: Text(e.name,
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                    color:
                                                        palette.textSecondary,
                                                    fontFamily: Platform.isMacOS
                                                        ? 'Menlo'
                                                        : Platform.isWindows
                                                            ? 'Consolas'
                                                            : 'monospace'),
                                                maxLines: 1,
                                                overflow:
                                                    TextOverflow.ellipsis))),
                                  ]))));
                    });
                  }))
    ]);
  }

  String date(String value) {
    final d = DateTime.tryParse(value);
    if (d == null) return value;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${two(d.year % 100)}';
  }

  Widget preview(RemoteFile f) => SelectionArea(
      key: ValueKey(f.id),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text(f.displayName, style: Theme.of(context).textTheme.titleMedium),
        Text('${f.owner}  ·  ${date(f.timestamp)}',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        Text(f.text,
            style: TextStyle(
                fontFamily: Platform.isMacOS
                    ? 'Menlo'
                    : Platform.isWindows
                        ? 'Consolas'
                        : 'monospace',
                height: 1.5))
      ]));
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final narrow = box.maxWidth < 690;
        final canShowStats = !busy &&
            !failed &&
            selection == null &&
            file == null &&
            workspaceFiles.isNotEmpty;
        return Column(children: [
          Row(children: [
            if (selection != null || file != null)
              IconButton(
                  tooltip: tr('Back', 'Tilbake', 'Volver'),
                  icon: const DesktopIcon(Icons.arrow_back, size: 16),
                  onPressed: busy
                      ? null
                      : () => setState(() {
                            if (selection == null) {
                              file = null;
                            } else if (narrow &&
                                file != null &&
                                tree!.entries.first.folder) {
                              file = null;
                            } else {
                              clear();
                            }
                          })),
            const SizedBox(width: 8),
            Expanded(
                child: selection == null
                    ? searchField()
                    : Text(selection!.alias,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium)),
            if (canShowStats)
              IconButton(
                tooltip:
                    tr('File analytics', 'Filanalyse', 'Análisis de archivos'),
                icon: const DesktopIcon(Icons.bar_chart, size: 16),
                isSelected: lineCount != null,
                onPressed: toggleStats,
              ),
            IconButton(
                tooltip: tr('Refresh', 'Oppdater', 'Actualizar'),
                onPressed: busy ? null : () => refresh(preserve: true),
                icon: const DesktopIcon(Icons.refresh, size: 16)),
            if (tree != null)
              PopupMenuButton<String>(
                  icon: const DesktopIcon(Icons.more_horiz, size: 13),
                  enabled: !busy,
                  tooltip: tr('Repository actions', 'Handlinger for kodelager',
                      'Acciones del repositorio'),
                  onSelected: (_) => remove(),
                  itemBuilder: (_) => [
                        PopupMenuItem(
                            value: 'remove',
                            child: Text(
                                tr(
                                    'Delete repository ${selection!.alias}',
                                    'Slett kodelager ${selection!.alias}',
                                    'Eliminar repositorio ${selection!.alias}'),
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error)))
                      ])
          ]),
          if (canShowStats && lineCount != null)
            DefaultTextStyle.merge(style: DesktopStyle.label, child: stats()),
          if (busy)
            const LinearProgressIndicator()
          else
            const Divider(height: 1),
          Expanded(
              child: busy
                  ? const SizedBox()
                  : failed
                      ? Center(
                          child: Text(tr(
                              'Could not verify repository state. Refresh to retry.',
                              'Kunne ikke bekrefte status. Oppdater for å prøve igjen.',
                              'No se pudo verificar el estado. Actualiza para volver a intentar.')))
                      : file == null
                          ? explorer()
                          : narrow
                              ? preview(file!)
                              : Row(children: [
                                  SizedBox(width: 250, child: explorer()),
                                  const VerticalDivider(width: 1),
                                  Expanded(child: preview(file!))
                                ]))
        ]);
      });
}
