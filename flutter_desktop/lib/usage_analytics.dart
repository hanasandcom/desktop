import 'package:url_launcher/url_launcher.dart';
import 'activity_bars.dart';
import 'package:material_ui/material_ui.dart';

import 'desktop_icon.dart';
import 'destinations.dart';
import 'session.dart';

Uri? billingPortalUri(Object? response) {
  if (response is! Map || response['url'] is! String) return null;
  final value = response['url'] as String;
  if (!value.startsWith('https://billing.stripe.com/')) return null;
  final uri = Uri.tryParse(value);
  return uri != null &&
          uri.authority == 'billing.stripe.com' &&
          uri.scheme == 'https'
      ? uri
      : null;
}

class UsageAnalytics extends StatefulWidget {
  const UsageAnalytics(
      {super.key,
      required this.session,
      this.subscription = false,
      this.initialView = 'overview'});
  final bool subscription;
  final String initialView;
  final DesktopSession session;
  @override
  State<UsageAnalytics> createState() => _UsageAnalyticsState();
}

typedef _Rows = Map<String, List<Map>>;

class _UsageAnalyticsState extends State<UsageAnalytics> {
  late Future<_Rows> request = load();
  int period = 7;
  bool platform = false;
  String view = 'overview';
  String? metric;
  bool opening = false;

  @override
  void initState() {
    super.initState();
    if (const {'overview', 'analytics', 'weekly'}.contains(widget.initialView)) {
      view = widget.initialView;
    }
  }

