import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'desktop_icon.dart';
import 'desktop_theme.dart';
import 'session.dart';

class AiMetricsPane extends StatefulWidget {
  const AiMetricsPane({super.key, required this.session});
  final DesktopSession session;

  static List<Map<String, dynamic>> parseClients(Object? value) =>
      _AiMetricsPaneState.parseClients(value);

  static Map<String, dynamic>? decodeSocketEvent(Object? raw) =>
      _AiMetricsPaneState.decodeSocketEvent(raw);

  static (
    double?,
    double?,
    double?,
    int?,
    List<Map<String, dynamic>>
  ) parseEconomics(Object? value) => _AiMetricsPaneState.parseEconomics(value);

  static (List<Map<String, dynamic>>, String) parseContainers(Object? value) =>
      _AiMetricsPaneState.parseContainers(value);

  @override
  State<AiMetricsPane> createState() => _AiMetricsPaneState();
}

class _AiMetricsPaneState extends State<AiMetricsPane> {
  static const _maxRows = 512;
  List<Map<String, dynamic>> clients = const [];
  List<Map<String, dynamic>> queue = const [];
  List<Map<String, dynamic>> containers = const [];
  String containerNotice = '';
  String liveState = 'Disconnected';
  String liveError = '';
  String error = '';
  DateTime? lastRead;
  double? windowDays, p50, p95;
  int? samples;
  int? participants;
  bool loading = false;
  bool active = false;
  WebSocket? socket;
  StreamSubscription<dynamic>? socketSubscription;
  Timer? timer;
  int generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.valuesOf(context).enabled;
    if (next == active) return;
    active = next;
    if (active) {
      refresh();
      connect();
      timer = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
    } else {
      timer?.cancel();
      timer = null;
      disconnect();
      if (mounted) setState(() => liveState = 'Disconnected');
    }
  }

  @override
  void dispose() {
    generation++;
    timer?.cancel();
    disconnect();
    super.dispose();
  }

  Future<void> refresh() async {
    if (!active || loading) return;
    final request = ++generation;
    setState(() {
      loading = true;
      error = '';
    });
    final results = await Future.wait<Object?>([
      widget.session.getJson('ai/models'),
      widget.session.getWebsiteAiEconomics(),
      widget.session.getJson('docker'),
    ].map((future) async {
      try {
        return await future;
      } catch (e) {
        return _ReadFailure(e);
      }
    }));
    if (!mounted || request != generation) return;
    final errors = <String>[];
    try {
      final parsed = parseClients(results[0]);
      if (liveState != 'Connected') clients = parsed;
    } catch (e) {
      errors.add('Models: ${_message(e)}');
    }
    try {
      final parsed = parseEconomics(results[1]);
      windowDays = parsed.$1;
      p50 = parsed.$2;
      p95 = parsed.$3;
      samples = parsed.$4;
      queue = parsed.$5;
    } catch (e) {
      errors.add('Economics: ${_message(e)}');
    }
    try {
      final parsed = parseContainers(results[2]);
      containers = parsed.$1;
      containerNotice = parsed.$2;
    } catch (e) {
      errors.add('Containers: ${_message(e)}');
    }
    setState(() {
      error = errors.join('\n');
      lastRead = DateTime.now();
      loading = false;
    });
  }

  static List<Map<String, dynamic>> parseClients(Object? value) {
    if (value is _ReadFailure) throw value.error;
    if (value is! Map || value['connected'] is! List) {
      throw const FormatException('Model discovery response is invalid.');
    }
    final rows = value['connected'] as List;
    if (rows.length > _maxRows) {
      throw const FormatException('Too many AI model rows.');
    }
    return rows.map((row) {
      if (row is! Map ||
          row['name'] is! String ||
          (row['name'] as String).trim().isEmpty ||
          (row['name'] as String).length > 300) {
        throw const FormatException('Invalid AI client telemetry.');
      }
      return Map<String, dynamic>.from(row);
    }).toList(growable: false);
  }

  static (double?, double?, double?, int?, List<Map<String, dynamic>>)
      parseEconomics(Object? value) {
    if (value is _ReadFailure) throw value.error;
    if (value is! Map) throw const FormatException('Invalid economics data.');
    final reliability = value['reliability'];
    final timing = reliability is Map ? reliability['promptTiming'] : null;
    final rawQueue = reliability is Map ? reliability['queueDepth'] : null;
    if (rawQueue is! List || rawQueue.length > 10000) {
      throw const FormatException('Queue telemetry is unavailable.');
    }
    final rows = rawQueue
        .whereType<Map>()
        .map(Map<String, dynamic>.from)
        .where((row) =>
            const {'queued', 'running'}
                .contains('${row['status']}'.toLowerCase()) &&
            (_number(row['count']) ?? 0) != 0)
        .toList(growable: false);
    return (
      _number(value['windowDays']),
      timing is Map ? _number(timing['p50FirstUsefulOutputMs']) : null,
      timing is Map ? _number(timing['p95FirstUsefulOutputMs']) : null,
      timing is Map ? _integer(timing['sampleCount']) : null,
      rows,
    );
  }

  static (List<Map<String, dynamic>>, String) parseContainers(Object? value) {
    if (value is _ReadFailure) throw value.error;
    if (value is! Map) throw const FormatException('Invalid container data.');
    final nested = value['data'];
    final data = nested is Map ? nested : value;
    final rawRows = nested is List ? nested : data['containers'];
    if (rawRows is! List || rawRows.length > 10000) {
      throw const FormatException('Container telemetry is unavailable.');
    }
    final rows = rawRows
        .whereType<Map>()
        .map(Map<String, dynamic>.from)
        .where((row) =>
            RegExp(r'(^|_)ai(_|$)|model|parser|gpt', caseSensitive: false)
                .hasMatch('${row['name'] ?? ''} ${row['image'] ?? ''}'))
        .toList(growable: false);
    return (rows, '${data['unavailable_reason'] ?? ''}');
  }

  static double? _number(Object? value) {
    if (value is! num || !value.isFinite || value < 0) return null;
    return value.toDouble();
  }

  static Map<String, dynamic>? decodeSocketEvent(Object? raw) {
    final String text;
    if (raw is String) {
      if (utf8.encode(raw).length > 2 * 1024 * 1024) return null;
      text = raw;
    } else if (raw is List<int>) {
      if (raw.length > 2 * 1024 * 1024) return null;
      try {
        text = utf8.decode(raw);
      } on FormatException {
        return null;
      }
    } else {
      return null;
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map || decoded['type'] is! String) return null;
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      return null;
    }
  }

  static int? _integer(Object? value) {
    final number = _number(value);
    return number == null || number > 9007199254740991 ? null : number.toInt();
  }

  static String _message(Object error) {
    final cause = error is _ReadFailure ? error.error : error;
    if (cause is SessionFailure &&
        (cause.status == 401 || cause.status == 403)) {
      return 'AI access could not be verified. Sign in again or check access.';
    }
    return 'Telemetry is unavailable. Refresh to try again.';
  }

  Future<void> connect() async {
    if (!active || socket != null || widget.session.isVisualReview) return;
    final request = generation;
    setState(() {
      liveState = 'Connecting…';
      liveError = '';
    });
    try {
      final value = await widget.session.openChatSocket();
      if (!mounted || !active || request != generation) {
        await value.close();
        return;
      }
      socket = value;
      socketSubscription = value.listen(_consume,
          onError: (_) => _lost(), onDone: _lost, cancelOnError: true);
    } catch (_) {
      if (mounted && active) {
        setState(() {
          liveState = 'Disconnected';
          liveError =
              'Live AI telemetry could not connect. Check your sign-in and network, then retry.';
        });
      }
    }
  }

  void _consume(dynamic raw) {
    final event = decodeSocketEvent(raw);
    if (event == null) return;
    final type = event['type'] as String;
    if (type == 'snapshot' && event['clients'] is List) {
      try {
        final next = parseClients({'connected': event['clients']});
        if (mounted)
          setState(() {
            clients = next;
            participants = _integer(event['participants']);
            liveState = 'Connected';
            liveError = '';
          });
      } catch (_) {}
    } else if (type == 'update' && event['client'] is Map) {
      try {
        final row = parseClients({
          'connected': [event['client']]
        }).single;
        if (mounted)
          setState(() {
            clients = [
              ...clients.where((item) => item['name'] != row['name']),
              row
            ].take(_maxRows).toList(growable: false);
            participants = _integer(event['participants']);
            liveState = 'Connected';
            liveError = '';
          });
      } catch (_) {}
    } else if (type == 'join' || type == 'update') {
      if (mounted) {
        setState(() {
          participants = _integer(event['participants']);
          liveState = 'Connected';
        });
      }
    }
  }

  void _lost() {
    socket = null;
    socketSubscription = null;
    if (mounted && active) setState(() => liveState = 'Disconnected');
  }

  void disconnect() {
    final current = socket;
    socket = null;
    socketSubscription?.cancel();
    socketSubscription = null;
    current?.close(WebSocketStatus.goingAway);
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    final live = liveState == 'Connected';
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Row(children: [
                DesktopIcon(live ? Icons.computer_outlined : Icons.wifi_off,
                    size: 18, color: live ? theme.accent : theme.textSecondary),
                const SizedBox(width: 8),
                Text(live
                    ? (clients.isEmpty ? 'No connected clients' : 'Connected')
                    : liveState),
                if (live && participants != null && participants! > 0) ...[
                  const SizedBox(width: 10),
                  Text('$participants viewers',
                      style:
                          TextStyle(color: theme.textSecondary, fontSize: 12)),
                ],
                const Spacer(),
                if (loading)
                  const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                IconButton(
                  tooltip: live ? 'Refresh' : 'Retry',
                  onPressed: loading
                      ? null
                      : () {
                          refresh();
                          if (!live) connect();
                        },
                  icon: const DesktopIcon(Icons.refresh, size: 17),
                ),
              ]),
              if (lastRead != null)
                Text(
                    'Last HTTP read ${TimeOfDay.fromDateTime(lastRead!).format(context)}',
                    style: TextStyle(color: theme.textSecondary, fontSize: 12)),
              if (error.isNotEmpty) ...[
                const SizedBox(height: 8),
                _notice(error, theme),
              ],
              if (liveError.isNotEmpty) ...[
                const SizedBox(height: 8),
                _notice(liveError, theme),
              ],
              if (!live && clients.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                    'Live updates paused. Showing the last available readings.',
                    style: TextStyle(color: theme.textSecondary, fontSize: 12)),
              ],
              if (clients.isNotEmpty) ...[
                const SizedBox(height: 12),
                _metricGrid(theme),
                const SizedBox(height: 12),
              ],
              if (queue.isNotEmpty || p50 != null || p95 != null) ...[
                const SizedBox(height: 12),
                _card(theme, 'Response timing and queue', [
                  Text([
                    if (windowDays != null) '${windowDays!.round()} days',
                    if (p50 != null) 'P50 ${p50!.toStringAsFixed(1)} ms',
                    if (p95 != null) 'P95 ${p95!.toStringAsFixed(1)} ms',
                    if (samples != null) '$samples samples',
                  ].join(' · ')),
                  for (final row in queue)
                    Text([
                      '${row['status'] ?? ''}',
                      '${row['count'] ?? ''}',
                      '${row['lane'] ?? ''}',
                      '${row['model'] ?? ''}',
                      '${row['kind'] ?? ''}',
                    ].where((part) => part.trim().isNotEmpty).join(' · ')),
                ]),
              ],
              if (containers.isNotEmpty) ...[
                const SizedBox(height: 12),
                _card(theme, 'AI container health', [
                  if (containerNotice.isNotEmpty) Text(containerNotice),
                  for (final row in containers)
                    Text([
                      '${row['name'] ?? ''}',
                      '${row['health'] ?? row['state'] ?? ''}',
                      '${row['image'] ?? ''}',
                      '${row['status'] ?? ''}',
                    ].where((part) => part.trim().isNotEmpty).join(' · ')),
                ]),
              ],
            ]),
          ),
        ),
        if (clients.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final count =
                  (constraints.crossAxisExtent / 300).floor().clamp(1, 4);
              return SliverGrid.builder(
                itemCount: clients.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: count,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: 180),
                itemBuilder: (context, index) =>
                    _clientCard(clients[index], theme),
              );
            }),
          ),
      ],
    );
  }

  Widget _metricGrid(DesktopTheme theme) {
    double? aggregate(String field, String group) {
      if (clients.isEmpty) return null;
      final clientAverages = <double>[];
      for (final client in clients) {
        final sensors = client[group];
        if (sensors is! List || sensors.isEmpty) return null;
        final values = sensors.whereType<Map>().map((sensor) {
          final value = _number(sensor[field]);
          return field == 'load' && (value == null || value > 1) ? null : value;
        }).toList();
        if (values.isEmpty || values.any((value) => value == null)) return null;
        final loads = values.cast<double>();
        clientAverages.add(loads.reduce((a, b) => a + b) / loads.length);
      }
      return clientAverages.reduce((a, b) => a + b) / clientAverages.length;
    }

    final allLanes = clients.map((client) => client['lanes']).toList();
    final laneRows = allLanes.every((value) => value is List)
        ? allLanes.expand((value) => value as List).whereType<Map>().toList()
        : const <Map>[];
    double? laneTotal(String field) {
      if (laneRows.isEmpty) return null;
      final values = laneRows.map((row) => _number(row[field])).toList();
      if (values.any((value) => value == null)) return null;
      return values.cast<double>().fold<double>(0, (a, b) => a + b);
    }

    final metrics = <(String, String)>[
      if (aggregate('load', 'ram') case final value?)
        ('RAM load', '${(value * 100).round()}%'),
      if (aggregate('load', 'cpu') case final value?)
        ('CPU load', '${(value * 100).round()}%'),
      if (aggregate('load', 'gpu') case final value?)
        ('GPU load', '${(value * 100).round()}%'),
      if (_mean(clients.map((row) => _number((row['model'] as Map?)?['tps'])))
          case final value?)
        ('Throughput', '${value.toStringAsFixed(1)} TPS'),
      if (_sum(clients
              .map((row) => _number((row['power'] as Map?)?['totalWatts'])))
          case final value?)
        ('GPU energy', '${value.toStringAsFixed(1)} W'),
      if (_sum(clients
              .map((row) => _number((row['power'] as Map?)?['monthlyKwh'])))
          case final value?)
        ('Monthly energy', '${value.toStringAsFixed(2)} kWh'),
      if (laneTotal('activeRequests') case final active?)
        (
          'Lane capacity',
          [
            '${active.toStringAsFixed(0)} active',
            if (laneTotal('availableRequests') case final available?)
              '${available.toStringAsFixed(0)} available',
            if (laneTotal('maxRequests') case final maximum?)
              '${maximum.toStringAsFixed(0)} max',
          ].join(' · ')
        ),
    ];
    if (metrics.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 12, runSpacing: 12, children: [
      for (final metric in metrics)
        SizedBox(
            width: 176,
            child: _card(theme, metric.$1, [
              Text(metric.$2,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w600)),
            ])),
    ]);
  }

  Widget _clientCard(Map<String, dynamic> client, DesktopTheme theme) {
    final model = client['model'] is Map ? client['model'] as Map : const {};
    final sensors = ['ram', 'cpu', 'gpu'].expand((group) {
      final values = client[group];
      if (values is! List) return const <String>[];
      return values.whereType<Map>().map((value) {
        final name = '${value['name'] ?? group}';
        final rawLoad = _number(value['load']);
        final load = rawLoad != null && rawLoad <= 1 ? rawLoad : null;
        final temperature = _number(value['temperatureC']);
        final memoryUsed = _number(value['memoryUsedMb']);
        final memoryTotal = _number(value['memoryTotalMb']);
        final watts = _number(value['powerDrawWatts']);
        return [
          name,
          if (load != null) '${(load * 100).round()}%',
          if (temperature != null) '${temperature.toStringAsFixed(1)}°C',
          if (memoryUsed != null && memoryTotal != null)
            '${memoryUsed.toStringAsFixed(0)}/${memoryTotal.toStringAsFixed(0)} MB',
          if (watts != null) '${watts.toStringAsFixed(1)} W',
        ].join(' · ');
      });
    }).toList();
    final lanes = client['lanes'];
    final laneRows = lanes is List
        ? lanes
            .whereType<Map>()
            .map((lane) => [
                  '${lane['label'] ?? ''}',
                  '${lane['model'] ?? lane['gpuName'] ?? ''}',
                  if (lane['activeRequests'] != null)
                    '${lane['activeRequests']} active',
                  if (lane['queuedRequests'] != null)
                    '${lane['queuedRequests']} queued',
                  if (lane['maxRequests'] != null) '${lane['maxRequests']} max',
                  if (lane['powerDrawWatts'] != null)
                    '${lane['powerDrawWatts']} W',
                  if (lane['temperatureC'] != null) '${lane['temperatureC']}°C',
                  if (lane['memoryUsedMb'] != null &&
                      lane['memoryTotalMb'] != null)
                    '${lane['memoryUsedMb']}/${lane['memoryTotalMb']} MB',
                ].where((part) => part.trim().isNotEmpty).join(' · '))
            .toList()
        : const <String>[];
    return _card(theme, '${client['displayName'] ?? client['name']}', [
      Text(
          [
            '${client['modelId'] ?? ''}',
            '${client['profile'] ?? ''}',
            if (model['status'] != null) '${model['status']}',
            if (model['tps'] != null) '${model['tps']} TPS',
            if (model['lastError'] is String &&
                (model['lastError'] as String).isNotEmpty)
              '${model['lastError']}',
            if (model['generatedTokens'] != null)
              '${model['generatedTokens']} tokens',
            if (model['contextTokens'] != null)
              '${model['contextTokens']} context',
            if (model['contextMaxTokens'] != null)
              '${model['contextMaxTokens']} max context',
          ].where((part) => part.trim().isNotEmpty).join(' · '),
          style: TextStyle(color: theme.textSecondary, fontSize: 12)),
      for (final row in sensors)
        Text(row, style: const TextStyle(fontSize: 12)),
      for (final row in laneRows)
        Text(row, style: const TextStyle(fontSize: 12)),
    ]);
  }

  Widget _card(DesktopTheme theme, String title, List<Widget> children) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: theme.card,
            border: Border.all(color: theme.divider),
            borderRadius: BorderRadius.circular(14)),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ...children,
            ]),
      );

  Widget _notice(String text, DesktopTheme theme) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.card,
          border: Border.all(color: theme.divider),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(text, style: TextStyle(color: theme.textSecondary)),
      );

  static double? _mean(Iterable<double?> values) {
    final rows = values.whereType<double>().toList();
    return rows.isEmpty ? null : rows.reduce((a, b) => a + b) / rows.length;
  }

  static double? _sum(Iterable<double?> values) {
    final rows = values.toList(growable: false);
    if (rows.isEmpty || rows.any((value) => value == null)) return null;
    return rows.cast<double>().fold<double>(0, (sum, value) => sum + value);
  }
}

class _ReadFailure {
  const _ReadFailure(this.error);
  final Object error;
}
