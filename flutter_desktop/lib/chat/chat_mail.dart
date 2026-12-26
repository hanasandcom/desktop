import '../desktop_icon.dart';
import 'package:material_ui/material_ui.dart';

import '../destinations.dart';

typedef _Json = Map<String, dynamic>;

final _unsafe = RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]');
final _unsafeBody =
    RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\u202a-\u202e\u2066-\u2069]');

String _clean(Object? raw, int max, {bool body = false}) {
  if (raw is! String) return '';
  final s = body
      ? raw.replaceAll(_unsafeBody, ' ')
      : raw.replaceAll(_unsafe, ' ').trim();
  if (s.length <= max) return s;
  final last = s.codeUnitAt(max - 1);
  return s.substring(0, last >= 0xd800 && last <= 0xdbff ? max - 1 : max);
}

// IDs are opaque. Reject malformed values instead of truncating to another target.
String _id(Object? raw) => raw is String &&
        raw.length <= 200 &&
        raw.trim() == raw &&
        !_unsafe.hasMatch(raw)
    ? raw
    : '';

Iterable<_Json> _rows(Object? value, int limit) =>
    value is List ? value.take(limit).whereType<_Json>() : const [];

List<_Json> _people(Object? value) => [
      for (final p in _rows(value, 10))
        {'name': _clean(p['name'], 150), 'email': _clean(p['email'], 254)}
    ];

_Json? _identity(_Json row, {required bool search}) {
  final message =
      _id(search ? row['messageId'] : row['messageId'] ?? row['id']);
  final user = _id(row['mailboxUser']);
  final folder = _id(row['mailboxId']);
  if (message.isEmpty ||
      user.isEmpty ||
      (folder.isEmpty &&
          (search || row['mailboxId'] != null && row['mailboxId'] != '')))
    return null;
  return {'messageId': message, 'mailboxUser': user, 'mailboxId': folder};
}

_Json _common(_Json row, _Json target) => {
      ...target,
      'subject': _clean(row['subject'], 300),
      'from': _people(row['from']),
      'receivedAt': _clean(row['receivedAt'], 80),
    };

num _size(Object? raw) =>
    raw is num && raw.isFinite ? raw.clamp(0, 1000000000) : 0;

// The gateway uses kind. Mobile replay can use type. Never accept producer
// destinations, URLs, payloads, HTML or raw tool metadata as actions.
_Json? safeMailArtifact(Object? raw) {
  if (raw is! _Json) return null;
  final kind = raw['kind'] ?? raw['type'];
  final data = raw['data'];
  if (data is! _Json) return null;
  final title = _clean(raw['title'], 160);
  if (kind == 'mail_search_results') {
    if (data['results'] is! List) return null;
    final results = <_Json>[];
    for (final row in _rows(data['results'], 20)) {
      final target = _identity(row, search: true);
      if (target == null) continue;
      results.add({
        ..._common(row, target),
        'mailboxName': _clean(row['mailboxName'], 120),
        'preview': _clean(row['preview'], 500),
        'hasAttachment': row['hasAttachment'] == true,
      });
    }
    return {
      'kind': kind,
      'title': title.isEmpty ? 'Mail search results' : title,
      'data': {
        'query': _clean(data['query'], 200),
        'results': results,
        if (data['searchTruncated'] is bool)
          'searchTruncated': data['searchTruncated']
      }
    };
  }
  if (kind != 'mail_message') return null;
  final target = _identity(data, search: false);
  if (target == null) return null;
  final subject = _clean(data['subject'], 160);
  return {
    'kind': kind,
    'title': title.isNotEmpty
        ? title
        : subject.isNotEmpty
            ? subject
            : 'Email message',
    'data': {
      ..._common(data, target),
      'id': target['messageId'],
      'to': _people(data['to']),
      'text': _clean(data['text'], 20000, body: true),
      'attachments': <_Json>[
        for (final file in _rows(data['attachments'], 30))
          {
            'name': _clean(file['name'], 255),
            'type': _clean(file['type'], 120),
            'blobId': _clean(file['blobId'], 512),
            'size': _size(file['size']),
          }
      ]
    }
  };
}

class ChatMail extends StatelessWidget {
  const ChatMail(this.artifact, this.open, {super.key});
  final _Json artifact;
  final void Function(_Json target)? open;

