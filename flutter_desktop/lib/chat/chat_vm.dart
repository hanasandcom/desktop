import '../desktop_icon.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import '../inventory/machine.dart';
import '../inventory/vm_confirmation.dart';
import '../session.dart';

class ChatVmActions {
  final _inFlight = <String>{};
  final revision = ValueNotifier<int>(0);
  static final _sessions = Expando<ChatVmActions>();
  static ChatVmActions of(DesktopSession session) =>
      _sessions[session] ??= ChatVmActions();

  Future<void> open(BuildContext context, DesktopSession session, String id,
      bool Function() active) async {
    bool current() =>
        context.mounted && active() && ModalRoute.isCurrentOf(context) == true;
    if (!current() || !_inFlight.add(id)) return;
    Future<Machine> read() async {
      final rows = Machine.parse(await session.getJson('vms'));
      return rows.singleWhere((m) => m.id == id);
    }

    void notice(String text) => ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
    bool submitted = false;
    try {
      final vm = await read();
      if (!current()) return;
      const allowed = {'Start', 'Stop', 'Restart'};
      final actions = vm.actions.where(allowed.contains).toList();
      if (actions.isEmpty) throw const FormatException();
      final labels = {
        'Start': context.tr('Start', 'Start', 'Iniciar'),
        'Stop': context.tr('Stop', 'Stopp', 'Detener'),
        'Restart': context.tr('Restart', 'Start på nytt', 'Reiniciar')
      };
      final choice = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(title: Text(vm.name), children: [
                for (final action in actions)
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, action),
                      child: Row(children: [
                        DesktopIcon(
                            switch (action) {
                              'Start' => Icons.play_arrow_outlined,
                              'Stop' => Icons.stop_outlined,
                              _ => Icons.restart_alt
                            },
                            size: 19),
                        const SizedBox(width: 10),
                        Text(labels[action]!)
                      ]))
              ]));
      if (choice == null || !actions.contains(choice) || !current()) return;
      final confirmed = await confirmVmAction(context, [vm], choice, 0);
      if (confirmed == null || !current()) return;
      final latest = await read();
      if (!current()) return;
      if (latest.name != vm.name || !latest.actions.contains(choice))
        throw const FormatException();
      submitted = true;
      await session.postJson('vm/$id/${choice.toLowerCase()}', {});
      if (current())
        notice(context.tr(
            'Request sent for ${vm.name}',
            'Forespørsel sendt for ${vm.name}',
            'Solicitud enviada para ${vm.name}'));
    } catch (_) {
      if (current())
        notice(submitted
            ? context.tr(
                'Check VM status before retrying.',
                'Kontroller VM-status før nytt forsøk.',
                'Comprueba el estado antes de volver a intentarlo.')
            : context.tr(
                'VM action unavailable. Check Infrastructure.',
                'VM-handlingen er utilgjengelig. Sjekk Infrastruktur.',
                'Acción no disponible. Consulta Infraestructura.'));
    } finally {
      if (submitted) revision.value++;
      _inFlight.remove(id);
    }
  }
}
