import 'activity_bars.dart';
import 'desktop_icon.dart';
import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'destinations.dart';
import 'session.dart';
import 'desktop_style.dart';
import 'inventory/sample_time.dart';

// Mirrors organizationPagePolicy. Every read still requires server authorization.
const logsOrganization = '3e735e7b-4d7f-444d-9806-231fa26cfcec';

class LogPane extends StatefulWidget {
  const LogPane(
      {super.key, required this.session, this.initialFeed = LogFeed.search});
  final DesktopSession session;
  final LogFeed initialFeed;
  @override
  State<LogPane> createState() => _LogPaneState();
}

enum LogFeed {
  search,
  realtime,
  errors;

  static LogFeed? fromPath(String query) =>
      switch (Destination.normalize(query)) {
        'logs/realtime' => realtime,
        'logs/errors' => errors,
        'logs/search' => search,
        _ => null
      };
}

class _LogPaneState extends State<LogPane> with WidgetsBindingObserver {
  final search = TextEditingController();
  final scroll = ScrollController();
  late LogFeed feed = widget.initialFeed;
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
    scroll.addListener(more);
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
    if (active) load(background: true);
  }

  void more() {
    if (mounted &&
        active &&
        !busy &&
        !failed &&
        cursor != null &&
        scroll.hasClients &&
        scroll.position.extentAfter < 140) {
      load(older: true);
    }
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

  void reset(LogFeed next) {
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

  Future<void> load({bool older = false, bool background = false}) async {
    if (!active || busy) return;
    timer?.cancel();
    final request = ++generation;
    final errors = feed == LogFeed.errors;
    final live = feed == LogFeed.realtime;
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
          // realtime=1 on the server is a high/critical severity filter.
          if (older && cursor != null) 'cursor': cursor!,
        }
      });
      if (request != generation) return;
      final data = (response as Map)[errors ? 'errors' : 'rows'] as List;
      final page = <String, Map>{};
      // Validate before replacing the last good page. A malformed response
      // must not look like an empty feed or the end of pagination.
      for (final row in data) {
        if (row is! Map || (!errors && row['normalized'] is! Map)) {
          throw const FormatException();
        }
        final id = row['id'];
        if (id is! int && (id is! String || id.trim().isEmpty)) {
          throw const FormatException();
        }
        final key = "${row['source'] ?? ''}:$id";
        if (page.containsKey(key)) throw const FormatException();
        page[key] = row;
      }
      final next = response['next_cursor'];
      if (next != null &&
          (next is! String ||
              utf8.encode(next).length > 2048 ||
              RegExp(r'[\x00-\x1f\x7f]').hasMatch(next))) {
        throw const FormatException();
      }
      // Revalidate access on return without displacing a reader in history.
      if (background &&
          rows.isNotEmpty &&
          scroll.hasClients &&
          scroll.offset > 0) return;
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
        if (!failed && cursor != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && request == generation) more();
          });
        }
        if (live && active && !failed) {
          timer =
              Timer(const Duration(seconds: 10), () => load(background: true));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.session.organization != logsOrganization)
      return const SizedBox.shrink();
    final style = DesktopStyle(context);
    final labels = [
      context.tr('Events', 'Hendelser', 'Eventos'),
      context.tr('Realtime', 'Sanntid', 'Tiempo real'),
      context.tr('Errors', 'Feil', 'Errores')
    ];
    final entries = rows.entries.toList();
    return Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: SizedBox(
              height: 34,
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MenuAnchor(
                        style: MenuStyle(
                            backgroundColor: WidgetStatePropertyAll(
                                style.colors.surfaceContainerLow),
                            side: WidgetStatePropertyAll(
                                BorderSide(color: style.rule)),
                            shape: const WidgetStatePropertyAll(
                                RoundedRectangleBorder(
                                    borderRadius: DesktopStyle.radius))),
                        menuChildren: [
                          for (final item in LogFeed.values)
                            MenuItemButton(
                                leadingIcon: SizedBox(
                                    width: 16,
                                    child: item == feed
                                        ? const DesktopIcon(Icons.check,
                                            size: 15)
                                        : null),
                                onPressed: () {
                                  if (item != feed) reset(item);
                                },
                                child: Text(labels[item.index],
                                    style: DesktopStyle.label))
                        ],
                        builder: (context, controller, _) => TextButton(
                            style: style.button,
                            onPressed: () => controller.isOpen
                                ? controller.close()
                                : controller.open(),
                            child: Row(children: [
                              Text(labels[feed.index]),
                              const SizedBox(width: 9),
                              DesktopIcon(Icons.unfold_more_rounded,
                                  size: 15, color: style.muted)
                            ]))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: TextField(
                            controller: search,
                            onSubmitted: (_) => reset(feed),
                            style: DesktopStyle.label,
                            textAlignVertical: TextAlignVertical.center,
                            decoration: style.search(context.tr('Search logs',
                                'Søk i logger', 'Buscar registros')))),
                    const SizedBox(width: 8),
                    IconButton(
                        tooltip: context.tr('Log analytics', 'Logganalyse',
                            'Análisis de registros'),
                        onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => _LogMetrics(widget.session)),
                        style: style.button,
                        icon: DesktopIcon(Icons.bar_chart,
                            size: 17, color: style.muted)),
                    IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .refreshIndicatorSemanticLabel,
                        onPressed: busy ? null : () => load(),
                        style: style.button,
                        icon: DesktopIcon(Icons.refresh_rounded,
                            size: 17, color: style.muted))
                  ]))),
      Divider(height: 1, thickness: .5, color: style.rule),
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
                    itemCount: entries.length,
                    itemBuilder: (context, i) {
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
                      ].whereType<Object>().join(' · ');
                      final open = expanded.contains(e.key);
                      return Material(
                          key: ValueKey(e.key),
                          color: open
                              ? style.colors.surfaceContainerLow
                              : Colors.transparent,
                          child: InkWell(
                              hoverColor: style.theme.accentSoft,
                              onTap: () => setState(() {
                                    if (open) {
                                      expanded.remove(e.key);
                                    } else {
                                      expanded.add(e.key);
                                    }
                                  }),
                              child: Container(
                                  margin: const EdgeInsets.symmetric(
                                      horizontal: 18),
                                  decoration: BoxDecoration(
                                      border: Border(
                                          bottom: BorderSide(
                                              color: style.rule, width: .5))),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 11),
                                  child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                            padding: const EdgeInsets.only(
                                                top: 1, right: 7),
                                            child: DesktopIcon(
                                                open
                                                    ? Icons
                                                        .keyboard_arrow_down_rounded
                                                    : Icons
                                                        .keyboard_arrow_right_rounded,
                                                size: 16,
                                                color: style.muted)),
                                        Expanded(
                                            child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                              if (open)
                                                SelectableText(message,
                                                    style: DesktopStyle.label)
                                              else
                                                Text(message,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: DesktopStyle.label),
                                              if (details.isNotEmpty) ...[
                                                const SizedBox(height: 3),
                                                Text(details,
                                                    style: style.secondary,
                                                    maxLines: open ? null : 1,
                                                    overflow: open
                                                        ? null
                                                        : TextOverflow.ellipsis)
                                              ],
                                              if (open) ...[
                                                const SizedBox(height: 6),
                                                SelectableText(
                                                    [
                                                      'ID ${row["id"]}',
                                                      event['error_code'],
                                                      event['request_id']
                                                    ]
                                                        .whereType<Object>()
                                                        .join(' · '),
                                                    style: style.secondary)
                                              ]
                                            ])),
                                        const SizedBox(width: 12),
                                        Text(stamp,
                                            style: style.secondary.copyWith(
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures()
                                                ]))
                                      ]))));
                    })))
    ]);
  }
}

