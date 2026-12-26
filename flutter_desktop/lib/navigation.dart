part of 'main.dart';

// 002-Hanasand+NavigateCommands and 005-DesktopSection. The removed
// Dashboard shortcut is intentionally unassigned.
const _navigationKeys = {
  Destination.chat: LogicalKeyboardKey.digit1,
  Destination.control: LogicalKeyboardKey.digit2,
  Destination.workspace: LogicalKeyboardKey.digit4,
  Destination.projects: LogicalKeyboardKey.digit5,
  Destination.mail: LogicalKeyboardKey.digit7,
  Destination.documents: LogicalKeyboardKey.digit8,
  Destination.gallery: LogicalKeyboardKey.digit9,
  Destination.infra: LogicalKeyboardKey.keyR,
  Destination.updates: LogicalKeyboardKey.keyU,
  Destination.settings: LogicalKeyboardKey.comma,
};

class CommandPalette extends StatefulWidget {
  const CommandPalette(
      {super.key,
      required this.labels,
      required this.session,
      this.openMail,
      this.openLogs,
      required this.select});
  final Map<Destination, (IconData, String)> labels;
  final DesktopSession? session;
  final ValueChanged<Destination> select;
  final ValueChanged<LogFeed>? openLogs;
  final ValueChanged<Map<String, dynamic>>? openMail;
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
          session: widget.session!,
          destinations: widget.labels.keys.toSet(),
          navigate: widget.select,
          openMail: widget.openMail,
          autofocus: true,
          initialPrompt: query);
    final q = Destination.normalize(query);
    final options = Destination.matches(widget.labels.keys, query);
    final ask = widget.session != null && q.isNotEmpty;
    final length = options.length + (ask ? 1 : 0);
    void activate(int i) {
      if (i < options.length) {
        final feed = LogFeed.fromPath(query);
        if (options[i] == Destination.logs &&
            feed != null &&
            widget.openLogs != null) {
          widget.openLogs!(feed);
        } else {
          widget.select(options[i]);
        }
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
                      prefixIcon: const DesktopIcon(Icons.search),
                      hintText: context.tr('Search', 'Søk', 'Buscar'))))),
      Expanded(
          child: SingleChildScrollView(
              child: Column(children: [
        for (int i = 0; i < options.length; i++)
          ListTile(
              key: index == i ? _active : null,
              selected: index == i,
              leading: DesktopIcon(widget.labels[options[i]]!.$1),
              title: Text(widget.labels[options[i]]!.$2),
              onTap: () => activate(i)),
        if (ask)
          ListTile(
              key: index == options.length ? _active : null,
              selected: index == options.length,
              leading: const DesktopIcon(Icons.auto_awesome),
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
    final colors = DesktopTheme.of(context);
    Widget tab(IconData icon, String title, bool selected, VoidCallback press) {
      final button = Semantics(
          selected: selected,
          child: Tooltip(
              message: title,
              child: Material(
                  color: selected ? colors.sidebarSelected : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  child: InkWell(
                      borderRadius: BorderRadius.circular(7),
                      onTap: press,
                      child: SizedBox(
                          height: 30,
                          width: expanded ? null : 46,
                          child: DesktopIcon(icon,
                              style: SymbolStyle.tab,
                              size: 18,
                              semanticLabel: title,
                              color: selected
                                  ? colors.text
                                  : colors.textSecondary))))));
      return expanded ? Expanded(child: button) : button;
    }

    return Padding(
        padding: EdgeInsets.only(
            left: expanded ? 16 : 8, right: expanded ? 16 : 8, bottom: 10),
        child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                color: colors.card, borderRadius: BorderRadius.circular(10)),
            child: Flex(
                spacing: 4,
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
                ])));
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
            child: const DesktopIcon(Icons.all_inclusive, size: 14)));
  }
}
