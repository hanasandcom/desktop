import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'host_power.dart';

typedef ServiceDelete = Future<Object?> Function(String path);

class ServiceControls {
  const ServiceControls(this.create, this.remove);
  final HostWrite create;
  final ServiceDelete remove;
}

const _protocols = ['http', 'tls', 'minecraft-java', 'tcp', 'udp'];

class ServiceForm extends StatefulWidget {
  const ServiceForm(this.vm, {super.key});
  final String vm;
  @override
  State<ServiceForm> createState() => _ServiceFormState();
}

class _ServiceFormState extends State<ServiceForm> {
  final form = GlobalKey<FormState>();
  String name = '', protocol = 'http';
  int? port;
  bool get validName =>
      RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,39}[a-z0-9])?$').hasMatch(name) &&
      !RegExp(r'^\d+-').hasMatch(name);
  bool get validPort => port != null && port! >= 1 && port! <= 65535;

  @override
  Widget build(BuildContext context) => AlertDialog(
          scrollable: true,
          title: Text(context.tr(
              'Publish service', 'Publiser tjeneste', 'Publicar servicio')),
          content: SizedBox(
              width: 330,
              child: Form(
                  key: form,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(context.tr(
                            'Public internet access to ${widget.vm}',
                            'Offentlig internettilgang til ${widget.vm}',
                            'Acceso público desde Internet a ${widget.vm}')),
                        TextFormField(
                            autofocus: true,
                            maxLength: 41,
                            decoration: InputDecoration(
                                counterText: '',
                                labelText: context.tr('Service name',
                                    'Tjenestenavn', 'Nombre del servicio')),
                            autovalidateMode: AutovalidateMode.onUnfocus,
                            onChanged: (v) =>
                                setState(() => name = v.trim().toLowerCase()),
                            validator: (_) => validName
                                ? null
                                : context.tr(
                                    'Use letters, digits and internal hyphens',
                                    'Bruk bokstaver, tall og bindestreker',
                                    'Usa letras, números y guiones internos')),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                            initialValue: protocol,
                            decoration: InputDecoration(
                                labelText: context.tr(
                                    'Protocol', 'Protokoll', 'Protocolo')),
                            items: [
                              for (final p in _protocols)
                                DropdownMenuItem(
                                    value: p, child: Text(p.toUpperCase()))
                            ],
                            onChanged: (p) {
                              if (p != null) protocol = p;
                            }),
                        TextFormField(
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                                labelText: context.tr(
                                    'VM port', 'VM-port', 'Puerto de la VM')),
                            autovalidateMode: AutovalidateMode.onUnfocus,
                            onChanged: (v) => setState(
                                () => port = int.tryParse(v.trim(), radix: 10)),
                            validator: (_) => !validPort
                                ? context.tr(
                                    'Enter a port from 1 to 65535',
                                    'Angi en port fra 1 til 65535',
                                    'Introduce un puerto del 1 al 65535')
                                : null),
                      ]))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.tr('Cancel', 'Avbryt', 'Cancelar'))),
            FilledButton(
                onPressed: !validName || !validPort
                    ? null
                    : () {
                        if (form.currentState!.validate())
                          Navigator.pop(context, <String, dynamic>{
                            'name': name,
                            'port': port,
                            'type': protocol
                          });
                      },
                child: Text(context.tr('Publish', 'Publiser', 'Publicar')))
          ]);
}

bool validServiceId(Object? id) =>
    id is String && RegExp(r'^[a-zA-Z0-9_-]{1,160}$').hasMatch(id);

Future<bool> removeServiceDialog(
        BuildContext context, String vm, Map service) async =>
    await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(context.tr(
                    'Remove public service?',
                    'Fjerne offentlig tjeneste?',
                    '¿Eliminar servicio público?')),
                content: Text(
                    "${service['name']} · $vm · ${service['type'].toUpperCase()} ${service['port']}"),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(context.tr('Cancel', 'Avbryt', 'Cancelar'))),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(context.tr('Remove', 'Fjern', 'Eliminar')))
                ])) ==
    true;
