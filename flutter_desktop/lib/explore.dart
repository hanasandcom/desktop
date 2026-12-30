part of 'main.dart';

// Mirrors the category order and membership in
// Sources/Hanasand/Components/SidebarCatalog.swift. Destinations absent from
// this Flutter app remain absent; a category never grants a route by itself.
const Map<String, List<Destination>> _groups = {
  'tools': [
    Destination.explore,
    Destination.control,
    Destination.projects,
    Destination.repositories,
    Destination.support
  ],
  'files': [
    Destination.documents,
    Destination.notes,
    Destination.articles
  ],
  'servers': [Destination.status, Destination.aiMetrics],
  'automation': [],
  'traffic': [Destination.traffic, Destination.rateLimits],
  'monitoring': [Destination.overview, Destination.cases, Destination.findings],
  'logs': [Destination.logs],
  'intelligence': [Destination.activity],
  'security': [],
  'organization': [
    Destination.team,
    Destination.orgSettings,
    Destination.subscription
  ],
  // Settings is rendered by the persistent account footer in Swift's sidebar,
  // not as a member of the Account & API disclosure.
  'account': [Destination.apiReference],
  'administration': [],
};

String _groupName(BuildContext c, String group) => switch (group) {
      'tools' => c.tr('Tools', 'Verktøy', 'Herramientas'),
      'files' => c.tr('Files', 'Filer', 'Archivos'),
      'servers' => c.tr('Servers', 'Servere', 'Servidores'),
      'automation' => c.tr('Automation', 'Automatisering', 'Automatización'),
      'traffic' => c.tr('Traffic', 'Trafikk', 'Tráfico'),
      'monitoring' => c.tr('Monitoring', 'Overvåking', 'Monitorización'),
      'logs' => c.tr('Logs', 'Logger', 'Registros'),
      'intelligence' => c.tr('Intelligence', 'Etterretning', 'Inteligencia'),
      'security' => c.tr('Security', 'Sikkerhet', 'Seguridad'),
      'organization' => c.tr('Organization', 'Organisasjon', 'Organización'),
      'account' => c.tr('Account & API', 'Konto og API', 'Cuenta y API'),
      'administration' =>
        c.tr('Administration', 'Administrasjon', 'Administración'),
      _ => c.tr('Shortcuts', 'Snarveier', 'Accesos directos')
    };

// Mirrors NativeToolsCatalog's section order. Only destinations the current
// session can open are shown; a category never grants access by itself.
const Map<String, List<Destination>> _exploreGroups = {
  'security': [Destination.overview, Destination.cases, Destination.findings, Destination.activity],
  'infrastructure': [
    Destination.infra,
    Destination.status,
    Destination.aiMetrics,
    Destination.updates,
  ],
  'traffic': [Destination.traffic, Destination.rateLimits],
  'workspace': [
    Destination.support,
    Destination.notes,
    Destination.sharedAlbum,
    Destination.cdnFile,
    Destination.repositories,
    Destination.articles,
    Destination.documents,
  ],
  'organization': [
    Destination.team,
    Destination.orgSettings,
    Destination.subscription
  ],
  'account': [Destination.apiReference],
  'administration': [Destination.logs],
};

String _exploreGroupName(BuildContext c, String group) => switch (group) {
      'security' => c.tr('Security & intelligence', 'Sikkerhet og innsikt',
          'Seguridad e inteligencia'),
      'infrastructure' =>
        c.tr('Infrastructure', 'Infrastruktur', 'Infraestructura'),
      'traffic' => c.tr('Traffic', 'Trafikk', 'Tráfico'),
      'workspace' => c.tr('Workspace & content', 'Arbeidsområde og innhold',
          'Espacio de trabajo y contenido'),
      'organization' => c.tr('Organization', 'Organisasjon', 'Organización'),
      'account' => c.tr('Account & API', 'Konto og API', 'Cuenta y API'),
      _ => c.tr('Administration', 'Administrasjon', 'Administración'),
    };

String _exploreSubtitle(BuildContext c, Destination page) => switch (page) {
      Destination.overview => c.tr(
          'Current monitoring, alerts, cases, and source health',
          'Overvåking, varsler, saker og kildehelse',
          'Monitoreo, alertas, casos y estado de fuentes'),
      Destination.subscription => c.tr(
          'Current account subscription and access',
          'Abonnement og tilgang',
          'Suscripción y acceso'),
      Destination.cases => c.tr('Review monitoring cases',
          'Se gjennom overvåkingssaker', 'Revisar casos de monitoreo'),
      Destination.findings => c.tr('Review source-backed findings',
          'Se gjennom kildebaserte funn', 'Revisar hallazgos con fuentes'),
      Destination.activity => c.tr('Recent account activity',
          'Nylig kontoaktivitet', 'Actividad reciente de la cuenta'),
      Destination.infra => c.tr('Hosts and virtual machines',
          'Verter og virtuelle maskiner', 'Hosts y máquinas virtuales'),
      Destination.status => c.tr('Incidents and service health',
          'Hendelser og tjenestestatus', 'Incidentes y estado del servicio'),
      Destination.updates => c.tr(
          'Desktop app updates',
          'Oppdateringer for skrivebordsappen',
          'Actualizaciones de la aplicación'),
      Destination.support => c.tr('Get help from support',
          'Få hjelp fra brukerstøtte', 'Obtener ayuda de soporte'),
      Destination.notes =>
        c.tr('Personal notes', 'Personlige notater', 'Notas personales'),
      Destination.sharedAlbum => c.tr('Browse a shared album',
          'Bla gjennom et delt album', 'Explorar un álbum compartido'),
      Destination.cdnFile => c.tr('Open a shared file', 'Åpne en delt fil',
          'Abrir un archivo compartido'),
      Destination.repositories => c.tr('Browse source repositories',
          'Bla gjennom kodelagre', 'Explorar repositorios de código'),
      Destination.articles => c.tr(
          'Guides and product information',
          'Veiledninger og produktinformasjon',
          'Guías e información del producto'),
      Destination.documents => c.tr(
          'Create and manage documents',
          'Opprett og administrer dokumenter',
          'Crear y administrar documentos'),
      Destination.team =>
        c.tr('Members and access', 'Medlemmer og tilgang', 'Miembros y acceso'),
      Destination.orgSettings => c.tr('Organization preferences',
          'Organisasjonsinnstillinger', 'Preferencias de la organización'),
      Destination.apiReference =>
        c.tr('API documentation', 'API-dokumentasjon', 'Documentación de API'),
      Destination.logs => c.tr('Operational and security logs',
          'Drifts- og sikkerhetslogger', 'Registros operativos y de seguridad'),
      _ => '',
    };

