import 'dart:async';

import '../desktop_icon.dart';
import '../desktop_theme.dart';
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
  String path,
  Map<String, dynamic> body,
);

class VmInventory extends StatefulWidget {
  const VmInventory({
    super.key,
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
    this.initialScrollOffset = 0,
    this.changes,
    this.get,
    this.post,
    this.put,
    this.remove,
  });
  final ServiceControls? services;
  final ConsoleTransport? console;
  final double initialScrollOffset;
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
  late final ScrollController vmScroll;
  final hostDialogs = HostDialogs();
  DialogRoute<bool>? creation;
  DialogRoute<void>? consoleRoute;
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
        active: () => mounted && creation == route && route.isCurrent,
      ),
    );
    creation = route;
    final changed = await Navigator.of(context).push(route);
    creation = null;
    if (mounted && changed == true) _refresh();
  }

  InventoryLimits limits = const InventoryLimits();
  MachineFilter filter = MachineFilter.all;
  Future<void> editLimits() async {
    final request = widget.targetRequest;
    final next = await showDialog<InventoryLimits>(
        context: context, builder: (_) => _FilterDialog(limits));
    if (!mounted || next == null || request != widget.targetRequest) return;
    if (vmScroll.hasClients) vmScroll.jumpTo(0);
    setState(() {
      limits = next;
      selected.clear();
    });
  }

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
      context,
      targets,
      action,
      machines.length - targets.length,
    );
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not confirm $action for ${failed.join(", ")}. Check status before retrying.',
          ),
        ),
      );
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
    vmScroll = ScrollController(
      initialScrollOffset: widget.initialScrollOffset,
      keepScrollOffset: true,
    );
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
        active: () => mounted,
      ),
    );
  }

  void openConsole(Machine machine) {
    final transport = widget.console;
    final read = widget.get;
    if (consoleRoute != null ||
        transport == null ||
        read == null ||
        !machine.canAccess ||
        machine.state != MachineFilter.running) return;
    late final DialogRoute<void> route;
    route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VmConsole(
        transport: transport,
        read: read,
        machine: machine,
        inScope: () => mounted && consoleRoute == route && route.isActive,
      ),
    );
    consoleRoute = route;
    unawaited(
      Navigator.of(context).push<void>(route).whenComplete(() {
        if (consoleRoute == route) consoleRoute = null;
      }),
    );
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
      limits = const InventoryLimits();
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
    vmScroll.dispose();
    final pendingConsole = consoleRoute;
    if (pendingConsole != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (pendingConsole.isActive)
          pendingConsole.navigator?.removeRoute(pendingConsole);
      });
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Machine>>(
        future: data,
        builder: (context, snapshot) {
          final busy = snapshot.connectionState != ConnectionState.done;
          final machines = snapshot.data ?? const <Machine>[];
          final rows = machines
              .where((m) => limits.accepts(m) && m.matches(search.text, filter))
              .toList();
          final selectable = rows
              .where((m) => m.actions.any((a) => a != 'Rename' && available(a)))
              .toList();
          final chosen =
              selectable.where((m) => selected.contains(m.id)).toList();
          return Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: search,
                      onChanged: (_) {
                        if (vmScroll.hasClients) vmScroll.jumpTo(0);
                        setState(selected.clear);
                      },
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
                                  if (vmScroll.hasClients) vmScroll.jumpTo(0);
                                }),
                                icon: const DesktopIcon(Icons.close),
                              ),
                      ),
                    ),
                  ),
                  if (widget.post != null && widget.authorizeCreation != null)
                    IconButton(
                      tooltip:
                          context.tr('Create VM', 'Opprett VM', 'Crear VM'),
                      icon: const DesktopIcon(Icons.add),
                      onPressed:
                          busy || sending || snapshot.hasError ? null : create,
                    ),
                  if (widget.get != null)
                    IconButton(
                      tooltip: 'Hosts',
                      icon: const DesktopIcon(Icons.dns_outlined),
                      onPressed: sending ? null : () => openHosts(),
                    ),
                  IconButton(
                    tooltip: 'Refresh',
                    icon: const DesktopIcon(Icons.refresh),
                    onPressed: busy || sending
                        ? null
                        : () => setState(() {
                              selected.clear();
                              data = fetch();
                            }),
                  ),
                ],
              ),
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
                      label: const Text('Unable to load machines. Retry'),
                    ),
                  ),
                )
              else if (!busy || machines.isNotEmpty) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 6,
                    children: [
                      IconButton(
                          tooltip: context.tr('Filter inventory',
                              'Filtrer maskiner', 'Filtrar inventario'),
                          onPressed: sending ? null : editLimits,
                          icon: Badge(
                              isLabelVisible: limits.active,
                              child: const DesktopIcon(Icons.filter_list,
                                  size: 16))),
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
                            if (vmScroll.hasClients) vmScroll.jumpTo(0);
                          }),
                        ),
                    ],
                  ),
                ),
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
                                      selected
                                          .addAll(selectable.map((m) => m.id));
                                    } else {
                                      selected.clear();
                                    }
                                  }),
                          child: Text(
                            chosen.isEmpty
                                ? 'Select all'
                                : 'Clear (${chosen.length})',
                          ),
                        ),
                        for (final a in [
                          'Start',
                          'Stop',
                          'Restart',
                          'Restore',
                          'Delete',
                        ])
                          if (available(a) &&
                              chosen.any((m) => m.actions.contains(a)))
                            TextButton(
                              onPressed: sending ? null : () => act(chosen, a),
                              child: Text(a),
                            ),
                      ],
                    ),
                  ),
                Expanded(
                  child: rows.isEmpty
                      ? Center(
                          child: Text(
                            machines.isEmpty
                                ? 'No virtual machines'
                                : 'No matching machines',
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            // Five cards form the compact list viewport only
                            // when there are more rows to scroll. Short
                            // inventories keep the full panel height so
                            // expanded VM details remain visible.
                            final desiredHeight = rows.length > 5
                                ? 5 * 90.0
                                : constraints.maxHeight;
                            final listHeight =
                                constraints.maxHeight < desiredHeight
                                    ? constraints.maxHeight
                                    : desiredHeight;
                            return Align(
                              alignment: Alignment.topCenter,
                              child: SizedBox(
                                width: double.infinity,
                                height: listHeight,
                                child: Scrollbar(
                                  controller: vmScroll,
                                  thumbVisibility: rows.length > 5,
                                  child: ListView.builder(
                                    controller: vmScroll,
                                    scrollCacheExtent:
                                        ScrollCacheExtent.pixels(90),
                                    padding: const EdgeInsets.only(right: 12),
                                    itemCount: rows.length,
                                    itemBuilder: (context, i) {
                                      final vm = rows[i];
                                      return _MachineRow(
                                        key: ValueKey((
                                          vm.id,
                                          widget.targetRequest,
                                        )),
                                        machine: vm,
                                        expand: widget.targetRequest > 0 &&
                                            vm.id == widget.targetID,
                                        resume: widget.userId != null &&
                                                vm.owner == widget.userId &&
                                                vm.organizationId ==
                                                    (widget.organization ==
                                                                'personal' ||
                                                            widget.organization
                                                                .isEmpty
                                                        ? null
                                                        : widget
                                                            .organization) &&
                                                widget.post != null &&
                                                widget.authorizeCreation !=
                                                    null &&
                                                !sending &&
                                                !busy
                                            ? create
                                            : null,
                                        sample: latest[vm.id],
                                        services: widget.services,
                                        console: widget.console,
                                        openConsole: widget.console != null &&
                                                widget.get != null &&
                                                vm.canAccess
                                            ? () => openConsole(vm)
                                            : null,
                                        post: widget.post,
                                        put: widget.put,
                                        read: widget.get,
                                        generation: generation,
                                        checkbox: selectable.contains(vm)
                                            ? Checkbox(
                                                semanticLabel: context.tr(
                                                  'Select ${vm.name}',
                                                  'Velg ${vm.name}',
                                                  'Seleccionar ${vm.name}',
                                                ),
                                                value: selected.contains(vm.id),
                                                onChanged: sending
                                                    ? null
                                                    : (v) => setState(() {
                                                          if (v == true) {
                                                            selected.add(vm.id);
                                                          } else {
                                                            selected
                                                                .remove(vm.id);
                                                          }
                                                        }),
                                              )
                                            : null,
                                        actions: chosen.isEmpty
                                            ? vm.actions
                                                .where(available)
                                                .toList()
                                            : const [],
                                        act: sending || busy
                                            ? null
                                            : (action) => act([vm], action),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ],
          );
        },
      );
}

class _MachineRow extends StatelessWidget {
  final ValueChanged<ResumeTarget>? resume;
  const _MachineRow({
    super.key,
    this.resume,
    required this.machine,
    required this.expand,
    required this.services,
    this.post,
    this.put,
    this.console,
    this.openConsole,
    required this.checkbox,
    required this.actions,
    required this.act,
    required this.read,
    required this.sample,
    required this.generation,
  });
  final VmWrite? post, put;
  final HostRead? read;
  final VmSample? sample;
  final int generation;
  final ServiceControls? services;
  final ConsoleTransport? console;
  final VoidCallback? openConsole;
  final Widget? checkbox;
  final List<String> actions;
  final ValueChanged<String>? act;
  final Machine machine;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = machine;
    final palette = DesktopTheme.of(context);
    final color = switch (m.state) {
      MachineFilter.running => palette.success,
      MachineFilter.stopped => palette.danger,
      _ => palette.textSoft,
    };
    final powerAction = actions.contains('Start')
        ? 'Start'
        : actions.contains('Stop')
            ? 'Stop'
            : null;
    final powerEnglish = powerAction ?? '';
    final powerNorwegian = powerAction == 'Start' ? 'Start' : 'Stopp';
    final powerSpanish = powerAction == 'Start' ? 'Iniciar' : 'Detener';
    final moreActions = actions.where((action) => action != powerAction);
    Widget circleAction({
      required String tooltip,
      required IconData icon,
      required Color foreground,
      required VoidCallback? onPressed,
    }) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            foregroundColor: foreground,
            minimumSize: const Size(34, 34),
            maximumSize: const Size(34, 34),
            padding: EdgeInsets.zero,
            shape: const CircleBorder(),
            side: BorderSide(color: palette.surfaceBorderSoft),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: DesktopIcon(icon,
              size: 16, style: SymbolStyle.resultTargetControl),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border.all(color: palette.surfaceBorderSoft),
          borderRadius: BorderRadius.circular(14),
        ),
        child: ExpansionTile(
          initiallyExpanded: expand,
          tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          backgroundColor: Colors.transparent,
          collapsedBackgroundColor: Colors.transparent,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
          collapsedShape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (checkbox != null) checkbox!,
              Tooltip(
                message: m.status,
                child: DesktopIcon(
                  Icons.circle,
                  size: 9,
                  color: color,
                  semanticLabel: m.status,
                ),
              ),
            ],
          ),
          title: LayoutBuilder(builder: (context, box) {
            final summary = Row(
              children: [
                Flexible(
                  child: Text(
                    m.name,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: palette.text,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (m.cpu.isNotEmpty) ...[
                  const SizedBox(width: 7),
                  _ResourceBadge('${m.cpu} CPU', Icons.memory),
                ],
                if (m.memory.isNotEmpty) ...[
                  const SizedBox(width: 7),
                  _ResourceBadge(m.memory, Icons.sd_storage,
                      highlight: (memoryGiB(m.memory) ?? 0) >= 8),
                ],
              ],
            );
            final meta = _MachineMeta(
                machine: m, sample: sample, color: palette.textMuted);
            final controls = Row(mainAxisSize: MainAxisSize.min, children: [
              if (openConsole != null)
                circleAction(
                  tooltip: context.tr(
                    'Open ${m.name} console',
                    'Åpne konsollen til ${m.name}',
                    'Abrir consola de ${m.name}',
                  ),
                  icon: Icons.terminal,
                  foreground: palette.textMuted,
                  onPressed:
                      m.state == MachineFilter.running ? openConsole : null,
                ),
              if (openConsole != null && powerAction != null)
                const SizedBox(width: 6),
              if (powerAction != null)
                circleAction(
                  tooltip: context.tr(
                    '$powerEnglish ${m.name}',
                    '$powerNorwegian ${m.name}',
                    '$powerSpanish ${m.name}',
                  ),
                  icon: powerAction == 'Start'
                      ? Icons.play_arrow_outlined
                      : Icons.stop_outlined,
                  foreground: powerAction == 'Start'
                      ? palette.success
                      : palette.textMuted,
                  onPressed: act == null ? null : () => act!(powerAction),
                ),
              if (moreActions.isNotEmpty &&
                  (openConsole != null || powerAction != null))
                const SizedBox(width: 6),
              if (moreActions.isNotEmpty)
                PopupMenuButton<String>(
                  enabled: act != null,
                  tooltip: context.tr(
                    'More actions for ${m.name}',
                    'Flere handlinger for ${m.name}',
                    'Más acciones para ${m.name}',
                  ),
                  style: IconButton.styleFrom(
                    foregroundColor: palette.textMuted,
                    minimumSize: const Size(34, 34),
                    maximumSize: const Size(34, 34),
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                    side: BorderSide(color: palette.surfaceBorderSoft),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const DesktopIcon(
                    Icons.more_horiz,
                    size: 16,
                    style: SymbolStyle.resultTargetControl,
                  ),
                  position: PopupMenuPosition.under,
                  onSelected: act,
                  itemBuilder: (_) => [
                    for (final action in moreActions)
                      PopupMenuItem(
                        value: action,
                        child: Text(_machineActionLabel(context, action)),
                      ),
                  ],
                ),
            ]);
            final details = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [summary, const SizedBox(height: 6), meta]);
            return ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 58),
                child: box.maxWidth >= 360
                    ? Row(children: [
                        Expanded(child: details),
                        const SizedBox(width: 8),
                        controls
                      ])
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                            details,
                            Align(
                                alignment: Alignment.centerRight,
                                child: controls)
                          ]));
          }),
          children: [
            if (read != null &&
                RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,62}$').hasMatch(m.id))
              VmDetails(
                resume: resume,
                key: ValueKey((
                  m.id,
                  generation,
                  Localizations.localeOf(context),
                )),
                machine: m,
                services: services,
                console: console,
                post: post,
                put: put,
                read: read!,
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: SelectableText(
                    [
                      m.status,
                      m.reason,
                      m.id,
                      m.host,
                      m.system,
                      m.address,
                    ].where((s) => s.isNotEmpty).join('\n'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _machineActionLabel(BuildContext context, String action) =>
    switch (action) {
      'Start' => context.tr('Start', 'Start', 'Iniciar'),
      'Stop' => context.tr('Stop', 'Stopp', 'Detener'),
      'Restart' => context.tr('Restart', 'Start på nytt', 'Reiniciar'),
      'Rename' => context.tr('Rename', 'Gi nytt navn', 'Cambiar nombre'),
      'Restore' => context.tr('Restore', 'Gjenopprett', 'Restaurar'),
      'Delete' => context.tr('Delete', 'Slett', 'Eliminar'),
      _ => action,
    };

class _ResourceBadge extends StatelessWidget {
  const _ResourceBadge(this.label, this.icon, {this.highlight = false});
  final IconData icon;
  final bool highlight;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = DesktopTheme.of(context);
    final tint = highlight ? palette.warning : palette.success;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: .10),
        border: Border.all(color: tint.withValues(alpha: .46)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        DesktopIcon(icon, size: 11, color: tint),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: tint,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
        )
      ]),
    );
  }
}