  VoidCallback? _action(_Json row) {
    final show = open;
    if (show == null) return null;
    return () => show({
          'mailboxUser': row['mailboxUser'],
          'mailboxId': row['mailboxId'],
          'messageId': row['messageId']
        });
  }

  String _subject(BuildContext context, _Json row) {
    final s = row['subject'] as String;
    return s.isEmpty || s == '(No subject)'
        ? context.tr('No subject', 'Uten emne', 'Sin asunto')
        : s;
  }

  String _peopleLine(_Json row, String field) => _rows(row[field], 10)
      .map((p) => p['name'] == '' ? p['email'] : p['name'])
      .where((s) => s != '')
      .join(', ');

  String _summary(BuildContext context, _Json row) {
    final stamp = DateTime.tryParse(row['receivedAt']);
    final locale = MaterialLocalizations.of(context);
    return [
      _peopleLine(row, 'from'),
      if (stamp != null) locale.formatShortDate(stamp.toLocal()),
      if (stamp != null)
        locale.formatTimeOfDay(TimeOfDay.fromDateTime(stamp.toLocal()),
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context)),
    ].where((s) => s.isNotEmpty).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final item = safeMailArtifact(artifact);
    if (item == null) return const SizedBox.shrink();
    final data = item['data'] as _Json;
    final colors = Theme.of(context).colorScheme;
    return Container(
        constraints: const BoxConstraints(maxWidth: 680),
        margin: const EdgeInsets.only(top: 8),
        child: Material(
            color: colors.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: colors.outlineVariant)),
            child: item['kind'] == 'mail_message'
                ? _message(context, data)
                : _results(context, data)));
  }

  Widget _results(BuildContext context, _Json data) {
    final results = data['results'] as List<_Json>;
    final theme = Theme.of(context);
    final styles = theme.textTheme;
    final muted =
        styles.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (results.isEmpty)
            Padding(
                padding: const EdgeInsets.all(14),
                child: Text(context.tr('No matching emails.',
                    'Ingen treff i e-post.', 'No hay correos coincidentes.'))),
          for (final row in results) ...[
            if (row != results.first) const Divider(height: 1),
            InkWell(
                onTap: _action(row),
                child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    child: Row(children: [
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(_subject(context, row),
                                style: styles.titleSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            if (_summary(context, row).isNotEmpty)
                              Text(_summary(context, row),
                                  style: muted,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                            if (row['preview'] != '')
                              Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(row['preview'],
                                      style: styles.bodyMedium,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis)),
                          ])),
                      if (row['hasAttachment'])
                        DesktopIcon(Icons.attach_file,
                            size: 16,
                            semanticLabel: context.tr(
                                'Attachments', 'Vedlegg', 'Archivos adjuntos')),
                      if (open != null)
                        const DesktopIcon(Icons.chevron_right, size: 18),
                    ]))),
          ],
          if (data['searchTruncated'] == true && results.isNotEmpty)
            Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                    context.tr('Showing partial results',
                        'Viser noen av treffene', 'Resultados parciales'),
                    style: muted)),
        ]);
  }

  Widget _message(BuildContext context, _Json row) {
    final styles = Theme.of(context).textTheme;
    final to = _peopleLine(row, 'to');
    final summary = _summary(context, row);
    return Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_subject(context, row), style: styles.titleMedium),
              if (summary.isNotEmpty) Text(summary, style: styles.bodySmall),
              if (to.isNotEmpty)
                Text('${context.tr("To", "Til", "Para")} $to',
                    style: styles.bodySmall),
              if (row['text'] != '')
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: SelectableText(row['text'])),
              for (final file in _rows(row['attachments'], 30))
                if (file['name'] != '')
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        const DesktopIcon(Icons.attach_file, size: 16),
                        const SizedBox(width: 4),
                        Flexible(
                            child: Text(file['name'],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: styles.bodySmall))
                      ])),
              if (open != null)
                TextButton.icon(
                    onPressed: _action(row),
                    icon: const DesktopIcon(Icons.mail_outline, size: 16),
                    label: Text(context.tr(
                        'Open in Mail', 'Åpne i E-post', 'Abrir en Correo'))),
            ]));
  }
}
