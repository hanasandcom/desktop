import '../desktop_icon.dart';
import 'vm_resume.dart';
import 'host_dialogs.dart';
import 'vm_create.dart';
import 'package:material_ui/material_ui.dart';
import 'machine.dart';
import '../destinations.dart';
import 'vm_details.dart';
import 'vm_services.dart';
import 'vm_console.dart';
import 'host_panel.dart';
import 'vm_confirmation.dart';

typedef VmWrite = Future<Object?> Function(
    String path, Map<String, dynamic> body);

class VmInventory extends StatefulWidget {
  const VmInventory(
      {super.key,
      required this.load,
      this.userId,
      this.authorizeCreation,
      this.targetID,
      this.targetRequest = 0,
      this.hostRequest = 0,
      this.hostConsole,
      this.updates,
      this.organization = "personal",
      this.services,
      this.console,
      this.changes,
      this.get,
      this.post,
      this.put,
      this.remove});
  final ServiceControls? services;
  final ConsoleTransport? console;
  final int hostRequest;
  final String? targetID;
  final int targetRequest;
  final ConsoleOpen? hostConsole;
  final HostRead? updates;
  final Future<void> Function()? authorizeCreation;
  final String? userId;
  final String organization;
  final Listenable? changes;
  final HostRead? get;
  final VmWrite? post, put, remove;
  final Future<Object?> Function() load;

  @override
  State<VmInventory> createState() => _VmInventoryState();
}

class _VmInventoryState extends State<VmInventory> {
  final search = TextEditingController();
  final hostDialogs = HostDialogs();
  DialogRoute<bool>? creation;
  Future<void> create([ResumeTarget? resume]) async {
    if (creation != null) return;
    final target = widget;
    late final DialogRoute<bool> route;
    route = DialogRoute(
        context: context,
        barrierDismissible: false,
        builder: (_) => VmCreate(
            resume: resume,
            authorize: () async {
              await target.authorizeCreation!();
              if (resume != null && mounted && route.isCurrent)
                await verifyResume(target.get!, resume);
            },
            load: target.load,
            post: target.post!,
            organization: target.organization,
            active: () => mounted && creation == route && route.isCurrent));
    creation = route;
    final changed = await Navigator.of(context).push(route);
    creation = null;
    if (mounted && changed == true) _refresh();
  }

  MachineFilter filter = MachineFilter.all;
  bool sending = false;

  final selected = <String>{};
  bool available(String action) => switch (action) {
        'Delete' => widget.remove != null,
        'Rename' => widget.put != null,
        _ => widget.post != null,
      };
  Future<void> act(List<Machine> machines, String action) async {
    final targets = machines.where((m) => m.actions.contains(action)).toList();
    if (sending || targets.isEmpty || !available(action)) return;
    final name = await confirmVmAction(
        context, targets, action, machines.length - targets.length);
    if (!mounted || sending || name == null) return;
    setState(() => sending = true);
    final failed = <String>[];
    for (final m in targets) {
      if (!mounted) return;
      try {
        if (action == 'Rename') {
          await widget.put!('vm/${m.id}/display-name', {'displayName': name});
        } else if (action == 'Delete') {
          await widget.remove!('vm/${m.id}', {'confirmation': m.id});
        } else {
          await widget.post!('vm/${m.id}/${action.toLowerCase()}', {});
        }
      } catch (_) {
        failed.add(m.id);
      }
    }
    if (!mounted) return;
    if (failed.isNotEmpty)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Could not confirm $action for ${failed.join(", ")}. Check status before retrying.')));
    setState(() {
      sending = false;
      selected.clear();
      data = fetch();
    });
  }

  late Future<List<Machine>> data;

  @override
  void initState() {
    super.initState();
    widget.changes?.addListener(_refresh);
    if (widget.targetRequest > 0) search.text = widget.targetID ?? '';
    data = fetch();
    if (widget.hostRequest > 0) scheduleHosts();
  }

  void openHosts() {
    if (sending || widget.get == null || creation != null) return;
    hostDialogs.show<void>(
        context: context,
        builder: (ctx) => HostPanel(
            dialogs: hostDialogs,
            read: widget.get!,
            updates: widget.updates,
            console: widget.hostConsole,
            write: widget.post,
            active: () => mounted));
  }

