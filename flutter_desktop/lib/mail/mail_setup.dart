part of 'mail_pane.dart';

class _MailSetup extends StatefulWidget {
  const _MailSetup(
      {super.key,
      required this.session,
      required this.owner,
      required this.tr,
      required this.active,
      required this.back});
  final DesktopSession session;
  final String owner;
  final String Function(String, String, String) tr;
  final bool Function() active;
  final VoidCallback back;
  @override
  State<_MailSetup> createState() => _MailSetupState();
}

class _MailSetupState extends State<_MailSetup> {
  _Json? overview;
  List<_Json> rules = [];
  bool busy = true, failed = false, editing = false, markRead = false;
  String field = 'subject', name = '', contains = '', folder = '';
  String? removing;
  String tr(String a, String b, String c) => widget.tr(a, b, c);
  Map<String, String> get fields => {
        'subject': tr('Subject', 'Emne', 'Asunto'),
        'from': tr('From', 'Fra', 'De'),
        'senderDomain':
            tr('Sender domain', 'Avsenderdomene', 'Dominio del remitente'),
        'body': tr('Body', 'Innhold', 'Contenido')
      };
  Map<String, String> get scope => {'mailboxUser': widget.owner};
  @override
  void initState() {
    super.initState();
    load();
  }

  String? ruleId(_Json rule) {
    final id = rule['id'].toString();
    return RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(id) &&
            rule['user_id'] == widget.owner
        ? id
        : null;
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final data = await widget.session.getJson('mail/overview', query: scope);
      if (!mounted) return;
      if (data is! _Json ||
          data['mailboxUser'] != widget.owner ||
          data['actor']?['id'] != widget.session.userId ||
          data['filters'] is! List ||
          data['mailboxes'] is! List ||
          (data['mailboxes'] as List).isEmpty) throw const FormatException();
      overview = data;
      rules = _rows(data['filters']).where((r) => ruleId(r) != null).toList();
      removing = null;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool get valid =>
      name.trim().isNotEmpty &&
      contains.trim().isNotEmpty &&
      folder.trim().isNotEmpty;
  Future<void> save({String? remove}) async {
    if (busy || failed || !widget.active() || overview == null) return;
    if (remove == null
        ? !valid
        : remove != removing || !rules.any((r) => ruleId(r) == remove)) return;
    setState(() => busy = true);
    try {
      if (remove == null) {
        final result = await widget.session.postJson('mail/filters', {
          ...scope,
          'name': name.trim(),
          'enabled': true,
          'criteria': {'field': field, 'contains': contains.trim()},
          'action': {
            'type': 'move',
            'mailboxName': folder.trim(),
            'markRead': markRead
          }
        });
        if (!mounted) return;
        if (result is! _Json || ruleId(result) == null)
          throw const FormatException();
        rules.add(result);
        resetEditor();
      } else {
        final result = await widget.session
            .deleteJson('mail/filters/$remove', query: scope);
        if (!mounted) return;
        if (result is! _Json || result['ok'] != true)
          throw const FormatException();
        rules.removeWhere((r) => ruleId(r) == remove);
        removing = null;
      }
    } catch (_) {
      // A timeout may follow a successful write. Refresh before allowing another.
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void resetEditor() {
    name = contains = folder = '';
    field = 'subject';
    markRead = editing = false;
  }

  Widget fact(String label, Object? value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(label)),
        Expanded(child: SelectableText('$value', textAlign: TextAlign.end))
      ]));
  String checkedTime(DateTime date) {
    final t = date.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)}.${two(t.year % 100)} ${two(t.hour)}:${two(t.minute)}';
  }

  List<Widget> account(_Json data) {
    final settings = data['settings'], health = data['health'];
    return [
      for (final kind in ['imap', 'smtp'])
        if (settings is _Json &&
            (settings['${kind}Host'] ?? settings['host']) is String &&
            settings['${kind}Port'] is int)
          fact(kind.toUpperCase(),
              '${settings["${kind}Host"] ?? settings["host"]}:${settings["${kind}Port"]}'),
      if (health is _Json)
        ExpansionTile(
            tilePadding: EdgeInsets.zero,
            dense: true,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Row(children: [
              Expanded(child: Text(tr('Connection', 'Tilkobling', 'Conexión'))),
              Text(_field(health, 'status'))
            ]),
            children: [
              if (DateTime.tryParse('${health["checkedAt"]}')
                  case final DateTime date)
                fact(tr('Checked', 'Sjekket', 'Comprobado'), checkedTime(date)),
              if (health['queueDepth'] is int)
                fact(tr('Pending', 'Venter', 'Pendientes'),
                    health['queueDepth']),
              if (health['smtpBannerLatencyMs'] is num)
                fact(tr('SMTP latency', 'SMTP-forsinkelse', 'Latencia SMTP'),
                    '${health["smtpBannerLatencyMs"]} ms'),
              for (final check in _rows(health['checks'])) ...[
                fact(
                    _field(check, 'label').isEmpty
                        ? _field(check, 'id')
                        : _field(check, 'label'),
                    _field(check, 'status')),
                if (_field(check, 'detail').isNotEmpty)
                  SelectableText(_field(check, 'detail'))
              ]
            ])
    ];
  }

  Widget editor() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            autofocus: true,
            decoration: InputDecoration(
                labelText: tr('Rule name', 'Regelnavn', 'Nombre de regla')),
            onChanged: (v) => setState(() => name = v)),
        const SizedBox(height: 10),
        DropdownButton<String>(
            isExpanded: true,
            value: field,
            items: [
              for (final entry in fields.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value))
            ],
            onChanged: (v) => setState(() => field = v!)),
        TextField(
            decoration: InputDecoration(
                labelText: tr('Contains', 'Inneholder', 'Contiene')),
            onChanged: (v) => setState(() => contains = v)),
        TextField(
            decoration: InputDecoration(
                labelText:
                    tr('Move to folder', 'Flytt til mappe', 'Mover a carpeta')),
            onChanged: (v) => setState(() => folder = v)),
        CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title:
                Text(tr('Mark as read', 'Merk som lest', 'Marcar como leído')),
            value: markRead,
            onChanged: (v) => setState(() => markRead = v!)),
        OverflowBar(alignment: MainAxisAlignment.end, children: [
          TextButton(
              onPressed: () => setState(resetEditor),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel)),
          FilledButton(
              onPressed: valid && !busy && !failed ? () => save() : null,
              child: Text(tr('Add rule', 'Legg til regel', 'Añadir regla')))
        ])
      ]);
  Widget ruleRow(_Json rule) {
    final id = ruleId(rule)!,
        criteria = rule['criteria'],
        action = rule['action'];
    final deleting = removing == id;
    final label = tr('Delete rule', 'Slett regel', 'Eliminar regla');
    return ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(_field(rule, 'name')),
        subtitle: Text([
          if (rule['enabled'] != true)
            tr('Disabled', 'Deaktivert', 'Desactivada'),
          if (criteria is _Json)
            '${fields[criteria["field"]] ?? ""} · ${_field(criteria, "contains")}',
          if (action is _Json) '→ ${_field(action, "mailboxName")}',
          if (action is _Json && action['markRead'] == true)
            tr('Mark as read', 'Merk som lest', 'Marcar como leído')
        ].join(' ')),
        trailing: deleting
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    tooltip:
                        MaterialLocalizations.of(context).cancelButtonLabel,
                    onPressed: () => setState(() => removing = null),
                    icon: const DesktopIcon(Icons.close)),
                TextButton(
                    style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error),
                    onPressed: () => save(remove: id),
                    child: Text(label))
              ])
            : IconButton(
                tooltip: label,
                onPressed: () => setState(() => removing = id),
                icon: const DesktopIcon(Icons.delete_outline)));
  }

  @override
  Widget build(BuildContext context) {
    final data = overview;
    return Column(children: [
      Row(children: [
        IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: widget.back,
            icon: const DesktopIcon(Icons.arrow_back)),
        Expanded(
            child: Text(
                data == null
                    ? widget.owner
                    : _field(data, 'mailboxAddress').isEmpty
                        ? widget.owner
                        : _field(data, 'mailboxAddress'),
                style: Theme.of(context).textTheme.titleMedium))
      ]),
      if (busy) const LinearProgressIndicator(),
      if (failed)
        TextButton.icon(
            onPressed: load,
            icon: const DesktopIcon(Icons.refresh),
            label: Text(tr('Reload rules', 'Last inn regler på nytt',
                'Volver a cargar reglas'))),
      if (data != null)
        Expanded(
            child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: AbsorbPointer(
                        absorbing: busy || failed,
                        child: ListView(
                            padding: const EdgeInsets.all(12),
                            children: [
                              ...account(data),
                              const Divider(),
                              Row(children: [
                                Expanded(
                                    child: Text(tr('Rules', 'Regler', 'Reglas'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium)),
                                if (!editing)
                                  IconButton(
                                      tooltip: tr('Add rule', 'Legg til regel',
                                          'Añadir regla'),
                                      icon: const DesktopIcon(Icons.add),
                                      onPressed: () => setState(() {
                                            editing = true;
                                            removing = null;
                                          }))
                              ]),
                              if (editing) editor(),
                              for (final rule in rules) ruleRow(rule)
                            ])))))
    ]);
  }
}
