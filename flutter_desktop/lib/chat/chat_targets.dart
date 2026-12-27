import '../desktop_icon.dart';
import '../desktop_theme.dart';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' as rendering;
import 'package:material_ui/material_ui.dart';

import '../destinations.dart';

typedef _Target = Map<String, dynamic>;

final _identity = RegExp(r'^[\p{L}\p{N}_.:@-]+$', unicode: true);
final _display = RegExp(r"^[\p{L}\p{M}\p{N} _.@()+’'-]+$", unicode: true);
final _internal = RegExp(
    r'\b(bearer|stdout|stderr|password|secret|token|arguments|toolDetail|toolLabel)\b',
    caseSensitive: false);

// Project only visible fields on both sides of message persistence. Never
// use a replayed canManage value to authorize an infrastructure operation.
List<Map<String, dynamic>> safeTargets(Object? raw) {
  final rows = raw is Map ? raw['toolTargets'] ?? raw['targets'] : raw;
  if (rows is! List) return [];
  final targets = <(String, String), _Target>{};
  for (final row in rows.take(100)) {
    if (row is! Map) continue;
    final id = row['id'], type = row['type'], name = row['name'];
    if (type is! String ||
        (type != 'vm' && type != 'host') ||
        id is! String ||
        id.length > 160 ||
        id == '.' ||
        id == '..' ||
        !_identity.hasMatch(id) ||
        name is! String ||
        name.length > 160 ||
        name.trim().isEmpty ||
        !_display.hasMatch(name) ||
        _internal.hasMatch(name)) continue;
    final status = row['state'];
    final state = status is String && status.length <= 80
        ? status.trim().toLowerCase()
        : '';
    targets[(type, id)] = {
      'type': type,
      'id': id,
      'name': name.trim(),
      if (_states.containsKey(state)) 'state': state,
      if (row['canManage'] is bool) 'canManage': row['canManage'],
    };
  }
  return targets.values.toList(growable: false);
}

const _states = <String, (String, String, String)>{
  'available': ('Available', 'Tilgjengelig', 'Disponible'),
  'running': ('Running', 'Kjører', 'En ejecución'),
  'online': ('Online', 'Tilkoblet', 'En línea'),
  'offline': ('Offline', 'Frakoblet', 'Sin conexión'),
  'shut off': ('Off', 'Av', 'Apagada'),
  'stopped': ('Stopped', 'Stoppet', 'Detenida'),
  'starting': ('Starting', 'Starter', 'Iniciando'),
  'stopping': ('Stopping', 'Stopper', 'Deteniendo'),
  'restarting': ('Restarting', 'Starter på nytt', 'Reiniciando'),
  'paused': ('Paused', 'På pause', 'En pausa'),
  'suspended': ('Suspended', 'Suspendert', 'Suspendida'),
  'pending': ('Pending', 'Venter', 'Pendiente'),
  'provisioning': ('Provisioning', 'Klargjøres', 'Preparando'),
  'degraded': ('Degraded', 'Redusert drift', 'Degradado'),
  'unknown': ('Unknown', 'Ukjent', 'Desconocido'),
  'error': ('Error', 'Feil', 'Error'),
  'reboot requested': (
    'Restart requested',
    'Omstart forespurt',
    'Reinicio solicitado'
  ),
  'poweroff requested': (
    'Shutdown requested',
    'Avslutning forespurt',
    'Apagado solicitado'
  ),
};

class ChatTargets extends StatefulWidget {
  const ChatTargets(this.targets,
      {super.key,
      this.open,
      this.openTarget,
      this.manage,
      this.controlsEnabled = true,
      this.initialScrollOffset = 0});
  final List<Map<String, dynamic>> targets;
  final VoidCallback? open;
  final ValueChanged<String>? openTarget;
  final ValueChanged<String>? manage;
  final bool controlsEnabled;
  final double initialScrollOffset;

  @override
  State<ChatTargets> createState() => _ChatTargetsState();
}