  void scheduleHosts() {
    final ticket = widget.hostRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ticket == widget.hostRequest &&
          TickerMode.valuesOf(context).enabled &&
          ModalRoute.of(context)?.isCurrent == true) openHosts();
    });
  }

  void _refresh() {
    if (mounted && !sending)
      setState(() {
        data = fetch();
      });
  }

  @override
  void didUpdateWidget(VmInventory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.targetRequest != oldWidget.targetRequest &&
        widget.targetRequest > 0) {
      search.text = widget.targetID ?? '';
      filter = MachineFilter.all;
      selected.clear();
      data = fetch();
    }
    if (widget.hostRequest > 0 && widget.hostRequest != oldWidget.hostRequest)
      scheduleHosts();
    if (widget.changes != oldWidget.changes) {
      oldWidget.changes?.removeListener(_refresh);
      widget.changes?.addListener(_refresh);
    }
  }

  int generation = 0;
  Map<String, VmSample> latest = {};
  Future<List<Machine>> fetch() async {
    final ticket = ++generation;
    final machines = Machine.parse(await widget.load());
    if (!mounted || ticket != generation) return machines;
    latest = {};
    final running = machines
        .where((m) => m.state == MachineFilter.running)
        .map((m) => m.id)
        .toSet();
    if (widget.get != null && running.isNotEmpty) loadMetrics(ticket, running);
    return machines;
  }

  Future<void> loadMetrics(int ticket, Set<String> running) async {
    try {
      final rows = VmSample.parse(await widget.get!('vm/metrics'), running);
      if (!mounted || ticket != generation) return;
      setState(() {
        for (final row in rows) {
          latest.putIfAbsent(row.name, () => row);
        }
      });
    } catch (_) {
      // Inventory remains available. Per-machine metrics expose a retry.
    }
  }

  @override
  void dispose() {
    widget.changes?.removeListener(_refresh);
    final route = creation;
    if (route != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    hostDialogs.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Machine>>(
        future: data,
        builder: (context, snapshot) {
          final busy = snapshot.connectionState != ConnectionState.done;
          final machines = snapshot.data ?? const <Machine>[];
          final rows =
              machines.where((m) => m.matches(search.text, filter)).toList();
          final selectable = rows
              .where((m) => m.actions.any((a) => a != 'Rename' && available(a)))
              .toList();
          final chosen =
              selectable.where((m) => selected.contains(m.id)).toList();
          return Column(children: [
            Row(children: [
              Expanded(
                  child: TextField(
                controller: search,
                onChanged: (_) => setState(selected.clear),
                decoration: InputDecoration(
                  prefixIcon: const DesktopIcon(Icons.search),
                  hintText: 'Search virtual machines',
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () => setState(() {
                                search.clear();
                                selected.clear();
                              }),
                          icon: const DesktopIcon(Icons.close)),
                ),
              )),
              if (widget.post != null && widget.authorizeCreation != null)
                IconButton(
                    tooltip: context.tr('Create VM', 'Opprett VM', 'Crear VM'),
                    icon: const DesktopIcon(Icons.add),
                    onPressed:
                        busy || sending || snapshot.hasError ? null : create),
              if (widget.get != null)
                IconButton(
                    tooltip: 'Hosts',
                    icon: const DesktopIcon(Icons.dns_outlined),
                    onPressed: sending ? null : () => openHosts()),
              IconButton(
                  tooltip: 'Refresh',
                  icon: const DesktopIcon(Icons.refresh),
                  onPressed: busy || sending
                      ? null
                      : () => setState(() {
                            selected.clear();
                            data = fetch();
                          })),
            ]),
            if (busy || sending) const LinearProgressIndicator(),
            if (snapshot.hasError)
              Expanded(
                  child: Center(
                      child: TextButton.icon(
                          onPressed: () => setState(() {
                                selected.clear();
                                data = fetch();
                              }),
                          icon: const DesktopIcon(Icons.refresh),
                          label: const Text('Unable to load machines. Retry'))))
            else if (!busy || machines.isNotEmpty) ...[
              Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(spacing: 6, children: [
                    for (final entry in MachineFilter.values)
                      ChoiceChip(
                          label: Text(switch (entry) {
                            MachineFilter.all => 'All (${machines.length})',
                            MachineFilter.running => 'Running',
                            MachineFilter.stopped => 'Stopped',
                            MachineFilter.other => 'Other',
                          }),
                          selected: entry == filter,
                          onSelected: (_) => setState(() {
                                filter = entry;
                                selected.clear();
                              }))
                  ])),
              if (selectable.isNotEmpty)
                Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton(
                              onPressed: sending
                                  ? null
                                  : () => setState(() {
                                        if (chosen.isEmpty) {
                                          selected.addAll(
                                              selectable.map((m) => m.id));
                                        } else {
                                          selected.clear();
                                        }
                                      }),
                              child: Text(chosen.isEmpty
                                  ? 'Select all'
                                  : 'Clear (${chosen.length})')),
                          for (final a in [
                            'Start',
                            'Stop',
                            'Restart',
                            'Restore',
                            'Delete'
                          ])
                            if (available(a) &&
                                chosen.any((m) => m.actions.contains(a)))
                              TextButton(
                                  onPressed:
                                      sending ? null : () => act(chosen, a),
                                  child: Text(a))
                        ])),
              Expanded(
                  child: rows.isEmpty
                      ? Center(
                          child: Text(machines.isEmpty
                              ? 'No virtual machines'
                              : 'No matching machines'))
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (context, i) {
                            final vm = rows[i];
                            return _MachineRow(
                                key: ValueKey((vm.id, widget.targetRequest)),
                                machine: vm,
                                expand: widget.targetRequest > 0 &&
                                    vm.id == widget.targetID,
                                resume: widget.userId != null &&
                                        vm.owner == widget.userId &&
                                        vm.organizationId ==
                                            (widget.organization ==
                                                        'personal' ||
                                                    widget.organization.isEmpty
                                                ? null
                                                : widget.organization) &&
                                        widget.post != null &&
                                        widget.authorizeCreation != null &&
                                        !sending &&
                                        !busy
                                    ? create
                                    : null,
                                sample: latest[vm.id],
                                services: widget.services,
                                console: widget.console,
                                post: widget.post,
                                put: widget.put,
                                read: widget.get,
                                generation: generation,
                                checkbox: selectable.contains(vm)
                                    ? Checkbox(
                                        semanticLabel: context.tr(
                                            'Select ${vm.name}',
                                            'Velg ${vm.name}',
                                            'Seleccionar ${vm.name}'),
                                        value: selected.contains(vm.id),
                                        onChanged: sending
                                            ? null
                                            : (v) => setState(() {
                                                  if (v == true) {
                                                    selected.add(vm.id);
                                                  } else {
                                                    selected.remove(vm.id);
                                                  }
                                                }))
                                    : null,
                                actions: chosen.isEmpty
                                    ? vm.actions.where(available).toList()
                                    : const [],
                                act: sending || busy
                                    ? null
                                    : (action) => act([vm], action));
                          })),
            ],
          ]);
        },
      );
}

