import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import '../status.dart';

class Services extends StatefulWidget {
  const Services({super.key, this.load = loadReport});
  final Future<ServiceReport> Function() load;
  @override
  State<Services> createState() => _ServicesState();
}

class _ServicesState extends State<Services> {
  late Future<ServiceReport> pending = widget.load();
  String filter = '';
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  Color color(Object? state) => switch (state) {
        'up' || 'resolved' => Theme.of(context).brightness == Brightness.dark
            ? const Color(0xff89c595)
            : const Color(0xff207438),
        'degraded' => const Color(0xffd79231),
        'down' => Theme.of(context).colorScheme.error,
        _ => Theme.of(context).colorScheme.outline
      };
  String label(Object? state) => switch (state) {
        'up' => tr('Operational', 'I drift', 'Operativo'),
        'down' => tr('Down', 'Nede', 'Caído'),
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
                Icon(Icons.circle, size: 8, color: color(state)),
                const SizedBox(width: 5),
                Text(label(state), style: Theme.of(context).textTheme.bodySmall)
              ])
          ]),
          const SizedBox(height: 14),
          Text(
              tr('Incidents (${events.length})', 'Hendelser (${events.length})',
                  'Incidentes (${events.length})'),
              style: Theme.of(context).textTheme.titleSmall),
          for (final event in events)
            ExpansionTile(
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
                ])
        ]));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ServiceReport>(
      future: pending,
      builder: (_, snap) {
        final loading = snap.connectionState != ConnectionState.done;
        final data = snap.data;
        final rows = data?.checks
                .where((r) => '${r["check_name"]} ${r["service"]}'
                    .toLowerCase()
                    .contains(filter))
                .toList() ??
            [];
        return Column(children: [
          Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                Expanded(
                    child: TextField(
                        onChanged: (v) =>
                            setState(() => filter = v.toLowerCase().trim()),
                        decoration: InputDecoration(
                            hintText: tr('Filter services', 'Filtrer tjenester',
                                'Filtrar servicios'),
                            isDense: true,
                            prefixIcon: const Icon(Icons.search)))),
                IconButton(
                    tooltip: tr('Refresh', 'Oppdater', 'Actualizar'),
                    onPressed: loading
                        ? null
                        : () => setState(() => pending = widget.load()),
                    icon: const Icon(Icons.refresh))
              ])),
          if (loading)
            const LinearProgressIndicator()
          else if (snap.hasError || data == null)
            Text(tr('Status unavailable', 'Status utilgjengelig',
                'Estado no disponible'))
          else if (rows.isEmpty)
            Text(tr('No checks', 'Ingen kontroller', 'Sin resultados'))
          else
            Expanded(
                child: ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final row = rows[i];
                      final state =
                          row['fresh'] == false ? 'unknown' : row['status'];
                      return ExpansionTile(
                          key: ValueKey((row['service'], row['check_name'])),
                          leading:
                              Icon(Icons.circle, size: 11, color: color(state)),
                          title: Text(row['check_name']),
                          subtitle: Text([
                            row['service'],
                            label(state),
                            metrics(row)
                          ].where((v) => v != '').join('  ·  ')),
                          children: [
                            Builder(builder: (_) => details(data, row))
                          ]);
                    }))
        ]);
      });
}
