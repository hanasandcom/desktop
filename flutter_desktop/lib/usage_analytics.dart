import 'activity_bars.dart';
import 'package:material_ui/material_ui.dart';

import 'desktop_icon.dart';
import 'destinations.dart';
import 'session.dart';

class UsageAnalytics extends StatefulWidget {
  const UsageAnalytics({super.key, required this.session});
  final DesktopSession session;
  @override
  State<UsageAnalytics> createState() => _UsageAnalyticsState();
}

typedef _Rows = Map<String, List<Map>>;

class _UsageAnalyticsState extends State<UsageAnalytics> {
  late Future<_Rows> request = load();
  int period = 7;
  bool platform = false;
  String? metric;

  Future<_Rows> load() async {
    final data = await widget.session.getJson('billing/subscription');
    if (data is! Map || data['quotas'] is! List || data['history'] is! List) {
      throw const FormatException('Invalid billing status');
    }
    return {
      for (final key in [
        'runs',
        'messages',
        'history',
        'hourly',
        'quotas',
        'memberUsage'
      ])
        key: List<Map>.from(data[key] ?? const [])
    };
  }

  @override
  void didUpdateWidget(UsageAnalytics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) request = load();
  }

  void refresh() => setState(() {
        request = load();
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(context.tr(
                'Usage analytics', 'Bruksanalyse', 'Análisis de uso')),
            actions: [
              IconButton(
                  onPressed: refresh,
                  tooltip: MaterialLocalizations.of(context)
                      .refreshIndicatorSemanticLabel,
                  icon: const DesktopIcon(Icons.refresh))
            ]),
        body: FutureBuilder<_Rows>(
            future: request,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done)
                return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError)
                return Center(
                    child: TextButton(
                        onPressed: refresh,
                        child: Text(context.tr(
                            'Could not load usage. Retry',
                            'Kunne ikke laste bruk. Prøv igjen',
                            'Error al cargar el uso. Reintentar'))));
              return dashboard(context, snapshot.requireData);
            }),
      );

  Widget dashboard(BuildContext context, _Rows data) {
    final tr = context.tr;
    final hourly = period == 24;
    final now = DateTime.now().toUtc();
    final end =
        DateTime.utc(now.year, now.month, now.day, hourly ? now.hour : 0);
    final dates = List.generate(
        period,
        (i) => end
            .subtract(Duration(hours: (period - 1 - i) * (hourly ? 1 : 24)))
            .toIso8601String()
            .substring(0, hourly ? 13 : 10));
    final positions = {for (final (i, d) in dates.indexed) d: i};
    final series = <String, List<int>>{};
    final conversations = <String, int>{};
    final titles = <String, String>{};
    final history = data[hourly ? 'hourly' : 'history']!;
    final keys = history.map((r) => r['key']).whereType<String>().toSet();
    final selected = keys.contains(metric) ? metric : keys.firstOrNull;
    final tokens = tr('AI tokens', 'KI-tokener', 'Tokens de IA');
    final tools = tr('Tool calls', 'Verktøykall', 'Llamadas a herramientas');
    final messages = tr(
        'Assistant messages', 'Assistentmeldinger', 'Mensajes del asistente');
    final groups = {
      tokens: <String, int>{},
      tools: <String, int>{},
      messages: <String, int>{}
    };
    int count(Object? value) =>
        value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    for (final source in ['runs', 'messages', 'activity']) {
      for (final row in source == 'activity' ? history : data[source]!) {
        final raw = row[hourly && source != 'activity' ? 'hour' : 'day'];
        if (raw is! String || raw.length < dates.first.length) continue;
        final index = positions[raw.substring(0, dates.first.length)];
        if (index == null) continue;
        void add(String name, int amount) {
          final points = series.putIfAbsent(name, () => List.filled(period, 0));
          points[index] += amount;
          if (source == 'activity') return;
          final label = row[platform ? 'platform' : 'model'];
          final group = label is String && label.isNotEmpty ? label : 'Unknown';
          groups[name]!
              .update(group, (n) => n + amount, ifAbsent: () => amount);
        }

        if (source == 'runs') {
          final n = count(row['input']) + count(row['output']);
          add(tokens, n);
          add(tools, count(row['tools']));
          final id = row['chat'];
          if (id is String && id.isNotEmpty) {
            conversations.update(id, (v) => v + n, ifAbsent: () => n);
            titles[id] = row['title']?.toString() ?? id;
          }
        } else if (source == 'messages') {
          add(messages, count(row['messages']));
        } else if (selected != null && row['key'] == selected) {
          add(_label(selected), count(row['amount']));
        }
      }
    }
    List<MapEntry<String, int>> ranked(Map<String, int> values) =>
        values.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    Widget line(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(
              child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Text(value)
        ]));
    Widget panel(String title, List<Widget> children) => Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              ...children
            ])));
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Wrap(spacing: 8, children: [
                for (final n in [24, 7, 30])
                  ChoiceChip(
                      label: Text(n == 24
                          ? '24h'
                          : '$n ${tr("days", "dager", "días")}'),
                      selected: n == period,
                      onSelected: (_) => setState(() => period = n))
              ]),
              Wrap(spacing: 8, children: [
                for (final p in [false, true])
                  ChoiceChip(
                      label: Text(p
                          ? tr('By platform', 'Etter plattform',
                              'Por plataforma')
                          : tr('By model', 'Etter modell', 'Por modelo')),
                      selected: platform == p,
                      onSelected: (_) => setState(() => platform = p))
              ]),
              if (keys.isNotEmpty)
                DropdownButton<String>(
                    isExpanded: true,
                    value: selected,
                    items: [
                      for (final k in keys)
                        DropdownMenuItem(value: k, child: Text(_label(k)))
                    ],
                    onChanged: (v) => setState(() => metric = v)),
              if (series.isEmpty)
                Text(tr(
                    'No activity in this period',
                    'Ingen aktivitet i perioden',
                    'Sin actividad en este período')),
              for (final e in series.entries)
                panel(e.key, [
                  line('${dates.first} – ${dates.last} UTC',
                      '${e.value.reduce((a, b) => a + b)}'),
                  ActivityBars(dates, e.value),
                  if (groups.containsKey(e.key))
                    for (final g in ranked(groups[e.key]!))
                      line(g.key, '${g.value}'),
                ]),
              if (conversations.isNotEmpty)
                panel(
                    tr('Top conversations', 'Mest aktive samtaler',
                        'Conversaciones principales'),
                    [
                      for (final c in ranked(conversations).take(5))
                        line(titles[c.key]!, '${c.value}')
                    ]),
              if (data['quotas']!.isNotEmpty)
                panel(
                    tr('Current quotas', 'Gjeldende kvoter', 'Cuotas actuales'),
                    [
                      for (final q in data['quotas']!)
                        line(_label('${q["key"]}'),
                            '${q["used"] ?? "—"} / ${q["limit"] ?? "—"}')
                    ]),
              if (data['memberUsage']!.isNotEmpty)
                panel(
                    tr('Member tokens', 'Tokener per medlem',
                        'Tokens por miembro'),
                    [
                      for (final m in data['memberUsage']!)
                        line('${m["name"]}', '${m["tokens"]}')
                    ]),
            ])));
  }
}

String _label(String key) =>
    key.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]}');
