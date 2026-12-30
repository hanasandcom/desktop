import 'package:material_ui/material_ui.dart';

extension Copy on BuildContext {
  String tr(String en, String nb, String es) =>
      switch (Localizations.localeOf(this).languageCode) {
        'nb' => nb,
        'es' => es,
        _ => en
      };
}

enum Destination {
  overview(Icons.dashboard_outlined, 'Overview', 'Oversikt', 'Resumen',
      aliases: ['dashboard', 'dashboard/overview'], requiresSession: true),
  chat(Icons.chat_bubble_outline, 'Chat', 'Samtaler', 'Chat',
      aliases: ['ai', 'ki'], requiresSession: true),
  mail(Icons.mail_outline, 'Mail', 'E-post', 'Correo',
      aliases: ['email', 'epost'], requiresSession: true),
  sharedAlbum(Icons.photo_album_outlined, 'Shared album', 'Delt album',
      'Álbum compartido',
      aliases: ['shared/album']),
  cdnFile(Icons.file_open_outlined, 'File preview', 'Filvisning',
      'Vista de archivo',
      aliases: ['cdn/files']),
  gallery(Icons.photo_library_outlined, 'Images', 'Bilder', 'Imágenes',
      aliases: ['photos', 'fotos'], requiresSession: true),
  infra(
      Icons.dns_outlined, 'Infrastructure', 'Infrastruktur', 'Infraestructura',
      aliases: [
        'vm',
        'vms',
        'virtual machines',
        'virtuelle maskiner',
        'máquinas virtuales',
        'hosts',
        'system/hosts',
        'dashboard/system/vms',
        'dashboard/vms'
      ],
      requiresSession: true),
  aiMetrics(Icons.monitor_heart_outlined, 'AI Metrics', 'KI-målinger',
      'Métricas de IA',
      aliases: ['system/ai', 'ai models'], requiresSession: true),
  rateLimits(Icons.speed, 'Rate Limits', 'Frekvensgrenser', 'Límites de uso',
      aliases: ['system/rates', 'rate limits'], requiresSession: true),
  traffic(Icons.route, 'Traffic', 'Trafikk', 'Tráfico',
      aliases: ['traffic overview'], requiresSession: true),
  workspace(Icons.workspaces_outline, 'Workspace', 'Arbeidsområde',
      'Espacio de trabajo',
      requiresSession: true),
  updates(Icons.update, 'Updates', 'Oppdateringer', 'Actualizaciones'),
  control(Icons.tune, 'Control', 'Kontroll', 'Control', requiresSession: true),
  explore(Icons.search, 'Explore', 'Utforsk', 'Explorar',
      aliases: ['tools'], requiresSession: true),
  team(Icons.people_outline, 'Organization Team', 'Organisasjonsteam',
      'Equipo de la organización',
      aliases: ['organizations/team', 'team', 'members'],
      requiresSession: true),
  orgSettings(Icons.tune, 'Organization Settings', 'Organisasjonsinnstillinger',
      'Ajustes de la organización',
      aliases: ['organizations/settings'], requiresSession: true),
  repositories(
      Icons.source_outlined, 'Repositories', 'Kodelagre', 'Repositorios',
      aliases: ['repos', 'repositories'], requiresSession: true),
  projects(Icons.code, 'IDE', 'IDE', 'IDE',
      aliases: ['projects', 'prosjekter', 'proyectos', 'code', 'editor']),
  support(Icons.support_agent, 'Support Desk', 'Brukerstøtte', 'Soporte',
      aliases: ['Support Chats', 'My tickets']),
  notes(Icons.notes, 'Notes', 'Notater', 'Notas', requiresSession: true),
  documents(
      Icons.description_outlined, 'Documents', 'Dokumenter', 'Documentos'),
  cases(Icons.assignment_outlined, 'Monitoring cases', 'Overvåkingssaker',
      'Casos de monitoreo',
      aliases: ['cases', 'cases/monitoring', 'monitoring'],
      requiresSession: true),
  findings(Icons.warning_amber_outlined, 'Findings', 'Funn', 'Hallazgos',
      aliases: ['findings', 'alerts', 'monitoring findings'],
      requiresSession: true),
  subscription(Icons.bar_chart, 'Subscription', 'Abonnement', 'Suscripción',
      aliases: ['billing', 'allowances'], requiresSession: true),
  logs(Icons.receipt_long_outlined, 'Logs', 'Logger', 'Registros',
      aliases: ['logs/search', 'logs/errors', 'logs/realtime'],
      requiresSession: true),
  articles(Icons.book_outlined, 'Articles', 'Artikler', 'Artículos',
      aliases: ['article', 'public-articles', 'public-article']),
  help(Icons.help_outline, 'Help', 'Hjelp', 'Ayuda', aliases: [
    'about',
    'contact',
    'faq',
    'cookies',
    'cookie-settings',
    'privacy',
    'terms',
    'pricing',
    'security.txt',
    'reserved-usernames'
  ]),
  activity(Icons.rss_feed, 'Activity', 'Aktivitet', 'Actividad',
      aliases: ['exposure reports']),
  apiReference(Icons.menu_book_outlined, 'API reference', 'API-referanse',
      'Referencia de API',
      aliases: ['api', 'openapi', 'docs']),
  status(Icons.monitor_heart_outlined, 'Service status', 'Tjenestestatus',
      'Estado de servicios'),
  settings(Icons.person_outline, 'Settings', 'Innstillinger', 'Ajustes',
      aliases: ['preferences', 'ajustes']);

