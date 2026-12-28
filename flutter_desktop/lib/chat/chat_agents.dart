part of 'chat_pane.dart';

class _Worker {
  _Worker(this.id, this.task);
  final int id;
  final String task;
  final tools = <String>[];
  String reply = '';
  int? start, end;
}

class _AgentMessage extends StatelessWidget {
  const _AgentMessage(this.line);
  final ChatLine line;
  static final event =
      RegExp(r'^agent-([1-9]|1\d|20)-(queued|start|end|tool)-(\d+)$');
  static final header =
      RegExp(r'^(?:\d+\.\s*)?\*\*Agent (\d+):?\*\*:?[ \t]*', multiLine: true);

  @override
  Widget build(BuildContext context) {
    final workers = <int, _Worker>{};
    for (final entry in line.activities.entries) {
      final m = event.firstMatch(entry.key);
      if (m == null) continue;
      final id = int.parse(m[1]!);
      final row = entry.value;
      final worker =
          workers.putIfAbsent(id, () => _Worker(id, text(row['label'])));
      final ms = int.tryParse(m[3]!);
      if (m[2] == 'start') worker.start = ms;
      if (m[2] == 'end') {
        worker.end = ms;
        worker.reply = text(row['reply']);
      }
      if (m[2] == 'tool')
        worker.tools.add([text(row['label']), text(row['state'])].join(' · '));
    }
    // The native transcript shows progress rather than a partially formatted
    // answer while a response is live. Keeping the growing text out of the
    // Markdown parser also prevents long streamed replies from competing with
    // pointer-wheel scrolling on the UI thread.
    var body = line.pending ? '' : line.content;
    if (workers.isEmpty)
      return body.isEmpty ? const SizedBox.shrink() : ChatMarkdown(body);
    final matches = header.allMatches(body).toList();
    if (matches.length == workers.length &&
        matches.indexed.every((pair) =>
            pair.$2[1] == (pair.$1 + 1).toString() &&
            workers.containsKey(pair.$1 + 1))) {
      for (final (i, m) in matches.indexed) {
        final w = workers[i + 1]!;
        if (w.reply.isEmpty)
          w.reply = body
              .substring(
                  m.end, i + 1 < matches.length ? matches[i + 1].start : null)
              .trim();
      }
      body = body.substring(0, matches.first.start).trim();
    }
    const icons = [
      Icons.auto_awesome,
      Icons.public,
      Icons.terminal,
      Icons.code,
      Icons.settings_outlined
    ];
    const colors = [
      Color(0xffef71b6),
      Color(0xff37cbb6),
      Color(0xffe7ae28),
      Color(0xff51bff4),
      Color(0xffac89fc)
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (body.isNotEmpty) ChatMarkdown(body),
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(6),
          child: Row(children: [
            SizedBox(
                width: 40 + (workers.length - 1) * 30.0,
                height: 40,
                child: Stack(children: [
                  for (final (i, w) in workers.values.indexed)
                    Positioned(
                        left: i * 30.0,
                        child: Container(
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHigh,
                                border: Border.all(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .outlineVariant),
                                boxShadow: const [
                                  BoxShadow(
                                      color: Color(0xb0000000),
                                      offset: Offset(-3, 1),
                                      blurRadius: 5)
                                ]),
                            width: 40,
                            height: 40,
                            child: IconButton(
                                tooltip: 'Agent ' + w.id.toString(),
                                icon: DesktopIcon(icons[i % 5],
                                    color: colors[i % 5], size: 19),
                                onPressed: () => open(context, w))))
                ])),
            const SizedBox(width: 10),
            Text(workers.length.toString() +
                (workers.length == 1 ? ' agent' : ' agents'))
          ]))
    ]);
  }

  String clock(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms).toString().substring(11, 19);

  void open(BuildContext context, _Worker w) {
    var times = false;
    showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                title: Row(children: [
                  Expanded(child: Text('Agent ' + w.id.toString())),
                  IconButton(
                      icon: const DesktopIcon(Icons.close),
                      onPressed: () => Navigator.pop(ctx))
                ]),
                scrollable: true,
                content: SizedBox(
                    width: 420,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (w.reply.isNotEmpty) ChatMarkdown(w.reply),
                          if (w.start != null && w.end != null)
                            TextButton.icon(
                                icon:
                                    const DesktopIcon(Icons.history, size: 14),
                                onPressed: () => update(() => times = !times),
                                label: Text(((w.end! - w.start!) / 1000)
                                        .toStringAsFixed(2) +
                                    's' +
                                    (times
                                        ? '   ' +
                                            clock(w.start!) +
                                            ' → ' +
                                            clock(w.end!)
                                        : ''))),
                          const Divider(),
                          Text(context.copy('Assignment', 'Oppgave', 'Tarea')),
                          SelectableText(w.task),
                          for (final tool in w.tools) Text(tool)
                        ])))));
  }
}
