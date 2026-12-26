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
  Repository? selection;
  Snapshot? tree;
  RemoteFile? file;
  bool busy = false, failed = false;
  int version = 0;
  String tr(String a, String b, String c) => context.tr(a, b, c);
  bool visible = false;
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
        clear();
      }
    } finally {
      if (active()) setState(() => busy = false);
    }
  }

  Future<void> refresh() => load((api) async {
        clear();
        projects = [];
        final result = await api.list();
        api.check();
        projects = result;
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
    final q = filter.text.toLowerCase();
    final roots = projects
        .where((p) => '${p.alias} ${p.owner}'.toLowerCase().contains(q))
        .toList();
    final entries =
        tree?.entries.where((e) => e.name.toLowerCase().contains(q)).toList();
    final count = entries?.length ?? roots.length;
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
                      final r = roots[i];
                      return ListTile(
                          leading: const DesktopIcon(Icons.source_outlined,
                              size: 16),
                          title: Text(r.alias,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                              '${r.owner}  ·  ${r.files} ${tr("items", "elementer", "elementos")}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          trailing:
                              const DesktopIcon(Icons.chevron_right, size: 16),
                          onTap: () => select(r));
                    }
                    final e = entries[i];
                    return ListTile(
                        dense: true,
                        selected: e.id == file?.id,
                        contentPadding: EdgeInsets.only(
                            left: 12 + 12.0 * e.depth.clamp(0, 5), right: 10),
                        leading: DesktopIcon(
                            e.folder
                                ? Icons.folder_outlined
                                : Icons.description_outlined,
                            size: 16),
                        title: Tooltip(
                            message: e.name,
                            child: Text(e.name,
                                maxLines: 1, overflow: TextOverflow.ellipsis)),
                        onTap: e.folder ? null : () => read(e));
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
        Text(f.alias, style: Theme.of(context).textTheme.titleMedium),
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
        return Column(children: [
          Row(children: [
            if (selection != null)
              IconButton(
                  tooltip: tr('Back', 'Tilbake', 'Volver'),
                  icon: const DesktopIcon(Icons.arrow_back, size: 16),
                  onPressed: busy
                      ? null
                      : () => setState(() {
                            if (narrow &&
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
            IconButton(
                tooltip: tr('Refresh', 'Oppdater', 'Actualizar'),
                onPressed: busy ? null : refresh,
                icon: const DesktopIcon(Icons.refresh, size: 16)),
            if (tree != null)
              PopupMenuButton<String>(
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
