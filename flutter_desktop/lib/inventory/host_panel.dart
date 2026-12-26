import 'package:material_ui/material_ui.dart';

import '../destinations.dart';
import 'host_power.dart';
export 'host_power.dart' show HostRead, HostWrite;

class HostPanel extends StatefulWidget {
  const HostPanel(
      {super.key, required this.read, required this.active, this.write});
  final HostRead read;
  final HostWrite? write;
  final bool Function() active;
  @override
  State<HostPanel> createState() => _HostPanelState();
}

class _HostPanelState extends State<HostPanel> {
  late Future<Object?> overview = widget.read('host-overview');
  bool working = false;
  bool confirming = false;
  String? notice;

  Future<void> inspect(String id) async {
    if (working || !widget.active()) return;
    setState(() {
      working = true;
      notice = null;
    });
    try {
      final impact = await HostImpact.read(id, widget.read);
      if (!mounted || !widget.active()) return;
      final name = impact.name, counts = impact.counts;
      final canPower = widget.write != null && impact.verified;
      setState(() => confirming = true);
      final action = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(name),
                  scrollable: true,
                  content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Running VMs: ${counts["runningVmCount"]}'),
                        Text(
                            'Running services: ${counts["runningServiceCount"]}'),
                        Text('Unverified VMs: ${counts["unverifiedVmCount"]}'),
                        if (!canPower)
                          const Text('Power controls unavailable.'),
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close')),
                    if (canPower) ...[
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, 'reboot'),
                          child: const Text('Restart')),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, 'poweroff'),
                          child: const Text('Power off')),
                    ]
                  ]));
      if (!mounted || !widget.active() || action == null || !canPower) return;
      final confirmed = !impact.active ||
          await confirmPower(context, name, action, counts) == true;
      if (!mounted || !widget.active() || !confirmed) return;
      setState(() => confirming = false);
      await impact.request(action, widget.write!, confirmed: confirmed);
      notice = 'Request sent to $name. Refresh to check status.';
    } catch (_) {
      notice = 'Could not confirm host state. Refresh before retrying.';
    } finally {
      if (mounted)
        setState(() {
          working = false;
          confirming = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('Hosts'),
          scrollable: true,
          content: SizedBox(
              width: 460,
              child: FutureBuilder<Object?>(
                  future: overview,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done)
                      return const LinearProgressIndicator();
                    final result = snap.data;
                    if (result is! Map || result['hosts'] is! List)
                      return const Text(
                          'Hosts unavailable for this workspace.');
                    final hosts = (result['hosts'] as List)
                        .whereType<Map>()
                        .where((m) => m['id'] == 'inspur' || m['id'] == 'ovh');
                    return Column(mainAxisSize: MainAxisSize.min, children: [
                      if (hosts.isEmpty) const Text('No hosts available.'),
                      for (final host in hosts)
                        ListTile(
                            title: Text(host['name']?.toString() ?? host['id']),
                            subtitle: Text([
                              host['status'],
                              host['hostname'],
                              host['operatingSystem']
                            ].whereType<String>().join(' · ')),
                            leading: Icon(Icons.circle,
                                size: 10,
                                color: host['status'] == 'online'
                                    ? Colors.green
                                    : Theme.of(context).colorScheme.error),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: working ? null : () => inspect(host['id'])),
                      if (working && !confirming)
                        const LinearProgressIndicator(),
                      if (notice != null) Text(notice!),
                    ]);
                  })),
          actions: [
            TextButton(
                onPressed: working || !widget.active()
                    ? null
                    : () => setState(() {
                          notice = null;
                          overview = widget.read('host-overview');
                        }),
                child: const Text('Refresh')),
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done')),
          ]);
}

Future<bool?> confirmPower(
    BuildContext context, String name, String action, Map<String, int> counts) {
  var input = '';
  final label = action == 'poweroff'
      ? context.tr('Power off', 'Slå av', 'Apagar')
      : context.tr('Restart', 'Start på nytt', 'Reiniciar');
  final vms = counts['runningVmCount'],
      services = counts['runningServiceCount'];
  return showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
                  title: Text('$label $name?'),
                  scrollable: true,
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(context.tr(
                        'This interrupts $vms VMs and $services services.',
                        'Dette avbryter $vms virtuelle maskiner og $services tjenester.',
                        'Se interrumpirán $vms máquinas virtuales y $services servicios.')),
                    if (action == 'poweroff')
                      Text(context.tr(
                          'You may need physical access to turn the host back on.',
                          'Du kan trenge fysisk tilgang for å slå på verten igjen.',
                          'Puede que necesites acceso físico para volver a encender el servidor.')),
                    TextField(
                        autofocus: true,
                        decoration: InputDecoration(
                            labelText: context.tr(
                                'Type $name to confirm',
                                'Skriv $name for å bekrefte',
                                'Escribe $name para confirmar')),
                        onChanged: (v) => update(() => input = v)),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child:
                            Text(context.tr('Cancel', 'Avbryt', 'Cancelar'))),
                    FilledButton(
                        onPressed: input == name
                            ? () => Navigator.pop(ctx, true)
                            : null,
                        child: Text(label))
                  ])));
}
