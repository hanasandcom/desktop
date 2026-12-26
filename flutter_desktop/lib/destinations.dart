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
  chat(Icons.chat_bubble_outline, 'Chat', 'Samtaler', 'Chat',
      aliases: ['ai', 'ki'], requiresSession: true),
  mail(Icons.mail_outline, 'Mail', 'E-post', 'Correo',
      aliases: ['email', 'epost'], requiresSession: true),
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
  repositories(
      Icons.source_outlined, 'Repositories', 'Kodelagre', 'Repositorios',
      aliases: ['repos', 'repositories'], requiresSession: true),
  projects(Icons.code, 'IDE', 'IDE', 'IDE',
      aliases: ['projects', 'prosjekter', 'proyectos', 'code', 'editor']),
  support(Icons.support_agent, 'Support Desk', 'Brukerstøtte', 'Soporte',
      requiresSession: true,
      aliases: ['Support Chats', 'My tickets']),
  notes(Icons.notes, 'Notes', 'Notater', 'Notas', requiresSession: true),
  documents(
      Icons.description_outlined, 'Documents', 'Dokumenter', 'Documentos'),
  cases(Icons.assignment_outlined, 'Monitoring cases', 'Overvåkingssaker',
      'Casos de monitoreo',
      aliases: ['cases', 'cases/monitoring', 'monitoring'],
      requiresSession: true),
  logs(Icons.receipt_long_outlined, 'Logs', 'Logger', 'Registros',
      aliases: ['logs/search', 'logs/errors', 'logs/realtime'],
      requiresSession: true),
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
        Destination.control ||
        Destination.explore ||
        Destination.logs ||
        Destination.cases ||
        Destination.support ||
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

  static List<Destination> matches(
      Iterable<Destination> permitted, String query) {
    final q = normalize(query);
    final exact = <Destination>[], partial = <Destination>[];
    for (final page in permitted) {
      final names = page.names.map(normalize).toSet();
      if (names.contains(q)) {
        exact.add(page);
      } else if (names.any((name) => name.contains(q))) {
        partial.add(page);
      }
    }
    return [...exact, ...partial];
  }
}