class _ChatTargetsState extends State<ChatTargets> {
  late final _scroll = ScrollController(
      initialScrollOffset: widget.initialScrollOffset, keepScrollOffset: false);
  final _search = TextEditingController();
  String _query = '';
  bool _searching = false;

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _filter(String text) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _query = text.trim().toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final rows = safeTargets(widget.targets);
    if (rows.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final vm = rows.any((row) => row['type'] == 'vm');
    final host = rows.any((row) => row['type'] == 'host');
    final title = vm && host
        ? Destination.infra.title(context)
        : vm
            ? context.tr(
                'Virtual machines', 'Virtuelle maskiner', 'Máquinas virtuales')
            : context.tr('Hosts', 'Verter', 'Servidores');
    final visible = rows
        .where((r) =>
            _query.isEmpty ||
            r['name'].toLowerCase().contains(_query) ||
            r['id'].toLowerCase().contains(_query))
        .toList();
    final height =
        math.max(58.0, MediaQuery.textScalerOf(context).scale(13) * 1.35 + 28);
    return Container(
      constraints: const BoxConstraints(maxWidth: 520),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(14),
          color: colors.surfaceContainerLow),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: _searching
                  ? TextField(
                      autofocus: true,
                      controller: _search,
                      onChanged: _filter,
                      decoration: InputDecoration(
                          isDense: true,
                          hintText: context.tr(
                              'Search by name or ID',
                              'Søk etter navn eller ID',
                              'Buscar por nombre o ID')),
                    )
                  : Text(title, style: Theme.of(context).textTheme.titleSmall)),
          if (rows.length > 1 || _searching)
            IconButton(
                tooltip: _searching
                    ? context.tr('Clear search', 'Tøm søk', 'Borrar búsqueda')
                    : context.tr('Search', 'Søk', 'Buscar'),
                onPressed: () {
                  _searching = !_searching;
                  _search.clear();
                  _filter('');
                },
                icon: DesktopIcon(_searching ? Icons.close : Icons.search,
                    size: 18)),
          if (widget.open != null)
            IconButton(
                tooltip: context.tr('Open infrastructure', 'Åpne infrastruktur',
                    'Abrir infraestructura'),
                onPressed: widget.open,
                icon: const DesktopIcon(Icons.arrow_outward, size: 18)),
        ]),
        if (visible.isEmpty)
          Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                  context.tr('No matches', 'Ingen treff', 'Sin resultados')))
        else
          SizedBox(
              height: height * math.min(5, visible.length),
              child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: false),
                  child: Scrollbar(
                      controller: _scroll,
                      thumbVisibility: visible.length > 5,
                      child: ListView.builder(
                        padding: const EdgeInsets.only(right: 12),
                        controller: _scroll,
                        primary: false,
                        itemExtent: height,
                        scrollCacheExtent:
                            const rendering.ScrollCacheExtent.pixels(0),
                        itemCount: visible.length,
                        itemBuilder: (_, index) =>
                            _row(context, visible[index]),
                      ))))
      ]),
    );
  }

  Widget _row(BuildContext context, _Target row) {
    final host = row['type'] == 'host';
    final name = row['name'] as String;
    final status = _states[row['state']];
    final rawState = row['state'] as String?;
    final normalizedState = rawState?.toLowerCase();
    final isRunning =
        const {'running', 'online', 'starting'}.contains(normalizedState);
    final statusText =
        status == null ? null : context.tr(status.$1, status.$2, status.$3);
    final canManage =
        !host && row['canManage'] == true && widget.manage != null;
    final palette = DesktopTheme.of(context);
    final stateColor = isRunning
        ? palette.success
        : normalizedState == 'stopped' ||
                normalizedState == 'offline' ||
                normalizedState == 'shut off'
            ? palette.danger
            : palette.textSoft;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: palette.surface.withValues(alpha: .72),
          border: Border.all(
              color: palette.surfaceBorderSoft.withValues(alpha: .72)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Container(
              width: 8,
              height: 8,
              decoration:
                  BoxDecoration(color: stateColor, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Tooltip(
                  message: name,
                  child: Text(name,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: palette.text,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                Text(
                  [
                    host ? 'HOST' : 'VM',
                    if (statusText != null) statusText,
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: palette.textSoft,
                      ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (widget.openTarget != null || widget.open != null)
            _targetControl(
              context,
              tooltip: context.tr('Open $name', 'Åpne $name', 'Abrir $name'),
              icon: Icons.terminal,
              color: palette.textMuted,
              onPressed: widget.openTarget != null
                  ? () => widget.openTarget!(row['id'])
                  : widget.open,
            ),
          if (canManage)
            _targetControl(
              context,
              tooltip: context.tr(
                  'Power options for $name',
                  'Strømalternativer for $name',
                  'Opciones de energía para $name'),
              icon: isRunning ? Icons.stop_outlined : Icons.play_arrow_outlined,
              color: isRunning ? palette.danger : palette.success,
              onPressed: widget.controlsEnabled
                  ? () => widget.manage!(row['id'])
                  : null,
            ),
        ]),
      ),
    );
  }

  Widget _targetControl(BuildContext context,
          {required String tooltip,
          required IconData icon,
          required Color color,
          required VoidCallback? onPressed}) =>
      Padding(
        padding: const EdgeInsets.only(left: 6),
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            foregroundColor: color,
            minimumSize: const Size(34, 34),
            maximumSize: const Size(34, 34),
            padding: EdgeInsets.zero,
            shape: const CircleBorder(),
            side: BorderSide(color: DesktopTheme.of(context).surfaceBorderSoft),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: DesktopIcon(icon, size: 17),
        ),
      );
}
