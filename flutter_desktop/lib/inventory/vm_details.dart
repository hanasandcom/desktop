import '../desktop_icon.dart';
import 'vm_resume.dart';
import 'sample_time.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'vm_console.dart';
import 'vm_management.dart';
import 'vm_password.dart';
import 'package:material_ui/material_ui.dart';

import '../destinations.dart';
import 'host_power.dart' show HostRead, HostWrite;
import 'machine.dart';
import 'vm_services.dart';

class VmSample {
  VmSample(this.name, this.time, this.cpu, this.used, this.total);
  final String name;
  final DateTime time;
  final double? cpu, used, total;

  static List<VmSample> parse(Object? data, Set<String> allowed) {
    if (data is! List) throw const FormatException();
    double? measurement(Object? raw) {
      final n = double.tryParse(raw.toString());
      return n != null && n.isFinite && n >= 0 ? n : null;
    }

    final samples = <VmSample>[];
    for (final row in data.whereType<Map>()) {
      if (!allowed.contains(row['name'])) continue;
      final stamp = DateTime.tryParse(row['created_at'].toString());
      if (stamp == null) continue;
      final cpu = measurement(row['cpu_usage_percent']);
      final used = measurement(row['ram_used_mb']);
      final total = measurement(row['ram_total_mb']);
      if (cpu == null && used == null) continue;
      samples.add(VmSample(row['name'], stamp.toLocal(), cpu, used, total));
    }
    return samples..sort((a, b) => b.time.compareTo(a.time));
  }

  String label(BuildContext context) {
    String amount(double n) {
      final value = n.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
      return Localizations.localeOf(context).languageCode == 'en'
          ? value
          : value.replaceAll('.', ',');
    }

    final capacity = total;
    final scale = (capacity ?? used ?? 0) >= 1024 ? 1024 : 1;
    final unit = scale == 1 ? 'MB' : 'GB';
    return [
      if (cpu != null) 'CPU ${amount(cpu!)}%',
      if (used != null)
        'RAM ${amount(used! / scale)}${capacity != null && capacity > 0 ? "/${amount(capacity / scale)}" : ""} $unit'
    ].join('  ·  ');
  }

  String timestamp(BuildContext context, {DateTime? now}) {
    return sampleTime(context, time, now: now);
  }
}

class VmDetails extends StatefulWidget {
  final ValueChanged<ResumeTarget>? resume;
  const VmDetails(
      {super.key,
      this.resume,
      this.services,
      this.console,
      this.post,
      this.put,
      required this.machine,
      required this.read});
  final ServiceControls? services;
  final ConsoleTransport? console;
  final Machine machine;
  final HostRead read;
  final HostWrite? post, put;
  @override
  State<VmDetails> createState() => _VmDetailsState();
}

enum _Page { details, history, services, access, management }

