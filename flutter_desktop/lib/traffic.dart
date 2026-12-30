import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'desktop_icon.dart';
import 'desktop_theme.dart';
import 'session.dart';

typedef TrafficMetric = ({String key, int count});
typedef TrafficSlowMetric = ({String key, double averageTime});
typedef TrafficSnapshot = ({
  String? sampledAt,
  int totalRequests,
  double averageRequestTime,
  double errorRate,
  List<TrafficMetric> topMethods,
  List<TrafficMetric> topStatusCodes,
  List<TrafficMetric> topDomains,
  List<TrafficMetric> topOperatingSystems,
  List<TrafficMetric> topBrowsers,
  List<TrafficMetric> requestsOverTime,
  List<TrafficMetric> topErrorPaths,
  List<TrafficSlowMetric> topSlowPaths,
  List<TrafficMetric> topPaths,
});

class TrafficPane extends StatefulWidget {
  const TrafficPane(
      {super.key, required this.session, this.deferInitialLoad = false});
  final DesktopSession session;
  final bool deferInitialLoad;

  static TrafficSnapshot parse(Object? value) => _parseSnapshot(value);

  @override
  State<TrafficPane> createState() => _TrafficPaneState();
}

class _TrafficPaneState extends State<TrafficPane> {
  List<String> domains = const [];
  String selectedDomain = '';
  TrafficSnapshot? metrics;
  Map<String, dynamic>? latest;
  String status = 'Traffic overview has not been loaded.';
  String error = '';
  DateTime? lastUpdated;
  bool loading = false;
  bool active = false;
  bool showHourly = false;
  int generation = 0;
  Timer? refreshTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.valuesOf(context).enabled;
    if (next == active) return;
    active = next;
    if (active && !widget.deferInitialLoad) {
      refresh();
    }
    if (active) {
      refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!loading) refresh();
      });
    } else {
      refreshTimer?.cancel();
      refreshTimer = null;
      generation++;
      loading = false;
    }
  }

  @override
  void didUpdateWidget(covariant TrafficPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      generation++;
      metrics = null;
      domains = const [];
      latest = null;
      if (active) refresh();
    }
  }

  @override
  void dispose() {
    generation++;
    refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    if (!active || loading) return;
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      Future<Object?> capture(Future<Object?> request) async {
        try {
          return await request;
        } catch (error) {
          return _TrafficRequestFailure(error);
        }
      }

      final results = await Future.wait<Object?>([
        capture(widget.session.getJson('traffic/domains')),
        capture(widget.session.getJson('traffic/metrics', query: {
          if (selectedDomain.isNotEmpty) 'domain': selectedDomain
        })),
        capture(widget.session.getJson('traffic/records', query: {
          'page': '1',
          'limit': '12',
          if (selectedDomain.isNotEmpty) 'domain': selectedDomain
        })),
      ]);
      if (!mounted || ticket != generation || !active) return;
      setState(() {
        final failures = <String>[];
        try {
          domains = _parseDomains(_unwrap(results[0]));
        } catch (_) {
          failures.add('Domains could not be loaded.');
        }
        try {
          metrics = _parseSnapshot(_unwrap(results[1]));
        } catch (_) {
          failures.add('Statistics could not be loaded.');
        }
        try {
          latest = _parseLatestRecord(_unwrap(results[2]));
        } catch (_) {
          failures.add('Latest request could not be loaded.');
        }
        error = failures.isEmpty ? '' : failures.join(' ');
        status = failures.isEmpty
            ? 'Loaded traffic statistics and latest request.'
            : 'Could not refresh traffic: ${failures.join(' ')}';
        if (failures.isEmpty) lastUpdated = DateTime.now();
        loading = false;
      });
    } catch (e) {
      if (!mounted || ticket != generation) return;
      setState(() {
        error = e is SessionFailure && (e.status == 401 || e.status == 403)
            ? 'Sign in with an account allowed to view traffic.'
            : 'Could not refresh traffic. Refresh to try again.';
        status = error;
        loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    final data = metrics;
    return CustomScrollView(slivers: [
      SliverPadding(
        padding: const EdgeInsets.all(24),
        sliver: SliverList(
          delegate: SliverChildListDelegate([
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 190, maxWidth: 360),
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: selectedDomain,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('All domains')),
                      for (final domain in domains)
                        DropdownMenuItem(value: domain, child: Text(domain)),
                    ],
                    onChanged: loading
                        ? null
                        : (value) {
                            if (value == null || value == selectedDomain) return;
                            setState(() => selectedDomain = value);
                            refresh();
                          },
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: loading ? null : refresh,
                  icon: loading
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const DesktopIcon(Icons.refresh, size: 16),
                  label: Text(loading ? 'Loading' : 'Refresh'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(status,
                style: TextStyle(
                    color: error.isNotEmpty
                        ? theme.danger
                        : theme.textSecondary,
                    fontSize: 12)),
            Text(
              lastUpdated == null
                  ? 'Refreshes every 30 seconds while open.'
                  : 'Updated ${TimeOfDay.fromDateTime(lastUpdated!).format(context)} · refreshes every 30 seconds while open.',
              style: TextStyle(color: theme.textSecondary, fontSize: 11),
            ),
            const SizedBox(height: 14),
            if (data == null)
              _panel(theme, loading ? 'Loading traffic overview' : 'Traffic statistics unavailable',
                  loading
                      ? 'Fetching request statistics and the latest request.'
                      : 'Refresh to load request volume, response time, routes, and errors.')
            else ...[
              _summary(theme, data),
              if (selectedDomain.isNotEmpty) ...[
                const SizedBox(height: 12),
                _hourly(theme, data.requestsOverTime),
              ],
              const SizedBox(height: 12),
              LayoutBuilder(builder: (context, constraints) {
                final columns = constraints.maxWidth >= 850 ? 2 : 1;
                final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
                final groups = <Widget>[
                  _metricList(theme, 'Methods', data.topMethods),
                  _metricList(theme, 'Status codes', data.topStatusCodes),
                  if (selectedDomain.isEmpty)
                    _metricList(theme, 'Domains', data.topDomains),
                  _slowList(theme, data.topSlowPaths),
                  _metricList(theme, 'Operating systems', data.topOperatingSystems),
                  _metricList(theme, 'Browsers', data.topBrowsers),
                  _metricList(theme, 'Top paths', data.topPaths),
                  _metricList(theme, 'Top error paths', data.topErrorPaths),
                ];
                return Wrap(spacing: 12, runSpacing: 12,
                    children: [for (final group in groups) SizedBox(width: width, child: group)]);
              }),
            ],
          ]),
        ),
      ),
    ]);
  }

  Widget _summary(DesktopTheme theme, TrafficSnapshot data) {
    final errorPercent = (data.errorRate * 1000).round() / 10;
    final latestMethod = latest?['method'] as String?;
    final latestStatus = latest?['status'];
    final latestDomain = latest?['domain'] as String?;
    final latestPath = latest?['path'] as String?;
    return _group(theme, 'Traffic summary', data.sampledAt == null
        ? 'Request volume, response times, routes, and errors'
        : 'Statistics sampled ${data.sampledAt}', [
      _lane(theme, 'Latest request', latestMethod == null ? 'No requests' : '$latestMethod · $latestStatus',
          latestDomain == null ? null : '$latestDomain${latestPath ?? ''}',
          warning: latestStatus is num && latestStatus >= 500),
      _lane(theme, 'Busiest route', data.topPaths.isEmpty ? 'No requests' : data.topPaths.first.key,
          data.topPaths.isEmpty ? null : '${data.topPaths.first.count} requests',
          footer: selectedDomain.isEmpty ? (data.topDomains.firstOrNull?.key ?? 'All domains') : selectedDomain),
      _lane(theme, 'Response time', data.totalRequests == 0 ? 'No requests' : '${data.averageRequestTime.toStringAsFixed(1)} ms',
          '${data.totalRequests} tracked requests', warning: data.averageRequestTime > 1000),
      _lane(theme, 'Errors', '${errorPercent.toStringAsFixed(1)}%',
          data.topErrorPaths.firstOrNull?.key, footer: '4xx/5xx share', warning: errorPercent > 5),
    ]);
  }

  Widget _hourly(DesktopTheme theme, List<TrafficMetric> values) => _group(
      theme, 'Requests over time', 'Hourly traffic for the selected domain', [
        if (values.isEmpty)
          Text('No hourly observations recorded.', style: TextStyle(color: theme.textSecondary, fontSize: 12))
        else ...[
          SizedBox(
            height: 110,
            child: CustomPaint(
              painter: _TrafficChart(values, theme.accent),
              child: const SizedBox.expand(),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => showHourly = !showHourly),
              child: Text(showHourly ? 'Hide hourly values' : 'Show hourly values'),
            ),
          ),
          if (showHourly)
            for (final item in values)
              _metricRow(theme, item.key, '${item.count} requests'),
        ],
      ]);

  Widget _metricList(DesktopTheme theme, String title, List<TrafficMetric> values) =>
      _group(theme, title, '', values.isEmpty
          ? [Text('No recorded breakdown.', style: TextStyle(color: theme.textSecondary, fontSize: 11))]
          : [for (final item in values.take(10)) _metricRow(theme, item.key, '${item.count}')]);

  Widget _slowList(DesktopTheme theme, List<TrafficSlowMetric> values) =>
      _group(theme, 'Top slow paths', 'Average response time', values.isEmpty
          ? [Text('No recorded slow paths.', style: TextStyle(color: theme.textSecondary, fontSize: 11))]
          : [for (final item in values.take(10)) _metricRow(theme, item.key, '${item.averageTime.toStringAsFixed(1)} ms')]);

  Widget _metricRow(DesktopTheme theme, String key, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(key, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.text, fontSize: 11, fontFamily: 'monospace'))),
          const SizedBox(width: 8),
          Text(value, style: TextStyle(color: theme.textSecondary, fontSize: 11, fontFamily: 'monospace')),
        ]),
      );

  Widget _lane(DesktopTheme theme, String title, String value, String? detail,
      {String? footer, bool warning = false}) => Container(
        constraints: const BoxConstraints(minHeight: 82),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: theme.card, borderRadius: BorderRadius.circular(9)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(color: theme.textSecondary, fontSize: 11)),
          Text(value, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: warning ? theme.danger : theme.text, fontSize: 13, fontWeight: FontWeight.w600)),
          if (detail != null) Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.textSecondary, fontSize: 10)),
          if (footer != null) Text(footer, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.textSecondary, fontSize: 10)),
        ]),
      );

  Widget _panel(DesktopTheme theme, String title, String message) => _group(
      theme, title, '', [Text(message, style: TextStyle(color: theme.textSecondary, fontSize: 12))]);

  Widget _group(DesktopTheme theme, String title, String subtitle, List<Widget> children) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: theme.surface, border: Border.all(color: theme.divider), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(color: theme.text, fontSize: 14, fontWeight: FontWeight.w600)),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(subtitle, style: TextStyle(color: theme.textSecondary, fontSize: 11)),
          ],
          const SizedBox(height: 10),
          ...children,
        ]),
      );
}