  Future<void> manageBilling() async {
    if (opening) return;
    final account = widget.session;
    setState(() => opening = true);
    try {
      final uri =
          billingPortalUri(await account.postJson('billing/portal', const {}));
      if (!mounted ||
          account != widget.session ||
          !TickerMode.valuesOf(context).enabled) return;
      if (uri == null ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication))
        throw const FormatException();
    } catch (error) {
      if (!mounted ||
          account != widget.session ||
          !TickerMode.valuesOf(context).enabled) return;
      final message = error is SessionFailure && error.status == 409
          ? context.tr('Complete a purchase before opening billing management.',
              'Fullfør et kjøp først.', 'Completa una compra primero.')
          : context.tr('Could not open billing management.',
              'Kan ikke åpne fakturering.', 'No se pudo abrir la facturación.');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted && account == widget.session) setState(() => opening = false);
    }
  }

  Future<_Rows> load() async {
    final data = await widget.session.getJson('billing/subscription');
    if (data is! Map || data['quotas'] is! List || data['history'] is! List) {
      throw const FormatException('Invalid billing status');
    }
    return {
      'plan': [if (data['subscription'] != null) data['subscription'] as Map],
      for (final key in [
        'runs',
        'messages',
        'history',
        'hourly',
        'quotas',
        'entitlements',
        'memberUsage'
      ])
        key: List<Map>.from(data[key] ?? const [])
    };
  }

  @override
  void didUpdateWidget(UsageAnalytics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      opening = false;
      request = load();
    }
  }

  void refresh() => setState(() {
        request = load();
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            automaticallyImplyLeading: !widget.subscription,
            title: Text(widget.subscription
                ? context.tr('Current account subscription and access',
                    'Abonnement og tilgang', 'Suscripción y acceso')
                : context.tr('Usage & billing', 'Bruk og fakturering',
                    'Uso y facturación')),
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
    final byConversation = <String, Map<String, int>>{};
    final weeks = <int, ({int tokens, int runs, int tools})>{};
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
        final label = row[platform ? 'platform' : 'model'];
        final group = label is String &&
                label.isNotEmpty &&
                (!platform ||
                    const {'Desktop', 'Web', 'CLI', 'Mobile'}.contains(label))
            ? label
            : 'Unknown';
        void add(String name, int amount) {
          final points = series.putIfAbsent(name, () => List.filled(period, 0));
          points[index] += amount;
          if (source == 'activity') return;
          groups[name]!
              .update(group, (n) => n + amount, ifAbsent: () => amount);
        }

        if (source == 'runs') {
          final n = count(row['input']) + count(row['output']);
          add(tokens, n);
          add(tools, count(row['tools']));
          if (!hourly) {
            // Like the website, group backwards from today, not calendar Mondays.
            final bucket = (dates.length - 1 - index) ~/ 7;
            final prev = weeks[bucket] ?? (tokens: 0, runs: 0, tools: 0);
            weeks[bucket] = (
              tokens: prev.tokens + n,
              runs: prev.runs + count(row['runs'] ?? 1),
              tools: prev.tools + count(row['tools'])
            );
          }
          final id = row['chat'];
          if (id is String && id.isNotEmpty) {
            (byConversation[id] ??= <String, int>{})
                .update(group, (v) => v + n, ifAbsent: () => n);
            conversations.update(id, (v) => v + n, ifAbsent: () => n);
            titles[id] = row['title']?.toString() ?? id;
          }
        } else if (source == 'messages') {
          add(messages, count(row['messages']));
        } else if (selected != null && row['key'] == selected) {
          add('${tr("Product activity", "Produktaktivitet", "Actividad del producto")} · ${_label(selected)}',
              count(row['amount']));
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
    if (widget.subscription) {
      String planLabel(Object? value) {
        if (value is! String || value.isEmpty) return '—';
        return value
            .split(RegExp('[-_]'))
            .where((w) => w.isNotEmpty)
            .map((w) => w[0].toUpperCase() + w.substring(1))
            .join(' ');
      }

      final plan = data['plan']!.firstOrNull;
      final access = data['entitlements']!;
      final quotas = data['quotas']!;
      String date(Object? raw) {
        final time = DateTime.tryParse('$raw');
        return time == null
            ? '—'
            : MaterialLocalizations.of(context)
                .formatMediumDate(time.toLocal());
      }

      return ListView(padding: const EdgeInsets.all(16), children: [
        panel(tr('Subscription', 'Abonnement', 'Suscripción'), [
          if (plan == null)
            Text(tr(
                'No subscription was reported for this account.',
                'Ingen abonnement funnet.',
                'No se encontró ninguna suscripción.'))
          else ...[
            line(tr('Plan', 'Plan', 'Plan'), planLabel(plan['planId'])),
            line(tr('Status', 'Status', 'Estado'), planLabel(plan['status'])),
            line(
                tr('Current period starts', 'Periodestart',
                    'Inicio del período'),
                date(plan['currentPeriodStart'])),
            line(tr('Current period ends', 'Periodeslutt', 'Fin del período'),
                date(plan['currentPeriodEnd'])),
            if (plan['cancelAtPeriodEnd'] == true)
              Text(tr(
                  'Scheduled to end after the current period',
                  'Avsluttes etter gjeldende periode',
                  'Finaliza al terminar el período')),
          ],
          Wrap(children: [
            TextButton.icon(
                onPressed: opening ? null : manageBilling,
                icon: const DesktopIcon(Icons.open_in_new, size: 15),
                label: Text(tr('Manage billing', 'Administrer fakturering',
                    'Gestionar facturación'))),
          ]),
        ]),
        panel(tr('Active access', 'Aktiv tilgang', 'Acceso activo'), [
          if (access.isEmpty)
            Text(tr('No active plan access was reported.',
                'Ingen aktiv tilgang.', 'Sin acceso activo.')),
          for (final item in access) ...[
            Text(planLabel(item['planId']),
                style: Theme.of(context).textTheme.labelLarge),
            if (item['features'] case final List features)
              Text(features.map(planLabel).join(' · ')),
          ],
        ]),
        panel(tr('Allowances', 'Kvoter', 'Cuotas'), [
          TextButton(
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => UsageAnalytics(session: widget.session))),
              child: Text(
                  tr('Usage analytics', 'Bruksanalyse', 'Análisis de uso'))),
          if (quotas.isEmpty)
            Text(tr('Allowances were not reported.', 'Ingen kvoter rapportert.',
                'Sin cuotas disponibles.')),
          for (final q in quotas) _Quota(q, now),
        ])
      ]);
    }
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Wrap(spacing: 8, children: [
                for (final tab in ['overview', 'analytics', 'weekly'])
                  ChoiceChip(
                      key: ValueKey('usage-view-$tab'),
                      label: Text(tr(
                          tab[0].toUpperCase() + tab.substring(1),
                          switch (tab) {
                            'overview' => 'Oversikt',
                            'analytics' => 'Analyse',
                            _ => 'Ukentlig'
                          },
                          switch (tab) {
                            'overview' => 'Resumen',
                            'analytics' => 'Analítica',
                            _ => 'Semanal'
                          })),
                      selected: view == tab,
                      onSelected: (_) => setState(() {
                        view = tab;
                        if (tab == 'weekly' && period == 24) period = 30;
                      }))
              ]),
              if (view == 'overview') ...[
                panel(tr('Usage summary', 'Brukssammendrag', 'Resumen de uso'), [
                  for (final label in [tokens, tools, messages])
                    line(label,
                        '${(series[label] ?? const <int>[]).fold<int>(0, (sum, value) => sum + value)}')
                ]),
                if (data['quotas']!.isNotEmpty)
                  panel(tr('Current quotas', 'Gjeldende kvoter', 'Cuotas actuales'),
                      [for (final q in data['quotas']!) _Quota(q, now)]),
                if (data['memberUsage']!.isNotEmpty)
                  panel(tr('Member tokens', 'Tokener per medlem', 'Tokens por miembro'), [
                    for (final m in data['memberUsage']!)
                      line('${m["name"]}', '${m["tokens"]}')
                  ]),
              ] else if (view == 'analytics') ...[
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
                        ExpansionTile(
                            key: ValueKey(c.key),
                            tilePadding: EdgeInsets.zero,
                            title: line(titles[c.key]!, '${c.value}'),
                            children: [
                              for (final breakdown
                                  in ranked(byConversation[c.key]!))
                                line(breakdown.key, '${breakdown.value}')
                            ])
                    ]),
              ] else if (weeks.isNotEmpty)
                panel(tr('Usage by week', 'Bruk per uke', 'Uso por semana'), [
                  for (final i in weeks.keys.toList()..sort())
                    ExpansionTile(
                        key: ValueKey('week-$period-$i'),
                        tilePadding: EdgeInsets.zero,
                        title: line(
                            '${dates[(dates.length - 7 * (i + 1)).clamp(0, dates.length - 1)]} – ${dates[dates.length - 1 - 7 * i]}',
                            '${weeks[i]!.tokens}'),
                        children: [
                          line(tr('Runs', 'Kjøringer', 'Ejecuciones'),
                              '${weeks[i]!.runs}'),
                          line(tools, '${weeks[i]!.tools}')
                        ])
                ])
              else
                Text(tr('No recorded activity for these weeks.',
                    'Ingen aktivitet registrert for disse ukene.',
                    'No hay actividad registrada en estas semanas.')),
            ])));
  }
}

