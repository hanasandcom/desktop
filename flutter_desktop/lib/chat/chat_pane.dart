import '../desktop_theme.dart';
import '../desktop_icon.dart';
import 'dart:math' show max;

import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../destinations.dart';
import 'chat_data.dart';
import 'chat_mail.dart';
import 'chat_targets.dart';
import 'chat_vm.dart';
import 'chat_browser.dart';
import 'chat_visual.dart';
import 'chat_images.dart';
import 'chat_power.dart';
import 'chat_markdown.dart';
import 'chat_store.dart';

part 'chat_agents.dart';
part 'chat_history.dart';
part 'chat_queue.dart';
part 'chat_tools.dart';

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
      this.inlineHistory = true,
      this.toolsMode = ChatToolsMode.hidden,
      this.changeTools,
      this.destinations = const {},
      this.navigate,
      this.openMail,
      this.openVm,
      this.autofocus = false,
      this.active = true,
      this.initialPrompt = ''});
  final DesktopSession session;
  final bool autofocus, active, inlineHistory;
  final ChatToolsMode toolsMode;
  final ValueChanged<ChatToolsMode>? changeTools;
  final Set<Destination> destinations;
  final ValueChanged<Destination>? navigate;
  final ValueChanged<ChatJson>? openMail;
  final ValueChanged<String>? openVm;
  final String initialPrompt;

  static void endSession(DesktopSession session) =>
      ChatStore.endSession(session);

  @override
  State<ChatPane> createState() => _ChatPaneState();
}

