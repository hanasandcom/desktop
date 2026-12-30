import '../desktop_icon.dart';
import 'host_dialogs.dart';
import 'sample_time.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'host_power.dart';
import 'vm_console.dart';

enum _Tab { overview, details, metrics, updates, access }

class HostDetails extends StatefulWidget {
  const HostDetails(
      {super.key,
      required this.host,
      required this.impact,
      required this.read,
      required this.updates,
      required this.console,
      required this.active,
      required this.dialogs,
      required this.canPower});
  final Map host;
  final HostImpact? impact;
  final HostRead read;
  final HostRead? updates;
  final ConsoleOpen? console;
  final HostDialogs dialogs;
  final bool Function() active;
  final bool canPower;
  @override
  State<HostDetails> createState() => _HostDetailsState();
}

class _HostDetailsState extends State<HostDetails> {
  _Tab tab = _Tab.overview;
  Future<Object?>? data;
  String get id => widget.host['id'];
  String get key => id == 'ovh' ? 'ovhcloud' : id;
  String tr(String a, String b, String c) => context.tr(a, b, c);
  void choose(_Tab next) {
    if (!widget.active()) return;
    setState(() {
      tab = next;
      data = switch (tab) {
        _Tab.metrics => widget.read('metrics'),
        _Tab.updates => widget.updates!(key),
        _Tab.access => widget.read('host-overview'),
        _ => null
      };
      data?.ignore();
    });
  }

