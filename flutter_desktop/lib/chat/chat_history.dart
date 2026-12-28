part of 'chat_pane.dart';

class _HistoryRow extends StatefulWidget {
  const _HistoryRow(
      {required this.thread,
      required this.selected,
      required this.enabled,
      required this.edit,
      required this.open});
  final ChatThread thread;
  final bool selected, enabled;
  final ValueChanged<HistoryAction>? edit;
  final VoidCallback open;
  @override
  State<_HistoryRow> createState() => _HistoryRowState();
}

class _HistoryRowState extends State<_HistoryRow> {
  final menu = GlobalKey<PopupMenuButtonState<HistoryAction>>();
  final _revealMenu = ValueNotifier<bool>(false);
  bool _hovered = false, _focused = false;

  void _updateMenuVisibility() {
    final visible = _hovered || _focused;
    if (_revealMenu.value != visible) _revealMenu.value = visible;
  }

  @override
  void dispose() {
    _revealMenu.dispose();
    super.dispose();
  }

  String _preview(ChatLine line) {
    final snippet = String.fromCharCodes(line.content.runes.take(512));
    if (line.user) return snippet.trim().replaceAll(RegExp(r'\s+'), ' ');
    final lines = snippet.split('\n').map((s) => s.trim()).where((s) =>
        s.isNotEmpty &&
        !s.startsWith('```') &&
        !s.startsWith('|') &&
        !RegExp(r'^[-:| ]+$').hasMatch(s));
    return (lines.firstOrNull ?? snippet.split('\n').first.replaceAll('|', ' '))
        .replaceAll(RegExp(r'\*\*|__|`|^#+ '), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final thread = widget.thread;
    final recent = thread.lines.values.lastOrNull;
    final preview = recent == null || recent.failed || recent.pending
        ? ''
        : _preview(recent);
    final palette = DesktopTheme.of(context);
    final label =
        context.copy('Chat actions', 'Samtalevalg', 'Acciones del chat');
    return Focus(
        onFocusChange: (v) {
          _focused = v;
          _updateMenuVisibility();
        },
        canRequestFocus: false,
        child: MouseRegion(
            // Scrolling moves different rows under the stationary pointer.
            // Keep hover changes local to the action affordance instead of
            // rebuilding the row title and parsing its preview on every
            // pointer enter/exit.
            onEnter: (_) {
              _hovered = true;
              _updateMenuVisibility();
            },
            onExit: (_) {
              _hovered = false;
              _updateMenuVisibility();
            },
            child: GestureDetector(
                onSecondaryTap: widget.edit == null
                    ? null
                    : () => menu.currentState?.showButtonMenu(),
                child: Stack(alignment: Alignment.centerRight, children: [
                  Material(
                      color:
                          widget.selected ? palette.card : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                        hoverColor: palette.card,
                        borderRadius: BorderRadius.circular(8),
                        onTap: widget.enabled ? widget.open : null,
                        child: Padding(
                            padding: EdgeInsets.fromLTRB(
                                9, 8, widget.edit == null ? 9 : 38, 8),
                            child: ConstrainedBox(
                                constraints: BoxConstraints(
                                    minHeight: widget.edit == null ? 0 : 24),
                                child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Row(children: [
                                        if (thread.pinned) ...[
                                          DesktopIcon(Icons.push_pin,
                                              size: 10, color: palette.text),
                                          const SizedBox(width: 4),
                                        ],
                                        Expanded(
                                            child: Text(
                                                thread.title.isEmpty
                                                    ? context.copy(
                                                        'New chat',
                                                        'Ny samtale',
                                                        'Nuevo chat')
                                                    : thread.title,
                                                style: TextStyle(
                                                    fontSize: 13,
                                                    height: 16 / 13,
                                                    fontWeight: FontWeight.w600,
                                                    color: widget.enabled
                                                        ? palette.text
                                                        : palette.textSoft),
                                                maxLines: 1,
                                                overflow:
                                                    TextOverflow.ellipsis))
                                      ]),
                                      if (preview.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(preview,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 11,
                                                height: 13 / 11,
                                                color: palette.textTertiary))
                                      ]
                                    ]))),
                      )),
                  if (widget.edit != null)
                    Positioned(
                        right: 9,
                        width: 24,
                        height: 24,
                        child: ValueListenableBuilder<bool>(
                            valueListenable: _revealMenu,
                            builder: (context, revealed, _) => Opacity(
                                opacity: revealed ||
                                        MediaQuery.of(context)
                                            .accessibleNavigation
                                    ? 1
                                    : 0,
                                alwaysIncludeSemantics: true,
                                child: Material(
                                    color: Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                    child: PopupMenuButton<HistoryAction>(
                                        key: menu,
                                        padding: EdgeInsets.zero,
                                        iconSize: 16,
                                        tooltip: label,
                                        icon: const DesktopIcon(
                                            Icons.more_horiz,
                                            size: 16),
                                        onSelected: widget.edit,
                                        itemBuilder: (ctx) => [
                                              PopupMenuItem(
                                                  value: HistoryAction.rename,
                                                  child: Text(ctx.copy(
                                                      'Rename',
                                                      'Gi nytt navn',
                                                      'Cambiar nombre'))),
                                              PopupMenuItem(
                                                  value: HistoryAction.pin,
                                                  child: Text(thread.pinned
                                                      ? ctx.copy('Unpin',
                                                          'Løsne', 'Desfijar')
                                                      : ctx.copy('Pin', 'Fest',
                                                          'Fijar'))),
                                              PopupMenuItem(
                                                  value: HistoryAction.archive,
                                                  child: Text(ctx.copy(
                                                      'Archive',
                                                      'Arkiver',
                                                      'Archivar'))),
                                            ])))))
                ]))));
  }
}

