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
    final colors = Theme.of(context).colorScheme;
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
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 14, right: 4),
                    horizontalTitleGap: 4,
                    minLeadingWidth: 14,
                    selectedColor: colors.onSurface,
                    selectedTileColor: colors.surfaceContainer,
                    leading: thread.pinned
                        ? const DesktopIcon(Icons.push_pin, size: 14)
                        : null,
                    title: Text(thread.title,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    subtitle: preview.isEmpty
                        ? null
                        : Text(preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                color:
                                    colors.onSurface.withValues(alpha: .65))),
                    selected: widget.selected,
                    enabled: widget.enabled,
                    onTap: widget.open,
                  ),
                  if (widget.edit != null)
                    Positioned(
                        right: 0,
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
                                    color: widget.selected
                                        ? colors.surfaceContainer
                                        : colors.surfaceContainerLow,
                                    borderRadius: BorderRadius.circular(12),
                                    child: PopupMenuButton<HistoryAction>(
                                        key: menu,
                                        tooltip: label,
                                        icon: const DesktopIcon(
                                            Icons.more_horiz),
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
                                                      ? ctx.copy(
                                                          'Unpin',
                                                          'Løsne',
                                                          'Desfijar')
                                                      : ctx.copy(
                                                          'Pin',
                                                          'Fest',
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
              : Text(context.copy('No chats', 'Ingen samtaler', 'Sin chats')));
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
        child: ListView.builder(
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
