part of 'chat_pane.dart';

class ChatHistoryPreviewCache {
  ChatHistoryPreviewCache({this.onCompute});

  final void Function()? onCompute;
  final _entries = Expando<_HistoryPreviewEntry>();

  String preview(ChatLine line) {
    final cached = _entries[line];
    if (cached != null && identical(cached.source, line.content)) {
      return cached.preview;
    }
    final value = _compute(line);
    onCompute?.call();
    _entries[line] = _HistoryPreviewEntry(line.content, value);
    return value;
  }

  String _compute(ChatLine line) {
    final snippet = String.fromCharCodes(line.content.runes.take(512));
    if (line.user) return snippet.trim().replaceAll(RegExp(r'\s+'), ' ');
    final lines = snippet.split('\n').map((s) => s.trim()).where((s) =>
        s.isNotEmpty &&
        !s.startsWith('```') &&
        !s.startsWith('|') &&
        !RegExp(r'^[-:| ]+$').hasMatch(s));
    final first =
        lines.firstOrNull ?? snippet.split('\n').first.replaceAll('|', ' ');
    return first
        .replaceAll(RegExp(r'\*\*|__|`|^#+ '), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

final chatHistoryPreviewCache = ChatHistoryPreviewCache();

class _HistoryPreviewEntry {
  const _HistoryPreviewEntry(this.source, this.preview);
  final String source;
  final String preview;
}

class _HistoryRow extends StatefulWidget {
  const _HistoryRow(
      {super.key,
      required this.thread,
      required this.selected,
      required this.enabled,
      required this.scrolling,
      required this.edit,
      required this.open});
  final ChatThread thread;
  final bool selected, enabled;
  final ValueListenable<bool> scrolling;
  final ValueChanged<HistoryAction>? edit;
  final VoidCallback open;
  @override
  State<_HistoryRow> createState() => _HistoryRowState();
}

class _HistoryRowState extends State<_HistoryRow> {
  final menu = GlobalKey<PopupMenuButtonState<HistoryAction>>();
  final _revealMenu = ValueNotifier<bool>(false);
  bool _hovered = false, _focused = false;
  bool _pointerOver = false;

  @override
  void initState() {
    super.initState();
    widget.scrolling.addListener(_scrollChanged);
  }

  @override
  void didUpdateWidget(_HistoryRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrolling != widget.scrolling) {
      oldWidget.scrolling.removeListener(_scrollChanged);
      widget.scrolling.addListener(_scrollChanged);
    }
  }

  void _scrollChanged() {
    final hovered = _pointerOver && !widget.scrolling.value;
    if (_hovered == hovered) return;
    _hovered = hovered;
    _updateMenuVisibility();
  }

  void _updateMenuVisibility() {
    final visible = _hovered || _focused;
    if (_revealMenu.value != visible) _revealMenu.value = visible;
  }

  @override
  void dispose() {
    widget.scrolling.removeListener(_scrollChanged);
    _revealMenu.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final thread = widget.thread;
    final recent = thread.lines.values.lastOrNull;
    final preview = recent == null || recent.failed || recent.pending
        ? ''
        : chatHistoryPreviewCache.preview(recent);
    final theme = DesktopTheme.of(context);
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
              _pointerOver = true;
              if (widget.scrolling.value) return;
              _hovered = true;
              _updateMenuVisibility();
            },
            onExit: (_) {
              _pointerOver = false;
              _hovered = false;
              _updateMenuVisibility();
            },
            child: GestureDetector(
                onSecondaryTap: widget.edit == null
                    ? null
                    : () => menu.currentState?.showButtonMenu(),
                child: Stack(alignment: Alignment.centerRight, children: [
                  ValueListenableBuilder<bool>(
                      valueListenable: _revealMenu,
                      builder: (context, revealed, child) => DecoratedBox(
                          decoration: BoxDecoration(
                              color: widget.selected || revealed
                                  ? theme.card
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8)),
                          child: child),
                      child: Semantics(
                          selected: widget.selected,
                          button: true,
                          child: InkWell(
                              onTap: widget.enabled ? widget.open : null,
                              hoverColor: Colors.transparent,
                              splashFactory: NoSplash.splashFactory,
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 8),
                                  child: Row(children: [
                                    Expanded(
                                        child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                          Row(children: [
                                            if (thread.pinned) ...[
                                              DesktopIcon(Icons.push_pin,
                                                  size: 11, color: theme.text),
                                              const SizedBox(width: 4)
                                            ],
                                            Flexible(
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
                                                        letterSpacing: 0,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: widget.enabled
                                                            ? theme.text
                                                            : theme
                                                                .textTertiary),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis)),
                                          ]),
                                          if (preview.isNotEmpty) ...[
                                            const SizedBox(height: 3),
                                            Text(preview,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    height: 13 / 11,
                                                    letterSpacing: 0,
                                                    color: theme.textTertiary))
                                          ]
                                        ])),
                                    if (widget.edit != null)
                                      const SizedBox(width: 29, height: 24),
                                  ]))))),
                  if (widget.edit != null)
                    Positioned(
                        right: 9,
                        child: ValueListenableBuilder<bool>(
                            valueListenable: _revealMenu,
                            builder: (context, revealed, _) => Opacity(
                                opacity: revealed ||
                                        MediaQuery.of(context)
                                            .accessibleNavigation
                                    ? 1
                                    : 0,
                                alwaysIncludeSemantics: true,
                                child: SizedBox.square(
                                    dimension: 24,
                                    child: PopupMenuButton<HistoryAction>(
                                        key: menu,
                                        tooltip: label,
                                        padding: EdgeInsets.zero,
                                        child: Center(
                                            child: DesktopIcon(Icons.more_horiz,
                                                size: 13,
                                                color: theme.textSecondary)),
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
      {super.key, required this.session, this.onOpen, this.showNew = false});
  final DesktopSession session;
  final VoidCallback? onOpen;
  final bool showNew;
  @override
  State<ChatHistory> createState() => _ChatHistoryState();
}

class _ChatHistoryState extends State<ChatHistory> {
  final _scrolling = ValueNotifier<bool>(false);
  Timer? _scrollEndTimer;
  ChatStore get store => ChatStore.of(widget.session);

  @override
  void dispose() {
    _scrollEndTimer?.cancel();
    _scrolling.dispose();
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
      builder: (context, _) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(children: [
            if (widget.showNew) ...[
              InkWell(
                  onTap: store.pending == null
                      ? () {
                          store.select(null);
                          widget.onOpen?.call();
                        }
                      : null,
                  child: Padding(
                      padding: const EdgeInsets.all(9),
                      child: Row(children: [
                        DesktopIcon(Icons.edit_square,
                            size: 13,
                            color: store.pending == null
                                ? DesktopTheme.of(context).text
                                : DesktopTheme.of(context).textTertiary),
                        const SizedBox(width: 8),
                        Flexible(
                            child: Text(
                                context.copy(
                                    'New chat', 'Ny samtale', 'Nuevo chat'),
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: store.pending == null
                                        ? DesktopTheme.of(context).text
                                        : DesktopTheme.of(context)
                                            .textTertiary)))
                      ]))),
              const SizedBox(height: 10)
            ],
            Expanded(child: _history(context))
          ])));

  Widget _history(BuildContext context) {
    final items = store.threads.values.toList();
    if (items.isEmpty) {
      return Align(
          alignment: Alignment.topLeft,
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: store.loading
                  ? Row(children: [
                      const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator.adaptive(
                              strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Flexible(
                          child: Text(context.copy('Loading chats…',
                              'Laster inn samtaler …', 'Cargando chats…')))
                    ])
                  : Text(
                      context.copy(
                          'Your previous chats will appear here.',
                          'Tidligere samtaler vises her.',
                          'Aquí aparecerán tus chats anteriores.'),
                      style: TextStyle(
                          fontSize: 12,
                          color: DesktopTheme.of(context).textTertiary))));
    }
    return NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollStartNotification ||
              notification is ScrollUpdateNotification) {
            _scrollEndTimer?.cancel();
            if (!_scrolling.value) _scrolling.value = true;
          } else if (notification is ScrollEndNotification &&
              _scrolling.value) {
            // Wheel scrolling emits its end before MouseTracker processes the
            // newly exposed row. Keep hover menus quiet through that hit-test
            // pass, then reveal the one under the stationary pointer.
            _scrollEndTimer?.cancel();
            _scrollEndTimer = Timer(const Duration(milliseconds: 120), () {
              if (mounted) _scrolling.value = false;
            });
          }
          return false;
        },
        child: ListView.separated(
            // Keep the history lookahead small; composing and painting hidden
            // rows is work the user cannot see while scrolling.
            scrollCacheExtent: ScrollCacheExtent.pixels(96),
            separatorBuilder: (_, __) => const SizedBox(height: 4),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final thread = items[index];
              return _HistoryRow(
                  key: ValueKey(thread.id),
                  thread: thread,
                  selected: store.selected == thread,
                  enabled: store.pending == null || store.selected == thread,
                  scrolling: _scrolling,
                  edit: store.canEdit(thread)
                      ? (action) => _edit(thread, action)
                      : null,
                  open: () {
                    store.select(thread);
                    widget.onOpen?.call();
                  });
            }));
  }
}
