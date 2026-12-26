import 'package:material_ui/material_ui.dart';
import '../desktop_icon.dart';
import '../desktop_style.dart';
import '../desktop_theme.dart';
import '../destinations.dart';
import '../session.dart';
import 'support.dart';
import 'support_live.dart';
import 'support_discord.dart';
import 'support_filters.dart';

class SupportPane extends StatefulWidget {
  const SupportPane({super.key, required this.session, this.live});
  final OpenSupportSocket? live;
  final DesktopSession session;
  @override
  State<SupportPane> createState() => _SupportPaneState();
}

class _SupportPaneState extends State<SupportPane> {
  SupportLive? stream;
  bool queued = false, refreshing = false, submitting = false;
  void changed() {
    if (!mounted || !visible || failed) return;
    if (loading || refreshing || submitting || draft != null) {
      queued = true;
      return;
    }
    queued = false;
    load(selected?.id, true);
  }

  void denied() {
    if (!mounted || !visible) return;
    dismissDraft();
    stream = null;
    setState(() {
      epoch++;
      tickets = [];
      selected = null;
      thread = [];
      failed = true;
      loading = refreshing = submitting = queued = false;
    });
  }

  int epoch = 0;
  Map<String, String> filters = const {};
  bool filtering = false;
  String status = 'open';
  bool visible = false, loading = false, failed = false;
  List<Ticket> tickets = [];
  Ticket? selected;
  List<TicketMessage> thread = [];
  late SupportClient api;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (enabled == visible) return;
    visible = enabled;
    reset();
  }

  @override
  void didUpdateWidget(SupportPane old) {
    super.didUpdateWidget(old);
    if (widget.session != old.session) reset();
  }

  DialogRoute<String>? draft;

  void dismissDraft() {
    final route = draft;
    draft = null;
    if (route == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  @override
  void dispose() {
    stream?.stop();
    dismissDraft();
    super.dispose();
  }

  void reset() {
    stream?.stop();
    stream = null;
    queued = refreshing = submitting = false;
    dismissDraft();
    filters = const {};
    status = 'open';
    epoch++;
    tickets = [];
    selected = null;
    thread = [];
    if (visible) load();
  }

  Future<void> load([String? id, bool quiet = false]) async {
    final generation = ++epoch;
    bool active() => mounted && visible && epoch == generation;
    final next = SupportClient(widget.session, active);
    submitting = false;
    refreshing = quiet;
    if (quiet) setState(() {});
    if (!quiet)
      setState(() {
        api = next;
        filtering = false;
        loading = true;
        failed = false;
        tickets = [];
        thread = [];
        selected = null;
      });
    try {
      final rows = await next.current(filters: filters);
      if (!active()) return;
      if (!next.staff) {
        filters = const {};
        filtering = false;
      }
      final ticket = rows.where((t) => t.id == id).firstOrNull;
      final messages =
          ticket == null ? <TicketMessage>[] : await next.messages(ticket);
      if (!active()) return;
      api = next;
      tickets = rows;
      selected = ticket;
      thread = messages;
      if (widget.live != null && stream == null) {
        stream = SupportLive(widget.live!, changed, denied)..start();
      }
    } catch (_) {
      if (active()) {
        failed = true;
        tickets = [];
        thread = [];
        selected = null;
      }
    } finally {
      if (active()) {
        setState(() => loading = refreshing = false);
        if (queued) changed();
      }
    }
  }

  Future<void> changeStatus(Ticket ticket) async {
    final original = api;
    setState(() => loading = true);
    try {
      await original.changeStatus(ticket);
      if (mounted && visible && identical(api, original)) await load(ticket.id);
    } catch (_) {
      if (!mounted || !visible || !identical(api, original)) return;
      setState(() {
        loading = false;
        failed = true;
        selected = null;
        tickets = [];
        thread = [];
      });
    }
  }

  Future<void> compose() async {
    final generation = epoch;
    final ticket = selected;
    if (draft != null || refreshing) return;
    final original = api;
    final route = DialogRoute<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _Compose(api: original, ticket: ticket));
    draft = route;
    final sent = await Navigator.of(context, rootNavigator: true).push(route);
    if (draft == route) draft = null;
    if (mounted && epoch == generation) {
      if (sent != null) {
        await load(ticket?.id ?? sent);
      } else if (queued) {
        changed();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = DesktopStyle(context);
    final t = selected;
    final palette = DesktopTheme.of(context);
    final rows = tickets
        .where((item) =>
            status == 'all' ||
            (status == 'closed') == (item.status == 'closed'))
        .toList();
    final labels = {
      'open': context.tr('Open', 'Åpne', 'Abiertas'),
      'closed': context.tr('Resolved', 'Løst', 'Resueltas'),
      'all': context.tr('All statuses', 'Alle statuser', 'Todos'),
    };
    return Column(children: [
      Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            if (t != null)
              IconButton(
                  tooltip: context.tr('Back', 'Tilbake', 'Volver'),
                  icon: const DesktopIcon(Icons.arrow_back, size: 16),
                  onPressed: () => setState(() {
                        if (refreshing) {
                          load();
                          return;
                        }
                        selected = null;
                        thread = [];
                      })),
            Expanded(
                child: Text(
                    t?.subject ??
                        (visible && !loading && !failed && api.staff
                            ? context.tr(
                                'Support queue', 'Supportkø', 'Cola de soporte')
                            : context.tr(
                                'My tickets', 'Mine saker', 'Mis solicitudes')),
                    style: DesktopStyle.label,
                    overflow: TextOverflow.ellipsis)),
            if (visible && !loading && !failed && api.staff && t == null)
              IconButton(
                  tooltip: context.tr('Filters', 'Filtre', 'Filtros'),
                  isSelected: filtering || filters.isNotEmpty,
                  icon: const DesktopIcon(Icons.filter_list, size: 16),
                  onPressed: () => setState(() => filtering = !filtering)),
            IconButton(
                tooltip: context.tr('Refresh', 'Oppdater', 'Actualizar'),
                icon: const DesktopIcon(Icons.refresh, size: 16),
                onPressed: loading ? null : () => load(t?.id)),
            if (t != null &&
                !loading &&
                !failed &&
                api.staff &&
                {'open', 'closed'}.contains(t.status))
              IconButton(
                  tooltip: t.status == 'closed'
                      ? context.tr('Reopen', 'Åpne igjen', 'Reabrir')
                      : context.tr('Resolve', 'Løs', 'Resolver'),
                  icon: DesktopIcon(
                      t.status == 'closed' ? Icons.undo : Icons.check,
                      size: 16),
                  onPressed: refreshing ? null : () => changeStatus(t)),
            if (visible &&
                !failed &&
                !loading &&
                (t == null ? !api.staff : t.status == 'open'))
              TextButton(
                  onPressed: refreshing ? null : compose,
                  child: Text(t == null
                      ? context.tr('New ticket', 'Ny sak', 'Nueva solicitud')
                      : context.tr('Reply', 'Svar', 'Responder')))
          ])),
      if (visible && !failed && !loading && t == null && !filtering)
        Align(
            alignment: Alignment.centerLeft,
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 120),
                    child: SingleChildScrollView(
                        child: DiscordLink(
                            key: ObjectKey(widget.session),
                            session: widget.session))))),
      if (filtering && visible && !failed && !loading && api.staff && t == null)
        Flexible(
            child: SupportFilters(
                initial: filters,
                apply: (next) {
                  filters = next;
                  if (next.isEmpty) status = 'open';
                  load();
                })),
      if (visible && !failed && !loading && t == null)
        Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(children: [
              for (final entry in labels.entries)
                Expanded(
                    child: Semantics(
                        selected: status == entry.key,
                        child: TextButton(
                            style: TextButton.styleFrom(
                                backgroundColor: status == entry.key
                                    ? palette.backgroundRaised
                                    : null,
                                foregroundColor: status == entry.key
                                    ? palette.text
                                    : palette.textSecondary,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                textStyle: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500)),
                            onPressed: () => setState(() => status = entry.key),
                            child: Text(entry.value,
                                maxLines: 1, overflow: TextOverflow.ellipsis))))
            ])),
      if (loading)
        const LinearProgressIndicator()
      else
        const Divider(height: 1),
      Expanded(
          child: loading
              ? const SizedBox.shrink()
              : failed
                  ? Center(
                      child: TextButton(
                          onPressed: () => load(),
                          child: Text(context.tr(
                              'Could not load tickets. Retry',
                              'Kunne ikke hente saker. Prøv igjen',
                              'Error al cargar. Reintentar'))))
                  : t == null && rows.isEmpty
                      ? Center(
                          child: Text(
                              context.tr('No support conversations',
                                  'Ingen samtaler', 'Sin solicitudes'),
                              style: ui.secondary))
                      : ListView.separated(
                          key: ValueKey(t?.id ?? status),
                          itemCount: t == null ? rows.length : thread.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            if (t == null) {
                              final item = rows[i];
                              return ListTile(
                                  title: Text(item.subject,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: DesktopStyle.label),
                                  subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                            "${labels[item.status] ?? item.status} · ${context.tr('updated', 'oppdatert', 'actualizado')} ${MaterialLocalizations.of(context).formatShortDate(item.updated.toLocal())}",
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w500,
                                                color: palette.textSecondary)),
                                        if (item.preview?.isNotEmpty == true)
                                          Text(item.preview!,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: palette.textTertiary))
                                      ]),
                                  trailing: const DesktopIcon(
                                      Icons.chevron_right,
                                      size: 14),
                                  onTap: () => load(item.id));
                            }
                            final msg = thread[i];
                            return Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 6,
                                    children: [
                                      Text(
                                          '${msg.sender} · ${MaterialLocalizations.of(context).formatShortDate(msg.sent.toLocal())}',
                                          style: ui.secondary),
                                      SelectableText(msg.text)
                                    ]));
                          })),
      if (t != null &&
          !api.staff &&
          !loading &&
          t.status == 'closed' &&
          (t.version ?? -1) >= 0 &&
          t.rating == null)
        Flexible(
            flex: 1,
            child: SingleChildScrollView(
                child: _Rating(
                    key: ValueKey((t.id, t.version)),
                    send: (stars, comment) async {
                      final current = api;
                      if (refreshing) throw StateError('Refreshing');
                      submitting = true;
                      try {
                        await current.feedback(t, stars, comment);
                      } finally {
                        if (mounted && identical(current, api))
                          submitting = false;
                      }
                      if (mounted && identical(current, api)) await load(t.id);
                    }))),
    ]);
  }
}

