import '../desktop_icon.dart';
import 'package:material_ui/material_ui.dart';

import '../destinations.dart';
import '../inventory/host_panel.dart' show confirmPower;
import '../inventory/host_power.dart';
import '../session.dart';

typedef _Json = Map<String, dynamic>;

// Retain only the suggested operation and historical counts. A saved
// artifact cannot grant permission, supply a URL or confirm an operation.
_Json? safePowerArtifact(_Json raw) {
  if ((raw['kind'] ?? raw['type']) != 'host_power_preview') return null;
  final data = raw['data'];
  if (data is! Map ||
      data['host'] is! Map ||
      !hostActions.contains(data['action'])) return null;
  final id = data['host']['id'];
  if (!hostNames.containsKey(id)) return null;
  final counts = <String, int>{};
  for (final field in impactFields) {
    final value = data[field];
    if (field == 'runningServiceCount' && value == null) continue;
    if (value is! int || value < 0 || value > 9007199254740991) return null;
    counts[field] = value;
  }
  final name = hostNames[id]!;
  return {
    'kind': 'host_power_preview',
    'title': 'Review ${data['action']} of $name',
    'data': {
      'host': {'id': id, 'displayName': name},
      'action': data['action'],
      ...counts,
      'confirmationRequired': true
    }
  };
}

// Shared by full Chat and the command palette for the current session only.
class PowerRequests extends ChangeNotifier {
  final checking = <String>{};
  final running = <String>{};
  final sent = <(String, String, String, String)>{};
  void changed() => notifyListeners();
}

class ChatPower extends StatelessWidget {
  const ChatPower(
      {super.key,
      required this.artifact,
      required this.thread,
      required this.message,
      required this.requests,
      required this.read,
      required this.write,
      required this.active});
  final _Json artifact;
  final String thread, message;
  final PowerRequests requests;
  final HostRead read;
  final HostWrite write;
  final bool Function() active;

  Future<void> run(BuildContext context, String host, String action) async {
    final key = (thread, message, host, action);
    bool current() =>
        context.mounted && active() && ModalRoute.isCurrentOf(context) == true;
    if (!current() ||
        requests.sent.contains(key) ||
        !requests.running.add(host)) return;
    requests.checking.add(host);
    requests.changed();
    void issue(String text) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }

    try {
      final impact = await HostImpact.read(host, read);
      if (!current()) return;
      requests.checking.remove(host);
      requests.changed();
      if (!impact.verified) {
        issue(context.tr(
            'Host offline or workload unknown.',
            'Verten er frakoblet eller belastningen er ukjent.',
            'Servidor sin conexión o carga desconocida.'));
        return;
      }
      final confirmed = !impact.active ||
          await confirmPower(context, impact.name, action, impact.counts) ==
              true;
      if (!confirmed || !current()) return;
      await impact.request(action, write, confirmed: confirmed);
      requests.sent.add(key);
    } catch (error) {
      if (!current()) return;
      issue(error is SessionFailure && error.status == 409
          ? context.tr(
              'Workload changed. Check again.',
              'Belastningen er endret. Sjekk igjen.',
              'La carga cambió. Vuelve a comprobarla.')
          : context.tr(
              'Check host status before retrying.',
              'Kontroller vertsstatus før du prøver igjen.',
              'Comprueba el estado antes de volver a intentarlo.'));
    } finally {
      requests.checking.remove(host);
      requests.running.remove(host);
      requests.changed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = artifact['data'];
    final String id = data['host']['id'], action = data['action'];
    final restart = action == 'reboot';
    final label = restart
        ? context.tr('Restart', 'Start på nytt', 'Reiniciar')
        : context.tr('Power off', 'Slå av', 'Apagar');
    final vm = data['runningVmCount'],
        services = data['runningServiceCount'] ?? '—',
        unknown = data['unverifiedVmCount'];
    final details = context.tr('VMs: $vm · Services: $services',
        'VM-er: $vm · Tjenester: $services', 'VM: $vm · Servicios: $services');
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
        listenable: requests,
        builder: (ctx, _) {
          final busy = requests.running.contains(id),
              sent = requests.sent.contains((thread, message, id, action));
          return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(hostNames[id]!,
                              style: Theme.of(context).textTheme.titleSmall),
                          Text(
                              context.tr(
                                  'At request time · $details',
                                  'Ved forespørsel · $details',
                                  'Al solicitar · $details'),
                              style: Theme.of(context).textTheme.bodySmall),
                          if (unknown > 0)
                            Text(
                                context.tr(
                                    'Unknown VMs: $unknown',
                                    'Ukjente VM-er: $unknown',
                                    'VM sin verificar: $unknown'),
                                style: TextStyle(color: colors.error))
                        ]),
                    if (sent)
                      Text(context.tr('Request sent', 'Forespørsel sendt',
                          'Solicitud enviada'))
                    else
                      OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              foregroundColor:
                                  restart ? colors.onSurface : colors.error),
                          icon: DesktopIcon(
                              restart
                                  ? Icons.restart_alt
                                  : Icons.power_settings_new,
                              size: 18),
                          label: Text(requests.checking.contains(id)
                              ? context.tr(
                                  'Checking…', 'Sjekker…', 'Comprobando…')
                              : '$label ${hostNames[id]}'),
                          onPressed:
                              busy ? null : () => run(context, id, action))
                  ]));
        });
  }
}
