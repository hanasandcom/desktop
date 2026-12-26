import 'package:material_ui/material_ui.dart';
import 'machine.dart';
import 'host_panel.dart';
import 'vm_confirmation.dart';

typedef VmWrite = Future<Object?> Function(
    String path, Map<String, dynamic> body);

class VmInventory extends StatefulWidget {
  const VmInventory(
      {super.key,
      required this.load,
      this.changes,
      this.get,
      this.post,
      this.put,
      this.remove});
  final Listenable? changes;
  final HostRead? get;
  final VmWrite? post, put, remove;
  final Future<Object?> Function() load;

  @override
  State<VmInventory> createState() => _VmInventoryState();
}

class _VmInventoryState extends State<VmInventory> {
  final search = TextEditingController();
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
    data = fetch();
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
    if (widget.changes != oldWidget.changes) {
      oldWidget.changes?.removeListener(_refresh);
      widget.changes?.addListener(_refresh);
    }
  }

  Future<List<Machine>> fetch() async => Machine.parse(await widget.load());

  @override
  void dispose() {
    widget.changes?.removeListener(_refresh);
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
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search virtual machines',
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () => setState(() {
                                search.clear();
                                selected.clear();
                              }),
                          icon: const Icon(Icons.close)),
                ),
              )),
              if (widget.get != null)
                IconButton(
                    tooltip: 'Hosts',
                    icon: const Icon(Icons.dns_outlined),
                    onPressed: sending
                        ? null
                        : () => showDialog<void>(
                            context: context,
                            builder: (ctx) => HostPanel(
                                read: widget.get!,
                                write: widget.post,
                                active: () => mounted))),
              IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh),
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
                          icon: const Icon(Icons.refresh),
                          label: const Text('Unable to load machines. Retry'))))
            else if (!busy) ...[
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
                          itemBuilder: (context, i) => Row(children: [
                                if (selectable.contains(rows[i]))
                                  Checkbox(
                                      semanticLabel: 'Select ${rows[i].name}',
                                      value: selected.contains(rows[i].id),
                                      onChanged: sending
                                          ? null
                                          : (v) => setState(() {
                                                if (v == true) {
                                                  selected.add(rows[i].id);
                                                } else {
                                                  selected.remove(rows[i].id);
                                                }
                                              })),
                                Expanded(
                                    child: _MachineRow(
                                        key: ValueKey(rows[i].id),
                                        machine: rows[i],
                                        buttons: [
                                      for (final action in rows[i].actions)
                                        if (available(action) && chosen.isEmpty)
                                          TextButton(
                                              onPressed: sending
                                                  ? null
                                                  : () =>
                                                      act([rows[i]], action),
                                              child: Text(action))
                                    ]))
                              ]))),
            ],
          ]);
        },
      );
}

class _MachineRow extends StatelessWidget {
  const _MachineRow({super.key, required this.machine, required this.buttons});
  final List<Widget> buttons;
  final Machine machine;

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
      tilePadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Tooltip(
          message: m.status,
          child: Icon(Icons.circle,
              size: 10, color: color, semanticLabel: m.status)),
      title: Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(m.name, style: theme.textTheme.titleSmall),
            for (final text in [
              if (m.cpu.isNotEmpty) '${m.cpu} CPU',
              if (m.memory.isNotEmpty) m.memory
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
        if (buttons.isNotEmpty) Wrap(children: buttons),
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
