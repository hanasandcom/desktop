part of 'main.dart';

// Match the original Swift NativeToolsCatalog ordering. Group membership
// never grants access to a destination omitted from the session's routes.
const _groups = {
  'tools': [Destination.explore],
  'security': [Destination.cases],
  'infra': [Destination.status],
  'workspace': [Destination.notes, Destination.repositories],
  'organization': [Destination.team],
  'account': [Destination.apiReference],
  'admin': [Destination.logs],
  'shortcuts': [Destination.activity, Destination.help],
};
String _groupName(BuildContext c, String group) => switch (group) {
      'tools' => c.tr('Tools', 'Verktøy', 'Herramientas'),
      'security' => c.tr('Security & intelligence', 'Sikkerhet og etterretning',
          'Seguridad e inteligencia'),
      'infra' => Destination.infra.title(c),
      'workspace' => c.tr('Workspace & content', 'Arbeidsområde og innhold',
          'Espacio de trabajo y contenido'),
      'organization' => c.tr('Organization', 'Organisasjon', 'Organización'),
      'account' => c.tr('Account & API', 'Konto og API', 'Cuenta y API'),
      'admin' => c.tr('Administration', 'Administrasjon', 'Administración'),
      _ => c.tr('Shortcuts', 'Snarveier', 'Accesos directos')
    };

class _Explore extends StatefulWidget {
  const _Explore(this.allowed, this.open);
  final Set<Destination> allowed;
  final ValueChanged<Destination> open;
  @override
  State<_Explore> createState() => _ExploreState();
}

class _ExploreState extends State<_Explore> {
  final collapsed = <String>{};
  String query = '';
  @override
  Widget build(BuildContext context) {
    final t = DesktopTheme.of(context);
    final entries = Destination.matches(
        widget.allowed.where((d) => d != Destination.explore), query);
    final groups = {
      'tools': [
        Destination.chat,
        Destination.control,
        Destination.projects,
        Destination.documents,
        Destination.updates
      ],
      'security': _groups['security']!,
      'infra': [Destination.infra, Destination.status],
      'workspace': [
        Destination.workspace,
        Destination.mail,
        Destination.gallery,
        ..._groups['workspace']!
      ],
      'organization': _groups['organization']!,
      'account': [Destination.settings, Destination.apiReference],
      'admin': _groups['admin']!,
      'shortcuts': _groups['shortcuts']!,
    };
    Widget section(String id, List<Destination> pages) {
      final expanded = query.isNotEmpty || !collapsed.contains(id);
      return Container(
          margin: const EdgeInsets.only(top: 12),
          decoration: ShapeDecoration(
              color: t.card,
              shape: RoundedSuperellipseBorder(
                  side: BorderSide(color: t.divider),
                  borderRadius: BorderRadius.circular(18))),
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
                onTap: query.isNotEmpty
                    ? null
                    : () => setState(() {
                          if (!collapsed.remove(id)) collapsed.add(id);
                        }),
                child: Row(children: [
                  Expanded(
                      child: Text(_groupName(context, id),
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: t.text))),
                  if (query.isEmpty)
                    DesktopIcon(
                        expanded ? Icons.expand_more : Icons.chevron_right,
                        size: 14,
                        color: t.textMuted)
                ])),
            if (expanded) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final page in pages)
                  Material(
                      color: t.field,
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => widget.open(page),
                          child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 9, horizontal: 12),
                              child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    DesktopIcon(page.icon,
                                        size: 16, color: t.textMuted),
                                    const SizedBox(width: 8),
                                    Text(
                                        page == Destination.projects
                                            ? 'IDE'
                                            : page.title(context),
                                        style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: t.text))
                                  ]))))
              ])
            ]
          ]));
    }

    return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1072),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              TextField(
                  onChanged: (s) => setState(() => query = s.trim()),
                  onSubmitted: (_) {
                    if (entries.isNotEmpty) widget.open(entries.first);
                  },
                  style: DesktopStyle.label,
                  decoration: DesktopStyle(context).search(context.tr(
                      'Find a tool', 'Finn et verktøy', 'Buscar herramienta'))),
              if (entries.isEmpty)
                Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                        context.tr('No matching tools', 'Ingen treff',
                            'Sin resultados'),
                        textAlign: TextAlign.center)),
              for (final group in groups.entries)
                if (group.value.any(entries.contains))
                  section(
                      group.key, group.value.where(entries.contains).toList()),
            ])));
  }
}
