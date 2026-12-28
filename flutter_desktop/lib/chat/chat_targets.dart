import '../desktop_icon.dart';
import '../desktop_theme.dart';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../destinations.dart';

typedef _Target = Map<String, dynamic>;

final _identity = RegExp(r'^[\p{L}\p{N}_.:@-]+$', unicode: true);
final _display = RegExp(r"^[\p{L}\p{M}\p{N} _.@()+’'-]+$", unicode: true);
final _internal = RegExp(
    r'\b(bearer|stdout|stderr|password|secret|token|arguments|toolDetail|toolLabel)\b',
    caseSensitive: false);
final _resourceValue = RegExp(r'^[\p{L}\p{N} ._-]{1,24}$', unicode: true);

String? _safeTargetText(Object? value, {int max = 48}) {
  if (value is! String && value is! num) return null;
  final text = value.toString().trim();
  if (text.isEmpty || text.length > max || _internal.hasMatch(text))
    return null;
  return _display.hasMatch(text) ? text : null;
}

String? _safeResource(Object? value) {
  final text = _safeTargetText(value, max: 24);
  if (text == null || !_resourceValue.hasMatch(text)) return null;
  return text;
}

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
      if (_safeResource(row['cpu']) case final cpu?) 'cpu': cpu,
      if (_safeResource(row['memory']) case final memory?) 'memory': memory,
      if (_safeTargetText(row['organization']) case final organization?)
        'organization': organization,
      if (_safeTargetText(row['owner']) case final owner?) 'owner': owner,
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
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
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
                LayoutBuilder(builder: (context, constraints) {
                  final nameStyle =
                      Theme.of(context).textTheme.labelLarge?.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: palette.text,
                              ) ??
                          TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: palette.text);
                  final badgeStyle =
                      Theme.of(context).textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: palette.success,
                              ) ??
                          TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: palette.success);
                  final direction = Directionality.of(context);
                  final scaler = MediaQuery.textScalerOf(context);
                  double badgeWidth(String label) {
                    final painter = TextPainter(
                      text: TextSpan(text: label, style: badgeStyle),
                      textDirection: direction,
                      textScaler: scaler,
                      maxLines: 1,
                    )..layout();
                    return painter.width + 29;
                  }

                  final cpu = row['cpu'] as String?;
                  final memory = row['memory'] as String?;
                  final resourceWidth = (cpu == null
                          ? 0.0
                          : badgeWidth('$cpu CPU')) +
                      (memory == null ? 0.0 : badgeWidth(memory)) +
                      ((cpu == null ? 0 : 1) + (memory == null ? 0 : 1)) * 6.0;
                  final maxNameWidth = (constraints.maxWidth - resourceWidth)
                      .clamp(0.0, constraints.maxWidth)
                      .toDouble();
                  final namePainter = TextPainter(
                    text: TextSpan(text: name, style: nameStyle),
                    textDirection: direction,
                    textScaler: scaler,
                    maxLines: 1,
                    ellipsis: '…',
                  )..layout(maxWidth: maxNameWidth);
                  return Row(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(
                      width: namePainter.width,
                      child: Tooltip(
                        message: name,
                        child: Text(name,
                            style: nameStyle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    if (cpu != null) ...[
                      const SizedBox(width: 6),
                      _targetBadge(context, Icons.memory, '$cpu CPU'),
                    ],
                    if (memory != null) ...[
                      const SizedBox(width: 6),
                      _targetBadge(context, Icons.sd_storage, memory),
                    ],
                  ]);
                }),
                if (row['organization'] is String || row['owner'] is String)
                  Row(children: [
                    if (row['organization'] case final String organization)
                      Text(organization,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: palette.textMuted,
                                  ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    if (row['organization'] is String && row['owner'] is String)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Text('·',
                            style: TextStyle(color: palette.textMuted)),
                      ),
                    if (row['owner'] is String) ...[
                      DesktopIcon(Icons.person_outline,
                          size: 12, color: palette.textMuted),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(row['owner'] as String,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: palette.textMuted,
                                    ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ])
                else
                  Text(
                    [host ? 'HOST' : 'VM', if (statusText != null) statusText]
                        .join(' · '),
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
              icon: host ? Icons.dns_outlined : Icons.terminal,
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
              color: isRunning ? palette.textSecondary : palette.success,
              onPressed: widget.controlsEnabled
                  ? () => widget.manage!(row['id'])
                  : null,
            ),
        ]),
      ),
    );
  }

  Widget _targetBadge(BuildContext context, IconData icon, String label) {
    final palette = DesktopTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: palette.success.withValues(alpha: .09),
        border: Border.all(color: palette.success.withValues(alpha: .32)),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        DesktopIcon(icon,
            size: 12, style: SymbolStyle.resultTarget, color: palette.success),
        const SizedBox(width: 3),
        Text(label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: palette.success,
                )),
      ]),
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
          icon: DesktopIcon(
            icon,
            size: 16,
            style: SymbolStyle.resultTargetControl,
          ),
        ),
      );
}