class _TrafficRequestFailure {
  const _TrafficRequestFailure(this.error);
  final Object error;
}

Object? _unwrap(Object? value) {
  if (value is _TrafficRequestFailure) throw value.error;
  return value;
}

List<String> _parseDomains(Object? value) {
  if (value is! Map || value['domains'] is! List) throw const FormatException('Invalid traffic domains response.');
  final rows = value['domains'] as List;
  if (rows.length > 50 || rows.any((row) => row is! String || row.isEmpty || row.length > 253 || RegExp(r'[/?#\\\s]').hasMatch(row))) {
    throw const FormatException('Invalid traffic domains response.');
  }
  return rows.cast<String>().toSet().toList()..sort();
}

TrafficSnapshot _parseSnapshot(Object? value) {
  if (value is! Map) throw const FormatException('Invalid traffic metrics response.');
  int integer(Object? raw, String field) {
    final number = raw is num ? raw : num.tryParse(raw is String ? raw : '');
    if (number == null || !number.isFinite || number < 0 || number > 9007199254740991 || number % 1 != 0) {
      throw FormatException('Invalid traffic $field.');
    }
    return number.toInt();
  }
  double decimal(Object? raw, String field) {
    final number = raw is num ? raw.toDouble() : double.tryParse(raw is String ? raw : '');
    if (number == null || !number.isFinite || number < 0 || number > 9007199254740991) throw FormatException('Invalid traffic $field.');
    return number;
  }
  List<TrafficMetric> group(String field, {bool dateKeys = false}) {
    final raw = value[field];
    if (raw is! List || raw.length > 100) throw FormatException('Invalid traffic $field.');
    return raw.map((row) {
      if (row is! Map || row['key'] is! String || (row['key'] as String).isEmpty || (row['key'] as String).length > 4096) throw FormatException('Invalid traffic $field row.');
      final key = row['key'] as String;
      if (dateKeys && DateTime.tryParse(key) == null) throw const FormatException('Invalid traffic trend timestamp.');
      return (key: key, count: integer(row['count'], field));
    }).toList(growable: false);
  }
  final total = integer(value['total_requests'], 'request count');
  final average = decimal(value['avg_request_time'], 'response time');
  final errorRate = decimal(value['error_rate'], 'error rate');
  if (errorRate > 1 || (value['sampled_at'] != null && (value['sampled_at'] is! String || DateTime.tryParse(value['sampled_at'] as String) == null))) throw const FormatException('Invalid traffic summary values.');
  final rawSlow = value['top_slow_paths'];
  if (rawSlow is! List || rawSlow.length > 100) throw const FormatException('Invalid traffic slow paths.');
  final slow = rawSlow.map((row) {
    if (row is! Map || row['key'] is! String || (row['key'] as String).isEmpty || (row['key'] as String).length > 4096) throw const FormatException('Invalid traffic slow path.');
    return (key: row['key'] as String, averageTime: decimal(row['avg_time'], 'slow path time'));
  }).toList(growable: false);
  return (
    sampledAt: value['sampled_at'] as String?,
    totalRequests: total,
    averageRequestTime: average,
    errorRate: errorRate,
    topMethods: group('top_methods'),
    topStatusCodes: group('top_status_codes'),
    topDomains: group('top_domains'),
    topOperatingSystems: group('top_os'),
    topBrowsers: group('top_browsers'),
    requestsOverTime: group('requests_over_time', dateKeys: true),
    topErrorPaths: group('top_error_paths'),
    topSlowPaths: slow,
    topPaths: group('top_paths'),
  );
}

