import 'package:material_ui/material_ui.dart';
import '../desktop_icon.dart';
import '../desktop_style.dart';
import '../desktop_theme.dart';
import '../destinations.dart';
import '../session.dart';
import 'guest_support.dart';
import 'support.dart';
import 'support_live.dart';

class GuestSupportPane extends StatefulWidget {
  const GuestSupportPane(
      {super.key, this.open = GuestSupport.open, this.live = true});
  final Future<GuestSupport> Function() open;
  final bool live;
  @override
  State<GuestSupportPane> createState() => _GuestSupportPaneState();
}

class _GuestSupportPaneState extends State<GuestSupportPane> {
  final editor = TextEditingController();
  final comment = TextEditingController();
  GuestSupport? client;
  GuestThread? thread;
  SupportLive? stream;
  String newId = submissionId();
  int epoch = 0, stars = 0;
  bool visible = false,
      busy = false,
      failed = false,
      closing = false,
      queued = false;
  ({String id, bool human})? retry;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (visible == enabled) return;
    visible = enabled;
    reset();
    if (enabled) refresh();
  }

  void reset() {
    epoch++;
    newId = submissionId();
    stream?.stop();
    stream = null;
    client = null;
    thread = null;
    queued = busy = failed = closing = false;
    retry = null;
    stars = 0;
    editor.clear();
    comment.clear();
  }

  @override
  void dispose() {
    epoch++;
    stream?.stop();
    editor.dispose();
    comment.dispose();
    super.dispose();
  }

  void change() {
    if (busy || retry != null || closing) {
      queued = true;
      return;
    }
    if (thread?.id != null) refresh(thread?.id, true);
  }

  Future<void> refresh([String? id, bool quiet = false]) async {
    await run((api) => api.load(id), quiet: quiet);
  }

  Future<void> run(Future<GuestThread> Function(GuestSupport) action,
      {bool quiet = false, bool sending = false}) async {
    if (!visible || busy) return;
    final generation = epoch;
    bool active() => mounted && generation == epoch && visible;
    setState(() {
      busy = true;
      failed = false;
      queued = false;
      closing = false;
    });
    try {
      final api = client ?? await widget.open();
      if (!active()) return;
      client = api;
      final next = await action(api);
      if (!active()) return;
      if (next.id != thread?.id || sending || !quiet) {
        editor.clear();
        comment.clear();
        stars = 0;
      }
      thread = next;
      if (!quiet) retry = null;
      if (widget.live && stream == null) {
        stream = SupportLive(
            (valid) async => openGuestSupportSocket(await api.ticket(), valid),
            change, () {
          if (active())
            setState(() {
              reset();
              failed = true;
            });
        })
          ..start();
      }
    } catch (_) {
      if (active()) failed = true;
    } finally {
      if (active()) {
        setState(() => busy = false);
        if (queued && !failed) change();
      }
    }
  }

  void send(bool human) {
    final attempt = retry ?? (id: submissionId(), human: human);
    retry = attempt;
    final body = editor.text;
    run(
        (api) => api.send(thread?.id ?? newId, body, attempt.id,
            human: attempt.human),
        sending: true);
  }

  @override
  Widget build(BuildContext context) {
    final t = thread;
    final style = DesktopStyle(context);
    final palette = DesktopTheme.of(context);
    final locked = busy || retry != null;
    final tr = context.tr;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
            child: Text(
                tr('Guest support', 'Gjestehjelp', 'Soporte para invitados'),
                style: DesktopStyle.label)),
        if (t != null && t.id != null)
          IconButton(
              tooltip:
                  tr('New conversation', 'Ny samtale', 'Nueva conversación'),
              icon: const DesktopIcon(Icons.add, size: 16),
              onPressed:
                  locked || editor.text.isNotEmpty || comment.text.isNotEmpty
                      ? null
                      : () => setState(() {
                            stars = 0;
                            newId = submissionId();
                            closing = false;
                            thread = (
                              id: null,
                              channel: 'ai',
                              closed: false,
                              pending: false,
                              version: null,
                              rating: null,
                              found: null,
                              history: t.history,
                              messages: <TicketMessage>[]
                            );
                          })),
        if (t != null && t.history.isNotEmpty)
          PopupMenuButton<String>(
              enabled: !locked && editor.text.isEmpty && comment.text.isEmpty,
              tooltip: tr('Conversations', 'Samtaler', 'Conversaciones'),
              icon: const DesktopIcon(Icons.history, size: 16),
              onSelected: (id) => refresh(id),
              itemBuilder: (_) => [
                    for (final entry in t.history.entries)
                      PopupMenuItem(
                          value: entry.key,
                          child: Text(entry.value,
                              maxLines: 2, overflow: TextOverflow.ellipsis))
                  ]),
        IconButton(
            tooltip: tr('Refresh', 'Oppdater', 'Actualizar'),
            onPressed:
                busy || t != null && t.id == null && retry == null && !failed
                    ? null
                    : () => refresh(t == null ? null : t.id ?? newId, true),
            icon: const DesktopIcon(Icons.refresh, size: 16))
      ]),
      if (busy) const LinearProgressIndicator(),
      if (failed)
        Text(tr(
            'Could not confirm the latest conversation. Refresh to check.',
            'Kunne ikke bekrefte samtalen. Oppdater for å sjekke.',
            'No se pudo confirmar la conversación. Actualiza para comprobarla.')),
      if (t != null) ...[
        if (t.id != null) Text(t.history[t.id]!, style: DesktopStyle.label),
        for (final message in t.messages)
          Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: palette.card, borderRadius: BorderRadius.circular(8)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(message.sender,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.text)),
                    SelectableText(message.text,
                        style: TextStyle(
                            fontSize: 12, color: palette.textSecondary)),
                    Text(
                        MaterialLocalizations.of(context)
                            .formatShortDate(message.sent.toLocal()),
                        style: TextStyle(
                            fontSize: 10, color: palette.textTertiary))
                  ])),
        const SizedBox(height: 12),
        if (t.pending)
          Text(
              tr('Waiting for a reply', 'Venter på svar',
                  'Esperando respuesta'),
              style: style.secondary),
        if (!t.closed) ...[
          TextField(
              controller: editor,
              minLines: 3,
              maxLines: 8,
              maxLength: 4000,
              readOnly: locked,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                  labelText: tr('Write a message', 'Skriv en melding',
                      'Escribe un mensaje'))),
          Wrap(spacing: 8, children: [
            if (retry != null)
              TextButton(
                  onPressed: busy ? null : () => send(retry!.human),
                  child: Text(tr('Retry', 'Prøv igjen', 'Reintentar')))
            else if (closing) ...[
              TextButton(
                  onPressed: () => setState(() => closing = false),
                  child: Text(
                      MaterialLocalizations.of(context).cancelButtonLabel)),
              FilledButton(
                  onPressed: busy
                      ? null
                      : () => run((api) async {
                            await api.resolve(t);
                            return api.load(t.id);
                          }),
                  child: Text(tr('Confirm resolution', 'Bekreft løsning',
                      'Confirmar resolución')))
            ] else ...[
              FilledButton(
                  onPressed: locked || editor.text.trim().isEmpty || t.pending
                      ? null
                      : () => send(false),
                  child: Text(
                      tr('Send message', 'Send melding', 'Enviar mensaje'))),
              if (t.channel != 'human')
                TextButton(
                    onPressed: locked ? null : () => send(true),
                    child: Text(tr('Talk to a person', 'Snakk med en person',
                        'Hablar con una persona'))),
              if (t.id != null)
                TextButton(
                    onPressed: locked || editor.text.isNotEmpty
                        ? null
                        : () => setState(() => closing = true),
                    child: Text(tr('Resolve conversation', 'Avslutt samtalen',
                        'Resolver conversación')))
            ]
          ])
        ] else ...[
          Text(tr('Resolved', 'Løst', 'Resuelta'), style: style.secondary),
          if (t.version != null && (t.rating == null || t.found == null)) ...[
            if (t.rating == null)
              Wrap(children: [
                for (int i = 1; i <= 5; i++)
                  IconButton(
                      tooltip: '$i / 5',
                      icon: DesktopIcon(
                          i <= stars ? Icons.star : Icons.star_border,
                          size: 16),
                      onPressed: busy ? null : () => setState(() => stars = i))
              ]),
            if (stars <= 4)
              TextField(
                  controller: comment,
                  maxLength: 2000,
                  enabled: !busy,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      labelText: tr('Optional comment', 'Valgfri kommentar',
                          'Comentario opcional'))),
            if (stars > 0)
              TextButton(
                  onPressed: busy
                      ? null
                      : () => run((api) async {
                            await api.feedback(t, comment.text, stars: stars);
                            return api.load(t.id);
                          }),
                  child: Text(tr(
                      'Send feedback', 'Send vurdering', 'Enviar valoración')))
            else if (t.found == null) ...[
              Text(tr('Did you find what you needed?',
                  'Fant du det du trengte?', '¿Encontraste lo que buscabas?')),
              Wrap(children: [
                for (final found in [true, false])
                  TextButton(
                      onPressed: busy
                          ? null
                          : () => run((api) async {
                                await api.feedback(t, comment.text,
                                    found: found);
                                return api.load(t.id);
                              }),
                      child: Text(found
                          ? tr('Yes', 'Ja', 'Sí')
                          : tr('No', 'Nei', 'No')))
              ])
            ]
          ],
        ]
      ]
    ]);
  }
}