class _LogMetrics extends StatefulWidget {
  const _LogMetrics(this.session);
  final DesktopSession session;
  @override
  State<_LogMetrics> createState() => _LogMetricsState();
}

class _LogMetricsState extends State<_LogMetrics> {
  Timer? timer;
  Map? metrics;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final result = await widget.session.getJson('logs/metrics');
      if (!mounted) return;
      if (result is! Map ||
          result['current'] is! Map ||
          result['history'] is! List) throw const FormatException();
      setState(() {
        metrics = result;
        failed = false;
      });
      timer = Timer(const Duration(seconds: 5), load);
    } catch (_) {
      if (mounted)
        setState(() {
          failed = true;
          metrics = null;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = metrics?['current'] as Map?;
    final points =
        (metrics?['history'] as List? ?? []).whereType<Map>().toList();
    final fields = {
      'pps': 'PPS',
      'eps': 'EPS',
      'historical_eps': 'Historical EPS',
      'npps': 'NPPS',
      'remaining': context.tr('Remaining', 'Gjenstår', 'Pendientes')
    };
    return AlertDialog(
        scrollable: true,
        title: Row(children: [
          Expanded(
              child: Text(context.tr(
                  'Log analytics', 'Logganalyse', 'Análisis de registros'))),
          const CloseButton()
        ]),
        content: SizedBox(
            width: 480,
            child: failed
                ? TextButton(
                    onPressed: () {
                      setState(() => failed = false);
                      load();
                    },
                    child: Text(context.tr(
                        'Metrics unavailable. Retry',
                        'Utilgjengelig. Prøv igjen',
                        'No disponible. Reintentar')))
                : current == null
                    ? const Center(child: CircularProgressIndicator())
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        for (final field in fields.entries) ...[
                          Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(children: [
                                Expanded(child: Text(field.value)),
                                Text('${current[field.key] ?? "—"}')
                              ])),
                          if (points.isNotEmpty &&
                              const ['eps', 'pps', 'npps']
                                  .contains(field.key) &&
                              points.every((p) => p[field.key] is num))
                            ActivityBars(
                                [for (final p in points) '${p["sampled_at"]}'],
                                [for (final p in points) p[field.key] as num]),
                        ]
                      ])));
  }
}
