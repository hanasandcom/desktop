import 'package:flutter/services.dart';
import 'dart:convert';
import '../desktop_icon.dart';
import 'package:material_ui/material_ui.dart';
import '../desktop_style.dart';
import '../destinations.dart';

typedef EditorAction = ({
  String title,
  int? line,
  int? offset,
  String? snippet
});

// Inspect the unsaved buffer, never a different revision from disk.
List<EditorAction> fileDiagnostics(
    String name, String text, String Function(String, String, String) tr) {
  final items = <EditorAction>[];
  void add(String title, int offset, int line) {
    items.add((title: title, offset: offset, line: line, snippet: null));
  }

  if (text.trim().isEmpty) {
    add(tr('Editor is empty', 'Tomt dokument', 'El editor está vacío'), 0, 1);
    return items;
  }
  if (name.toLowerCase().endsWith('.json')) {
    try {
      jsonDecode(text);
    } on FormatException catch (error) {
      final offset = (error.offset ?? 0).clamp(0, text.length);
      final line = '\n'.allMatches(text.substring(0, offset)).length + 1;
      add(tr('Invalid JSON', 'Ugyldig JSON', 'JSON no válido'), offset, line);
    }
  }
  var line = 1, lastTodoLine = 0;
  for (final match in RegExp(r'\n|\bTODO\b').allMatches(text)) {
    if (match[0] == '\n') {
      line++;
    } else if (lastTodoLine != line) {
      lastTodoLine = line;
      final end = text.indexOf('\n', match.start);
      add(text.substring(match.start, end < 0 ? text.length : end).trimRight(),
          match.start, line);
    }
  }
  if (text.length > 8000 && text.characters.length > 8000) {
    add(
        tr(
            'Large buffer. Consider splitting this file.',
            'Vurder å dele opp denne store filen.',
            'Considera dividir este archivo grande.'),
        0,
        1);
  }
  return items;
}

final _declaration = RegExp(
    r'^(?:(?:export|async|final|public|private|static|default|abstract) )*(?:class|struct|enum|interface|func|function|def|const|let|type|fn|extension)\s+');

List<EditorAction> fileOutline(String text) {
  final result = <EditorAction>[];
  var start = 0, line = 1;
  while (start < text.length) {
    final end = text.indexOf('\n', start);
    final raw = text.substring(start, end < 0 ? text.length : end);
    final body = raw.trimLeft();
    final title = body.startsWith('#') && !body.startsWith('#!')
        ? body.replaceFirst(RegExp(r'^#+\s*'), '').trimRight()
        : _declaration.hasMatch(body)
            ? body.replaceFirst(RegExp(r'\{\s*$'), '').trimRight()
            : '';
    if (title.isNotEmpty)
      result.add((
        title: title,
        line: line,
        offset: start + raw.length - body.length,
        snippet: null
      ));
    if (end < 0) break;
    start = end + 1;
    line++;
  }
  return result;
}

// Match the built-in templates from IDEWorkspaceModel. They are text only.
List<EditorAction> fileSnippets(String filename) {
  final templates = switch (filename.split('.').last.toLowerCase()) {
    'swift' => {
        'View':
            'struct NewView: View {\n    var body: some View {\n        Text("Hello")\n    }\n}\n',
        'Task': 'Task { @MainActor in\n    \n}\n',
        'Model':
            '@MainActor\nfinal class ViewModel: ObservableObject {\n    @Published var status = "Ready"\n}\n',
      },
    'js' || 'jsx' || 'ts' || 'tsx' || 'mjs' || 'cjs' => {
        'Async fn': 'async function run() {\n  \n}\n',
        'Fetch':
            'const response = await fetch(url);\nconst data = await response.json();\n',
        'Test':
            "test('works', async () => {\n  expect(true).toBe(true);\n});\n",
      },
    'md' || 'mdx' || 'markdown' => {
        'Section': '\n## Section\n\n',
        'Checklist': '- [ ] Item\n- [ ] Item\n',
        'Code': '```swift\n\n```\n',
      },
    'sh' || 'bash' || 'zsh' => {
        'Safe shell': 'set -euo pipefail\n\n',
        'Loop': 'for file in "\$@"; do\n  echo "\$file"\ndone\n',
      },
    _ => {
        'Note': '\n# Note\n\n',
        'TODO': 'TODO: ',
      },
  };
  return [
    for (final item in templates.entries)
      (title: item.key, line: null, offset: null, snippet: item.value)
  ];
}