String _label(String key) =>
    const {
      'aiRuns': 'Completed AI runs',
      'aiTokens': 'AI tokens',
      'browserRuns': 'Sandbox activity',
      'newTests': 'New load tests',
      'logBytes': 'Logs',
      'checks': 'Load tests',
      'browser': 'Sandbox runs',
      'compute': 'VMs & containers',
      'searchesPerDay': 'Intelligence searches',
      'watchTerms': 'Watch terms',
      'monitoredTargets': 'Scanner targets',
      'seats': 'Seats'
    }[key] ??
    key.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]}');

int? projectedUsage(Map meter, DateTime now) {
  final start = DateTime.tryParse('${meter['startsAt']}');
  final end = DateTime.tryParse('${meter['resetsAt']}');
  final used = meter['used'];
  if (used is! num ||
      start == null ||
      end == null ||
      !now.isBefore(end) ||
      now.difference(start) < const Duration(days: 1)) return null;
  return (used *
          end.difference(start).inMilliseconds /
          now.difference(start).inMilliseconds)
      .ceil();
}

class _Quota extends StatelessWidget {
  const _Quota(this.meter, this.now);
  final Map meter;
  final DateTime now;
  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final key = '${meter['key']}';
    final used = meter['used'];
    final limit = meter['limit'];
    final reset = DateTime.tryParse('${meter['resetsAt']}')?.toLocal();
    final projected = projectedUsage(meter, now);
    String format(num n) {
      if (key != 'logBytes') return '$n';
      var size = n.toDouble();
      var unit = 0;
      while (size >= 1000 && unit < 3) {
        size /= 1000;
        unit++;
      }
      return '${double.parse(size.toStringAsFixed(2))} ${const [
        'B',
        'KB',
        'MB',
        'GB'
      ][unit]}';
    }

    final reading = used is num
        ? format(used)
        : tr('Reading unavailable', 'Måling utilgjengelig',
            'Lectura no disponible');
    final remaining = meter['remaining'];
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
            Text(_label(key)),
            Text(limit is num ? '$reading / ${format(limit)}' : reading)
          ]),
          if (used is num && limit is num && limit > 0) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(
                value: (used / limit).clamp(0.0, 1.0).toDouble(),
                semanticsLabel: _label(key)),
            const SizedBox(height: 6),
            Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
              if (reset != null)
                Text(
                    '${tr("Resets", "Nullstilles", "Reinicio")} ${MaterialLocalizations.of(context).formatMediumDate(reset)}'),
              Text(
                  '${(100 * (remaining is num ? remaining : limit - used) / limit).clamp(0, 100).floor()}% ${tr("left", "igjen", "restante")}'),
            ]),
            if (projected != null)
              Text(
                  '${tr("Projected at reset", "Forventet ved nullstilling", "Proyección al reinicio")} · ${format(projected)}'),
          ]
        ]));
  }
}
