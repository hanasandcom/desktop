part of 'cases.dart';

extension _Detail on _CasesState {
  String? reviewId(_Row item) {
    final r = item['resolution'];
    if (!['resolved', 'closed'].contains(item['status']) ||
        r is! Map ||
        !['ai', 'automation'].contains(r['type']) ||
        r['confirmedAt'] != null ||
        r['id'] is! String ||
        r['id'] == '') return null;
    return r['id'];
  }

  Map<String, String> options(_Row item) => {
        'comment': tr('Add comment', 'Legg til kommentar', 'Añadir comentario'),
        if (item['notificationsEnabled'] is bool)
          'notify': item['notificationsEnabled']
              ? tr('Disable notifications', 'Slå av varsler',
                  'Desactivar notificaciones')
              : tr('Enable notifications', 'Slå på varsler',
                  'Activar notificaciones'),
        if (reviewId(item) != null)
          'review': tr('Confirm human review', 'Bekreft manuell gjennomgang',
              'Confirmar revisión humana'),
        for (final s in _statuses)
          if (item['status'] != s)
            'status:$s': '${tr("Status", "Status", "Estado")} · ${words[s]}',
        for (final s in _severity)
          if (item['severity'] != s)
            'severity:$s':
                '${tr("Severity", "Alvorlighet", "Gravedad")} · ${words[s]}'
      };
  Widget edit(_Row item) {
    final action = chosen!;
    final resolution = ['status:resolved', 'status:closed'].contains(action);
    final verb = action == 'status:resolved'
        ? tr('Resolve', 'Løs', 'Resolver')
        : tr('Close', 'Lukk', 'Cerrar');
    final caseId = item['id'];
    final needsComment = resolution || action == 'comment';
    final text = note.text.trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(resolution ? '$verb $caseId?' : '${options(item)[action]}?',
          style: Theme.of(context).textTheme.titleMedium),
      if (needsComment)
        TextField(
            controller: note,
            enabled: !busy,
            maxLength: 5000,
            minLines: 2,
            maxLines: 5,
            onChanged: (_) => change(() {}),
            decoration: InputDecoration(
                labelText: tr('Comment (required)', 'Kommentar (påkrevd)',
                    'Comentario (obligatorio)'))),
      if (resolution)
        CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: ai,
            onChanged: busy ? null : (v) => change(() => ai = v!),
            title: Text(tr(
                'AI-assisted resolution · Requires human review',
                'KI-assistert løsning · Krever manuell gjennomgang',
                'Resolución con IA · Requiere revisión humana'))),
      OverflowBar(alignment: MainAxisAlignment.end, children: [
        TextButton(
            onPressed: busy ? null : () => change(resetDraft),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel)),
        FilledButton(
            onPressed: busy || failed || needsComment && text.isEmpty
                ? null
                : () => submit(item, {
                      if (action == 'notify')
                        'notificationsEnabled': !item['notificationsEnabled'],
                      if (action == 'review')
                        'confirmResolutionId': reviewId(item),
                      if (action.contains(':'))
                        action.split(':').first: action.split(':').last,
                      if (needsComment) 'comment': text,
                      if (resolution && ai) 'resolutionMethod': 'ai'
                    }),
            child:
                Text(resolution ? verb : tr('Confirm', 'Bekreft', 'Confirmar')))
      ])
    ]);
  }

  Widget caseView(_Row item) {
    final events = _rows(item['events']);
    final tabs = {
      'comments': tr('Comments', 'Kommentarer', 'Comentarios'),
      'events': tr('Check runs', 'Kontrollkjøringer', 'Comprobaciones'),
      'history': tr('History', 'Historikk', 'Historial'),
      'notifications': tr('Notifications', 'Varsler', 'Notificaciones'),
      'relatedChecks':
          tr('Related checks', 'Relaterte kontroller', 'Controles relacionados')
    };
    final check = item['currentCheck'], resolution = item['resolution'];
    return Column(children: [
      Row(children: [
        IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: busy || chosen != null
                ? null
                : () => change(() {
                      selected = null;
                      resetDraft();
                      failed = false;
                    }),
            icon: const DesktopIcon(Icons.arrow_back)),
        Expanded(
            child: Text(item['title'],
                style: Theme.of(context).textTheme.titleMedium)),
        if (item['canManage'] == true && chosen == null)
          PopupMenuButton<String>(
              enabled: !busy && !failed,
              tooltip:
                  tr('Case actions', 'Sakshandlinger', 'Acciones del caso'),
              position: PopupMenuPosition.under,
              icon: const DesktopIcon(Icons.more_horiz),
              itemBuilder: (_) => [
                    for (final e in options(item).entries)
                      PopupMenuItem(value: e.key, child: Text(e.value))
                  ],
              onSelected: (v) {
                if (mounted && active && selected == item && !busy)
                  change(() => chosen = v);
              })
      ]),
      Expanded(
          child: ListView(
              key: ValueKey(item['id']),
              padding: const EdgeInsets.all(12),
              children: [
            tags(
                item,
                [item['assignedOwner'], stamp(item['updatedAt'])]
                    .whereType<String>()
                    .where((s) => s.isNotEmpty)
                    .join(' · ')),
            const SizedBox(height: 8),
            if (item['summary'] is String) SelectableText(item['summary']),
            if (resolution is Map && resolution['note'] is String)
              SelectableText(
                  '${resolution["actor"] ?? resolution["type"]} · ${resolution["note"]}'),
            if (chosen != null) edit(item),
            if (check is Map)
              ExpansionTile(
                  title: Text(tr('Current check', 'Gjeldende kontroll',
                      'Comprobación actual')),
                  dense: true,
                  children: [
                    for (final e in {
                      'endpoint': tr('Endpoint', 'Endepunkt', 'Destino'),
                      'checkType': tr('Type', 'Type', 'Tipo'),
                      'timeoutSeconds': tr('Timeout (s)', 'Tidsavbrudd (s)',
                          'Tiempo límite (s)'),
                      'retryCount': tr('Retries', 'Nye forsøk', 'Reintentos')
                    }.entries)
                      if (check[e.key] != null)
                        ListTile(
                            dense: true,
                            title: Text(e.value),
                            subtitle: SelectableText('${check[e.key]}'))
                  ]),
            for (final entry in tabs.entries)
              ExpansionTile(
                  key: ValueKey(entry.key),
                  dense: true,
                  title: Text(entry.value),
                  children: [
                    if (_rows(item[entry.key]).isEmpty)
                      ListTile(
                          dense: true,
                          title: Text(tr('No entries', 'Ingen oppføringer',
                              'Sin registros'))),
                    for (final row in _rows(item[entry.key]))
                      ListTile(
                          dense: true,
                          title: Text([
                            stamp(row['at'] ??
                                row['createdAt'] ??
                                row['startedAt'] ??
                                row['sentAt']),
                            for (final key in [
                              'author',
                              'actor',
                              'action',
                              'outcome',
                              'status',
                              'name',
                              'monitorName',
                              'channel'
                            ])
                              row[key],
                            if (row['durationMs'] is num)
                              '${row["durationMs"]} ms'
                          ]
                              .whereType<String>()
                              .where((v) => v.isNotEmpty)
                              .join(' · ')),
                          subtitle: SelectableText([
                            for (final key in [
                              'message',
                              'body',
                              'note',
                              'summary',
                              'title',
                              'error'
                            ])
                              row[key]
                          ].whereType<String>().join(' · '))),
                    if (entry.key == 'events' &&
                        events.length < item['eventTotal'] &&
                        (item['eventPage'] + 1) * 50 < item['eventTotal'])
                      TextButton(
                          onPressed: busy || chosen != null
                              ? null
                              : () => inspect(item['id'], more: true),
                          child: Text(tr('Older runs', 'Eldre kjøringer',
                              'Ejecuciones anteriores')))
                  ])
          ]))
    ]);
  }
}
