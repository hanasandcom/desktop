part of 'chat_pane.dart';

// 120-TopBar, 121-TopBarIconButton and 219-AIWorkspace.
enum ChatToolsMode { hidden, expanded, compact }

class ChatToolsToggle extends StatelessWidget {
  const ChatToolsToggle(
      {super.key, required this.mode, required this.onChange});
  final ChatToolsMode mode;
  final ValueChanged<ChatToolsMode> onChange;

  @override
  Widget build(BuildContext context) {
    final palette = DesktopTheme.of(context);
    final active = mode != ChatToolsMode.hidden;
    final color = active ? palette.text : palette.textSecondary;
    final label = active
        ? context.copy('Hide', 'Skjul', 'Ocultar')
        : context.copy('Tools', 'Verktøy', 'Herramientas');
    return Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: InkWell(
            onTap: () => onChange(
                active ? ChatToolsMode.hidden : ChatToolsMode.expanded),
            child: SizedBox(
                height: 28,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (active) ...[
                    Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                            color: palette.accent, shape: BoxShape.circle)),
                    const SizedBox(width: 6)
                  ],
                  DesktopIcon(
                      active
                          ? Icons.visibility_off_outlined
                          : Icons.vertical_split_outlined,
                      style: SymbolStyle.header,
                      size: 13,
                      color: color),
                  const SizedBox(width: 6),
                  Text(label,
                      maxLines: 1,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          letterSpacing: 0,
                          color: color))
                ]))));
  }
}

// 221-AIRightRail, 222-AIRailButton and 223-AIIconButton.
class _ChatTools extends StatelessWidget {
  const _ChatTools(
      {required this.store,
      required this.mode,
      required this.change,
      required this.browser,
      required this.showBrowser,
      required this.toggleBrowser});
  final ChatStore store;
  final ChatToolsMode mode;
  final ValueChanged<ChatToolsMode> change;
  final ChatBrowser? browser;
  final bool showBrowser;
  final VoidCallback toggleBrowser;

