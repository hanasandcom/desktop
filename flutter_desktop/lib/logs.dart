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
  Timer? analyticsTimer;
  final expanded = <String>{};
  String term = '';
  String? cursor;
  bool busy = false, failed = false, visible = false;
  bool analyticsBusy = false;
  bool showingTotalCounts = false;
  Map? searchStats, serviceSummary, throughputMetrics;
  String? summaryError, throughputError;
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
    analyticsTimer?.cancel();
    generation++;
    busy = false;
    if (active) {
      load(background: true);
      refreshAnalytics();
      analyticsTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        if (active) refreshAnalytics();
      });
    }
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
    analyticsTimer?.cancel();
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
    searchStats = null;
    term = search.text.trim();
    feed = next;
    if (scroll.hasClients) scroll.jumpTo(0);
    load();
    refreshAnalytics();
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
          if (!errors) 'stats': '1',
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
      if (!errors) searchStats = response;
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

  Future<void> refreshAnalytics() async {
    if (!active || analyticsBusy) return;
    analyticsBusy = true;
    try {
      Future<(Map?, String?)> loadSummary() async {
        try {
          final value = _validatedSummary(
              await widget.session.getJson('logs/services/summary'));
          return (value, null);
        } catch (_) {
          return (null, 'Most active service counts are temporarily unavailable.');
        }
      }

      Future<(Map?, String?)> loadMetrics() async {
        try {
          final value = _validatedMetrics(
              await widget.session.getPublicLogsMetrics());
          return (value, null);
        } catch (_) {
          return (null, 'Throughput metrics are temporarily unavailable.');
        }
      }

      final results = await Future.wait<(Map?, String?)>([
        loadSummary(),
        loadMetrics(),
      ]);
      if (mounted && active) {
        setState(() {
          if (results[0].$1 != null) serviceSummary = results[0].$1;
          summaryError = results[0].$2;
          if (results[1].$1 != null) throughputMetrics = results[1].$1;
          throughputError = results[1].$2;
        });
      }
    } finally {
      analyticsBusy = false;
    }
  }

  Map _validatedSummary(Object? value) {
    if (value is! Map) throw const FormatException();
    for (final scopeName in const ['last_24h', 'total']) {
      final scope = value[scopeName];
      if (scope is! Map || scope['services'] is! List || scope['severities'] is! Map) {
        throw const FormatException();
      }
      final services = scope['services'] as List;
      final severities = scope['severities'] as Map;
      if (services.length > 10 || services.any((row) => row is! Map || row['service'] is! String || row['count'] is! int || row['count'] < 0) ||
          severities.values.any((count) => count is! int || count < 0)) {
        throw const FormatException();
      }
    }
    return value;
  }

  Map _validatedMetrics(Object? value) {
    if (value is! Map || value['current'] is! Map || value['history'] is! List) {
      throw const FormatException();
    }
    final current = value['current'] as Map;
    final history = value['history'] as List;
    const rates = ['pps', 'eps', 'historical_eps', 'npps'];
    if (history.length > 300 || current['remaining'] is! int || current['remaining'] < 0 ||
        rates.any((key) => current[key] is! num || !(current[key] as num).isFinite || current[key] < 0) ||
        history.any((row) => row is! Map || row['sampled_at'] is! String || row['remaining'] is! int || rates.any((key) => row[key] is! num || !(row[key] as num).isFinite || row[key] < 0))) {
      throw const FormatException();
    }
    return value;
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
                        tooltip: MaterialLocalizations.of(context)
                            .refreshIndicatorSemanticLabel,
                        onPressed: busy
                            ? null
                            : () {
                                load();
                                refreshAnalytics();
                              },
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
      Expanded(
          child: Scrollbar(
              controller: scroll,
              child: entries.isEmpty
                  ? SingleChildScrollView(
                      controller: scroll,
                      child: Column(children: [
                        _analyticsPanel(context, style),
                        SizedBox(
                            height: 160,
                            child: Center(
                                child: Text(
                                    busy || failed
                                        ? ''
                                        : context.tr('No events',
                                            'Ingen hendelser', 'Sin eventos')))),
                      ]),
                    )
                  : ListView.builder(
                      controller: scroll,
                      itemCount: entries.length + 1,
                      itemBuilder: (context, i) {
                        if (i == 0) return _analyticsPanel(context, style);
                        final e = entries[i - 1];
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

  Widget _analyticsPanel(BuildContext context, DesktopStyle style) {
    final page = searchStats;
    final countRows = page?['counts'] is List
        ? (page!['counts'] as List).whereType<Map>().toList()
        : const <Map>[];
    final processing = page?['processing'] is Map ? page!['processing'] as Map : null;
    final summary = serviceSummary;
    final scopeName = 'last_24h';
    final scope = summary?[scopeName] is Map ? summary![scopeName] as Map : null;
    final services = scope?['services'] is List
        ? (scope!['services'] as List).whereType<Map>().toList()
        : const <Map>[];
    final selectedScope = summary?[showingTotalCounts ? 'total' : 'last_24h'] is Map
        ? summary![showingTotalCounts ? 'total' : 'last_24h'] as Map
        : null;
    final selectedServices = selectedScope?['services'] is List
        ? (selectedScope!['services'] as List).whereType<Map>().toList()
        : services;
    final severityCounts = selectedScope?['severities'] is Map
        ? selectedScope!['severities'] as Map
        : null;
    final current = throughputMetrics?['current'] is Map
        ? throughputMetrics!['current'] as Map
        : null;
    final history = throughputMetrics?['history'] is List
        ? (throughputMetrics!['history'] as List).whereType<Map>().toList()
        : const <Map>[];
    final panel = desktopGroup(context, 'Log analytics', Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Expanded(child: Text('Severity counts')),
          TextButton(
              onPressed: () => setState(() => showingTotalCounts = false),
              child: Text('24 hours', style: style.secondary.copyWith(
                  color: showingTotalCounts ? style.muted : style.theme.accent))),
          TextButton(
              onPressed: () => setState(() => showingTotalCounts = true),
              child: Text('Total', style: style.secondary.copyWith(
                  color: showingTotalCounts ? style.theme.accent : style.muted))),
        ]),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final severity in const ['low', 'medium', 'high', 'critical'])
            _metricPill(context, style, severity,
                (showingTotalCounts
                        ? (severityCounts == null
                            ? null
                            : severityCounts[severity])
                        : countRows.firstWhere(
                            (row) => row['severity'] == severity,
                            orElse: () => const {'count': '—'})['count'])
                    ?.toString() ?? '—'),
        ]),
        if (processing != null &&
            processing['catchup'] is Map &&
            (processing['catchup'] as Map)['remaining'] is int &&
            (processing['catchup'] as Map)['remaining'] > 1000) ...[
          const SizedBox(height: 10),
          Text('Log processing lag · ${(processing['catchup'] as Map)['remaining']} logs remain', style: style.secondary),
        ] else if (processing == null && page != null) ...[
          const SizedBox(height: 10),
          Text('Log processor status unavailable', style: style.secondary),
        ] else if (processing?['last_error'] is String &&
            (processing!['last_error'] as String).isNotEmpty &&
            !(processing['last_error'] as String)
                .endsWith('Waiting for active log writes; will retry.')) ...[
          const SizedBox(height: 10),
          Text('Log processor delayed · ${processing['last_error']}',
              style: style.secondary),
        ],
        if (current != null) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 16, runSpacing: 8, children: [
            for (final metric in const [
              ('pps', 'Events checked / sec'),
              ('eps', 'Incoming / sec'),
              ('historical_eps', 'Backlog / sec'),
              ('remaining', 'Logs remaining'),
            ])
              _metricPill(context, style, metric.$2, '${current[metric.$1] ?? '—'}'),
          ]),
          for (final metric in const [
            ('eps', 'Incoming logs / sec'),
            ('pps', 'Checked events / sec'),
            ('npps', 'Backlog / sec'),
          ])
            if (history.isNotEmpty &&
                history.every((row) => row[metric.$1] is num)) ...[
              const SizedBox(height: 8),
              Text(metric.$2, style: style.secondary),
              _LogRateChart(
                  [for (final row in history) (row[metric.$1] as num).toDouble()],
                  style.theme.accent),
            ],
        ] else if (throughputError != null) ...[
          const SizedBox(height: 10),
          Text(throughputError!, style: style.secondary),
        ],
        if (selectedServices.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Most active services · ${showingTotalCounts ? 'total' : '24 hours'}', style: style.secondary),
          for (final service in selectedServices.take(10))
            Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  Expanded(child: Text('${service['service']}', style: style.secondary)),
                  Text('${service['count']}', style: style.secondary.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                ])),
        ] else if (summaryError != null) ...[
          const SizedBox(height: 8),
          Text(summaryError!, style: style.secondary),
        ],
        if (analyticsBusy && page == null) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(minHeight: 2),
        ],
      ],
    ));
    return Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 12), child: panel);
  }

  Widget _metricPill(
      BuildContext context, DesktopStyle style, String title, String value) {
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
            color: style.colors.surfaceContainerLow,
            border: Border.all(color: style.rule),
            borderRadius: DesktopStyle.radius),
        child: Text('$title  $value', style: style.secondary));
  }
}

class _LogRateChart extends StatelessWidget {
  const _LogRateChart(this.values, this.accent);
  final List<double> values;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) {
      return const SizedBox(
          height: 120,
          child: Center(child: Text('Collecting throughput samples…')));
    }
    return SizedBox(
        height: 120,
        width: double.infinity,
        child: CustomPaint(painter: _LogRatePainter(values, accent)));
  }
}

class _LogRatePainter extends CustomPainter {
  const _LogRatePainter(this.values, this.accent);
  final List<double> values;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;
    final peak = values.fold<double>(1, (max, value) => value > max ? value : max);
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(
            values.length == 1 ? size.width / 2 : size.width * i / (values.length - 1),
            size.height - size.height * values[i] / peak),
    ];
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      line.lineTo(point.dx, point.dy);
    }
    final area = Path()
      ..moveTo(points.first.dx, size.height)
      ..lineTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      area.lineTo(point.dx, point.dy);
    }
    area
      ..lineTo(points.last.dx, size.height)
      ..close();
    canvas.drawPath(
        area,
        Paint()
          ..color = accent.withValues(alpha: .12)
          ..style = PaintingStyle.fill);
    canvas.drawPath(
        line,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(covariant _LogRatePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.accent != accent;
}