class _Rating extends StatefulWidget {
  const _Rating({super.key, required this.send});
  final Future<void> Function(int, String) send;
  @override
  State<_Rating> createState() => _RatingState();
}

class _RatingState extends State<_Rating> {
  int stars = 0;
  String comment = '';
  bool busy = false, failed = false;

  Future<void> submit() async {
    if (busy || stars == 0) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await widget.send(stars, comment);
    } catch (_) {
      if (mounted)
        setState(() {
          busy = false;
          failed = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text(
            context.tr('Rate this conversation', 'Vurder samtalen',
                'Valora la conversación'),
            style: DesktopStyle.label),
        Wrap(children: [
          for (int i = 1; i <= 5; i++)
            IconButton(
                tooltip: '$i / 5',
                isSelected: i == stars,
                icon: DesktopIcon(i <= stars ? Icons.star : Icons.star_border,
                    size: 16),
                onPressed: busy ? null : () => setState(() => stars = i)),
        ]),
        if (stars > 0 && stars <= 3)
          TextField(
              enabled: !busy,
              maxLength: 2000,
              onChanged: (v) => comment = v,
              decoration: InputDecoration(
                  hintText: context.tr('Optional comment', 'Valgfri kommentar',
                      'Comentario opcional'))),
        if (failed)
          Text(context.tr('Could not confirm. Refresh before retrying.',
              'Oppdater før nytt forsøk.', 'Actualiza antes de reintentar.')),
        TextButton(
            onPressed: busy || stars == 0 || failed ? null : submit,
            child: Text(context.tr(
                'Send feedback', 'Send vurdering', 'Enviar valoración'))),
      ]);
}

class _Compose extends StatefulWidget {
  const _Compose({required this.api, required this.ticket});
  final SupportClient api;
  final Ticket? ticket;
  @override
  State<_Compose> createState() => _ComposeState();
}

class _ComposeState extends State<_Compose> {
  String subject = '', message = '', requestId = submissionId();
  bool sending = false, failed = false, reviewing = false;
  Future<void> send() async {
    if (sending || message.trim().isEmpty) return;
    if (!reviewing) {
      FocusScope.of(context).unfocus();
      setState(() => reviewing = true);
      return;
    }
    setState(() {
      sending = true;
      failed = false;
    });
    try {
      final id =
          await widget.api.send(widget.ticket, subject, message, requestId);
      if (mounted) Navigator.pop(context, id);
    } catch (_) {
      if (mounted)
        setState(() {
          sending = false;
          failed = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !sending,
      child: AlertDialog(
          scrollable: true,
          title: Text(widget.ticket?.subject ??
              context.tr('New ticket', 'Ny sak', 'Nueva solicitud')),
          content: SizedBox(
              width: 440,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (widget.ticket == null)
                  TextField(
                      autofocus: true,
                      readOnly: reviewing,
                      maxLength: 160,
                      decoration: InputDecoration(
                          labelText: context.tr('Subject', 'Emne', 'Asunto')),
                      onChanged: (v) => subject = v),
                TextField(
                    autofocus: widget.ticket != null,
                    readOnly: reviewing,
                    maxLength: 10000,
                    minLines: 3,
                    maxLines: 8,
                    decoration: InputDecoration(
                        labelText: context.tr('Message', 'Melding', 'Mensaje')),
                    onChanged: (v) => setState(() => message = v)),
                if (sending) const LinearProgressIndicator(),
                if (failed)
                  Text(context.tr(
                      'Delivery unconfirmed. Retry the same message or check your tickets.',
                      'Ubekreftet levering. Prøv igjen eller sjekk sakene dine.',
                      'Envío sin confirmar. Reintenta o revisa tus solicitudes.'))
              ])),
          actions: [
            if (reviewing && !sending && !failed)
              TextButton(
                  onPressed: () => setState(() => reviewing = false),
                  child: Text(context.tr('Edit', 'Rediger', 'Editar'))),
            TextButton(
                onPressed: sending ? null : () => Navigator.pop(context),
                child:
                    Text(MaterialLocalizations.of(context).cancelButtonLabel)),
            FilledButton(
                onPressed: sending || message.trim().isEmpty ? null : send,
                child: Text(failed
                    ? context.tr('Retry', 'Prøv igjen', 'Reintentar')
                    : reviewing
                        ? context.tr('Send', 'Send', 'Enviar')
                        : context.tr('Review', 'Se over', 'Revisar')))
          ]));
}
