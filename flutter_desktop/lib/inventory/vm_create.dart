import '../desktop_icon.dart';
import 'vm_resume.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../destinations.dart';
import '../session.dart';
import 'host_power.dart';
import 'machine.dart';
import 'vm_setup.dart';
part 'vm_create_fields.dart';

class VmCreate extends StatefulWidget {
  const VmCreate(
      {super.key,
      this.resume,
      required this.post,
      required this.authorize,
      required this.load,
      required this.active,
      required this.organization});
  final ResumeTarget? resume;
  final HostWrite post;
  final Future<void> Function() authorize;
  final Future<Object?> Function() load;
  final bool Function() active;
  final String organization;
  @override
  State<VmCreate> createState() => _VmCreateState();
}

class _VmCreateState extends State<VmCreate> {
  final scroll = ScrollController();
  final prompt = TextEditingController();
  late final name = TextEditingController(text: widget.resume?.name);
  final confirm = TextEditingController();
  final packages = TextEditingController();
  String os = 'ubuntu-24.04', applied = '', error = '';
  VmSetup setup = VmSetup();
  Allocation size = allocations.first;
  bool custom = false, working = false, review = false, uncertain = false;
  bool get current => mounted && widget.active();
  void edit(VoidCallback change) => setState(() {
        change();
        error = "";
      });
  void editLinkError(String link) => setState(() => error = link);
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  @override
  void dispose() {
    scroll.dispose();
    prompt.dispose();
    name.dispose();
    confirm.dispose();
    packages.dispose();
    super.dispose();
  }

  Future<bool> allowed() async {
    await widget.authorize();
    if (!current) return false;
    if (widget.resume != null) return name.text == widget.resume!.name;
    final items = Machine.parse(await widget.load());
    if (!current) return false;
    if (name.text.isNotEmpty &&
        items
            .any((m) => m.id.toLowerCase() == name.text.trim().toLowerCase())) {
      setState(() => error =
          tr('Name already in use', 'Navnet er i bruk', 'Nombre en uso'));
      return false;
    }
    return true;
  }

  void resetPlan() {
    setup = VmSetup();
    packages.clear();
    applied = '';
    prompt.clear();
    error = '';
  }