class EditorActions extends StatefulWidget {
  const EditorActions({super.key, required this.entries, required this.title});
  final List<EditorAction> entries;
  final String title;
  @override
  State<EditorActions> createState() => _EditorActionsState();
}

class _EditorActionsState extends State<EditorActions> {
  String query = '';
  int selected = 0;
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = DesktopStyle(context);
    final matches = query.isEmpty
        ? widget.entries
        : widget.entries
            .where((e) =>
                e.title.toLowerCase().contains(query) ||
                e.line?.toString() == query)
            .toList();
    void step(int delta) {
      if (matches.isEmpty || !scroll.hasClients) return;
      setState(() => selected = (selected + delta) % matches.length);
      final pos = scroll.position;
      final top = selected * 38.0;
      if (top < pos.pixels)
        scroll.jumpTo(top);
      else if (top + 38 > pos.pixels + pos.viewportDimension)
        scroll.jumpTo(
            (top + 38 - pos.viewportDimension).clamp(0.0, pos.maxScrollExtent));
    }

    void pick(EditorAction entry) => Navigator.pop(context, entry);
    return Dialog(
        insetPadding: const EdgeInsets.all(16),
        backgroundColor: ui.theme.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: ui.theme.surfaceBorder)),
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 410),
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Expanded(
                        child: Text(widget.title, style: DesktopStyle.label)),
                    IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        icon: const DesktopIcon(Icons.close, size: 14),
                        onPressed: () => Navigator.pop(context))
                  ]),
                  CallbackShortcuts(
                      bindings: {
                        const SingleActivator(LogicalKeyboardKey.arrowDown):
                            () => step(1),
                        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                            step(-1),
                      },
                      child: TextField(
                          autofocus: true,
                          style: DesktopStyle.label,
                          decoration: ui.search(
                              context.tr('Filter', 'Filtrer', 'Filtrar')),
                          onSubmitted: (_) {
                            if (matches.isNotEmpty) pick(matches[selected]);
                          },
                          onChanged: (v) {
                            if (scroll.hasClients) scroll.jumpTo(0);
                            setState(() {
                              selected = 0;
                              query = v.trim().toLowerCase();
                            });
                          })),
                  const SizedBox(height: 8),
                  if (matches.isEmpty)
                    Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                            context.tr(
                                'No matches', 'Ingen treff', 'Sin resultados'),
                            style: ui.secondary))
                  else
                    Flexible(
                        child: Scrollbar(
                            controller: scroll,
                            child: ListView.builder(
                                controller: scroll,
                                shrinkWrap: true,
                                itemCount: matches.length,
                                itemExtent: 38,
                                itemBuilder: (_, i) {
                                  final entry = matches[i];
                                  return Semantics(
                                      selected: selected == i,
                                      child: Material(
                                          color: selected == i
                                              ? ui.theme.sidebarSelected
                                              : Colors.transparent,
                                          borderRadius: DesktopStyle.radius,
                                          child: InkWell(
                                              borderRadius: DesktopStyle.radius,
                                              onTap: () => pick(entry),
                                              child: Padding(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 10),
                                                  child: Row(children: [
                                                    if (entry.line != null)
                                                      SizedBox(
                                                          width: 57,
                                                          child: Text(
                                                              entry.line
                                                                  .toString(),
                                                              style: ui
                                                                  .secondary)),
                                                    Expanded(
                                                        child: Tooltip(
                                                            message:
                                                                entry.snippet ??
                                                                    entry.title,
                                                            child: Text(
                                                                entry.title,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style:
                                                                    DesktopStyle
                                                                        .label)))
                                                  ])))));
                                })))
                ]))));
  }
}
