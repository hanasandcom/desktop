import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../desktop_icon.dart';
import '../desktop_theme.dart';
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

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = safeTargets(widget.targets);
    if (rows.isEmpty) return const SizedBox.shrink();
    final rowExtent =
        math.max(58.0, MediaQuery.textScalerOf(context).scale(13) * 1.35 + 28);
    final visibleCount = math.min(5, rows.length);
    return Container(
      constraints: const BoxConstraints(maxWidth: 520),
      margin: const EdgeInsets.only(top: 4),
      child: SizedBox(
        height: rowExtent * visibleCount,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: rows.length > 5,
            child: ListView.builder(
              padding: const EdgeInsets.only(right: 12),
              controller: _scroll,
              primary: false,
              scrollCacheExtent: ScrollCacheExtent.pixels(rowExtent * 3),
              itemExtent: rowExtent,
              itemCount: rows.length,
              itemBuilder: (_, index) => _row(context, rows[index]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, _Target row) {
    final host = row['type'] == 'host';
    final name = row['name'] as String;
    final rawState = row['state'] as String?;
    final normalizedState = rawState?.toLowerCase();
    final isRunning =
        const {'running', 'online', 'starting'}.contains(normalizedState);
    final canManage =
        !host && row['canManage'] == true && widget.manage != null;
    final palette = DesktopTheme.of(context);
    final stateColor = isRunning ? palette.success : palette.danger;
    final cpu = row['cpu'] as String?;
    final memory = row['memory'] as String?;
    final organization = row['organization'] as String?;
    final owner = row['owner'] as String?;
    final hasOwnerLine = organization != null || owner != null;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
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
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(name,
                          style:
                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0,
                                    height: 1.2,
                                    color: palette.text,
                                  ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (cpu != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: _resourceBadge(
                            context,
                            icon: Icons.memory,
                            value: '$cpu CPU',
                            color: palette.success,
                          ),
                        ),
                      ),
                    ],
                    if (memory != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: _resourceBadge(
                            context,
                            icon: Icons.sd_storage,
                            value: memory,
                            color: palette.success,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                if (hasOwnerLine)
                  Row(
                    children: [
                      if (owner != null) ...[
                        Tooltip(
                          message: context.tr('Owner', 'Eier', 'Propietario'),
                          child: DesktopIcon(Icons.person_outline,
                              size: 13, color: palette.textSoft),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          [
                            if (organization != null) organization,
                            if (organization != null && owner != null) ' · ',
                            if (owner != null) owner,
                          ].join(),
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: 0,
                                    height: 1.2,
                                    color: palette.textSoft,
                                  ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  )
                else
                  Text(
                      rawState == null
                          ? (row['type'] as String).toUpperCase()
                          : '${(row['type'] as String).toUpperCase()} · $rawState',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0,
                            height: 1.2,
                            color: palette.textSoft,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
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

  Widget _resourceBadge(BuildContext context,
          {required IconData icon,
          required String value,
          required Color color}) =>
      Tooltip(
        message: value,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .10),
            border: Border.all(color: color.withValues(alpha: .42)),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DesktopIcon(icon, size: 12, color: color),
              const SizedBox(width: 4),
              Text(value,
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    height: 1,
                  )),
            ],
          ),
        ),
      );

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