class _ChatPaneState extends State<ChatPane> with WidgetsBindingObserver {
  late ChatStore store;
  ChatThread? browserThread;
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
            (!store.busy || store.canQueue) &&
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
        listenable: store.paneChanges,
        builder: (context, _) {
          final selected = store.selected;
          final newChat = context.copy('New chat', 'Ny samtale', 'Nuevo chat');
          final title = context.copy('History', 'Historikk', 'Historial');
          final preview = widget.toolsMode == ChatToolsMode.hidden
              ? null
              : selected?.lines.values
                  .toList()
                  .reversed
                  .expand(store.previews)
                  .where((p) => p.$2.value.live)
                  .firstOrNull;
          final browser = preview == null
              ? null
              : ChatBrowser(
                  preview.$2,
                  selected?.writable == true
                      ? (input) =>
                          store.sendInput(preview.$1, preview.$2, input)
                      : null);
          final inline = browser != null && browserThread == selected;
          return LayoutBuilder(builder: (context, bounds) {
            final mode = widget.toolsMode == ChatToolsMode.expanded &&
                    bounds.maxWidth < 610
                ? ChatToolsMode.compact
                : widget.toolsMode;
            return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                      child: Column(children: [
                    if (inline)
                      Flexible(
                          child: SingleChildScrollView(
                              primary: false, child: browser)),
                    if (widget.inlineHistory)
                      Row(children: [
                        IconButton(
                          tooltip: history
                              ? context.copy('Back', 'Tilbake', 'Atrás')
                              : title,
                          icon: DesktopIcon(
                              history ? Icons.arrow_back : Icons.history),
                          onPressed: () {
                            setState(() => history = !history);
                            if (history) store.reload();
                          },
                        ),
                        Expanded(
                            child: Text(
                                history ? title : selected?.title ?? newChat,
                                style: Theme.of(context).textTheme.titleMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis)),
                        if (!history && selected != null)
                          IconButton(
                              tooltip: newChat,
                              icon: const DesktopIcon(Icons.edit_square),
                              onPressed: store.pending == null
                                  ? () => store.select(null)
                                  : null),
                      ]),
                    if (store.loadFailed || store.saveFailed)
                      Row(children: [
                        Expanded(
                            child: Text(context.copy(
                                'Could not sync chat',
                                'Kunne ikke synkronisere',
                                'No se pudo sincronizar'))),
                        if (store.loadFailed)
                          TextButton(
                              onPressed: store.reload,
                              child: Text(context.copy(
                                  'Retry', 'Prøv igjen', 'Reintentar'))),
                      ]),
                    if (widget.inlineHistory && history)
                      Expanded(
                          child: ChatHistory(
                              session: widget.session,
                              onOpen: () => setState(() => history = false)))
                    else ...[
                      Expanded(child: Builder(builder: (context) {
                        final lines = store.transcriptLines(store.selected);
                        return lines.isEmpty
                            ? const _EmptyChat()
                            : ListView.builder(
                                key: ValueKey(store.selected?.id),
                                reverse: true,
                                // Transcript rows can contain Markdown replies. Keep
                                // two viewports of lookahead to prepare the next rows
                                // before a fast desktop wheel/trackpad scroll reaches
                                // them without eagerly laying out the whole thread.
                                scrollCacheExtent:
                                    ScrollCacheExtent.pixels(240),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 10),
                                itemCount: lines.length,
                                itemBuilder: (context, i) {
                                  final line = lines[lines.length - 1 - i];
                                  return ListenableBuilder(
                                      listenable: store.lineChanges(line.id),
                                      builder: (context, _) =>
                                          _bubble(context, line));
                                });
                      })),
                      if (selected?.writable == false)
                        Text(context.copy(
                            'Read only', 'Skrivebeskyttet', 'Solo lectura'))
                      else
                        Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                            child: ChatComposer(
                                store: store, autofocus: widget.autofocus)),
                    ],
                  ])),
                  if (mode != ChatToolsMode.hidden &&
                      widget.changeTools != null)
                    _ChatTools(
                        store: store,
                        mode: mode,
                        change: widget.changeTools!,
                        browser: browser,
                        showBrowser: inline,
                        toggleBrowser: () => setState(
                            () => browserThread = inline ? null : selected)),
                ]);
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
    final targets = line.targets;
    final thread = store.selected;
    final source = store;
    final pages = widget.navigate == null || line.pending || line.failed
        ? <Destination>{}
        : line.destinations.intersection(widget.destinations);
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!line.pending && line.images.isNotEmpty)
            ChatImages(line.images, store.library),
          _AgentMessage(line),
          // Swift hides the answer and its result cards while a turn is
          // streaming. Besides matching that state, this avoids rebuilding
          // and reparsing a growing Markdown document for every stream tick.
          if (!line.pending && targets.isNotEmpty)
            ChatTargets(targets,
                key: ObjectKey(line),
                controlsEnabled: !source.session.isVisualReview,
                initialScrollOffset: source.visualReviewTargetScrollOffset,
                manage: thread != null &&
                        thread.writable &&
                        widget.destinations.contains(Destination.infra)
                    ? (id) {
                        bool active() {
                          final now = source.selected;
                          return mounted &&
                              attached &&
                              source == store &&
                              now != null &&
                              now.writable &&
                              now.id == thread.id &&
                              now.lines[line.id]?.targets.any((t) =>
                                      t['type'] == 'vm' &&
                                      t['id'] == id &&
                                      t['canManage'] == true) ==
                                  true;
                        }

                        if (!active()) return;
                        ChatVmActions.of(source.session)
                            .open(context, source.session, id, active);
                      }
                    : null,
                open: widget.destinations.contains(Destination.infra) &&
                        widget.navigate != null
                    ? () => widget.navigate!(Destination.infra)
                    : null,
                openTarget: widget.destinations.contains(Destination.infra) &&
                        (widget.navigate != null || widget.openVm != null)
                    ? (id) {
                        if (widget.openVm case final openVm?) {
                          openVm(id);
                        } else if (widget.navigate case final navigate?) {
                          navigate(Destination.infra);
                        }
                      }
                    : null),
          if (!line.pending &&
              thread != null &&
              thread.writable &&
              widget.destinations.contains(Destination.infra))
            for (final entry in line.power.entries)
              ChatPower(
                  key: ValueKey((thread.id, line.id, entry.key)),
                  artifact: entry.value,
                  thread: thread.id,
                  message: line.id,
                  requests: source.powerRequests,
                  read: source.session.getJson,
                  write: source.session.postJson,
                  active: () =>
                      mounted &&
                      attached &&
                      source == store &&
                      source.canRequestPower(thread.id, line.id, entry.key,
                          entry.value['data']['action'])),
          if (!line.pending)
            for (final mail in line.mail)
              ChatMail(
                  mail,
                  widget.destinations.contains(Destination.mail)
                      ? widget.openMail
                      : null,
                  key: ObjectKey(mail)),
          if (!line.pending)
            for (final item in line.visuals)
              ChatVisual(item, key: ObjectKey(item)),
          if (!line.pending)
            for (final (key, frames) in store.previews(line))
              Padding(
                  key: ObjectKey(frames),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: ChatBrowser(
                      frames,
                      store.selected?.writable == true
                          ? (input) => store.sendInput(key, frames, input)
                          : null)),
          if (!line.pending && pages.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final page in pages)
                    OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                            foregroundColor: colors.onSurface),
                        icon: DesktopIcon(page.icon, size: 17),
                        label: Text(
                            '${context.copy("Open", "Åpne", "Abrir")} ${page.title(context)}'),
                        onPressed: () => widget.navigate!(page)),
                ])),
          if (line.pending)
            _Shimmer(line.label.isNotEmpty
                ? line.label
                : context.copy('Thinking…', 'Tenker…', 'Pensando…'))
          else if (line.failed)
            Text(context.copy('Response interrupted', 'Svaret ble avbrutt',
                'Respuesta interrumpida'))
          else if (line.content.isEmpty &&
              line.images.isEmpty &&
              pages.isEmpty &&
              line.visuals.isEmpty &&
              line.mail.isEmpty &&
              (line.power.isEmpty ||
                  thread?.writable != true ||
                  !widget.destinations.contains(Destination.infra)) &&
              targets.isEmpty)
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
    final theme = DesktopTheme.of(context);
    // 127-CommandDock.swift uses the same ink on both circular actions.
    ButtonStyle action() => IconButton.styleFrom(
            fixedSize: const Size.square(32),
            minimumSize: const Size.square(32),
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const CircleBorder(),
            backgroundColor: theme.text,
            disabledBackgroundColor:
                theme.textSoft.withValues(alpha: theme.textSoft.a * .45),
            foregroundColor: theme.commandPanel,
            disabledForegroundColor: theme.commandPanel)
        .copyWith(iconColor: WidgetStatePropertyAll(theme.commandPanel));
    final offline = !store.connected || store.session.isVisualReview;
    final hint = store.canQueue
        ? context.copy(
            'Schedule a follow-up while Hanasand AI keeps working...',
            'Legg en oppfølging i kø mens Hanasand AI jobber ...',
            'Programa un mensaje mientras Hanasand AI sigue trabajando...')
        : context.copy(
            'Ask Hanasand AI to build, inspect, debug, scaffold, or ship something...',
            'Be Hanasand AI om å bygge, undersøke, feilsøke, opprette eller publisere noe ...',
            'Pide a Hanasand AI que cree, revise, depure, prepare o publique algo...');
    return ValueListenableBuilder(
        valueListenable: store.draft,
        builder: (context, draft, _) {
          final canSend = store.ready &&
              (!store.busy || store.canQueue) &&
              !store.preparingImages &&
              (draft.text.trim().isNotEmpty || store.uploads.isNotEmpty);
          return ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(22),
                  child: ColoredBox(
                      color: theme.commandPanel,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        if (offline)
                          Container(
                              height: 34,
                              alignment: Alignment.centerRight,
                              color: theme.commandBar,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              child: Text(
                                  context.copy(
                                      'Offline', 'Frakoblet', 'Sin conexión'),
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: theme.textTertiary))),
                        if (store.queue.isNotEmpty)
                          TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: 1),
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 160),
                              curve: Curves.easeOut,
                              builder: (context, opacity, child) =>
                                  Opacity(opacity: opacity, child: child),
                              child: _QueueTray(store)),
                        Padding(
                            padding: const EdgeInsets.fromLTRB(18, 26, 18, 22),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 12,
                                children: [
                                  if (store.imageError)
                                    Text(context.copy(
                                        'Check the images and try again. Up to 25 images, 20 MB total.',
                                        'Kontroller bildene og prøv igjen. Maks 25 bilder, 20 MB totalt.',
                                        'Revisa las imágenes. Máximo 25 imágenes y 20 MB en total.')),
                                  if (store.uploads.isNotEmpty)
                                    SizedBox(
                                        height: 68,
                                        child: ListView(
                                            scrollDirection: Axis.horizontal,
                                            children: [
                                              for (final file in store.uploads)
                                                Padding(
                                                    padding:
                                                        const EdgeInsets.all(3),
                                                    child: Stack(children: [
                                                      SizedBox.square(
                                                          dimension: 62,
                                                          child: PrivatePreview(
                                                              file.preview,
                                                              key: ObjectKey(file
                                                                  .preview))),
                                                      Positioned(
                                                          top: 0,
                                                          right: 0,
                                                          child: IconButton.filledTonal(
                                                              tooltip: context
                                                                  .copy(
                                                                      'Remove',
                                                                      'Fjern',
                                                                      'Quitar'),
                                                              onPressed: () =>
                                                                  store
                                                                      .removeImage(
                                                                          file),
                                                              icon:
                                                                  const DesktopIcon(
                                                                      Icons
                                                                          .close,
                                                                      size:
                                                                          15))),
                                                    ]))
                                            ])),
                                  TextField(
                                      controller: store.draft,
                                      autofocus: autofocus,
                                      minLines: 2,
                                      maxLines: 5,
                                      style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: theme.text),
                                      maxLength: 16384,
                                      textInputAction: TextInputAction.send,
                                      onSubmitted: (_) {
                                        if (canSend) store.send();
                                      },
                                      decoration: InputDecoration(
                                        counterText: '',
                                        hintText: hint,
                                        hintMaxLines: 2,
                                        hintStyle: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w500,
                                            color: theme.textTertiary),
                                        isCollapsed: true,
                                        filled: false,
                                        contentPadding: EdgeInsets.zero,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                      )),
                                  Row(children: [
                                    store.preparingImages
                                        ? const Center(
                                            widthFactor: 1,
                                            child: SizedBox.square(
                                                dimension: 18,
                                                child: CircularProgressIndicator(
                                                    strokeWidth: 2)))
                                        : IconButton(
                                            style: IconButton.styleFrom(
                                                fixedSize:
                                                    const Size.square(32),
                                                minimumSize:
                                                    const Size.square(32),
                                                padding: EdgeInsets.zero,
                                                tapTargetSize: MaterialTapTargetSize
                                                    .shrinkWrap),
                                            tooltip: context.copy(
                                                'Attach images',
                                                'Legg ved bilder',
                                                'Adjuntar imágenes'),
                                            icon: const DesktopIcon(
                                                Icons
                                                    .add_photo_alternate_outlined,
                                                style: SymbolStyle.upload,
                                                size: 18),
                                            onPressed: store.busy ||
                                                    store.uploads.length >= 25
                                                ? null
                                                : store.pickImages),
                                    const Spacer(),
                                    Row(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 10,
                                        children: [
                                          if (store.pending != null)
                                            IconButton(
                                                style: action(),
                                                tooltip: context.copy(
                                                    'Stop', 'Stopp', 'Detener'),
                                                icon: DesktopIcon(
                                                    Icons.pause_rounded,
                                                    color: theme.commandPanel,
                                                    style: SymbolStyle.command,
                                                    size: 18),
                                                onPressed: store.stop),
                                          IconButton(
                                              style: action(),
                                              tooltip: store.canQueue
                                                  ? context.copy(
                                                      'Queue follow-up',
                                                      'Legg i kø',
                                                      'Añadir a la cola')
                                                  : context.copy(
                                                      'Send', 'Send', 'Enviar'),
                                              icon: DesktopIcon(
                                                  store.canQueue
                                                      ? Icons
                                                          .subdirectory_arrow_right
                                                      : Icons.arrow_upward,
                                                  color: theme.commandPanel,
                                                  style: SymbolStyle.command,
                                                  size: 18),
                                              onPressed:
                                                  canSend ? store.send : null)
                                        ])
                                  ]),
                                ]))
                      ]))));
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
      DesktopIcon(Icons.auto_awesome, size: 12, color: muted),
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