class ChatHistory extends StatefulWidget {
  const ChatHistory(
      {super.key,
      required this.session,
      this.onOpen,
      this.showNew = false,
      this.initialScrollOffset = 0});
  final DesktopSession session;
  final VoidCallback? onOpen;
  final bool showNew;
  final double initialScrollOffset;
  @override
  State<ChatHistory> createState() => _ChatHistoryState();
}

class _ChatHistoryState extends State<ChatHistory> {
  late final _scroll = ScrollController(
      initialScrollOffset: widget.initialScrollOffset, keepScrollOffset: false);
  ChatStore get store => ChatStore.of(widget.session);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _edit(ChatThread thread, HistoryAction action) async {
    String? name;
    if (action == HistoryAction.rename) {
      var draft = thread.title;
      name = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(ctx.copy('Rename chat', 'Gi samtalen nytt navn',
                      'Cambiar nombre del chat')),
                  content: TextFormField(
                      initialValue: draft,
                      autofocus: true,
                      maxLength: 160,
                      onChanged: (value) => draft = value,
                      onFieldSubmitted: (value) {
                        if (value.trim().isNotEmpty) Navigator.pop(ctx, value);
                      }),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(ctx.copy('Cancel', 'Avbryt', 'Cancelar'))),
                    TextButton(
                        onPressed: () {
                          if (draft.trim().isNotEmpty)
                            Navigator.pop(ctx, draft);
                        },
                        child: Text(ctx.copy('Save', 'Lagre', 'Guardar'))),
                  ]));
      if (!mounted || name == null || name.trim() == thread.title) return;
    }
    final saved = await store.edit(thread, action, name: name);
    if (!saved && mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(context.copy(
              'Could not update chat',
              'Kunne ikke oppdatere samtalen',
              'No se pudo actualizar el chat'))));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: store.historyChanges,
      builder: (context, _) => Column(children: [
            if (widget.showNew)
              ListTile(
                  dense: true,
                  leading: const DesktopIcon(Icons.edit_square, size: 18),
                  minLeadingWidth: 18,
                  horizontalTitleGap: 10,
                  title: Text(
                      context.copy('New chat', 'Ny samtale', 'Nuevo chat')),
                  enabled: store.pending == null,
                  onTap: () {
                    store.select(null);
                    widget.onOpen?.call();
                  }),
            Expanded(child: _history(context))
          ]));

  Widget _history(BuildContext context) {
    final items = store.threads.values.toList();
    if (items.isEmpty) {
      return Center(
          child: store.loading
              ? const CircularProgressIndicator()
              : Text(
                  context.copy(
                      'Your previous chats will appear here.',
                      'Tidligere samtaler vises her.',
                      'Tus chats anteriores aparecerán aquí.'),
                  style: TextStyle(
                      fontSize: 12,
                      color: DesktopTheme.of(context).textTertiary)));
    }
    return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        // Keep a few previews laid out ahead of the viewport. This avoids
        // building a row on the same frame that a fast desktop scroll reveals
        // it while keeping work bounded for long histories.
        scrollCacheExtent: ScrollCacheExtent.pixels(250),
        controller: _scroll,
        itemCount: items.length,
        itemBuilder: (context, index) {
          final thread = items[index];
          return Padding(
              key: ValueKey(thread.id),
              padding: const EdgeInsets.only(bottom: 4),
              child: _HistoryRow(
                  thread: thread,
                  selected: store.selected == thread,
                  enabled: store.pending == null || store.selected == thread,
                  edit: store.canEdit(thread)
                      ? (action) => _edit(thread, action)
                      : null,
                  open: () {
                    store.select(thread);
                    widget.onOpen?.call();
                  }));
        });
  }
}
