part of 'mail_pane.dart';

const _emojis = ['👍', '❤️', '😂', '😮', '🙏'];

// Same UUIDv8 input and byte layout as the mobile client. The server owns
// threading and delivery. This action must never also call mail/send.
String _reactionKey(String user, String mailbox, String message, String emoji) {
  final scope = jsonEncode(['mail-reaction-v1', user, mailbox, message, emoji]);
  final hex = sha256.convert(utf8.encode(scope)).toString();
  final variant = ((int.parse(hex[16], radix: 16) & 3) | 8).toRadixString(16);
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-8${hex.substring(13, 16)}-'
      '$variant${hex.substring(17, 20)}-${hex.substring(20, 32)}';
}

String? _reminderId(_Json row) {
  final id = row['id'].toString();
  return RegExp(r'^\d{1,18}$').hasMatch(id) ? id : null;
}

class _Reminders extends StatefulWidget {
  const _Reminders(
      {required this.session,
      required this.mailbox,
      required this.open,
      required this.back,
      required this.tr});
  final DesktopSession session;
  final String mailbox;
  final ValueChanged<_Json> open;
  final VoidCallback back;
  final String Function(String, String, String) tr;

  @override
  State<_Reminders> createState() => _RemindersState();
}

class _RemindersState extends State<_Reminders> {
  final List<_Json> _items = [];
  bool _loading = false, _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await widget.session
          .getJson('mail/reminders', query: {'mailboxUser': widget.mailbox});
      if (!mounted) return;
      if (result is! _Json || result['reminders'] is! List)
        throw const FormatException();
      final seen = <String>{};
      _items
        ..clear()
        ..addAll(_rows(result['reminders']).where((row) {
          final id = _reminderId(row);
          return id != null &&
              _field(row, 'messageId').isNotEmpty &&
              seen.add(id);
        }));
    } catch (_) {
      if (mounted) _failed = true;
    } finally {
      if (mounted)
        setState(() {
          _loading = false;
        });
    }
  }

  Future<void> _complete(_Json row) async {
    final id = _reminderId(row);
    if (id == null || _loading || !_items.contains(row)) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await widget.session.deleteJson('mail/reminders/$id');
      if (!mounted) return;
      if (result is! _Json || result['ok'] != true)
        throw const FormatException();
      _items.remove(row);
    } catch (_) {
      if (mounted) _failed = true;
    } finally {
      if (mounted)
        setState(() {
          _loading = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    return Column(children: [
      Row(children: [
        IconButton(
            icon: const DesktopIcon(Icons.arrow_back),
            onPressed: widget.back,
            tooltip: tr('Back', 'Tilbake', 'Volver')),
        Expanded(
            child: Text(tr('Reminders', 'Påminnelser', 'Recordatorios'),
                style: Theme.of(context).textTheme.titleMedium)),
      ]),
      if (_loading) const LinearProgressIndicator(minHeight: 2),
      if (_failed)
        TextButton.icon(
            onPressed: _load,
            icon: const DesktopIcon(Icons.refresh),
            label: Text(tr(
                'Could not update reminders. Retry',
                'Kunne ikke oppdatere påminnelsene. Prøv igjen',
                'No se pudieron actualizar los recordatorios. Reintentar'))),
      Expanded(
          child: _items.isEmpty && !_failed && !_loading
              ? Center(
                  child: Text(tr('No reminders', 'Ingen påminnelser',
                      'Sin recordatorios')))
              : ListView.builder(
                  itemCount: _items.length,
                  itemBuilder: (context, index) {
                    final row = _items[index];
                    final subject = _field(row, 'subject');
                    return ListTile(
                      key: ValueKey(_reminderId(row)),
                      title: Text(
                          subject.isEmpty
                              ? tr('No subject', 'Uten emne', 'Sin asunto')
                              : subject,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      subtitle: Text(_field(row, 'sender'),
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: _loading
                          ? null
                          : () => widget.open({
                                'id': _field(row, 'messageId'),
                                'subject': subject,
                              }),
                      trailing: IconButton(
                          icon: const DesktopIcon(Icons.check),
                          tooltip: tr('Done', 'Ferdig', 'Hecho'),
                          onPressed: _loading ? null : () => _complete(row)),
                    );
                  })),
    ]);
  }
}
