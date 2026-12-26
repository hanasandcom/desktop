import '../desktop_icon.dart';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'desktop_release_client.dart';
import 'download.dart';

class Updates extends StatefulWidget {
  const Updates({super.key, required this.version, this.client});
  final String version;
  final DesktopReleaseClient? client;
  @override
  State<Updates> createState() => _UpdatesState();
}

class _UpdatesState extends State<Updates> {
  late Future<DesktopRelease?> data = check();
  PackageDownload? job;
  double progress = 0;
  String? saved;
  bool failed = false;
  Future<DesktopRelease?> check() async {
    final r =
        await (widget.client ?? DesktopReleaseClient()).check(widget.version);
    if (r != null && !newer(r.version, widget.version))
      throw const FormatException();
    return r;
  }

  @override
  void dispose() {
    job?.cancel();
    super.dispose();
  }

  Future<void> download(DesktopRelease r) async {
    if (job != null) return;
    final work = PackageDownload();
    setState(() {
      job = work;
      failed = false;
      progress = 0;
      saved = null;
    });
    try {
      final target =
          await getSaveLocation(suggestedName: r.download.pathSegments.last);
      if (target == null || !mounted || job != work) return;
      final file = File(target.path);
      await work.download(r, widget.version, file, (value) {
        if (mounted && job == work && value - progress >= .005)
          setState(() => progress = value);
      });
      if (mounted && job == work) saved = file.path;
    } catch (_) {
      if (mounted && job == work) failed = true;
    } finally {
      work.cancel();
      if (mounted && job == work) setState(() => job = null);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: data,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final release = loading ? null : snapshot.data;
        final theme = Theme.of(context);
        return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 580),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(
                                child: Text('Hanasand ${widget.version}',
                                    style: theme.textTheme.titleMedium)),
                            IconButton(
                                tooltip: MaterialLocalizations.of(context)
                                    .refreshIndicatorSemanticLabel,
                                icon:
                                    const DesktopIcon(Icons.refresh, size: 16),
                                onPressed: loading || job != null
                                    ? null
                                    : () => setState(() {
                                          failed = false;
                                          saved = null;
                                          data = check();
                                        }))
                          ]),
                          const SizedBox(height: 12),
                          if (loading)
                            const LinearProgressIndicator(minHeight: 2)
                          else if (snapshot.hasError)
                            Text(context.tr(
                                'Update check failed',
                                'Oppdateringssjekk mislyktes',
                                'Error al buscar actualizaciones'))
                          else if (release == null)
                            Text(context.tr(
                                'No update available',
                                'Ingen oppdatering tilgjengelig',
                                'No hay actualizaciones disponibles'))
                          else ...[
                            Text(
                                context.tr(
                                    'Version ${release.version} available',
                                    'Versjon ${release.version} tilgjengelig',
                                    'Versión ${release.version} disponible'),
                                style: theme.textTheme.titleLarge),
                            const SizedBox(height: 8),
                            if (release.notes.isNotEmpty) Text(release.notes),
                            const SizedBox(height: 16),
                            if (job != null)
                              Row(children: [
                                Expanded(
                                    child: LinearProgressIndicator(
                                        value:
                                            progress == 0 ? null : progress)),
                                TextButton(
                                    onPressed: () {
                                      job?.cancel();
                                      setState(() => job = null);
                                    },
                                    child: Text(context.tr(
                                        'Cancel', 'Avbryt', 'Cancelar')))
                              ])
                            else if (saved != null)
                              SelectableText(context.tr(
                                  'SHA-256 verified. Saved to $saved',
                                  'SHA-256 bekreftet. Lagret i $saved',
                                  'SHA-256 verificado. Guardado en $saved'))
                            else
                              FilledButton.icon(
                                  onPressed: () => download(release),
                                  icon: const DesktopIcon(Icons.download,
                                      size: 16),
                                  label: Text(
                                      '${context.tr("Download", "Last ned", "Descargar")} · ${(release.bytes / 1048576).toStringAsFixed(1)} MB')),
                            if (failed)
                              Text(context.tr(
                                  'Download failed. Check the connection and choose a new filename.',
                                  'Nedlasting mislyktes. Sjekk tilkoblingen og velg et nytt filnavn.',
                                  'Error de descarga. Comprueba la conexión y elige otro nombre.')),
                            ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                title: Text(context.tr('Package details',
                                    'Pakkedetaljer', 'Detalles del paquete')),
                                children: [
                                  SelectableText(
                                      '${release.download}\nSHA-256  ${release.sha256}')
                                ])
                          ]
                        ]))));
      });
}
