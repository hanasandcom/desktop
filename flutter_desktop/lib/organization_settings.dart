import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'desktop_icon.dart';
import 'desktop_style.dart';
import 'destinations.dart';
import 'session.dart';

part 'organization_form.dart';

const _choices = {
  'defaultWebhookPolicy': [
    'active_destinations',
    'manual_selection',
    'disabled'
  ],
  'alertVisibilityPolicy': ['members', 'admins', 'owners'],
  'lifecycleStatus': ['active', 'archived'],
};

bool _valid(Map<String, dynamic> values) {
  final name = values['name'],
      slug = values['slug'],
      days = values['retentionDays'];
  return name is String &&
      name.trim().isNotEmpty &&
      name.characters.length <= 120 &&
      slug is String &&
      slug.length <= 80 &&
      RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(slug) &&
      days is int &&
      days >= 30 &&
      days <= 2555 &&
      _choices.entries.every((e) => e.value.contains(values[e.key]));
}

class OrganizationPolicy {
  OrganizationPolicy._(
      this.id, this.actor, this.role, this.values, this.editable);
  final String id, actor, role;
  final Map<String, dynamic> values;
  final Set<String> editable;

  static Future<OrganizationPolicy> read(DesktopSession session) async {
    final id = session.organization;
    if (id == 'personal' ||
        !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ||
        session.userId.isEmpty) throw const SessionFailure(403);
    return _parse(session, await session.getJson('organizations/$id/settings'));
  }

  static OrganizationPolicy _parse(DesktopSession session, Object? raw) {
    if (raw is! Map) throw const FormatException();
    final org = raw['organization'],
        settings = raw['settings'],
        permissions = raw['permissions'];
    if (org is! Map ||
        org['id'] != session.organization ||
        settings is! Map ||
        org['lifecycleStatus'] != settings['lifecycleStatus'] ||
        !const {'owner', 'admin', 'content', 'reader'}.contains(org['role']))
      throw const SessionFailure(403);
    final fields = <String, dynamic>{
      'name': org['name'],
      'slug': org['slug'],
      for (final key in [..._choices.keys, 'retentionDays']) key: settings[key]
    };
    if (!_valid(fields)) throw const FormatException();
    final allowed = <String>{};
    if (permissions is Map &&
        permissions['canEdit'] == true &&
        const {'admin', 'owner'}.contains(org['role']) &&
        permissions['editableFields'] is List) {
      allowed.addAll(
          fields.keys.where((k) => permissions['editableFields'].contains(k)));
    }
    return OrganizationPolicy._(session.organization, session.userId,
        org['role'], Map.unmodifiable(fields), Set.unmodifiable(allowed));
  }

  Future<OrganizationPolicy> save(DesktopSession session,
      Map<String, dynamic> changes, bool Function() current) async {
    final patch = Map<String, dynamic>.unmodifiable(changes);
    if (session.organization != id ||
        session.userId != actor ||
        !current() ||
        patch.isEmpty ||
        !editable.containsAll(patch.keys) ||
        !_valid({...values, ...patch})) throw const SessionFailure(403);
    final fresh = await read(session);
    if (!current() ||
        fresh.role != role ||
        !fresh.editable.containsAll(patch.keys) ||
        !mapEquals(fresh.values, values)) throw const SessionFailure(409);
    final result = await session.putJson('organizations/$id/settings', patch);
    final saved = _parse(session, result);
    final receipt = (result as Map)['settingsMutationReceipt'];
    if (receipt is! Map ||
        receipt['schemaVersion'] !=
            'organization.lifecycle_settings_mutation_receipt.v1' ||
        receipt['organizationId'] != id ||
        receipt['tenantId'] != id ||
        receipt['actorId'] != actor ||
        receipt['mutatedFields'] is! List ||
        !patch.keys.every((k) =>
            receipt['mutatedFields'].contains(k) &&
            saved.values[k] == patch[k])) throw const FormatException();
    return saved;
  }
}

class OrganizationSettings extends StatefulWidget {
  const OrganizationSettings({super.key, required this.session});
  final DesktopSession session;
  @override
  State<OrganizationSettings> createState() => _OrganizationSettingsState();
}

class _OrganizationSettingsState extends State<OrganizationSettings>
    with WidgetsBindingObserver {
  OrganizationPolicy? policy;
  bool visible = false,
      active = true,
      failed = false,
      saving = false,
      saved = false;
  int revision = 0;
  Map<String, dynamic> draft = {};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.valuesOf(context).enabled;
    if (next != visible) {
      visible = next;
      refresh();
    }
  }

  @override
  void didUpdateWidget(OrganizationSettings old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session) {
      draft = {};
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

  void resetFields() => setState(() {
        draft = {};
        saved = false;
        revision++;
      });
  void updateField(OrganizationPolicy data, String key, Object? next) =>
      setState(() {
        saved = false;
        if (data.values[key] == next) {
          draft.remove(key);
        } else {
          draft[key] = next;
        }
      });
  Future<void> refresh() async {
    final epoch = ++revision;
    setState(() {
      policy = null;
      failed = false;
      saved = false;
      saving = false;
    });
    if (!active || !visible) return;
    try {
      final data = await OrganizationPolicy.read(widget.session);
      if (!mounted || epoch != revision) return;
      setState(() {
        policy = data;
        draft.removeWhere((key, value) =>
            !data.editable.contains(key) || value == data.values[key]);
      });
    } catch (_) {
      if (mounted && epoch == revision)
        setState(() {
          failed = true;
        });
    }
  }

  Future<void> submit(
      OrganizationPolicy data, Map<String, String> labels) async {
    final epoch = revision;
    final session = widget.session;
    bool current() => mounted && epoch == revision && session == widget.session;
    final changes = Map<String, dynamic>.of(draft);
    String describe(BuildContext c, String key, Object value) =>
        _choices.containsKey(key) ? _display(c, value) : value.toString();
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: Text(c.tr('Save settings?', 'Lagre innstillinger?',
                    '¿Guardar ajustes?')),
                scrollable: true,
                content: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(data.values['name']),
                      Text(data.id, style: DesktopStyle(c).secondary),
                      const SizedBox(height: 12),
                      for (final e in changes.entries)
                        Text(
                            '${labels[e.key]}  ${describe(c, e.key, data.values[e.key])} → ${describe(c, e.key, e.value)}'),
                    ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: Text(c.tr('Cancel', 'Avbryt', 'Cancelar'))),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(c.tr('Save', 'Lagre', 'Guardar')))
                ]));
    if (!current() || ok != true) return;
    setState(() {
      saving = true;
    });
    try {
      final result = await data.save(session, changes, current);
      if (current())
        setState(() {
          policy = result;
          draft = {};
          saved = true;
          saving = false;
          revision++;
        });
    } catch (_) {
      if (current())
        setState(() {
          draft = {};
          policy = null;
          saving = false;
          failed = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = policy;
    if (failed)
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(context.tr(
            'Couldn’t verify organization settings',
            'Kunne ikke bekrefte organisasjonsinnstillingene',
            'No se pudieron verificar los ajustes')),
        TextButton(
            onPressed: refresh,
            child: Text(context.tr('Retry', 'Prøv igjen', 'Reintentar')))
      ]));
    if (data == null)
      return const Center(child: CircularProgressIndicator.adaptive());
    return _form(context, data);
  }
}
