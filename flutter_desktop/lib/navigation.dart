part of 'main.dart';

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
        'dashboard/system/vms',
        'dashboard/vms'
      ],
      requiresSession: true),
  workspace(Icons.workspaces_outline, 'Workspace', 'Arbeidsområde',
      'Espacio de trabajo',
      requiresSession: true),
  updates(Icons.update, 'Updates', 'Oppdateringer', 'Actualizaciones'),
  documents(
      Icons.description_outlined, 'Documents', 'Dokumenter', 'Documentos'),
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

class CommandPalette extends StatefulWidget {
  const CommandPalette(
      {super.key,
      required this.labels,
      required this.session,
      required this.select});
  final Map<Destination, (IconData, String)> labels;
  final DesktopSession? session;
  final ValueChanged<Destination> select;
  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  String query = '';
  bool asking = false;
  int index = 0;
  final _active = GlobalKey();
  @override
  Widget build(BuildContext context) {
    if (asking)
      return ChatPane(
          session: widget.session!, autofocus: true, initialPrompt: query);
    final q = Destination.normalize(query);
    final options = Destination.matches(widget.labels.keys, query);
    final ask = widget.session != null && q.isNotEmpty;
    final length = options.length + (ask ? 1 : 0);
    void activate(int i) {
      if (i < options.length) {
        widget.select(options[i]);
      } else if (ask) {
        setState(() => asking = true);
      }
    }

    void move(int delta) {
      if (length == 0) return;
      setState(() => index = (index + delta) % length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = _active.currentContext;
        if (mounted && row != null)
          Scrollable.ensureVisible(row, alignment: .5);
      });
    }

    return Column(children: [
      Padding(
          padding: const EdgeInsets.all(14),
          child: Focus(
              onKeyEvent: (node, event) {
                if (event is KeyUpEvent) return KeyEventResult.ignored;
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                  move(1);
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  move(-1);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                  autofocus: true,
                  onChanged: (value) => setState(() {
                        query = value;
                        index = 0;
                      }),
                  onSubmitted: (_) => activate(index),
                  decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: context.tr('Search', 'Søk', 'Buscar'))))),
      Expanded(
          child: SingleChildScrollView(
              child: Column(children: [
        for (int i = 0; i < options.length; i++)
          ListTile(
              key: index == i ? _active : null,
              selected: index == i,
              leading: Icon(widget.labels[options[i]]!.$1),
              title: Text(widget.labels[options[i]]!.$2),
              onTap: () => activate(i)),
        if (ask)
          ListTile(
              key: index == options.length ? _active : null,
              selected: index == options.length,
              leading: const Icon(Icons.auto_awesome),
              title: Text(context.tr('Ask AI', 'Spør KI', 'Preguntar a la IA')),
              onTap: () => activate(options.length))
      ])))
    ]);
  }
}

class _ChatTabs extends StatelessWidget {
  const _ChatTabs(
      {required this.expanded,
      required this.history,
      required this.home,
      required this.chats});
  final bool expanded, history;
  final VoidCallback home, chats;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget tab(IconData icon, String title, bool selected, VoidCallback press) {
      final button = Semantics(
          selected: selected,
          child: Tooltip(
              message: title,
              child: Material(
                  color:
                      selected ? colors.surfaceContainer : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: press,
                      child: SizedBox(
                          height: 36,
                          width: expanded ? null : 42,
                          child: Icon(icon,
                              size: 19,
                              semanticLabel: title,
                              color: selected
                                  ? colors.onSurface
                                  : colors.onSurfaceVariant))))));
      return expanded ? Expanded(child: button) : button;
    }

    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Flex(
            direction: expanded ? Axis.horizontal : Axis.vertical,
            mainAxisSize: MainAxisSize.min,
            children: [
              tab(Icons.home_outlined, context.tr('Home', 'Hjem', 'Inicio'),
                  !history || !expanded, home),
              tab(
                  Icons.auto_awesome,
                  context.tr('Previous chats', 'Tidligere samtaler',
                      'Chats anteriores'),
                  history && expanded,
                  chats),
            ]));
  }
}

class _BetaUsage extends StatelessWidget {
  const _BetaUsage();
  @override
  Widget build(BuildContext context) {
    final label = context.tr(
        'Usage is unlimited during Beta testing.',
        'Bruken er ubegrenset under betatestingen.',
        'El uso es ilimitado durante la prueba beta.');
    return PopupMenuButton<void>(
        tooltip: context.tr('Usage', 'Bruk', 'Uso'),
        itemBuilder: (_) => [
              PopupMenuItem<void>(
                  enabled: false,
                  child: Text(label,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface)))
            ],
        icon: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    width: 1.5)),
            child: const Icon(Icons.all_inclusive, size: 14)));
  }
}
