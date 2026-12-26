import 'dart:math' show max;

import 'package:material_ui/material_ui.dart';

import '../session.dart';
import 'chat_data.dart';
import 'chat_images.dart';
import 'chat_markdown.dart';
import 'chat_store.dart';

extension _Copy on BuildContext {
  String copy(String english, String norwegian, String spanish) =>
      switch (Localizations.localeOf(this).languageCode) {
        'nb' => norwegian,
        'es' => spanish,
        _ => english,
      };
}

class ChatPane extends StatefulWidget {
  const ChatPane(
      {super.key,
      required this.session,
      this.autofocus = false,
      this.active = true,
      this.initialPrompt = ''});
  final DesktopSession session;
  final bool autofocus, active;
  final String initialPrompt;

  static void endSession(DesktopSession session) =>
      ChatStore.endSession(session);

  @override
  State<ChatPane> createState() => _ChatPaneState();
}

class _ChatPaneState extends State<ChatPane> with WidgetsBindingObserver {
  late ChatStore store;
  bool history = false, attached = false, visible = false, foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bind();
  }

  void _bind() {
    store = ChatStore.of(widget.session);
    if (widget.initialPrompt.isNotEmpty) {
      final captured = store;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            store == captured &&
            !store.busy &&
            store.draft.text.isEmpty) {
          store.draft.text = widget.initialPrompt;
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.valuesOf(context).enabled;
    _updateActivity();
  }

  @override
  void didUpdateWidget(ChatPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.session != oldWidget.session) {
      if (attached) store.detach();
      attached = false;
      history = false;
      _bind();
    }
    _updateActivity();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    _updateActivity();
  }

  void _updateActivity() {
    final needed = widget.active && visible && foreground;
    if (needed == attached) return;
    attached = needed;
    if (needed) {
      store.attach();
    } else {
      store.detach();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (attached) store.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final selected = store.selected;
          final lines =
              selected?.lines.values.toList().reversed.toList() ?? <ChatLine>[];
          final newChat = context.copy('New chat', 'Ny samtale', 'Nuevo chat');
          final title = context.copy('History', 'Historikk', 'Historial');
          return Column(children: [
            Row(children: [
              IconButton(
                tooltip:
                    history ? context.copy('Back', 'Tilbake', 'Atrás') : title,
                icon: Icon(history ? Icons.arrow_back : Icons.history),
                onPressed: () {
                  setState(() => history = !history);
                  if (history) store.reload();
                },
              ),
              Expanded(
                  child: Text(history ? title : selected?.title ?? newChat,
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis)),
              if (!history && selected != null)
                IconButton(
                    tooltip: newChat,
                    icon: const Icon(Icons.edit_square),
                    onPressed: store.pending == null
                        ? () => store.select(null)
                        : null),
            ]),
            if (store.loadFailed || store.saveFailed)
              Row(children: [
                Expanded(
                    child: Text(context.copy('Could not sync chat',
                        'Kunne ikke synkronisere', 'No se pudo sincronizar'))),
                if (store.loadFailed)
                  TextButton(
                      onPressed: store.reload,
                      child: Text(
                          context.copy('Retry', 'Prøv igjen', 'Reintentar'))),
              ]),
            if (history)
              Expanded(child: _history(context))
            else ...[
              Expanded(
                  child: lines.isEmpty
                      ? Center(
                          child: Text(
                              context.copy(
                                  'What can I help with?',
                                  'Hva kan jeg hjelpe med?',
                                  '¿En qué puedo ayudarte?'),
                              style: Theme.of(context).textTheme.headlineSmall,
                              textAlign: TextAlign.center))
                      : ListView.builder(
                          key: ValueKey(selected?.id),
                          reverse: true,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          itemCount: lines.length,
                          itemBuilder: (context, i) =>
                              _bubble(context, lines[i]))),
              if (selected?.writable == false)
                Text(context.copy(
                    'Read only', 'Skrivebeskyttet', 'Solo lectura'))
              else
                Padding(
                    padding: const EdgeInsets.all(12),
                    child: ChatComposer(
                        store: store, autofocus: widget.autofocus)),
            ],
          ]);
        });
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

  Widget _history(BuildContext context) {
    final items = store.threads.values.toList();
    if (items.isEmpty) {
      return Center(
          child: store.loading
              ? const CircularProgressIndicator()
              : Text(context.copy('No chats', 'Ingen samtaler', 'Sin chats')));
    }
    return ListView.builder(
        itemCount: items.length,
        itemBuilder: (context, index) {
          final thread = items[index];
          return _HistoryRow(
              key: ValueKey(thread.id),
              thread: thread,
              selected: store.selected == thread,
              enabled: store.pending == null || store.selected == thread,
              edit: store.canEdit(thread)
                  ? (action) => _edit(thread, action)
                  : null,
              open: () {
                store.select(thread);
                setState(() => history = false);
              });
        });
  }

  Widget _bubble(BuildContext context, ChatLine line) {
    final colors = Theme.of(context).colorScheme;
    if (line.user) {
      return Align(
          alignment: Alignment.centerRight,
          child: Container(
              constraints: const BoxConstraints(maxWidth: 560),
              decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(14)),
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (line.images.isNotEmpty)
                      ChatImages(line.images, store.library),
                    if (line.content.isNotEmpty) SelectableText(line.content),
                  ])));
    }
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (line.images.isNotEmpty) ChatImages(line.images, store.library),
          if (line.content.isNotEmpty) ChatMarkdown(line.content),
          if (line.pending)
            _Shimmer(line.label.isNotEmpty
                ? line.label
                : context.copy('Thinking…', 'Tenker…', 'Pensando…'))
          else if (line.failed)
            Text(context.copy('Response interrupted', 'Svaret ble avbrutt',
                'Respuesta interrumpida'))
          else if (line.content.isEmpty && line.images.isEmpty)
            Text(context.copy('No text response', 'Ingen tekst i svaret',
                'Sin respuesta de texto')),
        ]));
  }
}

