import 'package:material_ui/material_ui.dart';
import 'desktop_style.dart';
import 'desktop_theme.dart';
import 'desktop_icon.dart';
import 'destinations.dart';
import 'session.dart';

part 'team_invites.dart';

typedef TeamEntry = ({String name, String id, String role, bool invitation});
const _roles = {'owner', 'admin', 'content', 'reader'};

Future<List<TeamEntry>> loadTeam(DesktopSession session) async {
  final id = session.organization;
  if (id == 'personal' ||
      !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id) ||
      session.userId.isEmpty) throw const SessionFailure(403);
  final path = 'organizations/$id';
  final data = await session.getJson('$path/members');
  if (data is! Map || data['organization'] is! Map || data['members'] is! List)
    throw const FormatException();
  final org = data['organization'] as Map;
  if (org['id'] != id ||
      org['lifecycleStatus'] != 'active' ||
      !_roles.contains(org['role'])) throw const SessionFailure(403);
  final rows = <TeamEntry>[];
  final seen = <String>{};
  for (final member in data['members']) {
    if (member is! Map ||
        member['organizationId'] != id ||
        member['status'] != 'active' ||
        !_roles.contains(member['role'])) throw const FormatException();
    final user = member['userId'];
    if (user is! String || user.trim().isEmpty || !seen.add(user))
      throw const FormatException();
    final name = member['name'];
    rows.add((
      name: name is String && name.trim().isNotEmpty ? name : user,
      id: user,
      role: member['role'] as String,
      invitation: false
    ));
  }
  if (!rows.any((m) => m.id == session.userId && m.role == org['role']))
    throw const SessionFailure(403);
  if (const {'admin', 'owner'}.contains(org['role'])) {
    final pending = await session.getJson('$path/invites');
    if (pending is! Map || pending['invites'] is! List)
      throw const FormatException();
    for (final invite in pending['invites']) {
      if (invite is! Map ||
          invite['organizationId'] != id ||
          invite['tenantId'] != id ||
          invite['status'] != 'pending' ||
          !_roles.contains(invite['role'])) throw const FormatException();
      final email = invite['email'];
      if (email is! String || email.trim().isEmpty)
        throw const FormatException();
      // Never retain invitation IDs, acceptance links, or tokens in the view.
      rows.add((
        name: email,
        id: '',
        role: invite['role'] as String,
        invitation: true
      ));
    }
  }
  return rows;
}

class OrganizationTeam extends StatefulWidget {
  const OrganizationTeam({super.key, required this.session});
  final DesktopSession session;
  @override
  State<OrganizationTeam> createState() => _TeamState();
}

