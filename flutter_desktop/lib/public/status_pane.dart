import '../desktop_icon.dart';
import 'dart:async';
import '../desktop_style.dart';
import '../desktop_theme.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import '../status.dart';

// 303-PublicStatusNativePanel.swift statusSymbol and statusColor.
({IconData icon, Color color}) serviceIndicator(
        DesktopTheme theme, Object? state) =>
    switch (state?.toString().toLowerCase()) {
      'up' || 'normal' || 'resolved' => (
          icon: Icons.check_circle,
          color: theme.green
        ),
      'degraded' || 'investigating' => (
          icon: Icons.warning,
          color: theme.accent
        ),
      'down' || 'outage' => (icon: Icons.clear, color: theme.danger),
      _ => (icon: Icons.help_outline, color: theme.textTertiary),
    };

class Services extends StatefulWidget {
  const Services({super.key, this.load = loadReport});
  final Future<ServiceReport> Function() load;
  @override
  State<Services> createState() => _ServicesState();
}

class _ServicesState extends State<Services> {
  int section = 0;
  ServiceReport? report;
  bool busy = false, failed = false;
  Timer? timer;
  bool visible = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (visible == active) return;
    visible = active;
    timer?.cancel();
    if (visible) refresh();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    if (busy || !visible) return;
    timer?.cancel();
    setState(() => busy = true);
    try {
      final fresh = await widget.load();
      if (!mounted) return;
      report = fresh;
      failed = false;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (visible) timer = Timer(const Duration(seconds: 3), refresh);
      }
    }
  }

  String filter = '';
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  Color color(Object? state) =>
      serviceIndicator(DesktopTheme.of(context), state).color;
  Widget indicator(Object? state) {
    final mark = serviceIndicator(DesktopTheme.of(context), state);
    return DesktopIcon(mark.icon, size: 13, color: mark.color);
  }

  String label(Object? state) => switch (state?.toString().toLowerCase()) {
        'up' || 'normal' => tr('Operational', 'I drift', 'Operativo'),
        'down' || 'outage' => tr('Down', 'Nede', 'Caído'),
        'resolved' => tr('Resolved', 'Løst', 'Resuelto'),
        'investigating' => tr('Investigating', 'Undersøkes', 'Investigando'),
        'degraded' => tr('Degraded', 'Redusert', 'Degradado'),
        _ => tr('Unknown', 'Ukjent', 'Desconocido')
      };
  String metrics(RowData r) => [
        if (r['latency_ms'] is num) '${r["latency_ms"]} ms',
        for (final n in [30, 90])
          if (r['uptime_${n}d'] != null) '${n}d  ${r["uptime_${n}d"]}%'
      ].join('  ·  ');
  Widget details(ServiceReport data, RowData check) {
    final days = data.timeline(check, DateTime.now());
    final events = data.events(check);
    return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (check['checked_at'] != null)
            Text('${check["checked_at"]}',
                style: Theme.of(context).textTheme.bodySmall),
          if ((check['message'] ?? '') != '') Text(check['message']),
          const SizedBox(height: 12),
          Text(tr('Last 90 days', 'Siste 90 dager', 'Últimos 90 días')),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (ctx, b) {
            final columns = b.maxWidth >= 630
                ? 90
                : b.maxWidth >= 360
                    ? 45
                    : 30;
            return Wrap(children: [
              for (final d in days)
                Builder(builder: (_) {
                  final samples = d['samples'];
                  final state =
                      samples is int && samples > 0 ? d['status'] : 'unknown';
                  final tooltip = [
                    '${d["date"]} · ${label(state)}',
                    if (state != 'unknown')
                      '${d["healthy_samples"] ?? "–"} / $samples'
                  ].join('  ');
                  return Tooltip(
                      message: tooltip,
                      triggerMode: TooltipTriggerMode.tap,
                      child: Container(
                          width: (b.maxWidth - 1) / columns,
                          height: 25,
                          padding: const EdgeInsets.all(1),
                          child: DecoratedBox(
                              decoration: BoxDecoration(
                                  color: color(state),
                                  borderRadius: BorderRadius.circular(2)))));
                })
            ]);
          }),
          const SizedBox(height: 8),
          Wrap(spacing: 14, children: [
            for (final state in ['up', 'degraded', 'down', 'unknown'])
              Row(mainAxisSize: MainAxisSize.min, children: [
                indicator(state),
                const SizedBox(width: 5),
                Text(label(state), style: Theme.of(context).textTheme.bodySmall)
              ])
          ]),
          const SizedBox(height: 14),
          Text(
              tr('Incidents (${events.length})', 'Hendelser (${events.length})',
                  'Incidentes (${events.length})'),
              style: Theme.of(context).textTheme.titleSmall),
          for (final event in events) incident(event)
        ]));
  }

  Widget incident(RowData event) => ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(event['title'] ?? event['status'],
              style: Theme.of(context).textTheme.bodyMedium),
          subtitle: Text([event['started_at'], event['status']]
              .whereType<String>()
              .join(' · ')),
          children: [
            Align(
                alignment: Alignment.centerLeft,
                child: SelectableText([
                  event['summary'],
                  event['cause'],
                  for (final update in event['updates'] ?? [])
                    [update['at'], update['message']]
                        .whereType<String>()
                        .join('  ')
                ].whereType<String>().join('\n\n')))
          ]);
  @override
  Widget build(BuildContext context) {
    final style = DesktopStyle(context);
    final t = style.theme;
    final data = report;
    final source = switch (section) {
      1 => data?.incidents,
      2 => data?.history,
      _ => data?.checks
    };
    final rows = (source ?? const <RowData>[])
        .where((r) => [r['check_name'], r['service'], r['title'], r['date']]
            .whereType<String>()
            .join(' ')
            .toLowerCase()
            .contains(filter))
        .toList();
    final tabs = [
      tr('Overview', 'Oversikt', 'Resumen'),
      tr('Incidents', 'Hendelser', 'Incidentes'),
      tr('Daily history', 'Daglig historikk', 'Historial diario')
    ];
    return Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                        color: t.field,
                        borderRadius: DesktopStyle.radius,
                        border: Border.all(color: t.divider)),
                    child: Wrap(children: [
                      for (int i = 0; i < tabs.length; i++)
                        Semantics(
                            selected: section == i,
                            child: TextButton(
                                style: style.button.copyWith(
                                    minimumSize: const WidgetStatePropertyAll(
                                        Size(0, 26)),
                                    backgroundColor:
                                        WidgetStateProperty.resolveWith(
                                            (states) => section == i
                                                ? t.sidebarSelected
                                                : states.contains(
                                                        WidgetState.hovered)
                                                    ? t.accentSoft
                                                    : Colors.transparent),
                                    side: WidgetStateProperty.resolveWith(
                                        (states) =>
                                            states.contains(WidgetState.focused)
                                                ? BorderSide(color: t.textMuted)
                                                : BorderSide.none)),
                                onPressed: () => setState(() => section = i),
                                child: Text(tabs[i],
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: section == i ? t.text : t.textMuted))))
                    ])),
                OutlinedButton.icon(
                    style: style.button,
                    onPressed: busy ? null : refresh,
                    icon: const DesktopIcon(Icons.refresh, size: 14),
                    label: Text(tr('Refresh', 'Oppdater', 'Actualizar')))
              ]),
          const SizedBox(height: 12),
          if (failed)
            Text(
                data == null
                    ? tr('Status unavailable', 'Status utilgjengelig',
                        'Estado no disponible')
                    : tr(
                        'Refresh failed. Showing the last results.',
                        'Oppdatering feilet. Viser siste resultater.',
                        'Error al actualizar. Se muestran los últimos resultados.'),
                style: style.secondary),
          if (data == null && busy) const LinearProgressIndicator(),
          if (data != null) ...[
            if (section == 0 && data.overall != null) ...[
              Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: t.card,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: t.divider)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            tr('Overall service status',
                                'Samlet tjenestestatus', 'Estado general'),
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: t.text)),
                        const SizedBox(height: 10),
                        Row(children: [
                          indicator(data.overall),
                          const SizedBox(width: 8),
                          Text(label(data.overall),
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  color: t.text))
                        ]),
                        if (data.verified != null)
                          Text(
                              '${tr("Last verified", "Sist bekreftet", "Última verificación")} ${data.verified!.substring(0, 16).replaceFirst("T", " ")} UTC',
                              style: style.secondary)
                      ])),
              const SizedBox(height: 12)
            ],
            TextField(
                style: DesktopStyle.label,
                onChanged: (v) =>
                    setState(() => filter = v.toLowerCase().trim()),
                decoration: style.search(tr('Filter services',
                    'Filtrer tjenester', 'Filtrar servicios'))),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              Text(tr('No results', 'Ingen treff', 'Sin resultados'),
                  style: style.secondary),
            Expanded(
                child: ListView.separated(
                    key: ValueKey(section),
                    itemCount: rows.length,
                    separatorBuilder: (_, i) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final row = rows[i];
                      final state =
                          row['fresh'] == false ? 'unknown' : row['status'];
                      return Material(
                          color: t.card,
                          shape: RoundedRectangleBorder(
                              side: BorderSide(color: t.divider),
                              borderRadius: BorderRadius.circular(18)),
                          child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              child: switch (section) {
                                1 => incident(row),
                                2 => ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(row['check_name'],
                                        style: DesktopStyle.label),
                                    subtitle: Text(
                                        [
                                          row['date'],
                                          label(state),
                                          row['service']
                                        ].whereType<String>().join('  ·  '),
                                        style: style.secondary)),
                                _ => ExpansionTile(
                                      tilePadding: EdgeInsets.zero,
                                      key: ValueKey(
                                          (row['service'], row['check_name'])),
                                      leading: indicator(state),
                                      title: Text(row['check_name'],
                                          style: DesktopStyle.label.copyWith(
                                              fontWeight: FontWeight.w600)),
                                      subtitle: Text(
                                          [
                                            row['service'],
                                            label(state),
                                            metrics(row)
                                          ].where((v) => v != '').join('  ·  '),
                                          style: style.secondary),
                                      children: [
                                        Builder(
                                            builder: (_) => details(data, row))
                                      ])
                              }));
                    }))
          ]
        ]));
  }
}