  Future<void> generate() async {
    final query = prompt.text.trim();
    if (working || review || !current || query.isEmpty) return;
    if (query.length < 5 || query.length > 1200) {
      setState(() => error = tr('Use 5–1,200 characters.', 'Bruk 5–1 200 tegn.',
          'Usa de 5 a 1200 caracteres.'));
      return;
    }
    setState(() {
      working = true;
      error = '';
    });
    try {
      if (!await allowed()) return;
      final result =
          await widget.post('vm/setup-plan', {'prompt': query, 'os': os});
      if (!current) return;
      final next = VmSetup.fromPlan(result, os);
      setState(() {
        applied = query;
        setup = next;
        packages.text = next.packages;
      });
    } catch (_) {
      if (current)
        setState(() => error = tr(
            'Could not generate this setup.',
            'Kunne ikke generere oppsettet.',
            'No se pudo generar la configuración.'));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  String? get issue {
    if (!validVmName(name.text.trim()))
      return tr(
          'Use 2–63 lowercase letters, numbers or hyphens, starting with a letter.',
          'Bruk 2–63 små bokstaver, tall eller bindestreker. Start med en bokstav.',
          'Usa entre 2 y 63 minúsculas, números o guiones. Empieza con una letra.');
    if (prompt.text.trim() != applied)
      return tr(
          'Press Enter to generate the setup.',
          'Trykk Enter for å generere oppsettet.',
          'Pulsa Intro para generar la configuración.');
    if (!size.valid)
      return tr(
          'Choose 1–10 vCPU, 1–64 GB RAM and 20–100 GB disk.',
          'Velg 1–10 vCPU, 1–64 GB RAM og 20–100 GB disk.',
          'Elige 1–10 vCPU, 1–64 GB de RAM y 20–100 GB de disco.');
    final min = setup.minimum(os);
    if (size.$2 < min.$1 || size.$3 < min.$2)
      return tr(
          'Minimum ${min.$1} GB RAM and ${min.$2} GB disk.',
          'Minst ${min.$1} GB RAM og ${min.$2} GB disk.',
          'Mínimo ${min.$1} GB de RAM y ${min.$2} GB de disco.');
    if (setup.minecraft && !setup.accepted)
      return tr(
          'Accept the Minecraft EULA in manual settings.',
          'Godta Minecraft-lisensen i manuelle innstillinger.',
          'Acepta el EULA de Minecraft en ajustes manuales.');
    if (!setup.compatible(os))
      return tr(
          'Check packages and services for this OS.',
          'Sjekk pakker og tjenester for dette systemet.',
          'Revisa paquetes y servicios para este sistema.');
    try {
      payload();
    } catch (_) {
      return tr('Check website settings.', 'Sjekk nettstedsinnstillingene.',
          'Revisa la configuración web.');
    }
    return null;
  }

  Json payload() =>
      setup.payload(name.text.trim(), os, size, widget.organization);
  Future<void> submit() async {
    if (working || uncertain || !current) return;
    final message = issue;
    if (message != null) {
      setState(() => error = message);
      return;
    }
    if (!review) {
      setState(() {
        review = true;
        error = '';
      });
      return;
    }
    final target = widget.resume;
    if (target != null && confirm.text != target.name) return;
    final body = target == null ? payload() : resumeBody(target, payload());
    setState(() {
      working = true;
      error = '';
    });
    bool sent = false;
    try {
      if (!await allowed()) return;
      sent = true;
      final receipt =
          await widget.post(target == null ? 'vm' : 'vm/resume-setup', body);
      if (!current) return;
      if (receipt is! Map ||
          receipt['name'] != body['name'] ||
          (target == null
              ? receipt['organization_id'] != body['organization_id']
              : receipt['queued'] != true)) throw const FormatException();
      Navigator.pop(context, true);
    } catch (e) {
      if (!current) return;
      final ambiguous = sent &&
          !(e is SessionFailure &&
              [400, 401, 403, 409, 422, 429].contains(e.status));
      setState(() {
        uncertain = ambiguous;
        error = ambiguous
            ? tr(
                'Creation unconfirmed. Check the inventory before retrying.',
                'Opprettelse ikke bekreftet. Sjekk listen før du prøver igjen.',
                'Creación sin confirmar. Revisa el inventario antes de reintentar.')
            : tr(
                'Check workspace permissions and VM settings.',
                'Sjekk tilgang og VM-innstillinger.',
                'Comprueba permisos y configuración de VM.');
      });
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !working,
      child: AlertDialog(
          title: Text(widget.resume != null
              ? tr('Resume setup', 'Fortsett oppsett', 'Reanudar configuración')
              : review
                  ? tr('Review VM', 'Se over VM', 'Revisar VM')
                  : tr('Create VM', 'Opprett VM', 'Crear VM')),
          content: SizedBox(
              width: 730,
              child: Scrollbar(
                  controller: scroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                      controller: scroll,
                      padding: const EdgeInsets.only(right: 12),
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (working) const LinearProgressIndicator(),
                            IgnorePointer(
                                ignoring: working,
                                child: ExcludeFocus(
                                    excluding: working,
                                    child: review ? summaryView() : fields())),
                            if (review && widget.resume != null && !uncertain)
                              TextField(
                                  controller: confirm,
                                  enabled: !working,
                                  onChanged: (_) => edit(() {}),
                                  decoration: InputDecoration(
                                      labelText: tr(
                                          'Type ${name.text} to confirm',
                                          'Skriv ${name.text} for å bekrefte',
                                          'Escribe ${name.text} para confirmar'))),
                            if (error.isNotEmpty)
                              Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(error,
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error)))
                          ])))),
          actions: [
            TextButton(
                onPressed: working
                    ? null
                    : () {
                        if (review && !uncertain) {
                          setState(() {
                            review = false;
                            confirm.clear();
                            error = '';
                          });
                        } else {
                          Navigator.pop(context, uncertain);
                        }
                      },
                child: Text(uncertain
                    ? tr('Close', 'Lukk', 'Cerrar')
                    : review
                        ? tr('Back', 'Tilbake', 'Volver')
                        : tr('Cancel', 'Avbryt', 'Cancelar'))),
            if (!uncertain)
              FilledButton(
                  onPressed: working ||
                          name.text.trim().isEmpty ||
                          (review &&
                              widget.resume != null &&
                              confirm.text != widget.resume!.name)
                      ? null
                      : submit,
                  child: Text(review
                      ? widget.resume != null
                          ? tr('Resume', 'Fortsett', 'Reanudar')
                          : tr('Create', 'Opprett', 'Crear')
                      : tr('Review', 'Se over', 'Revisar')))
          ]));
}