class ChatComposer extends StatelessWidget {
  const ChatComposer({super.key, required this.store, this.autofocus = false});
  final ChatStore store;
  final bool autofocus;
  @override
  Widget build(BuildContext context) {
    final hint = !store.connected
        ? context.copy('Connecting…', 'Kobler til…', 'Conectando…')
        : !store.ready
            ? context.copy('Waiting for a model', 'Venter på modell',
                'Esperando un modelo')
            : context.copy('Ask AI', 'Spør KI', 'Preguntar a la IA');
    return ValueListenableBuilder(
        valueListenable: store.draft,
        builder: (context, draft, _) {
          final canSend = store.ready &&
              !store.busy &&
              !store.preparingImages &&
              (draft.text.trim().isNotEmpty || store.uploads.isNotEmpty);
          return Column(mainAxisSize: MainAxisSize.min, children: [
            if (store.imageError)
              Text(context.copy(
                  'Check the images and try again. Up to 25 images, 20 MB total.',
                  'Kontroller bildene og prøv igjen. Maks 25 bilder, 20 MB totalt.',
                  'Revisa las imágenes. Máximo 25 imágenes y 20 MB en total.')),
            if (store.uploads.isNotEmpty)
              SizedBox(
                  height: 68,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final file in store.uploads)
                      Padding(
                          padding: const EdgeInsets.all(3),
                          child: Stack(children: [
                            SizedBox.square(
                                dimension: 62,
                                child: PrivatePreview(file.preview,
                                    key: ObjectKey(file.preview))),
                            Positioned(
                                top: 0,
                                right: 0,
                                child: IconButton.filledTonal(
                                    tooltip: context.copy(
                                        'Remove', 'Fjern', 'Quitar'),
                                    onPressed: () => store.removeImage(file),
                                    icon: const Icon(Icons.close, size: 15))),
                          ]))
                  ])),
            TextField(
                controller: store.draft,
                autofocus: autofocus,
                minLines: 1,
                maxLines: 6,
                maxLength: 16384,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) {
                  if (canSend) store.send();
                },
                decoration: InputDecoration(
                  counterText: '',
                  hintText: hint,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16)),
                  prefixIcon: store.preparingImages
                      ? const Center(
                          widthFactor: 1,
                          child: SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2)))
                      : IconButton(
                          tooltip: context.copy('Attach images',
                              'Legg ved bilder', 'Adjuntar imágenes'),
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          onPressed: store.busy || store.uploads.length >= 25
                              ? null
                              : store.pickImages),
                  suffixIcon: store.pending != null
                      ? IconButton(
                          tooltip: context.copy('Stop', 'Stopp', 'Detener'),
                          icon: const Icon(Icons.stop_circle_outlined),
                          onPressed: store.stop)
                      : IconButton(
                          tooltip: context.copy('Send', 'Send', 'Enviar'),
                          icon: const Icon(Icons.arrow_upward),
                          onPressed: canSend ? store.send : null),
                ))
          ]);
        });
  }
}

