part of 'organization_team.dart';

List<String> inviteAddresses(String value) {
  final emails = value
      .toLowerCase()
      .split(RegExp(r'[,;\s]+'))
      .where((s) => s.isNotEmpty)
      .toSet();
  if (emails.length > 25 ||
      emails.any((s) =>
          s.length > 254 ||
          !RegExp(r'^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$').hasMatch(s))) return [];
  return emails.toList();
}

bool _manager(Iterable<TeamEntry>? team, String user) =>
    team?.any((r) =>
        !r.invitation &&
        r.id == user &&
        const {'admin', 'owner'}.contains(r.role)) ??
    false;

class _InviteDraft {
  String role = 'reader', input = '';
  bool submitted = false;
}

class _Invite extends StatefulWidget {
  final _InviteDraft draft;
  const _Invite(
      {required this.draft,
      required this.session,
      required this.active,
      required this.done});
  final DesktopSession session;
  final bool Function() active;
  final VoidCallback done;
  @override
  State<_Invite> createState() => _InviteState();
}

class _InviteState extends State<_Invite> {
  String get role => widget.draft.role;
  String get input => widget.draft.input;
  @override
  void initState() {
    super.initState();
    uncertain = widget.draft.submitted;
  }

  bool review = false, working = false, uncertain = false;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  String roleName(String value) => switch (value) {
        'admin' => tr('Admin', 'Administrator', 'Administrador'),
        'content' => tr('Editor', 'Redaktør', 'Editor'),
        _ => tr('Reader', 'Leser', 'Lector')
      };
  Future<void> submit() async {
    final emails = inviteAddresses(input);
    if (working || uncertain || !review || emails.isEmpty || !widget.active())
      return;
    final session = widget.session;
    final id = session.organization;
    setState(() => working = true);
    bool submitted = false;
    try {
      final fresh = await loadTeam(session);
      if (!mounted || !widget.active()) return;
      if (!_manager(fresh, session.userId)) throw const SessionFailure(403);
      if (fresh
          .any((r) => r.invitation && emails.contains(r.name.toLowerCase()))) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr(
                'An invitation is already pending.',
                'En invitasjon venter allerede.',
                'Ya hay una invitación pendiente.'))));
        setState(() => review = false);
        return;
      }
      submitted = widget.draft.submitted = true;
      final data = await session.postJson(
          'organizations/$id/invites', {'emails': emails, 'role': role});
      if (!mounted || !widget.active()) return;
      if (data is! Map ||
          data['organizationId'] != id ||
          data['actorId'] != session.userId ||
          data['invites'] is! List) throw const FormatException();
      final confirmed = <String>{};
      for (final row in data['invites']) {
        if (row is! Map ||
            row['organizationId'] != id ||
            row['tenantId'] != id ||
            row['role'] != role ||
            row['status'] != 'pending' ||
            !emails.contains(row['email']) ||
            !confirmed.add(row['email'] as String))
          throw const FormatException();
      }
      final skipped = emails.length - confirmed.length;
      if (skipped > 0)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('Skipped: $skipped', 'Hoppet over: $skipped',
                'Omitidos: $skipped'))));
      widget.done();
    } catch (_) {
      if (!mounted || !widget.active()) return;
      if (submitted) {
        setState(() => uncertain = true);
      } else {
        widget.done();
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final emails = inviteAddresses(input);
    final t = DesktopTheme.of(context);
    return Container(
        padding: const EdgeInsets.all(14),
        decoration: ShapeDecoration(
            color: t.card,
            shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: t.divider))),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Invite members', 'Inviter medlemmer', 'Invitar miembros'),
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 8),
          if (uncertain)
            Text(tr(
                'Delivery unconfirmed. Check pending invitations.',
                'Levering ikke bekreftet. Kontroller ventende invitasjoner.',
                'Envío sin confirmar. Revisa las invitaciones pendientes.'))
          else if (review) ...[
            Text(widget.session.organization,
                style: TextStyle(color: t.textMuted)),
            const SizedBox(height: 8),
            for (final address in emails) Text(address),
            const SizedBox(height: 10),
            Text(roleName(role) + ' · ' + tr('14 days', '14 dager', '14 días'))
          ] else ...[
            TextFormField(
                initialValue: input,
                onChanged: (s) => setState(() => widget.draft.input = s),
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                    labelText: tr('Email addresses (up to 25)',
                        'E-postadresser (opptil 25)', 'Correos (hasta 25)'),
                    filled: true,
                    fillColor: t.field,
                    border:
                        OutlineInputBorder(borderRadius: DesktopStyle.radius),
                    errorText: input.trim().isNotEmpty && emails.isEmpty
                        ? tr(
                            'Check addresses and count',
                            'Kontroller adresser og antall',
                            'Revisa las direcciones y la cantidad')
                        : null)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final r in ['reader', 'content', 'admin'])
                ChoiceChip(
                    showCheckmark: false,
                    selectedColor: t.accentSoft,
                    backgroundColor: t.field,
                    side: BorderSide(color: r == role ? t.accent : t.divider),
                    selected: r == role,
                    label: Text(roleName(r)),
                    onSelected: (_) => setState(() => widget.draft.role = r))
            ])
          ],
          const SizedBox(height: 12),
          Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
            TextButton(
                onPressed: working
                    ? null
                    : review && !uncertain
                        ? () => setState(() => review = false)
                        : widget.done,
                child: Text(uncertain
                    ? tr('Check invitations', 'Sjekk invitasjoner',
                        'Ver invitaciones')
                    : review
                        ? tr('Back', 'Tilbake', 'Volver')
                        : MaterialLocalizations.of(context).cancelButtonLabel)),
            if (!uncertain)
              FilledButton(
                  onPressed: working || emails.isEmpty
                      ? null
                      : review
                          ? submit
                          : () => setState(() => review = true),
                  child: Text(working
                      ? tr('Sending…', 'Sender…', 'Enviando…')
                      : review
                          ? tr('Send invitations', 'Send invitasjoner',
                              'Enviar invitaciones')
                          : tr('Review', 'Se gjennom', 'Revisar')))
          ])
        ]));
  }
}
