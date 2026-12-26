import '../desktop_icon.dart';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'project_files.dart';

class ProjectHit {
  ProjectHit(
      this.path, this.line, this.offset, this.match, this.before, this.after);
  final String path, match, before, after;
  final int line, offset;
}

final _markers = RegExp(
    r'TODO|FIXME|HACK|XXX|fatalError\(|print\("DEBUG|console\.log\(|\bdebugger\b');
Future<({List<ProjectHit> hits, bool limited, int skipped})> searchProject(
    String root,
    ProjectIndex index,
    Map<String, String> buffers,
    String? term,
    bool Function() active) async {
  final hits = <ProjectHit>[];
  int skipped = 0, budget = 32 * 1024 * 1024;
  final Pattern pattern = term ?? _markers;
  if (term == '') return (hits: hits, limited: false, skipped: 0);
  final openFiles = Platform.isWindows
      ? {
          for (final entry in buffers.entries)
            entry.key.replaceAll('/', Platform.pathSeparator): entry.value
        }
      : buffers;
  for (final path in index.paths) {
    if (!active() || budget <= 0)
      return (hits: hits, limited: true, skipped: skipped);
    final absolute = Directory(root)
        .uri
        .resolveUri(Uri(pathSegments: path.split(Platform.pathSeparator)))
        .toFilePath();
    String source;
    try {
      source = openFiles[absolute] ??
          (await ProjectFile.read(absolute, root: root)).text;
    } on FileSystemException {
      skipped++;
      continue;
    } on FormatException {
      skipped++;
      continue;
    }
    budget -= source.length;
    int start = 0, line = 1;
    for (final m in pattern.allMatches(source)) {
      for (int i = start; i < m.start; i++) {
        if (source.codeUnitAt(i) == 10) line++;
      }
      start = m.start;
      final prefix = source
          .substring((start - 36).clamp(0, start), start)
          .split('\n')
          .last
          .trimLeft();
      final suffix = source
          .substring(m.end, (m.end + 130).clamp(m.end, source.length))
          .split('\n')
          .first
          .trimRight();
      hits.add(ProjectHit(path, line, start, m[0]!, prefix, suffix));
      if (hits.length >= 300)
        return (hits: hits, limited: true, skipped: skipped);
    }
  }
  return (hits: hits, limited: index.limited, skipped: skipped);
}

class ProjectSearch extends StatefulWidget {
  const ProjectSearch(
      {super.key,
      required this.root,
      required this.index,
      required this.buffers});
  final String root;
  final ProjectIndex index;
  final Map<String, String> buffers;
  @override
  State<ProjectSearch> createState() => _ProjectSearchState();
}

class _ProjectSearchState extends State<ProjectSearch> {
  final scroll = ScrollController();
  final query = TextEditingController();
  int generation = 0;
  bool loading = false, limited = false, markers = false, failed = false;
  int skipped = 0;
  List<ProjectHit>? hits;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  @override
  void dispose() {
    scroll.dispose();
    query.dispose();
    super.dispose();
  }

  Future<void> run(bool scan) async {
    final request = ++generation;
    bool active() => mounted && generation == request;
    setState(() {
      loading = true;
      failed = false;
      markers = scan;
      hits = null;
    });
    try {
      final result = await searchProject(widget.root, widget.index,
          widget.buffers, scan ? null : query.text, active);
      if (active())
        setState(() {
          hits = result.hits;
          limited = result.limited;
          skipped = result.skipped;
        });
    } catch (_) {
      if (active()) setState(() => failed = true);
    } finally {
      if (active()) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = hits?.length ?? 0;
    return Dialog(
        child: SizedBox(
            width: 650,
            height: 485,
            child: Column(children: [
              Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Expanded(
                        child: TextField(
                            controller: query,
                            autofocus: true,
                            onChanged: (_) => setState(() {
                                  generation++;
                                  loading = false;
                                  hits = null;
                                  markers = false;
                                  failed = false;
                                }),
                            onSubmitted: (_) => run(false),
                            decoration: InputDecoration(
                                hintText: tr(
                                    'Find in project',
                                    'Søk i prosjektet',
                                    'Buscar en el proyecto'),
                                suffixIcon: IconButton(
                                    tooltip: tr('Search', 'Søk', 'Buscar'),
                                    onPressed: () => run(false),
                                    icon: const DesktopIcon(Icons.search,
                                        size: 16))))),
                    IconButton(
                        tooltip: tr(
                            'Scan problem markers',
                            'Finn problemmarkører',
                            'Buscar marcadores de problemas'),
                        isSelected: markers,
                        onPressed: () => run(true),
                        icon: const DesktopIcon(Icons.bug_report_outlined,
                            size: 16)),
                    IconButton(
                        tooltip: tr('Close', 'Lukk', 'Cerrar'),
                        onPressed: () => Navigator.pop(context),
                        icon: const DesktopIcon(Icons.close, size: 14)),
                  ])),
              if (loading)
                const LinearProgressIndicator()
              else
                const Divider(height: 1),
              if (failed)
                Text(tr(
                    'Search failed', 'Søket mislyktes', 'Error de búsqueda')),
              if (hits != null)
                Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                        [
                          if (markers)
                            tr('Problem markers', 'Problemmarkører',
                                'Marcadores'),
                          tr('$n matches', '$n treff', '$n resultados'),
                          if (skipped > 0)
                            tr('$skipped skipped', '$skipped hoppet over',
                                '$skipped omitidos'),
                          if (limited)
                            tr('Partial results', 'Delvise resultater',
                                'Resultados parciales')
                        ].join('  ·  '),
                        style: Theme.of(context).textTheme.bodySmall)),
              if (hits == null && !loading && !failed)
                Expanded(
                    child: Center(
                        child: TextButton.icon(
                            onPressed: () => run(true),
                            icon: const DesktopIcon(Icons.bug_report_outlined,
                                size: 16),
                            label: Text(tr(
                                'Scan problem markers',
                                'Finn problemmarkører',
                                'Buscar marcadores de problemas')))))
              else
                Expanded(
                    child: Scrollbar(
                        controller: scroll,
                        thumbVisibility: true,
                        child: ListView.builder(
                            controller: scroll,
                            itemCount: n,
                            itemBuilder: (_, i) {
                              final h = hits![i];
                              return ListTile(
                                  dense: true,
                                  title: Text.rich(
                                      TextSpan(children: [
                                        TextSpan(text: h.before),
                                        TextSpan(
                                            text: h.match,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onPrimaryContainer,
                                                backgroundColor:
                                                    Theme.of(context)
                                                        .colorScheme
                                                        .primaryContainer)),
                                        TextSpan(text: h.after)
                                      ]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  subtitle: Text('${h.path}:${h.line}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  onTap: () => Navigator.pop(context, h));
                            })))
            ])));
  }
}
