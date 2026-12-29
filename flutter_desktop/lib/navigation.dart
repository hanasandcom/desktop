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
      this.openHosts,
      this.openVMs,
      this.openArticle,
      this.openFile,
      required this.select});
  final Map<Destination, (IconData, String)> labels;
  final DesktopSession? session;
  final ValueChanged<Destination> select;
  final ValueChanged<LogFeed>? openLogs;
  final ValueChanged<FileIntent>? openFile;
  final VoidCallback? openHosts;
  final VoidCallback? openVMs;
  final ValueChanged<String>? openArticle;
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
    final intent = FileIntent.parse(query);
    final target =
        intent?.album == true ? Destination.sharedAlbum : Destination.cdnFile;
    final options = intent == null
        ? Destination.matches(widget.labels.keys, query)
        : [if (widget.labels.containsKey(target)) target];
    final ask = widget.session != null &&
        q.isNotEmpty &&
        intent == null &&
        !q.contains('cdn.hanasand.com/') &&
        !q.startsWith('shared/');
    final length = options.length + (ask ? 1 : 0);
    void activate(int i) {
      if (i < options.length) {
        if (intent != null && widget.openFile != null) {
          widget.openFile!(intent);
          return;
        }
        final feed = LogFeed.fromPath(query);
        final article = Destination.articleID(query);
        if (options[i] == Destination.articles &&
            article != null &&
            widget.openArticle != null) {
          widget.openArticle!(article);
        } else if (options[i] == Destination.infra &&
            const {'vm', 'vms', 'virtual machines', 'dashboard/vms'}
                .contains(q) &&
            widget.openVMs != null) {
          widget.openVMs!();
        } else if (options[i] == Destination.infra &&
            const {'hosts', 'system/hosts'}.contains(q) &&
            widget.openHosts != null) {
          widget.openHosts!();
        } else if (options[i] == Destination.logs &&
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
                  obscureText: intent?.album == true,
                  enableSuggestions: false,
                  autocorrect: false,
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
    final theme = DesktopTheme.of(context);
    return MenuAnchor(
        consumeOutsideTap: true,
        style: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(theme.cardRaised),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            side: WidgetStatePropertyAll(BorderSide(color: theme.divider)),
            shape: const WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: DesktopStyle.radius))),
        menuChildren: [
          ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 312),
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Semantics(
                      liveRegion: true,
                      child: Text(label,
                          style: TextStyle(
                              fontSize: 13,
                              letterSpacing: 0,
                              color: theme.text)))))
        ],
        builder: (ctx, controller, _) => Semantics(
            label: context.tr('AI usage', 'KI-bruk', 'Uso de IA'),
            value: label,
            button: true,
            child: IconButton(
                onPressed: () =>
                    controller.isOpen ? controller.close() : controller.open(),
                style: IconButton.styleFrom(
                    fixedSize: const Size.square(33),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.standard),
                tooltip: context.tr('Usage', 'Bruk', 'Uso'),
                icon: Container(
                    width: 23,
                    height: 23,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border:
                            Border.all(color: theme.textSecondary, width: 2)),
                    child: const Center(
                        child: DesktopIcon(Icons.all_inclusive,
                            style: SymbolStyle.usage, size: 18))))));
  }
}

// SidebarAccount.swift. A different session gets a new keyed state so that
// an earlier profile response can never replace the active account.
class _SidebarAccount extends StatefulWidget {
  const _SidebarAccount(
      {super.key,
      required this.session,
      required this.expanded,
      required this.selected,
      required this.open});
  final DesktopSession session;
  final bool expanded, selected;
  final VoidCallback open;
  @override
  State<_SidebarAccount> createState() => _SidebarAccountState();
}

class _SidebarAccountState extends State<_SidebarAccount> {
  String? name;
  Uri? avatar;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final id = widget.session.userId;
    if (id.isEmpty || id == '.' || id == '..' || id.contains('/')) return;
    try {
      final profile = await widget.session.getJson('user/$id');
      if (!mounted || profile is! Map || profile['id'] != id) return;
      final display = profile['name'];
      final image = profile['avatar'];
      setState(() {
        if (display is String && display.trim().isNotEmpty)
          name = display.trim();
        if (image is String && image.isNotEmpty && !image.startsWith('//')) {
          final path = Uri.tryParse(image);
          if (path == null) return;
          final url = Uri.https('hanasand.com', '/').resolveUri(path);
          if (url.scheme == 'https' &&
              url.host.isNotEmpty &&
              url.userInfo.isEmpty) avatar = url;
        }
      });
    } on Exception {
      // The authenticated account ID remains visible during an unavailable profile read.
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = DesktopTheme.of(context);
    final display = name ?? widget.session.userId;
    final title = Destination.settings.title(context);
    final fallback = ColoredBox(
        color: style.cardRaised,
        child: Center(
            child: Text(display.characters.take(1).toString().toUpperCase(),
                style: TextStyle(
                    color: style.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0))));
    final account = Semantics(
        button: true,
        label: title,
        value: display,
        selected: widget.selected,
        onTap: widget.open,
        excludeSemantics: true,
        child: Tooltip(
            message: title,
            child: Material(
                color: widget.selected
                    ? style.sidebarSelected
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                    onTap: widget.open,
                    child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 9,
                            children: [
                              ClipOval(
                                  child: SizedBox.square(
                                      dimension: 24,
                                      child: avatar == null
                                          ? fallback
                                          : Image.network(avatar.toString(),
                                              fit: BoxFit.cover,
                                              cacheWidth: (24 *
                                                      MediaQuery
                                                          .devicePixelRatioOf(
                                                              context))
                                                  .ceil(),
                                              errorBuilder: (_, __, ___) =>
                                                  fallback,
                                              frameBuilder: (_, child, frame,
                                                      __) =>
                                                  frame == null
                                                      ? fallback
                                                      : child))),
                              if (widget.expanded)
                                Expanded(
                                    child: Text(display,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: style.textSecondary,
                                            fontSize: 13,
                                            letterSpacing: 0,
                                            fontWeight: FontWeight.w500)))
                            ]))))));
    return Padding(
        padding: EdgeInsets.symmetric(
            horizontal: widget.expanded ? 16 : 0, vertical: 10),
        child: widget.expanded
            ? Row(
                spacing: 10,
                children: [Expanded(child: account), const _BetaUsage()])
            : Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [account, const _BetaUsage()]));
  }
}
