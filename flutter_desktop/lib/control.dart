import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'desktop_icon.dart';
import 'desktop_theme.dart';
import 'destinations.dart';
import 'projects/project_terminal.dart';
import 'status.dart';

class ControlPane extends StatefulWidget {
  const ControlPane(
      {super.key,
      required this.allowed,
      required this.open,
      this.load = loadReport,
      this.pick = getDirectoryPath});
  final Set<Destination> allowed;
  final ValueChanged<Destination> open;
  final Future<ServiceReport> Function() load;
  final Future<String?> Function() pick;
  @override
  State<ControlPane> createState() => _ControlState();
}

class _ControlState extends State<ControlPane> {
  bool busy = false, picking = false, failed = false, folderError = false;
  ServiceReport? health;
  String tr(String a, String b, String c) => context.tr(a, b, c);
  Future<void> check() async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
      health = null;
    });
    try {
      final report = await widget.load();
      if (mounted) setState(() => health = report);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> terminal() async {
    if (picking) return;
    setState(() {
      picking = true;
      folderError = false;
    });
    try {
      final chosen = await widget.pick();
      if (chosen == null || chosen.isEmpty) return;
      final root = await Directory(chosen).resolveSymbolicLinks();
      if (!mounted ||
          !TickerMode.valuesOf(context).enabled ||
          ModalRoute.isCurrentOf(context) != true) return;
      await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ProjectTerminal(root: root));
    } catch (_) {
      if (mounted) setState(() => folderError = true);
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    final state = switch (health?.overall) {
      'normal' || 'up' => tr('Operational', 'I drift', 'Operativo'),
      'down' || 'outage' => tr('Down', 'Nede', 'Caído'),
      'degraded' || 'investigating' => tr('Degraded', 'Redusert', 'Degradado'),
      _ => tr('Unknown', 'Ukjent', 'Desconocido')
    };
    Widget action(IconData icon, String title, VoidCallback? tap) =>
        TextButton.icon(
            style: TextButton.styleFrom(
                foregroundColor: theme.text,
                backgroundColor: theme.field,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: theme.divider))),
            onPressed: tap,
            icon: DesktopIcon(icon, size: 15, color: theme.textMuted),
            label: Text(title,
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600)));
    Widget panel(String title, List<Widget> actions, {String? detail}) =>
        Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(
                color: theme.card,
                shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: theme.divider))),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: TextStyle(
                      color: theme.text,
                      fontWeight: FontWeight.w900,
                      fontSize: 16)),
              if (detail != null)
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(detail,
                        style:
                            TextStyle(color: theme.textMuted, fontSize: 12))),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: actions)
            ]));
    List<Widget> links(List<Destination> options) => [
          for (final d in options.where(widget.allowed.contains))
            action(d.icon, d == Destination.projects ? 'IDE' : d.title(context),
                () => widget.open(d))
        ];
    final local = panel(
        Platform.isMacOS
            ? tr('This Mac', 'Denne Macen', 'Este Mac')
            : tr('This computer', 'Denne maskinen', 'Este equipo'),
        [
          action(
              Icons.terminal,
              tr('Open terminal in folder…', 'Åpne terminal i mappe…',
                  'Abrir terminal en carpeta…'),
              picking ? null : terminal),
          ...links([Destination.projects, Destination.settings])
        ],
        detail: folderError
            ? tr('Cannot open folder', 'Kan ikke åpne mappen',
                'No se pudo abrir la carpeta')
            : Platform.operatingSystemVersion);
    final server = panel(
        tr('Server', 'Server', 'Servidor'),
        [
          action(
              Icons.monitor_heart_outlined,
              busy
                  ? tr('Checking…', 'Sjekker…', 'Comprobando…')
                  : tr('Health', 'Helse', 'Estado'),
              busy ? null : check),
          if (health != null)
            action(
                Icons.copy,
                tr('Copy diagnostics', 'Kopier diagnostikk',
                    'Copiar diagnóstico'),
                () => Clipboard.setData(ClipboardData(
                        text: [
                      state,
                      if (health?.verified != null) health!.verified!
                    ].join(' · ')))),
          ...links([
            Destination.status,
            Destination.logs,
            Destination.infra,
            Destination.chat
          ])
        ],
        detail: failed
            ? tr('Service status unavailable', 'Tjenestestatus utilgjengelig',
                'Estado no disponible')
            : health == null
                ? null
                : state);
    return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1072),
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: LayoutBuilder(
                    builder: (_, box) => box.maxWidth >= 780
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                                Expanded(child: local),
                                const SizedBox(width: 12),
                                Expanded(child: server)
                              ])
                        : Column(children: [
                            local,
                            const SizedBox(height: 12),
                            server
                          ])))));
  }
}
