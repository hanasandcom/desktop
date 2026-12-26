part of 'organization_team.dart';

enum _Action { resend, revoke }

Future<void> _actOnInvite(DesktopSession session, TeamEntry entry,
    String target, _Action action, bool Function() current) async {
  final actor = session.userId;
  final org = session.organization;
  final ids = <TeamEntry, String>{};
  final team = await loadTeam(session, targets: ids);
  if (!current() ||
      session.userId != actor ||
      session.organization != org ||
      !_manager(team, actor) ||
      ids[entry] != target) {
    throw const SessionFailure(403);
  }
  final random = Random.secure();
  final request = 'desktop-org-invite-${action.name}-' +
      List.generate(
              16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
  final resend = action == _Action.resend;
  final result =
      await session.postJson('organizations/$org/invites/$target/actions', {
    'action': action.name,
    'reason': resend
        ? 'Invitation resent from Hanasand Desktop.'
        : 'Access no longer required.',
    'requestId': request,
  });
  if (result is! Map) throw const FormatException();
  final receipt = result['inviteAction'];
  final invite = result['invite'];
  final status = resend ? 'pending' : 'revoked';
  if (receipt is! Map ||
      invite is! Map ||
      invite['id'] != target ||
      invite['status'] != status ||
      receipt['status'] != status ||
      receipt['previousStatus'] != 'pending' ||
      receipt['organizationId'] != org ||
      receipt['tenantId'] != org ||
      receipt['requestId'] != request ||
      receipt['actorId'] != actor ||
      receipt['inviteId'] != target ||
      receipt['action'] != action.name ||
      receipt['email'] != entry.name ||
      receipt['role'] != entry.role) {
    throw const FormatException();
  }
}

extension _PendingActions on _TeamState {
  List<Widget> actions(TeamEntry entry, DesktopTheme palette) => [
        const SizedBox(width: 7),
        IconButton(
            tooltip: context.tr('Resend', 'Send på nytt', 'Reenviar'),
            onPressed: managing ? null : () => manage(entry, _Action.resend),
            icon: const DesktopIcon(Icons.send_outlined, size: 16)),
        IconButton(
            tooltip: context.tr('Revoke', 'Trekk tilbake', 'Revocar'),
            onPressed: managing ? null : () => manage(entry, _Action.revoke),
            icon: DesktopIcon(Icons.cancel_outlined,
                size: 16, color: managing ? null : palette.danger))
      ];

  Future<void> manage(TeamEntry entry, _Action action) async {
    final target = targets[entry];
    if (target == null || managing) return;
    final session = widget.session;
    final revision = generation;
    bool current() =>
        mounted &&
        active &&
        visible &&
        revision == generation &&
        identical(widget.session, session);
    final resend = action == _Action.resend;
    final label = resend
        ? context.tr('Resend', 'Send på nytt', 'Reenviar')
        : context.tr('Revoke', 'Trekk tilbake', 'Revocar');
    final title = resend
        ? context.tr('Resend invitation?', 'Send invitasjonen på nytt?',
            '¿Reenviar invitación?')
        : context.tr('Revoke invitation?', 'Trekk tilbake invitasjonen?',
            '¿Revocar invitación?');
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: Text(title),
                content: Text(entry.name),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: Text(c.tr('Cancel', 'Avbryt', 'Cancelar'),
                          style: TextStyle(color: DesktopTheme.of(c).text))),
                  TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(label,
                          style: TextStyle(
                              color:
                                  resend ? null : DesktopTheme.of(c).danger)))
                ]));
    if (ok != true || !current() || managing) return;
    setManaging(true);
    try {
      await _actOnInvite(session, entry, target, action, current);
      if (current())
        notice(resend
            ? context.tr('Invitation resent.', 'Invitasjonen er sendt på nytt.',
                'Invitación reenviada.')
            : context.tr('Invitation revoked.',
                'Invitasjonen er trukket tilbake.', 'Invitación revocada.'));
    } catch (_) {
      if (current())
        notice(context.tr('Invitation change unconfirmed.',
            'Endringen er ikke bekreftet.', 'Cambio sin confirmar.'));
    } finally {
      if (mounted && identical(widget.session, session)) {
        setManaging(false);
        await refresh();
      }
    }
  }

  void notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}
