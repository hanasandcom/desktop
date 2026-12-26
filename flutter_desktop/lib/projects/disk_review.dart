import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';

typedef Change = ({String sign, String line, int? before, int? after});

/// Compare disk to buffer. Bound both the LCS matrix and the rendered preview.
List<Change> compareLines(String disk, String buffer) {
  if (disk == buffer) return [];
  List<String> lines(String text) {
    if (text.isEmpty) return [];
    final entries = text.split('\n');
    if (entries.length > 20000 || entries.any((line) => line.length > 16000))
      throw const FormatException();
    return entries;
  }

  final a = lines(disk), b = lines(buffer);
  int prefix = 0, x = a.length, y = b.length;
  while (prefix < x && prefix < y && a[prefix] == b[prefix]) {
    prefix++;
  }
  while (x > prefix && y > prefix && a[x - 1] == b[y - 1]) {
    x--;
    y--;
  }
  final width = y - prefix + 1, cells = (x - prefix + 1) * width;
  final matrix = cells <= 1000000 ? Uint16List(cells) : null;
  int index(int i, int j) => (i - prefix) * width + j - prefix;
  if (matrix != null) {
    for (int i = x - 1; i >= prefix; i--) {
      for (int j = y - 1; j >= prefix; j--) {
        final k = index(i, j);
        matrix[k] = a[i] == b[j]
            ? matrix[k + width + 1] + 1
            : matrix[k + width] > matrix[k + 1]
                ? matrix[k + width]
                : matrix[k + 1];
      }
    }
  }
  final changes = <Change>[];
  int i = prefix, j = prefix;
  while (i < x || j < y) {
    if (i < x && j < y && a[i] == b[j]) {
      changes.add((sign: ' ', line: a[i], before: ++i, after: ++j));
    } else if (i < x &&
        (j == y ||
            matrix == null ||
            matrix[index(i + 1, j)] >= matrix[index(i, j + 1)])) {
      changes.add((sign: '-', line: a[i], before: ++i, after: null));
    } else {
      changes.add((sign: '+', line: b[j], before: null, after: ++j));
    }
  }
  return changes;
}

class DiskReview extends StatelessWidget {
  const DiskReview(
      {super.key,
      required this.name,
      required this.changes,
      required this.external});
  final String name;
  final List<Change>? changes;
  final bool external;
  @override
  Widget build(BuildContext context) {
    String tr(String en, String nb, String es) => context.tr(en, nb, es);
    final colors = Theme.of(context).colorScheme;
    final rows = changes;
    final dark = colors.brightness == Brightness.dark;
    return Dialog(
        insetPadding: const EdgeInsets.all(14),
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880, maxHeight: 620),
            child: Column(children: [
              ListTile(
                  title:
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(external
                      ? tr('File changed on disk', 'Filen er endret på disken',
                          'El archivo cambió en disco')
                      : tr('Disk → Editor', 'Disk → Redigering',
                          'Disco → Editor')),
                  trailing: IconButton(
                      tooltip: tr('Close', 'Lukk', 'Cerrar'),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close))),
              if (rows != null && rows.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                            tr(
                                '− On disk     + Local edits',
                                '− På disk     + Lokale endringer',
                                '− En disco     + Cambios locales'),
                            style: Theme.of(context).textTheme.bodySmall))),
              const Divider(height: 1),
              Expanded(
                  child: rows == null || rows.isEmpty
                      ? Center(
                          child: Text(rows == null
                              ? tr(
                                  'Preview too large',
                                  'For stor forhåndsvisning',
                                  'Vista previa demasiado grande')
                              : tr('No text changes', 'Ingen tekstendringer',
                                  'Sin cambios de texto')))
                      : SelectionArea(
                          child: ListView.builder(
                              itemCount: rows.length,
                              itemBuilder: (_, i) {
                                final row = rows[i];
                                final color = switch (row.sign) {
                                  '+' => dark
                                      ? const Color(0xff9ee5b5)
                                      : const Color(0xff145a35),
                                  '-' => dark
                                      ? const Color(0xffffb3ae)
                                      : const Color(0xffa02222),
                                  _ => colors.onSurface
                                };
                                return ColoredBox(
                                    color: row.sign == ' '
                                        ? Colors.transparent
                                        : color.withValues(alpha: 0.08),
                                    child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 3, horizontal: 10),
                                        child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              SizedBox(
                                                  width: 60,
                                                  child: Text(
                                                      (row.after ?? row.before)
                                                          .toString(),
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodySmall)),
                                              Text(row.sign,
                                                  style:
                                                      TextStyle(color: color)),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                  child: Text(row.line,
                                                      style: TextStyle(
                                                          color: color,
                                                          fontFamily: Platform
                                                                  .isMacOS
                                                              ? 'Menlo'
                                                              : Platform
                                                                      .isWindows
                                                                  ? 'Consolas'
                                                                  : 'monospace')))
                                            ])));
                              }))),
              if (external || rows == null || rows.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(spacing: 8, children: [
                      TextButton(
                          style: TextButton.styleFrom(
                              foregroundColor:
                                  Theme.of(context).colorScheme.onSurface),
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(tr('Reload from disk', 'Last fra disk',
                              'Recargar desde disco'))),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: Text(tr('Keep edits', 'Behold endringer',
                              'Conservar cambios')))
                    ]))
            ])));
  }
}