  @override
  Widget build(BuildContext context) {
    final compact = mode == ChatToolsMode.compact;
    final theme = DesktopTheme.of(context);
    Color fade(Color color, double opacity) =>
        color.withValues(alpha: color.a * opacity);
    Text label(String value, double size, FontWeight weight, Color color) =>
        Text(value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: size,
                fontWeight: weight,
                color: color,
                letterSpacing: 0,
                height: 1.2));
    Widget action(
        IconData icon, String title, String? detail, VoidCallback? press) {
      final small = compact || detail == null;
      final glyph = DesktopIcon(icon,
          style: SymbolStyle.tools,
          size: 13,
          color: small ? theme.textTertiary : theme.accent);
      return Tooltip(
          message: title,
          excludeFromSemantics: !small,
          child: Material(
              color: fade(theme.card, small ? 0.56 : 0.74),
              shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(small ? 9 : 15)),
              child: InkWell(
                  onTap: press,
                  borderRadius: BorderRadius.circular(small ? 9 : 15),
                  child: small
                      ? SizedBox.square(
                          dimension: 32, child: Center(child: glyph))
                      : Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(children: [
                            Container(
                                width: 30,
                                height: 30,
                                alignment: Alignment.center,
                                decoration: ShapeDecoration(
                                    color: fade(theme.accentSoft, .72),
                                    shape: RoundedSuperellipseBorder(
                                        borderRadius:
                                            BorderRadius.circular(9))),
                                child: glyph),
                            const SizedBox(width: 10),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  label(title, 13, FontWeight.w500, theme.text),
                                  const SizedBox(height: 2),
                                  label(detail, 11, FontWeight.w400,
                                      theme.textTertiary)
                                ]))
                          ])))));
    }

    Widget panel(String title, List<Widget> children) => Container(
        padding: const EdgeInsets.all(12),
        decoration: ShapeDecoration(
            color: fade(theme.card, .62),
            shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(16))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          label(title.toUpperCase(), 10, FontWeight.w900, theme.textTertiary),
          for (final child in children) ...[const SizedBox(height: 10), child]
        ]));
    final models = store.runtimeModels.toList();
    final events = store.selected?.lines.values
        .toList()
        .reversed
        .expand((line) => line.activities.values.toList().reversed)
        .take(3)
        .toList()
        .reversed;
    final resize = action(
        Icons.vertical_split_outlined,
        compact
            ? context.copy(
                'Expand tools', 'Utvid verktøy', 'Expandir herramientas')
            : context.copy(
                'Collapse to icons', 'Vis bare ikoner', 'Reducir a iconos'),
        null,
        () => change(compact ? ChatToolsMode.expanded : ChatToolsMode.compact));
    return Container(
        key: const ValueKey('chat-tools-panel'),
        width: compact ? 62 : 292,
        decoration: BoxDecoration(
            color: fade(theme.backgroundElevated, .96),
            border: Border(left: BorderSide(color: theme.divider))),
        child: SingleChildScrollView(
            primary: false,
            padding: EdgeInsets.all(compact ? 8 : 16),
            child: Column(
                crossAxisAlignment: compact
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  if (compact)
                    resize
                  else
                    Row(children: [
                      resize,
                      const SizedBox(width: 8),
                      label(context.copy('Tools', 'Verktøy', 'Herramientas'),
                          12, FontWeight.w900, theme.textTertiary)
                    ]),
                  const SizedBox(height: 12),
                  action(
                      Icons.refresh,
                      context.copy('Reload', 'Last inn på nytt', 'Recargar'),
                      context.copy('Refresh runtime', 'Oppdater kjøremiljø',
                          'Actualizar entorno'),
                      store.busy || store.loading ? null : store.reload),
                  const SizedBox(height: 10),
                  action(
                      showBrowser ? Icons.web_asset_off_outlined : Icons.public,
                      showBrowser
                          ? context.copy('Hide browser', 'Skjul nettleser',
                              'Ocultar navegador')
                          : context.copy('Browser', 'Nettleser', 'Navegador'),
                      showBrowser
                          ? context.copy('Inline browser', 'Innebygd nettleser',
                              'Navegador integrado')
                          : context.copy('Open current page',
                              'Åpne gjeldende side', 'Abrir página actual'),
                      browser == null ? null : toggleBrowser),
                  const SizedBox(height: 10),
                  action(
                      Icons.picture_in_picture_outlined,
                      context.copy('Pop out', 'Åpne separat', 'Abrir aparte'),
                      context.copy('Floating browser', 'Flytende nettleser',
                          'Navegador flotante'),
                      browser == null ? null : () => browser!.popOut(context)),
                  const SizedBox(height: 10),
                  ValueListenableBuilder(
                      valueListenable: store.draft,
                      builder: (context, draft, _) => action(
                          Icons.school_outlined,
                          store.busy
                              ? context.copy(
                                  'Training', 'Trening', 'Entrenando')
                              : context.copy(
                                  'App parity',
                                  'Applikasjonsparitet',
                                  'Paridad de aplicaciones'),
                          context.copy(
                              'Run drill', 'Kjør øvelse', 'Ejecutar ejercicio'),
                          store.ready &&
                                  !store.busy &&
                                  draft.text.isEmpty &&
                                  store.uploads.isEmpty &&
                                  store.selected?.writable != false
                              ? store.runParityDrill
                              : null)),
                  if (!compact) ...[
                    const SizedBox(height: 12),
                    panel(context.copy('Runtime', 'Kjøremiljø', 'Entorno'), [
                      Row(children: [
                        Expanded(
                            child: label(
                                '${models.length} ${models.length == 1 ? context.copy("model", "modell", "modelo") : context.copy("models", "modeller", "modelos")}',
                                11,
                                FontWeight.w600,
                                theme.textSecondary)),
                        Flexible(
                            child: Align(
                                alignment: Alignment.centerRight,
                                child: label(
                                    store.busy
                                        ? context.copy(
                                            'Running', 'Kjører', 'En ejecución')
                                        : store.lastDuration ??
                                            context.copy(
                                                'No run yet',
                                                'Ikke kjørt ennå',
                                                'Sin ejecuciones'),
                                    11,
                                    FontWeight.w600,
                                    theme.textSecondary)))
                      ]),
                      for (final name in models.take(3))
                        label(name, 11, FontWeight.w600, theme.text)
                    ]),
                    const SizedBox(height: 12),
                    panel(context.copy('Trace', 'Sporing', 'Registro'), [
                      if (events != null)
                        for (final event in events)
                          label(event['label'] as String, 11, FontWeight.w500,
                              theme.textSecondary)
                    ])
                  ]
                ])));
  }
}