class _MachineRow extends StatelessWidget {
  final ValueChanged<ResumeTarget>? resume;
  const _MachineRow(
      {super.key,
      this.resume,
      required this.machine,
      required this.expand,
      required this.services,
      this.post,
      this.put,
      this.console,
      required this.checkbox,
      required this.actions,
      required this.act,
      required this.read,
      required this.sample,
      required this.generation});
  final VmWrite? post, put;
  final HostRead? read;
  final VmSample? sample;
  final int generation;
  final ServiceControls? services;
  final ConsoleTransport? console;
  final Widget? checkbox;
  final List<String> actions;
  final ValueChanged<String>? act;
  final Machine machine;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = machine;
    final secondary = theme.colorScheme.onSurfaceVariant;
    final color = switch (m.state) {
      MachineFilter.running => theme.brightness == Brightness.dark
          ? Colors.green.shade300
          : Colors.green.shade800,
      MachineFilter.stopped => theme.colorScheme.error,
      _ => secondary,
    };
    final subtitle = [m.organization, m.owner, m.address]
        .where((s) => s.isNotEmpty)
        .join('  ·  ');
    return ExpansionTile(
      initiallyExpanded: expand,
      tilePadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Row(mainAxisSize: MainAxisSize.min, children: [
        if (checkbox != null) checkbox!,
        Tooltip(
            message: m.status,
            child: DesktopIcon(Icons.circle,
                size: 10, color: color, semanticLabel: m.status))
      ]),
      trailing: actions.isEmpty
          ? null
          : PopupMenuButton<String>(
              enabled: act != null,
              tooltip: context.tr('Actions for ${m.name}',
                  'Handlinger for ${m.name}', 'Acciones para ${m.name}'),
              icon: const DesktopIcon(Icons.more_horiz),
              position: PopupMenuPosition.under,
              onSelected: act,
              itemBuilder: (_) => [
                    for (final action in actions)
                      PopupMenuItem(
                          value: action,
                          child: Text(switch (action) {
                            'Start' => context.tr('Start', 'Start', 'Iniciar'),
                            'Stop' => context.tr('Stop', 'Stopp', 'Detener'),
                            'Restart' => context.tr(
                                'Restart', 'Start på nytt', 'Reiniciar'),
                            'Rename' => context.tr(
                                'Rename', 'Gi nytt navn', 'Cambiar nombre'),
                            'Restore' =>
                              context.tr('Restore', 'Gjenopprett', 'Restaurar'),
                            'Delete' =>
                              context.tr('Delete', 'Slett', 'Eliminar'),
                            _ => action
                          }))
                  ]),
      title: Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(m.name, style: theme.textTheme.titleSmall),
            for (final text in [
              if (sample != null) sample!.label(context),
              if (sample != null) sample!.timestamp(context),
              if (sample?.cpu == null && m.cpu.isNotEmpty) '${m.cpu} CPU',
              if (sample?.used == null && m.memory.isNotEmpty) m.memory
            ])
              Text(text,
                  style:
                      theme.textTheme.labelSmall?.copyWith(color: secondary)),
          ]),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle,
              style: theme.textTheme.bodySmall?.copyWith(color: secondary)),
      children: [
        if (read != null &&
            RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,62}$').hasMatch(m.id))
          VmDetails(
              resume: resume,
              key:
                  ValueKey((m.id, generation, Localizations.localeOf(context))),
              machine: m,
              services: services,
              console: console,
              post: post,
              put: put,
              read: read!)
        else
          Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: SelectableText([
                    m.status,
                    m.reason,
                    m.id,
                    m.host,
                    m.system,
                    m.address
                  ].where((s) => s.isNotEmpty).join('\n')))),
      ],
    );
  }
}
