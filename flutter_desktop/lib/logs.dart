import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'destinations.dart';
import 'session.dart';
import 'inventory/sample_time.dart';

// Mirrors organizationPagePolicy. Every read still requires server authorization.
const logsOrganization = '3e735e7b-4d7f-444d-9806-231fa26cfcec';

class LogPane extends StatefulWidget {
  const LogPane({super.key, required this.session});
  final DesktopSession session;
  @override
  State<LogPane> createState() => _LogPaneState();
}

enum _Feed { search, realtime, errors }

class _LogPaneState extends State<LogPane> with WidgetsBindingObserver {
  final search = TextEditingController();
  final scroll = ScrollController();
  _Feed feed = _Feed.search;
  final rows = <String, Map>{};
  int generation = 0;
  Timer? timer;
  final expanded = <String>{};
  String term = '';
  String? cursor;
  bool busy = false, failed = false, visible = false;
  bool foreground = true;
  bool get active =>
      visible && foreground && widget.session.organization == logsOrganization;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.valuesOf(context).enabled;
    if (next == visible) return;
    visible = next;
    resume();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    foreground = state == AppLifecycleState.resumed;
    resume();
  }

  void resume() {
    timer?.cancel();
    generation++;
    busy = false;
    if (active) load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    generation++;
    timer?.cancel();
    scroll.dispose();
    search.dispose();
    super.dispose();
  }

  void reset(_Feed next) {
    timer?.cancel();
    generation++;
    busy = false;
    cursor = null;
    rows.clear();
    expanded.clear();
    term = search.text.trim();
    feed = next;
    if (scroll.hasClients) scroll.jumpTo(0);
    load();
  }

  Future<void> load({bool older = false}) async {
    if (!active || busy) return;
    timer?.cancel();
    final request = ++generation;
    final errors = feed == _Feed.errors;
    final live = feed == _Feed.realtime;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final response = await widget.session
          .getJson(errors ? 'logs/errors' : 'logs/search', query: {
        if (term.isNotEmpty) (errors ? 'q' : 'search'): term,
        if (errors)
          'limit': '100'
        else ...{
          'paginate': '1',
          'hql': 'Logs | take 100',
          'hours': live ? '1' : '24',
          if (live) 'realtime': '1',
          if (older && cursor != null) 'cursor': cursor!,
        }
      });
      if (request != generation) return;
      final data = (response as Map)[errors ? 'errors' : 'rows'] as List;
      final page = <String, Map>{};
      for (final row in data.whereType<Map>()) {
        final id = row['id'];
        if (id == null) continue;
        page["${row['source'] ?? ''}:$id"] = row;
      }
      final next = response['next_cursor'];
      if (!older) rows.clear();
      rows.addAll(page);
      expanded.retainAll(rows.keys);
      cursor = next is String && next.isNotEmpty && (!older || next != cursor)
          ? next
          : null;
    } catch (e) {
      if (request != generation) return;
      failed = true;
      if (e is SessionFailure && (e.status == 401 || e.status == 403)) {
        rows.clear();
        cursor = null;
        return;
      }
    } finally {
      if (request == generation) {
        setState(() {
          busy = false;
        });
        if (live && active && !failed && !older) {
          timer = Timer(const Duration(seconds: 10), () => load());
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.session.organization != logsOrganization)
      return const SizedBox.shrink();
    final labels = [
      context.tr('Search', 'Søk', 'Buscar'),
      context.tr('Realtime', 'Sanntid', 'Tiempo real'),
      context.tr('Errors', 'Feil', 'Errores')
    ];
    final entries = rows.entries.toList();
    return Column(children: [
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(children: [
            DropdownButton<_Feed>(
                value: feed,
                items: [
                  for (final f in _Feed.values)
                    DropdownMenuItem(value: f, child: Text(labels[f.index]))
                ],
                onChanged: (v) {
                  if (v != null && v != feed) reset(v);
                }),
            const SizedBox(width: 16),
            Expanded(
                child: TextField(
                    controller: search,
                    onSubmitted: (_) => reset(feed),
                    decoration: InputDecoration(
                        hintText: context.tr(
                            'Search logs', 'Søk i logger', 'Buscar registros'),
                        isDense: true,
                        prefixIcon: IconButton(
                            tooltip: labels.first,
                            onPressed: () => reset(feed),
                            icon: const Icon(Icons.search))))),
            IconButton(
                tooltip: MaterialLocalizations.of(context)
                    .refreshIndicatorSemanticLabel,
                onPressed: busy ? null : () => load(),
                icon: const Icon(Icons.refresh))
          ])),
      if (busy) const LinearProgressIndicator(minHeight: 2),
      if (failed)
        TextButton(
            onPressed: () => load(),
            child: Text(context.tr(
                'Could not load logs · Retry',
                'Kunne ikke laste logger · Prøv igjen',
                'No se pudieron cargar los registros · Reintentar'))),
      if (entries.isEmpty)
        Expanded(
            child: Center(
                child: Text(busy || failed
                    ? ''
                    : context.tr(
                        'No events', 'Ingen hendelser', 'Sin eventos'))))
      else
        Expanded(
            child: Scrollbar(
                controller: scroll,
                child: ListView.builder(
                    controller: scroll,
                    itemCount: entries.length + (cursor == null ? 0 : 1),
                    itemBuilder: (context, i) {
                      if (i == entries.length)
                        return TextButton(
                            onPressed: busy ? null : () => load(older: true),
                            child: Text(context.tr('Older events',
                                'Eldre hendelser', 'Eventos anteriores')));
                      final e = entries[i];
                      final row = e.value;
                      final event = row['normalized'] is Map
                          ? row['normalized'] as Map
                          : row;
                      final date = DateTime.tryParse((row['event_timestamp'] ??
                                  row['created_at'] ??
                                  '')
                              .toString())
                          ?.toLocal();
                      final stamp =
                          date == null ? '' : sampleTime(context, date);
                      final message =
                          (event['message'] ?? event['error_code'] ?? '—')
                              .toString();
                      final details = [
                        event['service'],
                        event['host'],
                        event['severity'] ?? event['level'],
                        event['status_code'],
                        stamp
                      ].whereType<Object>().join(' · ');
                      return ExpansionTile(
                          key: ValueKey(e.key),
                          dense: true,
                          initiallyExpanded: expanded.contains(e.key),
                          onExpansionChanged: (open) => setState(() {
                                if (open) {
                                  expanded.add(e.key);
                                } else {
                                  expanded.remove(e.key);
                                }
                              }),
                          title: expanded.contains(e.key)
                              ? SelectableText(message)
                              : Text(message,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(details,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          children: [
                            Align(
                                alignment: Alignment.centerLeft,
                                child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 0, 16, 14),
                                    child: SelectableText([
                                      'ID ${row["id"]}',
                                      event['error_code'],
                                      event['request_id']
                                    ].whereType<Object>().join(' · '))))
                          ]);
                    })))
    ]);
  }
}
