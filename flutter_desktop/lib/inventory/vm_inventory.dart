import 'package:material_ui/material_ui.dart';
import 'machine.dart';

typedef VmWrite = Future<Object?> Function(
    String path, Map<String, dynamic> body);

class VmInventory extends StatefulWidget {
  const VmInventory({super.key, required this.load, this.post, this.put});
  final VmWrite? post, put;
  final Future<Object?> Function() load;

  @override
  State<VmInventory> createState() => _VmInventoryState();
}

class _VmInventoryState extends State<VmInventory> {
  final search = TextEditingController();
  MachineFilter filter = MachineFilter.all;
  bool sending = false;

  Future<void> act(Machine m, String action) async {
    if (sending || !m.actions.contains(action)) return;
    final rename = action == 'Rename';
    var name = m.name;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text('$action ${m.name}?'),
                content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Instance: ${m.id}'),
                      if (rename)
                        TextFormField(
                            initialValue: m.name,
                            autofocus: true,
                            decoration: const InputDecoration(
                                labelText: 'Display name'),
                            onChanged: (value) => name = value.trim()),
                    ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(rename ? 'Save' : action)),
                ]));
    if (confirmed != true ||
        !mounted ||
        sending ||
        (rename && (name.isEmpty || name == m.name))) return;
    setState(() => sending = true);
    try {
      if (rename) {
        await widget.put!('vm/${m.id}/display-name', {'displayName': name});
      } else {
        await widget.post!('vm/${m.id}/${action.toLowerCase()}', {});
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not confirm $action. Check the machine before retrying.')));
    } finally {
      if (mounted)
        setState(() {
          sending = false;
          data = fetch();
        });
    }
  }

  late Future<List<Machine>> data;

  @override
  void initState() {
    super.initState();
    data = fetch();
  }

  Future<List<Machine>> fetch() async => Machine.parse(await widget.load());

  @override
  void dispose() {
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
          return Column(children: [
            Row(children: [
              Expanded(
                  child: TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search virtual machines',
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () => setState(search.clear),
                          icon: const Icon(Icons.close)),
                ),
              )),
              IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh),
                  onPressed: busy || sending
                      ? null
                      : () => setState(() => data = fetch())),
            ]),
            if (busy || sending) const LinearProgressIndicator(),
            if (snapshot.hasError)
              Expanded(
                  child: Center(
                      child: TextButton.icon(
                          onPressed: () => setState(() => data = fetch()),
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
                          onSelected: (_) => setState(() => filter = entry))
                  ])),
              Expanded(
                  child: rows.isEmpty
                      ? Center(
                          child: Text(machines.isEmpty
                              ? 'No virtual machines'
                              : 'No matching machines'))
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (context, i) => _MachineRow(
                                  key: ValueKey(rows[i].id),
                                  machine: rows[i],
                                  buttons: [
                                    for (final action in rows[i].actions)
                                      if (action == 'Rename'
                                          ? widget.put != null
                                          : widget.post != null)
                                        TextButton(
                                            onPressed: sending
                                                ? null
                                                : () => act(rows[i], action),
                                            child: Text(action))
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