  const Destination(this.icon, this.english, this.norwegian, this.spanish,
      {this.requiresSession = false, this.aliases = const []});
  final IconData icon;
  final String english, norwegian, spanish;
  final bool requiresSession;
  final List<String> aliases;

  // Only the server's documented navigation identifiers are accepted.
  // Aliases, labels and paths are for human input, never remote instructions.
  String? get wireId => switch (this) {
        Destination.gallery => 'images',
        Destination.infra => 'infrastructure',
        Destination.team ||
        Destination.orgSettings ||
        Destination.control ||
        Destination.explore ||
        Destination.aiMetrics ||
        Destination.rateLimits ||
        Destination.traffic ||
        Destination.subscription ||
        Destination.logs ||
        Destination.overview ||
        Destination.cases ||
        Destination.findings ||
        Destination.support ||
        Destination.sharedAlbum ||
        Destination.cdnFile ||
        Destination.articles ||
        Destination.help ||
        Destination.activity ||
        Destination.apiReference ||
        Destination.status ||
        Destination.projects ||
        Destination.repositories =>
          null,
        _ => name,
      };

  static Destination? fromWire(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return values.where((d) => d.wireId == value).firstOrNull;
  }

  /// Stable route labels used only by the isolated native screenshot harness.
  /// Every actual desktop destination has a route, so captures cannot silently
  /// omit a screen when a destination is added to the app.
  static const visualReviewRoutes = <String, Destination>{
    'top-overview': overview,
    'dashboard-overview': overview,
    'top-chat': chat,
    'history-wheel': chat,
    'top-mail': mail,
    'top-shared-album': sharedAlbum,
    'top-file-preview': cdnFile,
    'top-gallery': gallery,
    'gallery-scrolled': gallery,
    'gallery-wheel': gallery,
    'gallery-recent': gallery,
    'gallery-images': gallery,
    'gallery-favorites': gallery,
    'gallery-videos': gallery,
    'gallery-trash': gallery,
    'gallery-no-matches': gallery,
    'gallery-loading': gallery,
    'top-infra': infra,
    'top-ai-metrics': aiMetrics,
    'top-rate-limits': rateLimits,
    'top-traffic': traffic,
    'top-traffic-loaded': traffic,
    'sidebar-wheel': infra,
    'sidebar-help-wheel': help,
    'sidebar-search-empty': infra,
    'sidebar-search-mail': infra,
    'top-workspace': workspace,
    'top-updates': updates,
    'top-control': control,
    'top-explore': explore,
    'top-team': team,
    'top-org-settings': orgSettings,
    'top-repositories': repositories,
    'top-projects': projects,
    'top-support': support,
    'top-notes': notes,
    'top-documents': documents,
    'top-cases': cases,
    'top-findings': findings,
    'findings': findings,
    'top-logs': logs,
    'top-articles': articles,
    'top-help': help,
    'top-activity': activity,
    'top-api-reference': apiReference,
    'top-status': status,
    'top-settings': settings,
    'top-subscription': subscription,
    'subscription-active': subscription,
    'subscription-analytics': subscription,
    'subscription-weekly': subscription,
    'shared-album': sharedAlbum,
    'file-preview': cdnFile,
    'help': help,
    'service-status': status,
  };

  static Destination? visualReviewDestination(String? route) =>
      visualReviewRoutes[route];

  String title(BuildContext context) => context.tr(english, norwegian, spanish);
  Iterable<String> get names => [name, english, norwegian, spanish, ...aliases];

  static String normalize(String value) => value
      .trim()
      .toLowerCase()
      .replaceFirst(RegExp(r'^/?(dashboard/)?'), '')
      .replaceFirst(RegExp(r'/+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp('[áå]'), 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll(RegExp('[óø]'), 'o')
      .replaceAll('ú', 'u')
      .replaceAll('æ', 'ae');

  static String? articleID(String path) {
    final match = RegExp(r'^(?:public-)?articles?/([a-z0-9_-]+(?:\.md)?)$')
        .firstMatch(normalize(path));
    return match?.group(1);
  }

  static List<Destination> matches(
      Iterable<Destination> permitted, String query) {
    final q = normalize(query);
    final exact = <Destination>[], partial = <Destination>[];
    for (final page in permitted) {
      final names = page.names.map(normalize).toSet();
      if (names.contains(q) ||
          page == Destination.articles && articleID(query) != null) {
        exact.add(page);
      } else if (names.any((name) => name.contains(q))) {
        partial.add(page);
      }
    }
    return [...exact, ...partial];
  }
}
