import '../desktop_icon.dart';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'host_power.dart';
import 'machine.dart';

String _requestId() {
  final random = Random.secure();
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replaceAllMapped(
      RegExp('[xy]'),
      (m) => (m[0] == 'x' ? random.nextInt(16) : 8 + random.nextInt(4))
          .toRadixString(16));
}

enum _Change { failover, always, switchHost }

class VmManagement extends StatefulWidget {
  const VmManagement(
      {super.key,
      required this.machine,
      required this.read,
      required this.post,
      required this.put});
  final Machine machine;
  final HostRead read;
  final HostWrite post, put;
  @override
  State<VmManagement> createState() => _VmManagementState();
}

class _VmManagementState extends State<VmManagement> {
  late Machine vm = widget.machine;
  bool busy = false, queued = false, stale = false;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  bool get current => mounted && ModalRoute.isCurrentOf(context) == true;
  String get hosts =>
      '${hostNames[vm.host] ?? vm.host} → ${hostNames[vm.standby] ?? vm.standby}';
  Future<void> change(_Change action) async {
    if (!current || busy || stale || queued) return;
    final moving = action == _Change.switchHost;
    final always = action == _Change.always;
    final enabled = always ? vm.alwaysEnabled : vm.failoverEnabled;
    if (!vm.canAccess ||
        !(always ? vm.alwaysPremium : vm.failoverPremium) ||
        moving && !vm.canSwitch) return;
    final feature = always
        ? tr('Always running', 'Alltid på', 'Siempre activa')
        : 'Failover';
    final verb = moving
        ? tr('Switch host', 'Bytt vert', 'Cambiar servidor')
        : enabled
            ? tr('Disable', 'Deaktiver', 'Desactivar')
            : tr('Enable', 'Aktiver', 'Activar');
    setState(() => busy = true);
    try {
      final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title:
                      Text(moving ? verb : '$verb ${feature.toLowerCase()}?'),
                  content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            vm.name == vm.id ? vm.id : '${vm.name} · ${vm.id}'),
                        if (!always && !moving) ...[
                          const SizedBox(height: 10),
                          Text(enabled
                              ? tr(
                                  'The standby copy will stop syncing.',
                                  'Standbykopien slutter å synkronisere.',
                                  'La copia de reserva dejará de sincronizarse.')
                              : tr(
                                  'A standby copy will be synchronized.',
                                  'En standbykopi blir synkronisert.',
                                  'Se sincronizará una copia de reserva.'))
                        ],
                        if (moving) ...[
                          Text(hosts),
                          const SizedBox(height: 10),
                          Text(tr(
                              'The VM will stop briefly during the final disk copy.',
                              'VM-en stopper kort under siste diskkopiering.',
                              'La VM se detendrá brevemente durante la copia final.'))
                        ]
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(tr('Cancel', 'Avbryt', 'Cancelar'))),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(verb))
                  ]));
      if (ok != true || !current) return;
      final fresh = Machine.parse(await widget.read('vms'))
          .singleWhere((m) => m.id == vm.id);
      if (!current) return;
      if (!fresh.canAccess ||
          fresh.name != vm.name ||
          fresh.host != vm.host ||
          fresh.organizationId != vm.organizationId ||
          fresh.standby != vm.standby ||
          fresh.alwaysPremium != vm.alwaysPremium ||
          fresh.failoverPremium != vm.failoverPremium ||
          fresh.alwaysEnabled != vm.alwaysEnabled ||
          fresh.failoverEnabled != vm.failoverEnabled)
        throw const FormatException();
      final key = always ? 'always_running_enabled' : 'failover_enabled';
      final response = moving
          ? await widget.post('vm/${vm.id}/failover',
              {'targetHost': vm.standby, 'requestId': _requestId()})
          : await widget.put('vm/${vm.id}/host-features', {key: !enabled});
      if (!mounted) return;
      if (response is! Map) throw const FormatException();
      final receipt = moving ? response['vm'] : response;
      if (receipt is! Map ||
          receipt['name'] != vm.id ||
          receipt['organization_id'] != vm.organizationId ||
          receipt['primary_host'] != vm.host ||
          (moving
              ? (receipt['failover_host'] != vm.standby ||
                  receipt['failover_enabled'] != true ||
                  receipt['failover_premium'] != true)
              : receipt[key] != !enabled)) throw const FormatException();
      if (moving) {
        setState(() => queued = true);
        return;
      }
      final updated = Machine.parse(await widget.read('vms'))
          .singleWhere((m) => m.id == vm.id);
      if (!updated.canAccess ||
          updated.organizationId != vm.organizationId ||
          (always ? updated.alwaysEnabled : updated.failoverEnabled) == enabled)
        throw const FormatException();
      if (mounted) setState(() => vm = updated);
    } catch (_) {
      if (mounted) setState(() => stale = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final disabled = busy || stale || queued;
    return Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (vm.alwaysPremium)
                    SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr(
                            'Always running', 'Alltid på', 'Siempre activa')),
                        value: vm.alwaysEnabled,
                        onChanged:
                            disabled ? null : (_) => change(_Change.always)),
                  if (vm.failoverPremium)
                    SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Failover'),
                        subtitle: vm.standby.isEmpty ? null : Text(hosts),
                        value: vm.failoverEnabled,
                        onChanged:
                            disabled ? null : (_) => change(_Change.failover)),
                  if (stale)
                    Text(tr(
                        'Refresh inventory to verify host settings.',
                        'Oppdater listen for å sjekke vertsinnstillinger.',
                        'Actualiza el inventario para comprobar la configuración.'))
                  else if (queued)
                    Text(tr('Host switch queued', 'Vertsbytte i kø',
                        'Cambio en cola'))
                  else if (vm.canSwitch)
                    TextButton.icon(
                        onPressed:
                            disabled ? null : () => change(_Change.switchHost),
                        icon: const DesktopIcon(Icons.swap_horiz),
                        label: Text(tr(
                            'Switch host…', 'Bytt vert…', 'Cambiar servidor…')))
                ])));
  }
}