Map<String, dynamic>? _parseLatestRecord(Object? value) {
  if (value is! Map || value['result'] is! List || value['total'] is! int || (value['total'] as int) < 0) throw const FormatException('Invalid latest traffic response.');
  final rows = value['result'] as List;
  if (rows.length > 12) throw const FormatException('Invalid latest traffic response.');
  if (rows.isEmpty) return null;
  final row = rows.first;
  final rawId = row is Map ? row['id'] : null;
  final id = rawId is String
      ? rawId
      : rawId is int && rawId > 0
          ? rawId.toString()
          : '';
  final rawRequestTime = row is Map ? row['request_time'] : null;
  final requestTime = rawRequestTime is num
      ? rawRequestTime.toDouble()
      : double.tryParse(rawRequestTime is String ? rawRequestTime : '');
  final rawStatus = row is Map ? row['status'] : null;
  final recordStatus = rawStatus is num
      ? rawStatus
      : num.tryParse(rawStatus is String ? rawStatus : '');
  if (row is! Map ||
      !RegExp(r'^[1-9][0-9]{0,29}$').hasMatch(id) ||
      row['method'] is! String || (row['method'] as String).length > 20 ||
      row['domain'] is! String || (row['domain'] as String).length > 253 ||
      row['path'] is! String || (row['path'] as String).length > 4096 ||
      row['referer'] is! String || (row['referer'] as String).length > 4096 ||
      row['user_agent'] is! String || (row['user_agent'] as String).length > 2048 ||
      requestTime == null ||
      !requestTime.isFinite ||
      requestTime < 0 ||
      recordStatus == null ||
      !recordStatus.isFinite ||
      recordStatus % 1 != 0 ||
      recordStatus < 0 ||
      recordStatus > 599 ||
      row['timestamp'] is! String ||
      DateTime.tryParse(row['timestamp'] as String) == null ||
      row['country_iso'] != null &&
          row['country_iso'] != '' &&
          (row['country_iso'] is! String ||
              !RegExp(r'^[A-Za-z]{2}$')
                  .hasMatch(row['country_iso'] as String))) {
    throw const FormatException('Invalid latest traffic record.');
  }
  return Map<String, dynamic>.from(row);
}

class _TrafficChart extends CustomPainter {
  const _TrafficChart(this.values, this.color);
  final List<TrafficMetric> values;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final maxValue = values.map((e) => e.count).fold<int>(1, (a, b) => a > b ? a : b);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = values.length < 2 ? size.width / 2 : size.width * i / (values.length - 1);
      final y = size.height - size.height * values[i].count / maxValue;
      if (i == 0) { path.moveTo(x, y); } else { path.lineTo(x, y); }
    }
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
  }
  @override
  bool shouldRepaint(covariant _TrafficChart oldDelegate) => oldDelegate.values != values || oldDelegate.color != color;
}