class _Shimmer extends StatefulWidget {
  const _Shimmer(this.label);
  final String label;
  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer>
    with SingleTickerProviderStateMixin {
  late final animation = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat();
  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final muted = ink.withValues(alpha: 0.62);
    final label = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.auto_awesome, size: 12, color: muted),
      const SizedBox(width: 7),
      Flexible(
          child: Text(widget.label,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: muted))),
    ]);
    if (MediaQuery.disableAnimationsOf(context)) return label;
    return AnimatedBuilder(
        animation: animation,
        child: label,
        builder: (context, child) => ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (rect) {
              final width = max(40.0, rect.width * .42);
              final x = (rect.width + width) * animation.value - width;
              return LinearGradient(colors: [
                muted,
                Color.alphaBlend(ink.withValues(alpha: .76), muted),
                muted
              ]).createShader(Rect.fromLTWH(x, 0, width, rect.height));
            },
            child: child));
  }
}

class _HistoryRow extends StatefulWidget {
  const _HistoryRow(
      {super.key,
      required this.thread,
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
  bool hover = false, focused = false;
  @override
  Widget build(BuildContext context) {
    final thread = widget.thread;
    final label =
        context.copy('Chat actions', 'Samtalevalg', 'Acciones del chat');
    return Focus(
        onFocusChange: (v) => setState(() => focused = v),
        canRequestFocus: false,
        child: MouseRegion(
            onEnter: (_) => setState(() => hover = true),
            onExit: (_) => setState(() => hover = false),
            child: GestureDetector(
                onSecondaryTap: widget.edit == null
                    ? null
                    : () => menu.currentState?.showButtonMenu(),
                child: ListTile(
                    leading: Icon(thread.pinned
                        ? Icons.push_pin
                        : Icons.chat_bubble_outline),
                    title: Text(thread.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    selected: widget.selected,
                    enabled: widget.enabled,
                    onTap: widget.open,
                    trailing: widget.edit == null
                        ? null
                        : Opacity(
                            opacity: hover ||
                                    focused ||
                                    MediaQuery.of(context).accessibleNavigation
                                ? 1
                                : 0,
                            alwaysIncludeSemantics: true,
                            child: PopupMenuButton<HistoryAction>(
                                key: menu,
                                tooltip: label,
                                icon: const Icon(Icons.more_horiz),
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
                                                  'Unpin', 'Løsne', 'Desfijar')
                                              : ctx.copy(
                                                  'Pin', 'Fest', 'Fijar'))),
                                      PopupMenuItem(
                                          value: HistoryAction.archive,
                                          child: Text(ctx.copy('Archive',
                                              'Arkiver', 'Archivar'))),
                                    ]))))));
  }
}
