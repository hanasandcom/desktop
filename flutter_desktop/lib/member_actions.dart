part of 'organization_team.dart';

// Swift 298 excludes owner targets. API "content" is the editor role.
List<String> _choices(List<TeamEntry> rows, String user, TeamEntry entry) {
  if (entry.invitation ||
      entry.id == user ||
      entry.role == 'owner' ||
      !RegExp(r'^[A-Za-z0-9_@+-][A-Za-z0-9_@.+-]{0,253}$').hasMatch(entry.id) ||
      !rows.contains(entry) ||
      !_manager(rows, user)) return [];
  final owner = rows.any((r) => r.id == user && r.role == 'owner');
  if (!owner && entry.role == 'admin') return [];
  return [if (owner) 'admin', 'content', 'reader']..remove(entry.role);
}

String _mutationId(String kind) {
  final random = Random.secure();
  return 'desktop-org-$kind-${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
}

Future<void> _updateMember(DesktopSession s, TeamEntry entry, String? role,
    bool Function() current) async {
  final org = s.organization, user = s.userId;
  final rows = await loadTeam(s);
  final allowed = _choices(rows, user, entry);
  if (!current() ||
      org != s.organization ||
      user != s.userId ||
      allowed.isEmpty ||
      (role != null && !allowed.contains(role)))
    throw const SessionFailure(403);
  final remove = role == null;
  final request = _mutationId(remove ? 'remove' : 'role');
  final path = 'organizations/$org/members/${entry.id}';
  final data = remove
      ? await s.deleteWithBody(path, {
          'reason': 'Organization member removed from Hanasand Desktop.',
          'requestId': request
        })
      : await s.patchMemberRole(entry.id, {
          'role': role,
          'reason': 'Organization role updated from Hanasand Desktop.',
          'requestId': request
        });
  if (data is! Map) throw const FormatException();
  final member = data['member'];
  final receipt = data[remove ? 'memberRemovalCleanup' : 'roleChange'];
  if (member is! Map ||
      member['organizationId'] != org ||
      member['userId'] != entry.id ||
      member['status'] != (remove ? 'removed' : 'active') ||
      member['role'] != (role ?? entry.role) ||
      receipt is! Map ||
      receipt['organizationId'] != org ||
      receipt['tenantId'] != org ||
      receipt['targetUserId'] != entry.id ||
      (remove
          ? receipt['targetRole'] != entry.role
          : receipt['previousRole'] != entry.role ||
              receipt['newRole'] != role ||
              receipt['actorId'] != user ||
              receipt['requestId'] != request)) throw const FormatException();
}

extension _MemberActions on _TeamState {
  List<Widget> memberControls(TeamEntry entry, String Function(String) label) {
    final roles = _choices(rows!, widget.session.userId, entry);
    if (roles.isEmpty) return [];
    return [
      PopupMenuButton<String>(
          tooltip: context.tr('Change role', 'Endre rolle', 'Cambiar rol'),
          enabled: !managing,
          position: PopupMenuPosition.under,
          icon: const DesktopIcon(Icons.keyboard_arrow_down_rounded, size: 14),
          onSelected: (value) => changeMember(entry, value, label),
          itemBuilder: (_) => [
                for (final role in roles)
                  PopupMenuItem(value: role, child: Text(label(role)))
              ]),
      IconButton(
          tooltip:
              context.tr('Remove member', 'Fjern medlem', 'Eliminar miembro'),
          onPressed: managing ? null : () => changeMember(entry, null, label),
          icon: const DesktopIcon(Icons.person_remove, size: 16))
    ];
  }

  Future<void> changeMember(
      TeamEntry entry, String? role, String Function(String) label) async {
    final session = widget.session;
    final revision = generation;
    bool current() =>
        mounted &&
        visible &&
        active &&
        generation == revision &&
        identical(widget.session, session);
    final remove = role == null;
    final title = remove
        ? context.tr('Remove member?', 'Fjerne medlem?', '¿Eliminar miembro?')
        : context.tr('Change role?', 'Endre rolle?', '¿Cambiar rol?');
    final message = remove
        ? context.tr(
            'Organization access will end.',
            'Tilgangen til organisasjonen opphører.',
            'Perderá el acceso a la organización.')
        : '${label(entry.role)} → ${label(role)}';
    final confirm = remove
        ? context.tr('Remove', 'Fjern', 'Eliminar')
        : context.tr('Change role', 'Endre rolle', 'Cambiar rol');
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: Text(title),
                content: Text('${entry.name} (${entry.id})\n$message'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: Text(c.tr('Cancel', 'Avbryt', 'Cancelar'),
                          style: TextStyle(color: DesktopTheme.of(c).text))),
                  TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(confirm,
                          style: TextStyle(
                              color:
                                  remove ? DesktopTheme.of(c).danger : null)))
                ]));
    if (ok != true || !current() || managing) return;
    setManaging(true);
    try {
      await _updateMember(session, entry, role, current);
      if (current())
        notice(remove
            ? context.tr(
                'Member removed.', 'Medlem fjernet.', 'Miembro eliminado.')
            : context.tr(
                'Role updated.', 'Rolle oppdatert.', 'Rol actualizado.'));
    } catch (_) {
      if (current())
        notice(context.tr('Membership change unconfirmed.',
            'Endringen er ikke bekreftet.', 'Cambio sin confirmar.'));
    } finally {
      if (mounted && identical(session, widget.session)) {
        setManaging(false);
        await refresh();
      }
    }
  }
}
