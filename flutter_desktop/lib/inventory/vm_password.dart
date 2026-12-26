import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'host_power.dart';
import 'machine.dart';
import 'vm_console.dart';

class VmPasswordDialog extends StatefulWidget {
  const VmPasswordDialog(
      {super.key,
      required this.machine,
      required this.read,
      required this.post,
      required this.inScope});
  final Machine machine;
  final HostRead read;
  final HostWrite post;
  final bool Function() inScope;
  @override
  State<VmPasswordDialog> createState() => _VmPasswordDialogState();
}

class _VmPasswordDialogState extends State<VmPasswordDialog>
    with WidgetsBindingObserver {
  final field = TextEditingController();
  bool busy = false, failed = false, ended = false;
  String? result;
  Timer? expiry;
  bool get current =>
      mounted &&
      !ended &&
      widget.inScope() &&
      ModalRoute.isCurrentOf(context) == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void close() {
    if (!mounted || ended) return;
    ended = true;
    expiry?.cancel();
    field.clear();
    setState(() => result = null);
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) close();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    expiry?.cancel();
    field.dispose();
    result = null;
    super.dispose();
  }

  Future<void> reveal() async {
    if (!current ||
        busy ||
        result != null ||
        field.text.isEmpty ||
        field.text.length > 1024) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final vm = widget.machine;
      await checkVmAccess(widget.read, vm);
      if (!current) return;
      // The server separately verifies ownership, reauthentication, audit and notification.
      final request = widget
          .post('vm/${vm.id}/sudo-password', {'currentPassword': field.text});
      field.clear();
      final data = await request;
      if (!current) return;
      final password = data is Map ? data['password'] : null;
      if (password is! String ||
          password.length < 8 ||
          password.length > 128 ||
          RegExp(r'[\s\p{Cc}\p{Cf}]', unicode: true).hasMatch(password))
        throw const FormatException();
      setState(() => result = password);
      expiry = Timer(const Duration(seconds: 30), close);
    } catch (_) {
      if (current) setState(() => failed = true);
    } finally {
      if (mounted) {
        field.clear();
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.machine;
    return AlertDialog(
        title: Text(
            context.tr('Sudo password', 'Sudo-passord', 'Contraseña de sudo')),
        content: SizedBox(
            width: 360,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(vm.name == vm.id ? vm.id : '${vm.name} · ${vm.id}'),
                  const SizedBox(height: 14),
                  if (result == null) ...[
                    TextField(
                        controller: field,
                        enabled: !busy,
                        obscureText: true,
                        autofocus: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        enableIMEPersonalizedLearning: false,
                        decoration: InputDecoration(
                            labelText: context.tr('Hanasand password',
                                'Hanasand-passord', 'Contraseña de Hanasand')),
                        onSubmitted: (_) => reveal()),
                    const SizedBox(height: 10),
                    Text(
                        failed
                            ? context.tr(
                                'Could not verify access.',
                                'Kunne ikke bekrefte tilgang.',
                                'No se pudo verificar el acceso.')
                            : context.tr(
                                'This sends a security email.',
                                'Dette sender en sikkerhetsmelding på e-post.',
                                'Se enviará un correo de seguridad.'),
                        style: Theme.of(context).textTheme.bodySmall),
                  ] else ...[
                    Text(result!,
                        style: const TextStyle(fontFamily: 'monospace')),
                    const SizedBox(height: 10),
                    Text(
                        context.tr(
                            'Closes in 30 seconds.',
                            'Lukkes etter 30 sekunder.',
                            'Se cierra en 30 segundos.'),
                        style: Theme.of(context).textTheme.bodySmall)
                  ]
                ])),
        actions: [
          TextButton(
              onPressed: close,
              child: Text(context.tr('Close', 'Lukk', 'Cerrar'))),
          if (result == null)
            ValueListenableBuilder(
                valueListenable: field,
                builder: (context, value, _) => FilledButton(
                    onPressed:
                        busy || value.text.isEmpty || value.text.length > 1024
                            ? null
                            : reveal,
                    child: Text(context.tr('Reveal', 'Vis', 'Mostrar'))))
        ]);
  }
}