// 122-Transcript and 226-EmptyAIChatCard. Keep the prompt accessible
// when the window is shorter than the native minimum content height.
class _EmptyChat extends StatelessWidget {
  const _EmptyChat();
  @override
  Widget build(BuildContext context) {
    final t = DesktopTheme.of(context);
    return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 52, 20, 0),
        child: Center(
            child: ConstrainedBox(
                constraints:
                    const BoxConstraints(minHeight: 420, maxWidth: 900),
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                          width: 58,
                          height: 58,
                          alignment: Alignment.center,
                          decoration: ShapeDecoration(
                              color: t.card.withValues(alpha: t.card.a * .82),
                              shape: RoundedSuperellipseBorder(
                                  borderRadius: BorderRadius.circular(16))),
                          child: DesktopIcon(Icons.work_outline,
                              style: SymbolStyle.chatEmpty,
                              size: 22,
                              color: t.textSecondary)),
                      const SizedBox(height: 18),
                      Text(
                          context.copy(
                              'What can I help you with?',
                              'Hva kan jeg hjelpe deg med?',
                              '¿En qué puedo ayudarte?'),
                          style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w600,
                              color: t.text),
                          textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      Text(
                          context.copy(
                              'Ask for a feature, a bug fix, or an app. Add context only when it helps.',
                              'Be om en funksjon, en feilretting eller en app. Legg til kontekst ved behov.',
                              'Pide una función, una corrección o una aplicación. Añade contexto si es útil.'),
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w400,
                              color: t.textTertiary),
                          textAlign: TextAlign.center)
                    ]))));
  }
}