class _Explore extends StatefulWidget {
  const _Explore(this.allowed, this.open, {required this.back});
  final Set<Destination> allowed;
  final ValueChanged<Destination> open;
  final VoidCallback back;
  @override
  State<_Explore> createState() => _ExploreState();
}

class _ExploreState extends State<_Explore> {
  final collapsed = <String>{};
  String query = '';

  @override
  Widget build(BuildContext context) {
    final t = DesktopTheme.of(context);
    final available =
        widget.allowed.where((d) => d != Destination.explore).toSet();
    final entries = Destination.matches(available, query).toSet();
    final groups = {
      for (final e in _exploreGroups.entries)
        e.key: e.value.where(available.contains).toList(),
    };
    final shownGroups = groups.entries
        .where((e) => e.value.any(entries.contains))
        .map((e) => MapEntry(e.key, e.value.where(entries.contains).toList()))
        .toList();

    Widget section(String id, List<Destination> pages) {
      final expanded = query.isNotEmpty || !collapsed.contains(id);
      return Container(
        decoration: ShapeDecoration(
          color: t.card,
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: t.isLight ? .05 : .20),
              blurRadius: 18,
              offset: const Offset(0, 10),
            ),
          ],
          shape: RoundedSuperellipseBorder(
            side: BorderSide(color: t.divider),
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _exploreGroupName(context, id),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: t.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${pages.length} ${context.tr(pages.length == 1 ? 'tool' : 'tools', pages.length == 1 ? 'verktøy' : 'verktøy', pages.length == 1 ? 'herramienta' : 'herramientas')}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: t.textMuted,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            Semantics(
              button: true,
              label: context.tr(
                expanded
                    ? 'Collapse ${_exploreGroupName(context, id)}'
                    : 'Expand ${_exploreGroupName(context, id)}',
                expanded
                    ? 'Skjul ${_exploreGroupName(context, id)}'
                    : 'Vis ${_exploreGroupName(context, id)}',
                expanded
                    ? 'Contraer ${_exploreGroupName(context, id)}'
                    : 'Expandir ${_exploreGroupName(context, id)}',
              ),
              child: InkWell(
                onTap: query.isNotEmpty
                    ? null
                    : () => setState(() {
                          if (!collapsed.remove(id)) collapsed.add(id);
                        }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Text(
                        context.tr(
                            expanded ? 'Hide tools' : 'Show tools',
                            expanded ? 'Skjul verktøy' : 'Vis verktøy',
                            expanded
                                ? 'Ocultar herramientas'
                                : 'Mostrar herramientas'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      RotatedBox(
                        quarterTurns: expanded ? 2 : 0,
                        child: DesktopIcon(Icons.keyboard_arrow_down_rounded,
                            size: 14, color: t.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (expanded) ...[
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns =
                      ((constraints.maxWidth + 10) / 240).floor().clamp(1, 8);
                  final cardWidth =
                      (constraints.maxWidth - (columns - 1) * 10) / columns;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final page in pages)
                        SizedBox(
                          width: cardWidth,
                          child: Material(
                            color: t.cardRaised,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => widget.open(page),
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(minHeight: 58),
                                child: Padding(
                                  padding: const EdgeInsets.all(11),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: 22,
                                        child: DesktopIcon(page.icon,
                                            size: 15, color: t.accent),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(page.title(context),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: t.text)),
                                            const SizedBox(height: 4),
                                            Text(
                                                _exploreSubtitle(context, page),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                    color: t.textSecondary)),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      DesktopIcon(Icons.chevron_right,
                                          size: 10, color: t.textMuted),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(28, 28, 28, 32),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: context.tr('Back', 'Tilbake', 'Atrás'),
                onPressed: widget.back,
                constraints:
                    const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  backgroundColor: t.card,
                  foregroundColor: t.textSecondary,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                icon: DesktopIcon(Icons.chevron_left,
                    size: 14, color: t.textSecondary),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              onChanged: (s) => setState(() => query = s.trim()),
              onSubmitted: (_) {
                if (entries.isNotEmpty) widget.open(entries.first);
              },
              style: DesktopStyle.label,
              decoration: DesktopStyle(context).search(context.tr(
                  'Find a tool', 'Finn et verktøy', 'Buscar herramienta')),
            ),
            if (shownGroups.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  const DesktopIcon(Icons.search_off, size: 18),
                  const SizedBox(height: 8),
                  Text(context.tr(
                      'No matching tools', 'Ingen treff', 'Sin resultados')),
                ]),
              ),
            const SizedBox(height: 14),
            for (var i = 0; i < shownGroups.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              section(shownGroups[i].key, shownGroups[i].value),
            ],
          ],
        ),
      ),
    );
  }
}