  Widget fact(String title, Object? value) => value == null || value == ''
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(title)),
            const SizedBox(width: 8),
            Expanded(child: SelectableText('$value', textAlign: TextAlign.end))
          ]));
  String time(dynamic date) {
    final t = DateTime.tryParse('$date')?.toLocal();
    if (t == null) return '';
    return sampleTime(context, t);
  }

  String? percent(dynamic n) => n is num && n.isFinite && n >= 0 && n <= 100
      ? '${n.toStringAsFixed(1)}%'
      : null;
  List<Map> rows(dynamic list) =>
      list is List ? list.whereType<Map>().toList() : [];
  Widget get unavailable =>
      Text(tr('Unavailable', 'Utilgjengelig', 'No disponible'));
  Widget remote(Object? raw) {
    if (raw is! Map) return unavailable;
    final items = <Widget>[];
    switch (tab) {
      case _Tab.metrics:
        final data = raw['data'] ?? raw;
        if (data is! Map) return unavailable;
        final hosts = data['hosts'];
        final sample = id == 'inspur'
            ? data['host']
            : hosts is Map
                ? hosts[key]
                : null;
        if (sample is! Map || time(sample['sampledAt']).isEmpty)
          return unavailable;
        items.add(Text(time(sample['sampledAt']),
            style: Theme.of(context).textTheme.bodySmall));
        for (final (label, value) in [
          ('CPU', sample['cpuPercent']),
          ('RAM', sample['memoryPercent'])
        ]) {
          if (percent(value) != null) items.add(fact(label, percent(value)));
        }
        final targets = sample['storageTargets'];
        for (final row in [
          ...rows(sample['storage']),
          ...rows(sample['gpus']),
          if (targets is Map) ...targets.values.whereType<Map>()
        ]) {
          final label = row['path'] ?? row['name'];
          if (label is String && percent(row['usedPercent']) != null)
            items.add(fact(
                row['path'] == null
                    ? label
                    : tr('Disk ($label)', 'Disk ($label)', 'Disco ($label)'),
                percent(row['usedPercent'])));
        }
        for (final row in [
          ...rows(sample['temperatures']),
          ...rows(sample['power'])
        ]) {
          if (row['value'] is num && row['label'] is String)
            items.add(
                fact(row['label'], '${row["value"]} ${row["unit"] ?? ""}'));
        }
        if (items.length == 1) items.add(unavailable);
      case _Tab.access:
        if (!rows(raw['hosts']).any((h) => h['id'] == id) ||
            raw['users'] is! List) return unavailable;
        for (final user in rows(raw['users'])) {
          if (user['username'] is String && user['keyCount'] is int)
            items.add(fact(
                '@${user["username"]}',
                tr(
                    'SSH keys · ${user["keyCount"]}',
                    'SSH-nøkler · ${user["keyCount"]}',
                    'Claves SSH · ${user["keyCount"]}')));
        }
      case _Tab.updates:
        final status = raw['status'];
        if (raw['host'] != key || status is! Map || raw['history'] is! List)
          return unavailable;
        items.add(fact(tr('Last check', 'Sist sjekket', 'Última revisión'),
            time(status['checked_at'])));
        for (final (label, list) in [
          (tr('Pending', 'Venter', 'Pendientes'), status['pending_updates']),
          (tr('History', 'Historikk', 'Historial'), raw['history']),
          (
            tr('Installed', 'Installert', 'Instalados'),
            status['installed_packages']
          )
        ]) {
          final entries = rows(list);
          if (entries.isEmpty) continue;
          items.add(ExpansionTile(
              key: ValueKey(label),
              tilePadding: EdgeInsets.zero,
              dense: true,
              title: Text('$label · ${entries.length}'),
              children: [
                for (final entry in entries)
                  if (entry['package'] is String)
                    fact(entry['package'],
                        '${entry["version"] ?? ""}${entry["security"] == true ? tr(" · Security", " · Sikkerhet", " · Seguridad") : ""}')
                  else if (entry['packages'] is List)
                    fact(
                        '${time(entry["occurred_at"])} · ${entry["status"] ?? ""}',
                        (entry['packages'] as List)
                            .whereType<String>()
                            .join(', '))
              ]));
        }
        if (items.length == 1)
          items.add(Text(tr('No packages reported', 'Ingen pakker rapportert',
              'Sin paquetes registrados')));
      default:
        return unavailable;
    }
    if (items.isEmpty)
      return Text(tr('No SSH keys', 'Ingen SSH-nøkler', 'Sin claves SSH'));
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: items);
  }

  @override
  Widget build(BuildContext context) {
    final counts = widget.impact?.counts;
    final host = widget.host;
    final labels = {
      _Tab.overview: tr('Overview', 'Oversikt', 'Resumen'),
      _Tab.details: tr('Details', 'Detaljer', 'Detalles'),
      _Tab.metrics: tr('Analytics', 'Analyse', 'Análisis'),
      if (widget.updates != null)
        _Tab.updates: tr('Updates', 'Oppdateringer', 'Actualizaciones'),
      _Tab.access: tr('Access', 'Tilgang', 'Acceso')
    };
    return AlertDialog(
        title: Row(children: [
          Expanded(child: Text(hostNames[id]!)),
          IconButton(
              tooltip: tr('Close', 'Lukk', 'Cerrar'),
              onPressed: () => Navigator.pop(context),
              icon: const DesktopIcon(Icons.close))
        ]),
        content: SizedBox(
            width: 580,
            height: 300,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(children: [
                    for (final item in labels.entries)
                      TextButton(
                          onPressed: () => choose(item.key),
                          style: TextButton.styleFrom(
                              foregroundColor:
                                  Theme.of(context).colorScheme.onSurface,
                              backgroundColor: tab == item.key
                                  ? Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest
                                  : null),
                          child: Text(item.value)),
                    if (widget.console != null && widget.impact?.online == true)
                      IconButton(
                          tooltip: tr('Host console', 'Vertskonsoll',
                              'Consola del servidor'),
                          icon: const DesktopIcon(Icons.terminal, size: 18),
                          onPressed: () => widget.dialogs.show<void>(
                              context: context,
                              barrierDismissible: false,
                              builder: (_) => VmConsole.host(
                                  id: id,
                                  open: widget.console!,
                                  read: widget.read,
                                  inScope: () => mounted && widget.active())))
                  ]),
                  const SizedBox(height: 12),
                  Expanded(
                      child: SingleChildScrollView(
                          key: ValueKey(tab),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (tab == _Tab.overview) ...[
                                  if (counts != null) ...[
                                    Text(tr(
                                        'Running VMs: ${counts["runningVmCount"]}',
                                        'Aktive VM-er: ${counts["runningVmCount"]}',
                                        'VM activas: ${counts["runningVmCount"]}')),
                                    Text(tr(
                                        'Running services: ${counts["runningServiceCount"]}',
                                        'Aktive tjenester: ${counts["runningServiceCount"]}',
                                        'Servicios activos: ${counts["runningServiceCount"]}')),
                                    if (counts['unverifiedVmCount']! > 0)
                                      Text(tr(
                                          'Unverified VMs: ${counts["unverifiedVmCount"]}',
                                          'Ubekreftede VM-er: ${counts["unverifiedVmCount"]}',
                                          'VM sin verificar: ${counts["unverifiedVmCount"]}'))
                                  ],
                                  if (!widget.canPower)
                                    Text(tr(
                                        'Power controls unavailable.',
                                        'Strømstyring er utilgjengelig.',
                                        'Control de energía no disponible.'))
                                ] else if (tab == _Tab.details) ...[
                                  fact(
                                      tr('Hostname', 'Vertsnavn',
                                          'Nombre del servidor'),
                                      host['hostname']),
                                  fact(
                                      tr('Operating system', 'Operativsystem',
                                          'Sistema operativo'),
                                      host['operatingSystem']),
                                  fact(tr('Address', 'Adresse', 'Dirección'),
                                      host['address']),
                                  fact(
                                      tr('SSH user', 'SSH-bruker',
                                          'Usuario SSH'),
                                      host['username'])
                                ] else
                                  FutureBuilder<Object?>(
                                      future: data,
                                      builder: (_, snap) =>
                                          snap.connectionState !=
                                                  ConnectionState.done
                                              ? const LinearProgressIndicator()
                                              : snap.hasError
                                                  ? unavailable
                                                  : remote(snap.data))
                              ]))),
                  if (tab == _Tab.overview && widget.canPower)
                    OverflowBar(alignment: MainAxisAlignment.end, children: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, 'reboot'),
                          child: Text(
                              tr('Restart', 'Start på nytt', 'Reiniciar'))),
                      TextButton(
                          onPressed: () => Navigator.pop(context, 'poweroff'),
                          child: Text(tr('Power off', 'Slå av', 'Apagar')))
                    ])
                ])));
  }
}