class _VmDetailsState extends State<VmDetails> {
  _Page page = _Page.details;
  late Future<List<Widget>> rows;
  final scroll = ScrollController();
  @override
  void dispose() {
    final route = accessRoute;
    if (route != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    rows = load(page);
  }

  Future<List<Widget>> load(_Page requested) async {
    final m = widget.machine;
    final path = switch (requested) {
      _Page.management => 'vms',
      _Page.details => 'vm/details/${m.id}',
      _Page.history => 'vm/metrics/${m.id}',
      _Page.access => 'vm/${m.id}/connection',
      _Page.services => 'vm/${m.id}/public-services'
    };
    if (requested == _Page.access) {
      await checkVmAccess(widget.read, m);
      if (!mounted || page != requested) return [];
    }
    final raw = await widget.read(path);
    if (!mounted) return [];
    Widget pair(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              flex: 2,
              child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
          const SizedBox(width: 8),
          Expanded(
              flex: 3,
              child: SelectableText(value,
                  style: Theme.of(context).textTheme.bodySmall))
        ]));
    switch (requested) {
      case _Page.management:
        final current =
            Machine.parse(raw).singleWhere((item) => item.id == m.id);
        if (!current.canAccess ||
            current.organizationId != m.organizationId ||
            current.name != m.name ||
            !(current.alwaysPremium || current.failoverPremium))
          throw const FormatException();
        return [
          VmManagement(
              machine: current,
              read: widget.read,
              put: widget.put!,
              post: widget.post!)
        ];
      case _Page.details:
        ResumeTarget? target;
        if (raw is List && raw.isEmpty && widget.resume != null) {
          try {
            target = await resumeTarget(
                widget.read, m.id, m.owner, m.organizationId ?? 'personal');
          } catch (_) {
            /* Keep the inventory readable when eligibility is unavailable. */
          }
          if (!mounted || page != requested) return [];
        }
        final row =
            raw is List ? (raw.isEmpty ? {'name': m.id} : raw.single) : raw;
        if (row is! Map || row['name'] != m.id) throw const FormatException();
        String value(String key) =>
            row[key] is String ? (row[key] as String).trim() : '';
        final system = [value('config_image_os'), value('config_image_version')]
            .where((s) => s.isNotEmpty)
            .join(' ');
        final fields = {
          context.tr('Instance', 'Instans', 'Instancia'): m.id,
          context.tr('Host', 'Vert', 'Servidor'):
              value('primary_host').isEmpty ? m.host : value('primary_host'),
          context.tr('Operating system', 'Operativsystem', 'Sistema operativo'):
              system.isEmpty ? m.system : system,
          context.tr('Allocated CPU', 'Tildelt CPU', 'CPU asignada'):
              m.cpu.isEmpty ? value('limits_cpu') : m.cpu,
          context.tr('Allocated RAM', 'Tildelt RAM', 'RAM asignada'):
              m.memory.isEmpty ? value('limits_memory') : m.memory,
          if (m.address.isEmpty) 'IPv4': value('device_eth0_ipv4_address'),
          context.tr('Architecture', 'Arkitektur', 'Arquitectura'):
              value('architecture'),
          context.tr('Network', 'Nettverk', 'Red'):
              value('device_eth0_network'),
          context.tr('Description', 'Beskrivelse', 'Descripción'):
              value('description'),
          context.tr('Status reason', 'Statusårsak', 'Motivo del estado'):
              m.reason,
        };
        return [
          for (final field in fields.entries)
            if (field.value.isNotEmpty) pair(field.key, field.value),
          if (target != null)
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                    onPressed: () => widget.resume?.call(target!),
                    child: Text(context.tr('Resume setup', 'Fortsett oppsett',
                        'Reanudar configuración'))))
        ];
      case _Page.access:
        if (raw is! Map ||
            raw['vmName'] != m.id ||
            raw['username'] != m.id ||
            raw['certificateCount'] is! int ||
            raw['certificateCount'] < 0 ||
            raw['vmIp'] is! String) throw const FormatException();
        final ip = raw['vmIp'] as String;
        final command = raw['sshCommand'];
        final valid = command is String &&
            command.startsWith('ssh -p 443 ${m.id}@') &&
            RegExp(r'^ssh -p 443 [a-zA-Z0-9._-]+@[a-zA-Z0-9][a-zA-Z0-9.-]{0,252}$')
                .hasMatch(command);
        return [
          pair(context.tr('Username', 'Brukernavn', 'Usuario'), m.id),
          if (InternetAddress.tryParse(ip) != null)
            pair(context.tr('Address', 'Adresse', 'Dirección'), ip),
          pair(
              context.tr('Profile SSH keys', 'SSH-nøkler på profilen',
                  'Claves SSH del perfil'),
              raw['certificateCount'].toString()),
          if (valid)
            Row(children: [
              Expanded(
                  child: SelectableText(command,
                      style: const TextStyle(
                          fontFamily: 'monospace', fontSize: 13))),
              IconButton(
                  tooltip: context.tr('Copy SSH command', 'Kopier SSH-kommando',
                      'Copiar comando SSH'),
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: command)),
                  icon: const DesktopIcon(Icons.copy, size: 16))
            ]),
          if (widget.post != null)
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: () => openAccess(password: true),
                    icon: const DesktopIcon(Icons.lock_outline, size: 16),
                    label: Text(context.tr('Sudo password…', 'Sudo-passord…',
                        'Contraseña de sudo…'))))
        ];
      case _Page.history:
        final samples = VmSample.parse(raw, {m.id});
        return [
          for (final sample in samples.take(120))
            pair(sample.timestamp(context), sample.label(context))
        ];
      case _Page.services:
        if (raw is! Map || raw['services'] is! List)
          throw const FormatException();
        final manage = raw['canManage'] == true && widget.services != null;
        return [
          if (manage)
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: () => modify(null),
                    icon: const DesktopIcon(Icons.add, size: 17),
                    label: Text(context.tr('Publish service',
                        'Publiser tjeneste', 'Publicar servicio')))),
          for (final item in (raw['services'] as List).whereType<Map>())
            if (item['name'] is String &&
                item['type'] is String &&
                item['port'] is int)
              Row(children: [
                Expanded(
                    child: pair(
                        item['name'],
                        [
                          "${item['type'].toUpperCase()}",
                          "${item['port']}",
                          if (item['hostname'] is String) item['hostname'],
                          if (item['publicPort'] is int) "${item['publicPort']}"
                        ].join(' · '))),
                if (manage && validServiceId(item['id']))
                  IconButton(
                      tooltip: context.tr('Remove ${item["name"]}',
                          'Fjern ${item["name"]}', 'Eliminar ${item["name"]}'),
                      icon: const DesktopIcon(Icons.remove_circle_outline,
                          size: 18),
                      onPressed: () => modify(item))
              ])
        ];
    }
  }

  bool sending = false, writing = false;
  Future<void> modify(Map? item) async {
    final controls = widget.services;
    if (sending || controls == null || page != _Page.services) return;
    final vm = widget.machine.id;
    final path = 'vm/$vm/public-services';
    final original = rows;
    bool current() =>
        mounted && original == rows && ModalRoute.isCurrentOf(context) == true;
    setState(() => sending = true);
    try {
      Map<String, dynamic>? proposal;
      if (item == null) {
        proposal = await showDialog<Map<String, dynamic>>(
            context: context, builder: (_) => ServiceForm(vm));
        if (proposal == null) return;
      } else if (!validServiceId(item['id']) ||
          !await removeServiceDialog(context, vm, item)) return;
      if (!current()) return;
      setState(() => writing = true);
      final fresh = await widget.read(path);
      if (!current()) return;
      if (fresh is! Map ||
          fresh['canManage'] != true ||
          fresh['services'] is! List) throw const FormatException();
      if (item != null) {
        final same = (fresh['services'] as List)
            .whereType<Map>()
            .singleWhere((s) => s['id'] == item['id']);
        if ([
          'name',
          'port',
          'type',
          'hostname',
          'publicPort'
        ].any((key) => same[key] != item[key])) throw const FormatException();
        final result = await controls.remove('$path/${item["id"]}');
        if (result is! Map || result['ok'] != true)
          throw const FormatException();
      } else if (proposal != null) {
        final result = await controls.create(path, proposal);
        if (result is! Map ||
            !validServiceId(result['id']) ||
            proposal.entries.any((entry) => result[entry.key] != entry.value))
          throw const FormatException();
      }
      if (current()) choose(_Page.services);
    } catch (_) {
      if (current()) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(context.tr(
                'Could not confirm the change. Check public services.',
                'Kunne ikke bekrefte endringen. Sjekk offentlige tjenester.',
                'No se pudo confirmar el cambio. Revisa los servicios públicos.'))));
        choose(_Page.services);
      }
    } finally {
      if (mounted) setState(() => writing = sending = false);
    }
  }

  DialogRoute<void>? accessRoute;
  Future<void> openAccess({bool password = false}) async {
    if (accessRoute != null) return;
    final target = widget;
    late final DialogRoute<void> route;
    route = DialogRoute(
        context: context,
        barrierDismissible: false,
        builder: (_) => password
            ? VmPasswordDialog(
                machine: target.machine,
                read: target.read,
                post: target.post!,
                inScope: () =>
                    mounted && route.isActive && accessRoute == route)
            : VmConsole(
                transport: target.console!,
                read: target.read,
                machine: target.machine,
                inScope: () =>
                    mounted && route.isActive && accessRoute == route));
    accessRoute = route;
    await Navigator.of(context).push(route);
    accessRoute = null;
  }

  void choose(_Page next) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      page = next;
      // A synchronous denial can complete before FutureBuilder attaches on the next frame.
      rows = load(next)..ignore();
    });
  }

  @override
  Widget build(BuildContext context) {
    final labels = {
      _Page.details: context.tr('Details', 'Detaljer', 'Detalles'),
      _Page.history: context.tr('Analytics', 'Analyse', 'Análisis'),
      _Page.services: context.tr(
          'Public services', 'Offentlige tjenester', 'Servicios públicos'),
      if (widget.machine.canAccess)
        _Page.access: context.tr('Access', 'Tilgang', 'Acceso'),
      if (widget.machine.canAccess &&
          (widget.machine.failoverPremium || widget.machine.alwaysPremium) &&
          widget.post != null &&
          widget.put != null)
        _Page.management: context.tr('Management', 'Administrasjon', 'Gestión')
    };
    return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(children: [
            for (final entry in labels.entries)
              TextButton(
                  onPressed: sending ? null : () => choose(entry.key),
                  style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                      backgroundColor: page == entry.key
                          ? Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                          : null),
                  child: Text(entry.value)),
            if (widget.machine.canAccess &&
                widget.machine.state == MachineFilter.running &&
                widget.console != null)
              IconButton(
                  tooltip: context.tr(
                      'Open console', 'Åpne konsoll', 'Abrir consola'),
                  icon: const DesktopIcon(Icons.terminal, size: 18),
                  onPressed: sending ? null : openAccess)
          ]),
          const SizedBox(height: 6),
          if (writing) const LinearProgressIndicator(),
          FutureBuilder<List<Widget>>(
              future: rows,
              builder: (ctx, snap) {
                if (snap.connectionState != ConnectionState.done)
                  return const LinearProgressIndicator();
                if (snap.hasError)
                  return TextButton.icon(
                      onPressed: () => choose(page),
                      icon: const DesktopIcon(Icons.refresh, size: 16),
                      label: Text(context.tr(
                          'Could not load. Retry',
                          'Kunne ikke laste. Prøv igjen',
                          'Error al cargar. Reintentar')));
                final items = snap.data!;
                if (items.isEmpty)
                  return Text(switch (page) {
                    _Page.access => 'SSH',
                    _Page.management => 'Failover',
                    _Page.details => context.tr(
                        'No details', 'Ingen detaljer', 'Sin detalles'),
                    _Page.history => context.tr(
                        'No measurements', 'Ingen målinger', 'Sin mediciones'),
                    _Page.services => context.tr('No public services',
                        'Ingen offentlige tjenester', 'Sin servicios públicos')
                  });
                return ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 215),
                    child: ListView.builder(
                        controller: scroll,
                        shrinkWrap: true,
                        primary: false,
                        itemCount: items.length,
                        itemBuilder: (_, i) => items[i]));
              })
        ]));
  }
}