class _MachineMeta extends StatelessWidget {
  const _MachineMeta({
    required this.machine,
    required this.sample,
    required this.color,
  });
  final Machine machine;
  final VmSample? sample;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final values = [
      if (machine.organization.isNotEmpty) machine.organization,
      if (machine.owner.isNotEmpty) machine.owner,
      if (sample != null && sample!.label(context).isNotEmpty)
        sample!.label(context),
    ];
    if (values.isEmpty)
      return Text(machine.status, style: TextStyle(color: color));
    return Wrap(
      spacing: 7,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          values.first,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
        ),
        if (values.length > 1) ...[
          Text('·', style: TextStyle(color: color)),
          DesktopIcon(Icons.person_outline, size: 13, color: color),
          Text(
            values[1],
            style:
                Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
          ),
        ],
      ],
    );
  }
}

class _FilterDialog extends StatefulWidget {
  const _FilterDialog(this.initial);
  final InventoryLimits initial;
  @override
  State<_FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<_FilterDialog> {
  late String cpu = widget.initial.cpu,
      memory = widget.initial.memory,
      editor = widget.initial.editor;
  late MachineLifecycle lifecycle = widget.initial.lifecycle;
  final form = GlobalKey<FormState>();
  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    Widget field(String title, String initial, ValueChanged<String> save,
            {bool numeric = true}) =>
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextFormField(
                initialValue: initial,
                decoration: InputDecoration(
                    labelText: title,
                    hintText: numeric
                        ? tr('Any', 'Alle', 'Cualquiera')
                        : tr(
                            'with, without, or exact ID',
                            'with, without eller eksakt ID',
                            'with, without o ID exacto')),
                validator: (value) {
                  if (!numeric || value == null || value.trim().isEmpty)
                    return null;
                  final n = double.tryParse(value.trim());
                  return n != null && n.isFinite && n >= 0
                      ? null
                      : tr(
                          'Enter a non-negative number',
                          'Angi et positivt tall eller null',
                          'Introduce un número no negativo');
                },
                onSaved: (value) => save(value?.trim() ?? '')));
    return AlertDialog(
        scrollable: true,
        title: Text(
            tr('Filter inventory', 'Filtrer maskiner', 'Filtrar inventario')),
        content: SizedBox(
            width: 380,
            child: Form(
                key: form,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  DropdownButton<MachineLifecycle>(
                      value: lifecycle,
                      isExpanded: true,
                      items: [
                        for (final type in MachineLifecycle.values)
                          DropdownMenuItem(
                              value: type,
                              child: Text(switch (type) {
                                MachineLifecycle.all => tr(
                                    'All lifecycle states',
                                    'Alle tilstander',
                                    'Todos los estados'),
                                MachineLifecycle.active =>
                                  tr('Active', 'Aktive', 'Activas'),
                                MachineLifecycle.scheduled => tr(
                                    'Scheduled deletion',
                                    'Planlagt sletting',
                                    'Eliminación programada'),
                              }))
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => lifecycle = v);
                      }),
                  field(
                      tr('Minimum CPU cores', 'Minste antall CPU-kjerner',
                          'Núcleos mínimos de CPU'),
                      cpu,
                      (v) => cpu = v),
                  field(
                      tr('Minimum memory (GiB)', 'Minste minne (GiB)',
                          'Memoria mínima (GiB)'),
                      memory,
                      (v) => memory = v),
                  field(
                      tr('Editor access', 'Redigeringstilgang',
                          'Acceso de editor'),
                      editor,
                      (v) => editor = v,
                      numeric: false)
                ]))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, const InventoryLimits()),
              child: Text(tr('Reset', 'Tilbakestill', 'Restablecer'))),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel)),
          FilledButton(
              onPressed: () {
                if (!form.currentState!.validate()) return;
                form.currentState!.save();
                Navigator.pop(
                    context,
                    InventoryLimits(
                        cpu: cpu,
                        memory: memory,
                        editor: editor,
                        lifecycle: lifecycle));
              },
              child: Text(tr('Apply', 'Bruk', 'Aplicar')))
        ]);
  }
}