class _TeamState extends State<OrganizationTeam> with WidgetsBindingObserver {
  final search = TextEditingController();
  var draft = _InviteDraft();
  int generation = 0;
  bool visible = false, active = true;
  List<TeamEntry>? rows;
  bool failed = false, inviting = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (visible != enabled) {
      visible = enabled;
      refresh();
    }
  }

  @override
  void didUpdateWidget(OrganizationTeam old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session) {
      draft = _InviteDraft();
      inviting = false;
      search.clear();
      refresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final next = state == AppLifecycleState.resumed;
    if (next != active) {
      active = next;
      refresh();
    }
  }

  Future<void> refresh() async {
    final revision = ++generation;
    setState(() {
      rows = null;
      failed = false;
    });
    if (!visible || !active) return;
    try {
      final next = await loadTeam(widget.session);
      if (mounted && revision == generation) setState(() => rows = next);
    } catch (_) {
      if (mounted && revision == generation) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = DesktopStyle(context);
    final palette = DesktopTheme.of(context);
    String tr(String a, String b, String c) => context.tr(a, b, c);
    String role(String key) => switch (key) {
          'owner' => tr('Owner', 'Eier', 'Propietario'),
          'admin' => tr('Admin', 'Administrator', 'Administrador'),
          'content' => tr('Editor', 'Redaktør', 'Editor'),
          _ => tr('Reader', 'Leser', 'Lector')
        };
    final manager = _manager(rows, widget.session.userId);
    if (inviting && manager) {
      final revision = generation;
      return ListView(padding: const EdgeInsets.all(16), children: [
        Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: _Invite(
                    draft: draft,
                    session: widget.session,
                    active: () =>
                        mounted && visible && active && generation == revision,
                    done: () {
                      draft = _InviteDraft();
                      inviting = false;
                      refresh();
                    })))
      ]);
    }
    final q = search.text.trim().toLowerCase();
    final filtered = rows
            ?.where((m) => [m.name, m.id, role(m.role)]
                .any((text) => text.toLowerCase().contains(q)))
            .toList() ??
        [];
    return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1072),
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  Row(children: [
                    Expanded(
                        child: TextField(
                            controller: search,
                            style: DesktopStyle.label,
                            onChanged: (_) => setState(() {}),
                            decoration: style.search(tr(
                                'Search members and invitations',
                                'Søk etter medlemmer og invitasjoner',
                                'Buscar miembros e invitaciones')))),
                    const SizedBox(width: 8),
                    if (manager)
                      IconButton(
                          tooltip: tr('Invite members', 'Inviter medlemmer',
                              'Invitar miembros'),
                          onPressed: () => setState(() => inviting = true),
                          icon: const DesktopIcon(Icons.add, size: 17)),
                    IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .refreshIndicatorSemanticLabel,
                        onPressed: rows == null && !failed ? null : refresh,
                        icon: const DesktopIcon(Icons.refresh, size: 17))
                  ]),
                  const SizedBox(height: 12),
                  Expanded(
                      child: failed
                          ? Center(
                              child: Text(tr(
                                  'Team unavailable',
                                  'Teamet er utilgjengelig',
                                  'Equipo no disponible')))
                          : rows == null
                              ? const Center(child: CircularProgressIndicator())
                              : filtered.isEmpty
                                  ? Center(
                                      child: Text(tr('No matches',
                                          'Ingen treff', 'Sin resultados')))
                                  : ListView.builder(
                                      itemCount: filtered.length,
                                      itemBuilder: (_, index) {
                                        final entry = filtered[index];
                                        final heading = index == 0 ||
                                            filtered[index - 1].invitation !=
                                                entry.invitation;
                                        return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              if (heading)
                                                Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        vertical: 10),
                                                    child: Text(
                                                        entry.invitation
                                                            ? tr(
                                                                'Pending invitations',
                                                                'Ventende invitasjoner',
                                                                'Invitaciones pendientes')
                                                            : tr(
                                                                'Members',
                                                                'Medlemmer',
                                                                'Miembros'),
                                                        style: const TextStyle(
                                                            fontSize: 16,
                                                            fontWeight:
                                                                FontWeight
                                                                    .w800))),
                                              Padding(
                                                  padding: const EdgeInsets
                                                      .symmetric(vertical: 10),
                                                  child: Row(children: [
                                                    Expanded(
                                                        child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                          SelectableText(
                                                              entry.name,
                                                              style: const TextStyle(
                                                                  fontSize: 13,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600)),
                                                          if (entry
                                                                  .id.isNotEmpty &&
                                                              entry.id !=
                                                                  entry.name)
                                                            SelectableText(
                                                                entry.id,
                                                                style: TextStyle(
                                                                    color: palette
                                                                        .textMuted,
                                                                    fontSize:
                                                                        12))
                                                        ])),
                                                    const SizedBox(width: 8),
                                                    Text(role(entry.role),
                                                        style: TextStyle(
                                                            color: palette
                                                                .textSecondary,
                                                            fontSize: 12))
                                                  ])),
                                              Divider(
                                                  height: 1, color: style.rule)
                                            ]);
                                      }))
                ]))));
  }
}
