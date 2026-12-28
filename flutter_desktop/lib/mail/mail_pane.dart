import '../desktop_icon.dart';
import '../desktop_theme.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io' show SocketException;

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../session.dart';

part 'mail_extras.dart';
part 'mail_setup.dart';
part 'mail_actions.dart';

typedef _Json = Map<String, dynamic>;

String _field(_Json data, String key) =>
    data[key] is String ? (data[key] as String).trim() : '';
List<_Json> _rows(Object? data) =>
    data is List ? data.whereType<_Json>().toList() : [];
String _address(_Json message, String key, {bool name = false}) =>
    _rows(message[key])
        .map((row) {
          final display = _field(row, 'name');
          return name && display.isNotEmpty ? display : _field(row, 'email');
        })
        .where((s) => s.isNotEmpty)
        .join(', ');

// Match the Swift recipient policy using the selected mailbox, never
// the signed-in username (delegated mailboxes can differ).
String _replyAll(_Json message, String mailbox) {
  final address = RegExp(r'^[^@\s,;<>:"]+@[^@\s,;<>:"]+$');
  if (!address.hasMatch(mailbox)) return '';
  final seen = {mailbox.toLowerCase()};
  final reply = _rows(message['replyTo']);
  final targets = <String>[];
  for (final row in [
    ...(reply.isEmpty ? _rows(message['from']) : reply),
    ..._rows(message['to']),
    ..._rows(message['cc'])
  ]) {
    final email = _field(row, 'email');
    if (address.hasMatch(email) && seen.add(email.toLowerCase()))
      targets.add(email);
  }
  return targets.join(', ');
}

String _body(_Json message) {
  final text = _field(message, 'textBody');
  if (text.isNotEmpty) return text;
  // Render only text. No embedded browser, remote images or external resources.
  final html = _field(message, 'htmlBody');
  if (html.isEmpty) return _field(message, 'preview');
  return html
      .replaceAll(
          RegExp(r'<(style|script|head)\b[^>]*>.*?</\1\s*>',
              caseSensitive: false, dotAll: true),
          '')
      .replaceAll(
          RegExp(r'<(?:br\b[^>]*|/p|/div|/li)>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&')
      .trim();
}

class MailPane extends StatelessWidget {
  const MailPane(
      {super.key, required this.session, this.target, this.reviewRoute});
  final String? reviewRoute;
  final _Json? target;
  final DesktopSession session;

  @override
  Widget build(BuildContext context) => _Mailbox(
      key: ObjectKey(session),
      session: session,
      target: target,
      reviewRoute: reviewRoute);
}

class _Mailbox extends StatefulWidget {
  const _Mailbox(
      {super.key, required this.session, this.target, this.reviewRoute});
  final String? reviewRoute;
  final _Json? target;
  final DesktopSession session;

  @override
  State<_Mailbox> createState() => _MailboxState();
}

enum _Filter { all, unread, starred }

class _MailboxState extends State<_Mailbox> with WidgetsBindingObserver {
  final _search = TextEditingController();
  final _listFocus = FocusNode(debugLabel: 'Mail list');
  bool _firstFocus = true;
  String? _keyboardId;
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  final _draft = {
    for (final field in ['to', 'cc', 'bcc', 'subject', 'textBody'])
      field: TextEditingController()
  };
  final _files = <_Json>[];
  bool _picking = false, _saving = false;
  final _keys = <String, String>{};
  final _selected = <String>{};
  List<_Json> _folders = [], _accounts = [], _messages = [];
  String _readerMailbox = '';
  _Json? _reading;
  String _account = '', _folder = '', _cursor = '', _query = '';
  String? _retryMessageId;
  bool _loading = false, _failed = false, _showSearch = false, _canSend = false;
  bool _composing = false,
      _sending = false,
      _uncertain = false,
      _writing = false;
  _Filter _filter = _Filter.all;
  bool _active = true,
      _paged = false,
      _readerBusy = false,
      _readerFailed = false;
  String? _translation;
  bool _translating = false;
  int? _translationError;
  int _generation = 0, _readerID = 0;
  Timer? _debounce, _retry;
  int _failures = 0;
  bool _foreground = true, _failedOlder = false;
  void _cancelRetry() {
    _retry?.cancel();
    _retry = null;
  }

  void _scheduleRetry(int generation) {
    if (!_active || !_foreground || _failures >= 3) return;
    _retry = Timer(Duration(seconds: [2, 6, 15][_failures++]), () {
      if (mounted &&
          _foreground &&
          _active &&
          generation == _generation &&
          _failed) _resume();
    });
  }

  String tr(String en, String nb, String es) =>
      switch (Localizations.localeOf(context).languageCode) {
        'nb' || 'no' => nb,
        'es' => es,
        _ => en,
      };

  String _subject(_Json row) => _field(row, 'subject').isEmpty
      ? tr('No subject', 'Uten emne', 'Sin asunto')
      : _field(row, 'subject');

  @override
  void initState() {
    super.initState();
    if (widget.reviewRoute == 'mail-selected')
      _selected.add('review-message-1');
    if (widget.reviewRoute == 'mail-multiselect') {
      _selected.addAll(['review-message-1', 'review-message-2']);
    }
    if (widget.reviewRoute == 'mail-search') {
      _showSearch = true;
      _searchFocus.requestFocus();
    }
    _filter = switch (widget.reviewRoute) {
      'mail-unread' => _Filter.unread,
      'mail-starred' => _Filter.starred,
      _ => _Filter.all,
    };
    WidgetsBinding.instance.addObserver(this);
    if (widget.target == null) {
      _load();
    } else {
      _openTarget(widget.target!);
    }
  }

  @override
  void didUpdateWidget(_Mailbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.target;
    if (target != null && target != oldWidget.target) _openTarget(target);
  }

  // Fetch the exact result through Mail. The chat preview is never a source
  // of mailbox access, body content, download permissions or recipient data.
  void _openTarget(_Json target) {
    final owner = _field(target, 'mailboxUser'),
        folder = _field(target, 'mailboxId'),
        id = _field(target, 'messageId');
    if (owner.isEmpty || id.isEmpty) return;
    if (_writing ||
        _sending ||
        _picking ||
        _composing ||
        _saving ||
        (_draftExists && _account != owner)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(tr(
                  'Finish the current mail task first',
                  'Fullfør e-postoppgaven først',
                  'Termina la tarea de correo actual primero'))));
      });
      return;
    }
    _debounce?.cancel();
    ++_generation;
    _readerID++;
    _search.clear();
    _showSearch = false;
    _query = '';
    _filter = _Filter.all;
    _setup = false;
    _account = owner;
    _folder = folder;
    _folders = [];
    _accounts = [];
    _keyboardId = null;
    _messages = [];
    _selected.clear();
    _cursor = '';
    _paged = false;
    _showReminders = false;
    _canSend = false;
    _reading = null;
    _readerBusy = false;
    _load(messageId: id);
  }

  @override
  void dispose() {
    _cancelRetry();
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _search.dispose();
    _listFocus.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    for (final controller in _draft.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasActive = _active;
    _active = TickerMode.valuesOf(context).enabled;
    if (!_active) _cancelRetry();
    if (_active && (_firstFocus || !wasActive)) {
      _firstFocus = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _active &&
            !_composing &&
            !_setup &&
            !_showReminders &&
            _reading == null &&
            !_showSearch &&
            ModalRoute.of(context)?.isCurrent == true) {
          _listFocus.requestFocus();
        }
      });
    }
    if (!wasActive && _active && _foreground) _resume();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _cancelRetry();
    if (_foreground && _active) _resume();
  }

  void _resume() {
    if (!_loading &&
        !_writing &&
        !_composing &&
        !_setup &&
        !_showReminders &&
        _reading == null &&
        _debounce?.isActive != true) {
      _load(quiet: true);
    }
  }

  Map<String, String> get _scope => {
        if (_account.isNotEmpty) 'mailboxUser': _account,
        if (_folder.isNotEmpty) 'mailboxId': _folder,
      };

  // A missing mailboxUser in the request means the signed-in user's inbox.
  // Cursor/search pages normally omit actor and scope. If supplied, they
  // must still agree with the account and folder that requested the page.
  void _validate(_Json response, {bool page = false}) {
    final actor = response['actor'];
    final owner = _account.isEmpty ? widget.session.userId : _account;
    if ((!page || response.containsKey('actor')) &&
            (actor is! Map || actor['id'] != widget.session.userId) ||
        (!page || response.containsKey('mailboxUser')) &&
            response['mailboxUser'] != owner ||
        _folder.isNotEmpty &&
            (!page || response.containsKey('selectedMailboxId')) &&
            response['selectedMailboxId'] != _folder) {
      throw const FormatException('Mailbox changed');
    }
  }

  Future<void> _load(
      {bool older = false, bool quiet = false, String? messageId}) async {
    if (older && (_loading || _cursor.isEmpty)) return;
    _cancelRetry();
    final ticket = ++_generation;
    if (quiet && _retryMessageId != null) messageId = _retryMessageId;
    _retryMessageId = null;
    final after = older ? _cursor : '';
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final data = await widget.session
          .getJson(_query.isEmpty ? 'mail/overview' : 'mail/search', query: {
        ..._scope,
        if (_query.isNotEmpty) 'query': _query,
        if (messageId != null) 'messageId': messageId,
        if (older) 'after': after
      });
      if (!mounted || ticket != _generation) return;
      if (data is! _Json || data['messages'] is! List)
        throw const FormatException();
      final page = _query.isNotEmpty || older;
      if (!page &&
          data['mailboxUser'] ==
              (_account.isEmpty ? widget.session.userId : _account) &&
          data['actor']?['id'] == widget.session.userId &&
          data['health'] is _Json &&
          _rows(data['health']['checks'])
              .any((c) => c['id'] == 'mail-overview-timeout')) {
        throw const SessionFailure(504);
      }
      _validate(data, page: page);
      if (!page) {
        final account = _field(data, 'mailboxUser');
        final folder = _field(data, 'selectedMailboxId');
        final folders = _rows(data['mailboxes']);
        if (account.isEmpty ||
            folder.isEmpty ||
            !folders.any((f) => f['id'] == folder)) {
          throw const FormatException('Mailbox unavailable');
        }
        _account = account;
        _folder = folder;
        _folders = folders;
        _accounts = _rows(data['accessibleAccounts']);
        _canSend = data['actor'] is Map && data['actor']['canSend'] == true;
      }
      final next = _field(data, 'nextCursor');
      final incoming = _rows(data['messages'])
          .where((row) => _field(row, 'id').isNotEmpty)
          .map((row) => Map<String, dynamic>.of(row));
      final seen = <String>{};
      final retainOlder = quiet && _messages.isNotEmpty && _paged;
      _messages = [
        if (older) ..._messages,
        ...incoming,
        if (retainOlder) ..._messages,
      ].where((row) => seen.add(row['id'] as String)).toList();
      if (!retainOlder)
        _cursor = next == after || next.length > 1024 ? '' : next;
      if (!retainOlder) _paged = older;
      _retainVisible();
      if (messageId != null) {
        final details = data['selectedMessage'];
        if (details is! _Json || details['id'] != messageId)
          throw const FormatException();
        _beginReading(details);
        _readerBusy = false;
      }
      _failures = 0;
      _failedOlder = false;
    } catch (error) {
      if (mounted && ticket == _generation) {
        _retryMessageId = messageId;
        _failedOlder = older;
        _failed = true;
        if (!older &&
            (error is TimeoutException ||
                error is SocketException ||
                error is SessionFailure &&
                    const {408, 502, 503, 504}.contains(error.status)))
          _scheduleRetry(ticket);
      }
    } finally {
      if (mounted && ticket == _generation)
        setState(() {
          _loading = false;
        });
    }
  }

  void _reset({String? account, String? folder, String query = ''}) {
    _cancelRetry();
    _failures = 0;
    _debounce?.cancel();
    _generation++;
    _readerID++;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      if (account != null) {
        _account = account;
        _folder = '';
        _canSend = false;
        _folders = [];
        _clearDraft();
      }
      if (folder != null) _folder = folder;
      if (folder != null || account != null) {
        _search.clear();
        _showSearch = false;
        _filter = _Filter.all;
      }
      _query = query.trim();
      _showReminders = false;
      _reading = null;
      _cursor = '';
      _keyboardId = null;
      _messages = [];
      _paged = false;
      _selected.clear();
      _loading = true;
      _failed = false;
    });
    if (_query.isEmpty) {
      _load();
    } else {
      _debounce = Timer(const Duration(milliseconds: 280), _load);
    }
  }

  void _beginReading(_Json row) {
    _readerMailbox = '';
    _translation = null;
    _translationError = null;
    _translating = false;
    _reading = row;
    _reminded = _showReminders;
    _showReactions = _loadingReactions = false;
    _reactionLoadFailed = _reactionUnconfirmed = false;
    _reactionCounts.clear();
    _readerBusy = true;
    _readerFailed = false;
  }

  Future<void> _open(_Json row) async {
    _keyboardId = row['id'] as String;
    final ticket = ++_readerID;
    setState(() => _beginReading(row));
    try {
      final data = await widget.session.getJson('mail/overview',
          query: {..._scope, 'messageId': row['id'] as String});
      if (!mounted || ticket != _readerID) return;
      if (data is! _Json) throw const FormatException();
      _validate(data);
      final details = data['selectedMessage'];
      if (details is! _Json || details['id'] != row['id'])
        throw const FormatException();
      _readerMailbox = _field(data, 'mailboxAddress');
      _reading = Map<String, dynamic>.of(details);
      _canSend = data['actor']['canSend'] == true;
    } catch (_) {
      if (mounted && ticket == _readerID) _readerFailed = true;
    } finally {
      if (mounted && ticket == _readerID)
        setState(() {
          _readerBusy = false;
        });
    }
  }

  void _back() {
    if (_writing || _sending || _picking) return;
    setState(() {
      if (_setup) {
        _setup = false;
        _resume();
      } else if (_composing) {
        _composing = false;
      } else if (_reading != null) {
        _readerID++;
        _reading = null;
        _listFocus.requestFocus();
      } else if (_showReminders) {
        _showReminders = false;
      } else {
        _selected.clear();
      }
    });
  }

  Future<void> _act(String action, Iterable<String> ids, {String? to}) async {
    if (action == "move" && (to == null || !_moveTargets.containsKey(to)))
      return;
    if (!_active || _writing || _composing) return;
    final targets = ids.toList();
    final account = _account;
    final folder = _folder;
    ++_generation;
    setState(() {
      _writing = true;
      _loading = false;
    });
    try {
      for (final id in targets) {
        if (!mounted || account != _account || folder != _folder) return;
        if (id.isEmpty || id.contains('/') || id == '.' || id == '..')
          throw const FormatException();
        final receipt =
            await widget.session.postJson('mail/message/$id/action', {
          'action': action,
          'mailboxUser': account,
          if (action == 'move') 'targetMailboxId': to
        });
        if (receipt is! _Json || receipt['ok'] != true) {
          throw const FormatException();
        }
        if (!mounted || account != _account || folder != _folder) return;
        _selected.remove(id);
        if (const {'archive', 'trash', 'move', 'junk', 'ham', 'restore'}
            .contains(action)) {
          _messages.removeWhere((row) => row['id'] == id);
          if (_reading?['id'] == id) {
            _readerID++;
            _reading = null;
          }
        } else {
          final field =
              ['flag', 'unflag'].contains(action) ? 'isFlagged' : 'isRead';
          final value = ['flag', 'read'].contains(action);
          for (final row in _messages.where((m) => m['id'] == id)) {
            row[field] = value;
          }
          if (_reading?['id'] == id) _reading![field] = value;
        }
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('Mail action failed', 'Kunne ikke endre e-posten',
                'No se pudo actualizar el correo'))));
    } finally {
      if (mounted)
        setState(() {
          _retainVisible();
          _writing = false;
        });
    }
  }

  bool get _draftExists =>
      _files.isNotEmpty || _draft.values.any((field) => field.text.isNotEmpty);

  Future<void> _attach() async {
    if (_picking || _sending) return;
    setState(() {
      _picking = true;
    });
    try {
      final file = await openFile();
      if (!mounted || file == null || !_composing) return;
      final length = await file.length();
      final size =
          _files.fold<int>(0, (sum, item) => sum + (item['size'] as int));
      if (size + length > 25 * 1024 * 1024 * 3 ~/ 4)
        throw const FormatException();
      final bytes = await file.readAsBytes();
      if (!mounted || !_composing || bytes.length != length) return;
      _files.add({
        'name': file.name,
        'size': bytes.length,
        'type': file.mimeType ?? 'application/octet-stream',
        'contentBase64': base64Encode(bytes)
      });
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr(
                'Cannot attach file. Check its size.',
                'Kan ikke legge ved filen. Sjekk størrelsen.',
                'No se pudo adjuntar. Comprueba el tamaño.'))));
    } finally {
      if (mounted)
        setState(() {
          _picking = false;
        });
    }
  }

  Future<void> _saveAttachment(String id, _Json file) async {
    if (_saving || _reading?['id'] != id) return;
    final ticket = _readerID;
    final blob = _field(file, 'blobId');
    final name =
        _field(file, 'name').replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    setState(() {
      _saving = true;
    });
    try {
      if ([id, _account, blob, name]
          .any((s) => s.isEmpty || s == '.' || s == '..' || s.contains('/')))
        throw const FormatException();
      final result = await widget.session.getJson('mail/message/$id/reputation',
          query: {'mailboxUser': _account});
      if (!mounted || ticket != _readerID) return;
      if (result is! _Json || result['messageId'] != id)
        throw const FormatException();
      final reputation = _rows(result['attachments'])
          .where((a) => a['blobId'] == blob)
          .firstOrNull?['reputation'];
      if (reputation is! Map ||
          reputation['provider'] != 'virustotal' ||
          reputation['status'] != 'known' ||
          reputation['flagged'] != 0) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr(
                'Attachment did not pass safety checks.',
                'Vedlegget besto ikke sikkerhetssjekken.',
                'El adjunto no pasó los controles de seguridad.'))));
        return;
      }
      final target = await getSaveLocation(suggestedName: name);
      if (!mounted || target == null || ticket != _readerID) return;
      final bytes =
          await widget.session.getBytes('mail/blob/$_account/$blob/$name');
      if (!mounted || ticket != _readerID) return;
      await XFile.fromData(bytes, name: name).saveTo(target.path);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr(
                'Cannot save attachment',
                'Kunne ikke lagre vedlegget',
                'No se pudo guardar el adjunto'))));
    } finally {
      if (mounted)
        setState(() {
          _saving = false;
        });
    }
  }

  void _clearDraft() {
    _files.clear();
    for (final field in _draft.values) {
      field.clear();
    }
    _keys.clear();
    _uncertain = false;
  }

  void _compose({bool reply = false, bool forward = false, bool all = false}) {
    if (_setup || !_active || !_canSend || _sending || _writing || _composing)
      return;
    final row = _reading;
    if (row != null && (reply || forward)) {
      if (_draftExists) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('Finish your draft first',
                'Fullfør utkastet først', 'Termina primero tu borrador'))));
        return;
      }
      final to = _address(row, 'replyTo');
      if (reply)
        _draft['to']!.text = all
            ? _replyAll(row, _readerMailbox)
            : to.isEmpty
                ? _address(row, 'from')
                : to;
      final prefix = reply ? 'Re:' : 'Fwd:';
      final subject = _subject(row);
      _draft['subject']!.text =
          subject.toLowerCase().startsWith(prefix.toLowerCase())
              ? subject
              : '$prefix $subject';
      _draft['textBody']!.text =
          '\n\n${_body(row).split("\n").map((s) => "> $s").join("\n")}';
    }
    setState(() {
      _composing = true;
    });
  }

  Future<void> _send() async {
    if (!_active ||
        _sending ||
        _picking ||
        !_composing ||
        !_canSend ||
        _account.isEmpty) return;
    final fields = _draft.map((key, value) => MapEntry(key, value.text.trim()));
    if (fields['to']!.isEmpty ||
        (fields['subject']!.isEmpty &&
            fields['textBody']!.isEmpty &&
            _files.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr(
              'Add a recipient and a subject or message',
              'Legg til en mottaker og et emne eller en melding',
              'Añade destinatario y asunto o mensaje'))));
      return;
    }
    final body = <String, dynamic>{
      'mailboxUser': _account,
      ...fields,
      'attachments': [
        for (final file in _files)
          {
            'name': file['name'],
            'type': file['type'],
            'contentBase64': file['contentBase64'],
          }
      ]
    };
    final bytes = utf8.encode(jsonEncode(body));
    if (bytes.length > 25 * 1024 * 1024) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Message too large', 'Meldingen er for stor',
              'Mensaje demasiado grande'))));
      return;
    }
    final fingerprint = sha256.convert(bytes).toString();
    final key = _keys.putIfAbsent(fingerprint, () {
      final random = Random.secure();
      return base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    });
    setState(() {
      _sending = true;
    });
    try {
      final receipt =
          await widget.session.postJson('mail/send', body, idempotencyKey: key);
      if (!mounted) return;
      // SMTP can succeed even if filing a Sent copy fails. Its IDs are optional.
      if (receipt is! _Json ||
          receipt['ok'] != true ||
          receipt['mailboxUser'] != body['mailboxUser']) {
        throw const FormatException();
      }
      _clearDraft();
      setState(() {
        _composing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Sent', 'Sendt', 'Enviado'))));
      if (_reading == null) _load(quiet: true);
    } catch (_) {
      if (mounted)
        setState(() {
          _uncertain = true;
        });
    } finally {
      if (mounted)
        setState(() {
          _sending = false;
        });
    }
  }

  IconButton _icon(IconData icon, String label, VoidCallback? action) =>
      IconButton(
          icon: DesktopIcon(icon, style: SymbolStyle.sidebar, size: 18),
          tooltip: label,
          onPressed: action,
          visualDensity: VisualDensity.compact);

  String _stamp(_Json row) {
    final time = (DateTime.tryParse(_field(row, 'receivedAt')) ??
            DateTime.tryParse(_field(row, 'sentAt')))
        ?.toLocal();
    if (time == null)
      return tr('No timestamp', 'Ingen tidsangivelse', 'Sin fecha');
    final locale = MaterialLocalizations.of(context);
    final clock = locale.formatTimeOfDay(TimeOfDay.fromDateTime(time));
    return '${locale.formatShortDate(time)} $clock';
  }

  Widget _error(VoidCallback retry) => Center(
      child: TextButton.icon(
          icon: const DesktopIcon(Icons.refresh),
          onPressed: retry,
          label: Text(tr(
              'Could not load mail. Retry',
              'Kunne ikke laste e-post. Prøv igjen',
              'No se pudo cargar el correo. Reintentar'))));

  void _toggleSearch() {
    if (_setup ||
        !_active ||
        _writing ||
        _account.isEmpty ||
        _composing ||
        _showReminders ||
        _reading != null) return;
    if (_showSearch) {
      _search.clear();
      if (_query.isNotEmpty) _reset();
    } else {
      _searchFocus.requestFocus();
    }
    setState(() {
      _showSearch = !_showSearch;
    });
  }

  // MainFlutterWindow.swift draws 15r SF Symbols onto an 18pt canvas.
  // Keep the native bitmap at its original scale inside the 24pt target.
  double get _mailSymbolSide =>
      Theme.of(context).platform == TargetPlatform.macOS ? 18 : 15;

  Widget _folderMenu() => PopupMenuButton<(bool, String)>(
        child: SizedBox.square(
            dimension: 24,
            child: Center(
                child: DesktopIcon(Icons.view_sidebar_outlined,
                    style: SymbolStyle.sidebar, size: _mailSymbolSide))),
        tooltip: tr('Mailboxes', 'Postkasser', 'Buzones'),
        enabled: !_writing && (_folders.isNotEmpty || _accounts.isNotEmpty),
        itemBuilder: (context) => [
          if (_accounts.length > 1) ...[
            for (final account in _accounts)
              CheckedPopupMenuItem(
                  value: (true, _field(account, 'id')),
                  checked: account['id'] == _account,
                  child: Text(_field(account, 'address').isEmpty
                      ? _field(account, 'id')
                      : _field(account, 'address'))),
            const PopupMenuDivider(),
          ],
          for (final folder in _folders)
            CheckedPopupMenuItem(
                value: (false, _field(folder, 'id')),
                checked: folder['id'] == _folder,
                child: Text(_field(folder, 'name'))),
          if (_account.isNotEmpty) ...[
            const PopupMenuDivider(),
            PopupMenuItem(
                value: (false, ''),
                child: Row(children: [
                  const DesktopIcon(Icons.settings_outlined, size: 18),
                  const SizedBox(width: 10),
                  Text(tr(
                      'Mail setup', 'E-postoppsett', 'Configuración de correo'))
                ]))
          ]
        ],
        onSelected: (entry) {
          if (!mounted || _writing) return;
          if (!entry.$1 && entry.$2.isEmpty) {
            setState(() => _setup = true);
            return;
          }
          if (entry.$1) {
            if (entry.$2 == _account) return;
            if (_draftExists) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(tr(
                      'Finish or discard your draft before switching accounts.',
                      'Fullfør eller forkast utkastet før du bytter konto.',
                      'Termina o descarta el borrador antes de cambiar de cuenta.'))));
              _compose();
              return;
            }
            _reset(account: entry.$2);
          } else if (entry.$2 != _folder) {
            _reset(folder: entry.$2);
          }
        },
      );

  // 135-MailNativePanel parts 01 and 03 use a 15pt symbol in a 24pt target.
  Widget _mailIcon(IconData icon, String label, VoidCallback? action) =>
      SizedBox.square(
          dimension: 24,
          child: IconButton(
              tooltip: label,
              padding: EdgeInsets.zero,
              icon: DesktopIcon(icon,
                  style: SymbolStyle.sidebar, size: _mailSymbolSide),
              onPressed: action));

  Widget _selectionActions(List<_Json> visible) {
    return Row(spacing: 6, children: [
      _mailIcon(
          Icons.select_all,
          tr('Select all visible', 'Velg alle synlige', 'Seleccionar visibles'),
          _writing
              ? null
              : () => setState(() {
                    _selected
                      ..clear()
                      ..addAll(visible.map((m) => m['id'] as String));
                  })),
      _mailIcon(
          Icons.cancel_outlined,
          tr('Clear selection', 'Fjern utvalg', 'Quitar selección'),
          _writing ? null : _back),
      const Spacer(),
      _mailIcon(Icons.archive_outlined, tr('Archive', 'Arkiver', 'Archivar'),
          _writing ? null : () => _act('archive', _selected)),
      _mailIcon(
          Icons.mark_email_read_outlined,
          tr('Mark read', 'Merk som lest', 'Marcar como leído'),
          _writing ? null : () => _act('read', _selected)),
      _mailIcon(
          Icons.mark_email_unread_outlined,
          tr('Mark unread', 'Merk som ulest', 'Marcar como no leído'),
          _writing ? null : () => _act('unread', _selected)),
      _moreActions(_selected.toList(), busy: _writing, selection: true),
      _mailIcon(
          Icons.delete_outline,
          tr('Move to trash', 'Flytt til papirkurv', 'Mover a la papelera'),
          _writing ? null : () => _act('trash', _selected)),
    ]);
  }

  Widget _toolbar() {
    final box = _folders.where((f) => f['id'] == _folder).firstOrNull;
    final label = box == null || box['role'] == 'inbox'
        ? tr('Inbox', 'Innboks', 'Recibidos')
        : _field(box, 'name');
    final filters = [
      tr('All', 'Alle', 'Todos'),
      tr('Unread', 'Ulest', 'No leídos'),
      tr('Starred', 'Stjernemerket', 'Destacados')
    ];
    void applyFilter(_Filter value) {
      if (_filter == value) return;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      setState(() {
        _filter = value;
        _retainVisible();
      });
    }

    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(spacing: 8, children: [
          _folderMenu(),
          Expanded(child: LayoutBuilder(builder: (context, constraints) {
            final theme = DesktopTheme.of(context);
            final caption =
                TextStyle(fontSize: 11, color: theme.text, letterSpacing: 0);
            final heading =
                caption.copyWith(fontSize: 13, fontWeight: FontWeight.w600);
            double measure(String text, TextStyle style) {
              final painter = TextPainter(
                  text: TextSpan(text: text, style: style),
                  textScaler: MediaQuery.textScalerOf(context),
                  textDirection: Directionality.of(context))
                ..layout();
              final width = painter.width.ceilToDouble();
              painter.dispose();
              return width;
            }

            final segment =
                filters.map((text) => measure(text, caption)).reduce(max) + 12;
            final width = segment * filters.length;
            if (width > constraints.maxWidth) {
              return Row(children: [
                Expanded(
                    child: Tooltip(
                        message: _account,
                        child: Text(label,
                            style: heading,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis))),
                PopupMenuButton<_Filter>(
                  tooltip: tr('Filter', 'Filtrer', 'Filtrar'),
                  icon: DesktopIcon(_filter == _Filter.all
                      ? Icons.filter_list
                      : _filter == _Filter.unread
                          ? Icons.mark_email_unread_outlined
                          : Icons.star),
                  onSelected: applyFilter,
                  itemBuilder: (context) => [
                    for (final value in _Filter.values)
                      CheckedPopupMenuItem(
                          value: value,
                          checked: _filter == value,
                          child: Text(filters[value.index]))
                  ],
                )
              ]);
            }
            return Row(children: [
              if (measure(label, heading) + 12 + width <= constraints.maxWidth)
                Flexible(
                    child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Tooltip(
                            message: _account,
                            child: Text(label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: heading)))),
              DecoratedBox(
                  decoration: BoxDecoration(
                      color: theme.surfaceStrong,
                      borderRadius: BorderRadius.circular(5)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final value in _Filter.values)
                      Semantics(
                          selected: value == _filter,
                          child: SizedBox(
                              width: segment,
                              child: TextButton(
                                  style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 18),
                                      padding: EdgeInsets.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      foregroundColor: theme.text,
                                      backgroundColor: value == _filter
                                          ? theme.text.withValues(alpha: 0.24)
                                          : Colors.transparent,
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(5))),
                                  onPressed: () => applyFilter(value),
                                  child: Text(filters[value.index],
                                      style: caption, maxLines: 1))))
                  ]))
            ]);
          })),
          _mailIcon(
              Icons.notifications_none,
              tr('Reminders', 'Påminnelser', 'Recordatorios'),
              _folder.isEmpty || _writing
                  ? null
                  : () => setState(() {
                        _showReminders = true;
                      })),
          _mailIcon(
              Icons.search,
              _showSearch
                  ? tr('Close search', 'Lukk søk', 'Cerrar búsqueda')
                  : tr('Search mail', 'Søk i e-post', 'Buscar correo'),
              _folder.isEmpty || _writing ? null : _toggleSearch),
          _mailIcon(
              Icons.edit_square,
              tr('Compose', 'Skriv e-post', 'Redactar'),
              _canSend && !_writing ? _compose : null),
          PopupMenuButton<bool>(
            enabled: !_writing && _account.isNotEmpty,
            tooltip: tr('More', 'Mer', 'Más'),
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: true,
                  child: Text(tr('Setup', 'Oppsett', 'Configuración')))
            ],
            onSelected: (_) {
              if (mounted && !_writing) setState(() => _setup = true);
            },
            child: SizedBox.square(
                dimension: 24,
                child: Center(
                    child: DesktopIcon(Icons.more_horiz_rounded,
                        size: _mailSymbolSide,
                        style: SymbolStyle.sidebar,
                        color: DesktopTheme.of(context).accent))),
          ),
        ]));
  }

  void _select(String id) {
    if (_writing) return;
    setState(() {
      _keyboardId = id;
      _listFocus.requestFocus();
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  Widget _row(_Json row) {
    final id = row['id'] as String;
    final unread = row['isRead'] != true;
    final starred = row['isFlagged'] == true;
    final from = _rows(row['from']).firstOrNull;
    final name = from == null ? '' : _field(from, 'name').trim();
    final email = from == null ? '' : _field(from, 'email');
    final sender = name.isEmpty
        ? email
        : email.isEmpty
            ? name
            : '$name <$email>';
    final theme = DesktopTheme.of(context);
    final checked = _selected.contains(id);
    final content = Column(
        spacing: 2,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: 6,
              children: [
                Flexible(
                    child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                      Flexible(
                          child: Text(
                              sender.isEmpty
                                  ? tr('Unknown sender', 'Ukjent avsender',
                                      'Remitente desconocido')
                                  : sender,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13,
                                  height: 16 / 13,
                                  letterSpacing: 0,
                                  fontWeight: unread
                                      ? FontWeight.bold
                                      : FontWeight.w500))),
                      if (row['hasAttachment'] == true ||
                          _rows(row['attachments']).isNotEmpty)
                        DesktopIcon(Icons.attach_file,
                            size: 13,
                            semanticLabel: tr(
                                'Attachments', 'Vedlegg', 'Archivos adjuntos')),
                      if (starred)
                        DesktopIcon(Icons.star,
                            size: 13,
                            color: theme.accent,
                            semanticLabel:
                                tr('Starred', 'Stjernemerket', 'Destacados')),
                    ])),
                ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 165),
                    child: Text(_stamp(row),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11,
                            height: 13 / 11,
                            letterSpacing: 0,
                            color: DesktopTheme.of(context).textMuted))),
              ]),
          Text(_subject(row),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13,
                  height: 16 / 13,
                  letterSpacing: 0,
                  fontWeight: unread ? FontWeight.w600 : FontWeight.normal)),
          if (_field(row, 'preview').isNotEmpty)
            Text(_field(row, 'preview'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    height: 15 / 12,
                    letterSpacing: 0,
                    color: theme.textMuted)),
        ]);
    return Material(
        key: ValueKey(id),
        color: _selected.contains(id) ||
                (_listFocus.hasPrimaryFocus && id == _keyboardId)
            ? DesktopTheme.of(context).accentSoft
            : Colors.transparent,
        child: InkWell(
            onTap: _writing
                ? null
                : () {
                    if (_selected.isEmpty) {
                      _open(row);
                    } else {
                      _select(id);
                    }
                  },
            onSecondaryTapDown: _writing
                ? null
                : (details) => _contextActions(row, details.globalPosition),
            onLongPress: () => _select(id),
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                child: Row(children: [
                  Semantics(
                      checked: checked,
                      child: SizedBox.square(
                          dimension: 24,
                          child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: checked
                                  ? tr('Deselect message', 'Fjern meldingsvalg',
                                      'Deseleccionar mensaje')
                                  : tr('Select message', 'Velg melding',
                                      'Seleccionar mensaje'),
                              icon: DesktopIcon(
                                  checked
                                      ? Icons.check_box
                                      : Icons.check_box_outline_blank,
                                  style: SymbolStyle.sidebar,
                                  size: _mailSymbolSide,
                                  color: checked
                                      ? theme.accent
                                      : theme.textTertiary),
                              onPressed: _writing ? null : () => _select(id)))),
                  const SizedBox(width: 6),
                  Expanded(
                      child: Semantics(
                          value: unread
                              ? tr('Unread', 'Ulest', 'No leído')
                              : tr('Read', 'Lest', 'Leído'),
                          child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                    padding:
                                        const EdgeInsets.only(top: 5, right: 7),
                                    child: SizedBox.square(
                                        dimension: 7,
                                        child: DecoratedBox(
                                            decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: unread
                                                    ? theme.accent
                                                    : Colors.transparent)))),
                                Expanded(child: content),
                              ]))),
                ]))));
  }

  List<_Json> get _visibleRows => _messages
      .where((m) => switch (_filter) {
            _Filter.all => true,
            _Filter.unread => m['isRead'] != true,
            _Filter.starred => m['isFlagged'] == true,
          })
      .toList();

  void _retainVisible() {
    final ids = _visibleRows.map((row) => row['id']).toSet();
    _selected.retainAll(ids);
    if (!ids.contains(_keyboardId)) _keyboardId = null;
  }

  // Swift 135 Part03 keeps keyboard position separate from bulk selection.
  KeyEventResult _listKey(FocusNode node, KeyEvent event) {
    if (!node.hasPrimaryFocus ||
        !_active ||
        !_foreground ||
        _writing ||
        _setup ||
        _reading != null ||
        _composing ||
        _showReminders ||
        event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isAltPressed || keyboard.isShiftPressed)
      return KeyEventResult.ignored;
    final rows = _visibleRows;
    if (rows.isEmpty) return KeyEventResult.ignored;
    if (keyboard.isControlPressed || keyboard.isMetaPressed) {
      if (key != LogicalKeyboardKey.keyA) return KeyEventResult.ignored;
      setState(() {
        _selected
          ..clear()
          ..addAll(rows.map((r) => r['id'] as String));
      });
      return KeyEventResult.handled;
    }
    final index = rows.indexWhere((r) => r['id'] == _keyboardId);
    final down = key == LogicalKeyboardKey.arrowDown;
    if (down || key == LogicalKeyboardKey.arrowUp) {
      final last = rows.length - 1;
      final next = index < 0
          ? (down ? 0 : last)
          : (index + (down ? 1 : -1)).clamp(0, last);
      setState(() => _keyboardId = rows[next]['id'] as String);
      if (index < 0 && _scroll.hasClients)
        _scroll.jumpTo(down ? 0 : _scroll.position.maxScrollExtent);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = GlobalObjectKey(rows[next]).currentContext;
        if (mounted && target != null && _listFocus.hasPrimaryFocus) {
          Scrollable.ensureVisible(target,
              alignmentPolicy: down
                  ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
                  : ScrollPositionAlignmentPolicy.keepVisibleAtStart);
        }
      });
      return KeyEventResult.handled;
    }
    if (index < 0 || event is KeyRepeatEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.space) {
      _select(_keyboardId!);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _open(rows[index]);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _inbox() {
    final rows = _visibleRows;
    return Column(children: [
      _toolbar(),
      const SizedBox(height: 6),
      if (_showSearch)
        TextField(
          controller: _search,
          focusNode: _searchFocus,
          maxLength: 200,
          enabled: !_writing,
          style:
              const TextStyle(fontSize: 13, height: 16 / 13, letterSpacing: 0),
          cursorHeight: 16,
          cursorWidth: 1,
          cursorColor: DesktopTheme.of(context).text,
          decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: DesktopTheme.of(context).field,
              border: InputBorder.none,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              hintText: tr('Search mail', 'Søk i e-post', 'Buscar correo'),
              hintStyle: TextStyle(
                  fontSize: 13,
                  height: 16 / 13,
                  letterSpacing: 0,
                  color: DesktopTheme.of(context).textSoft),
              counterText: '',
              suffixIconConstraints:
                  const BoxConstraints.tightFor(width: 20, height: 20),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: tr('Clear', 'Tøm', 'Borrar'),
                      icon: const DesktopIcon(Icons.clear, size: 13),
                      onPressed: _writing
                          ? null
                          : () {
                              _search.clear();
                              _reset();
                              _searchFocus.requestFocus();
                            })),
          onChanged: (value) => _reset(query: value),
          onSubmitted: (value) {
            _debounce?.cancel();
            if (value.trim() == _query) _load();
          },
        ),
      if (_showSearch) const SizedBox(height: 4),
      if (_selected.isNotEmpty) ...[
        _selectionActions(rows),
        const SizedBox(height: 4),
      ],
      if ((_loading && rows.isNotEmpty) || _writing)
        const LinearProgressIndicator(minHeight: 2)
      else
        const Divider(height: 1),
      const SizedBox(height: 4),
      if (_failed)
        _error(() => _load(messageId: _retryMessageId, older: _failedOlder)),
      Expanded(
          child: Stack(fit: StackFit.expand, children: [
        ListView.separated(
            controller: _scroll,
            itemCount: rows.length +
                (rows.isNotEmpty && _cursor.isNotEmpty && !_failed ? 1 : 0),
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, index) => index == rows.length
                ? Center(child: _olderButton())
                : KeyedSubtree(
                    key: GlobalObjectKey(rows[index]),
                    child: _row(rows[index]))),
        if (rows.isEmpty && !_failed)
          Center(
              child: _loading
                  ? SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          semanticsLabel: _query.isEmpty
                              ? tr('Loading mail', 'Laster e-post',
                                  'Cargando correo')
                              : tr('Searching mail', 'Søker i e-post',
                                  'Buscando correo')))
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                          const ExcludeSemantics(
                              child: DesktopIcon(Icons.inbox_outlined,
                                  size: 18, style: SymbolStyle.mailEmpty)),
                          Text(
                              _query.isEmpty && _filter == _Filter.all
                                  ? tr('No messages', 'Ingen meldinger',
                                      'Sin mensajes')
                                  : tr('No matching mail', 'Ingen treff',
                                      'Sin resultados'),
                              style: TextStyle(
                                  fontSize: 13,
                                  letterSpacing: 0,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant))
                        ])),
        if (rows.isEmpty && !_failed && _cursor.isNotEmpty)
          Align(alignment: Alignment.bottomCenter, child: _olderButton())
      ])),
    ]);
  }

  Widget _olderButton() => TextButton(
      onPressed: _loading || _writing ? null : () => _load(older: true),
      child: Text(tr('Load older messages', 'Last inn eldre meldinger',
          'Cargar mensajes anteriores')));

  final _sentReactions = <String>{};
  final _reactionCounts = <String, int>{};
  bool _showReactions = false, _loadingReactions = false;
  bool _reactionLoadFailed = false, _reactionUnconfirmed = false;
  bool _setup = false;
  bool _reminded = false, _showReminders = false;

  Future<void> _addReminder(String id) async {
    if (_writing || !_active || _reading?['id'] != id || _reminded) return;
    final ticket = _readerID;
    setState(() {
      _writing = true;
    });
    try {
      final response = await widget.session.postJson('mail/reminders', {
        'mailboxUser': _account,
        'messageId': id,
      });
      if (!mounted || ticket != _readerID) return;
      final reminder = response is _Json ? response['reminder'] : null;
      if (reminder is! _Json ||
          _reminderId(reminder) == null ||
          reminder['messageId'] != id) {
        throw const FormatException();
      }
      _reminded = true;
    } catch (_) {
      if (mounted && ticket == _readerID) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr(
                'Could not add reminder',
                'Kunne ikke legge til påminnelse',
                'No se pudo añadir el recordatorio'))));
      }
    } finally {
      if (mounted)
        setState(() {
          _retainVisible();
          _writing = false;
        });
    }
  }

  bool _validReactionTarget(String id) =>
      _active &&
      _reading?['id'] == id &&
      _reactionDestination(_reading!).isNotEmpty &&
      !_readerFailed &&
      !_readerBusy &&
      !_composing &&
      !_writing &&
      _canSend &&
      _account.isNotEmpty &&
      id.isNotEmpty &&
      id != '.' &&
      id != '..' &&
      !id.contains('/') &&
      utf8.encode(id).length <= 512;

  String _keyFor(String id, String emoji) =>
      _reactionKey(widget.session.userId, _account, id, emoji);

  Future<void> _loadReactions(String id) async {
    if (!_validReactionTarget(id) || _loadingReactions) return;
    final ticket = _readerID;
    setState(() {
      _showReactions = true;
      _loadingReactions = true;
      _reactionLoadFailed = false;
    });
    try {
      final result = await widget.session.getJson('mail/message/$id/reactions',
          query: {'mailboxUser': _account});
      if (!mounted || ticket != _readerID) return;
      if (result is! _Json ||
          result['mine'] is! List ||
          result['counts'] is! Map) {
        throw const FormatException();
      }
      _reactionCounts.clear();
      for (final emoji in _emojis) {
        if ((result['mine'] as List).contains(emoji)) {
          _sentReactions.add(_keyFor(id, emoji));
        }
        final count = result['counts'][emoji];
        if (count is int && count > 0) _reactionCounts[emoji] = count;
      }
    } catch (_) {
      if (mounted && ticket == _readerID) _reactionLoadFailed = true;
    } finally {
      if (mounted && ticket == _readerID)
        setState(() {
          _loadingReactions = false;
        });
    }
  }

  Future<void> _sendReaction(String id, String emoji) async {
    if (!_validReactionTarget(id) ||
        !_emojis.contains(emoji) ||
        !_showReactions ||
        _loadingReactions ||
        _reactionLoadFailed) return;
    final key = _keyFor(id, emoji);
    if (_sentReactions.contains(key)) return;
    final ticket = _readerID;
    setState(() {
      _writing = true;
      _reactionUnconfirmed = false;
    });
    try {
      final receipt = await widget.session.postJson(
          'mail/message/$id/reactions',
          {'mailboxUser': _account, 'emoji': emoji},
          idempotencyKey: key);
      if (!mounted || ticket != _readerID) return;
      if (receipt is! _Json ||
          receipt['ok'] != true ||
          receipt['sent'] != true ||
          receipt['emoji'] != emoji) throw const FormatException();
      _sentReactions.add(key);
      _reactionCounts[emoji] = (_reactionCounts[emoji] ?? 0) + 1;
    } catch (_) {
      if (mounted && ticket == _readerID) _reactionUnconfirmed = true;
    } finally {
      if (mounted)
        setState(() {
          _retainVisible();
          _writing = false;
        });
    }
  }

  Widget _reactionPicker(String id, String destination) {
    if (_loadingReactions) return const LinearProgressIndicator(minHeight: 2);
    if (_reactionLoadFailed) return _error(() => _loadReactions(id));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr(
          'Choosing an emoji sends an email reply to $destination.',
          'Velger du en emoji, sendes et e-postsvar til $destination.',
          'Al elegir un emoji se envía una respuesta por correo a $destination.')),
      Wrap(children: [
        for (final emoji in _emojis)
          TextButton(
            key: ValueKey('reaction-$emoji'),
            onPressed: !_validReactionTarget(id) ||
                    _sentReactions.contains(_keyFor(id, emoji))
                ? null
                : () => _sendReaction(id, emoji),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(emoji, style: const TextStyle(fontSize: 18)),
              if (_reactionCounts.containsKey(emoji))
                Text(' ${_reactionCounts[emoji]}'),
              if (_sentReactions.contains(_keyFor(id, emoji)))
                const DesktopIcon(Icons.check, size: 14),
            ]),
          ),
      ]),
      if (_reactionUnconfirmed)
        Text(
            tr(
                'Reply not confirmed. Check Sent before retrying.',
                'Svar ikke bekreftet. Sjekk Sendt før nytt forsøk.',
                'Respuesta sin confirmar. Revisa Enviados antes de reintentar.'),
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ]);
  }

  // Mirror the reaction handler's first Message-ID and single reply target.
  // The server loads the original again and supplies the actual recipient.
  String _reactionDestination(_Json row) {
    final ids = row['messageId'];
    if (ids is! List || ids.isEmpty || ids.first is! String) return '';
    final raw = ids.first as String;
    if (raw.contains(RegExp(r'[\r\n]'))) return '';
    if (!RegExp(r'^(?:<[^\s<>]+>|[^\s<>]+)$').hasMatch(raw.trim())) return '';
    final reply = row['replyTo'];
    final recipients = reply is List && reply.isNotEmpty ? reply : row['from'];
    if (recipients is! List || recipients.isEmpty) return '';
    final first = recipients.first;
    if (first is! _Json) return '';
    final destination = _field(first, 'email');
    return destination.contains(RegExp(r'[\r\n]')) ? '' : destination;
  }

  Future<void> _translate(String id, String language, int ticket) async {
    if (!mounted ||
        ticket != _readerID ||
        !_active ||
        _translating ||
        _reading?['id'] != id ||
        _account.isEmpty ||
        id.isEmpty ||
        id == '.' ||
        id == '..' ||
        id.contains('/') ||
        utf8.encode(id).length > 512) return;
    final session = widget.session;
    final account = _account;
    bool current() =>
        mounted &&
        ticket == _readerID &&
        account == _account &&
        session == widget.session;
    setState(() {
      _translating = true;
      _translationError = null;
    });
    try {
      final data = await session.postJson('mail/message/$id/translate',
          {'mailboxUser': account, 'language': language});
      if (!current()) return;
      if (data is! _Json || _field(data, 'translated').isEmpty) {
        throw const FormatException();
      }
      _translation = _field(data, 'translated');
    } catch (error) {
      if (current())
        _translationError = error is SessionFailure ? error.status : 0;
    } finally {
      if (current()) setState(() => _translating = false);
    }
  }

  Widget _reader(_Json row) {
    final ticket = _readerID;
    final destination = _reactionDestination(row);
    final canReact = _canSend && destination.isNotEmpty;
    final busy = _readerBusy || _readerFailed || _writing;
    final id = row['id'] as String;
    final read = row['isRead'] == true;
    final all = _replyAll(row, _readerMailbox);
    final reply = _address(row, 'replyTo');
    final direct = reply.isEmpty ? _address(row, 'from') : reply;
    Widget action(IconData icon, String label, VoidCallback? tap) => SizedBox(
        width: 34,
        child: IconButton(
            padding: EdgeInsets.zero,
            icon: DesktopIcon(icon, style: SymbolStyle.sidebar, size: 18),
            tooltip: label,
            onPressed: tap,
            visualDensity: VisualDensity.compact));
    return Column(children: [
      Row(children: [
        action(Icons.arrow_back, tr('Back', 'Tilbake', 'Volver'),
            _writing ? null : _back),
        const Spacer(),
        _moreActions([id], busy: busy, row: row),
        action(Icons.archive_outlined, tr('Archive', 'Arkiver', 'Archivar'),
            busy ? null : () => _act('archive', [id])),
        action(
            Icons.delete_outline,
            tr('Move to trash', 'Flytt til papirkurv', 'Mover a la papelera'),
            busy ? null : () => _act('trash', [id])),
        action(
            read
                ? Icons.mark_email_unread_outlined
                : Icons.mark_email_read_outlined,
            read
                ? tr('Mark unread', 'Merk som ulest', 'Marcar como no leído')
                : tr('Mark read', 'Merk som lest', 'Marcar como leído'),
            busy ? null : () => _act(read ? 'unread' : 'read', [id])),
        action(Icons.reply, tr('Reply', 'Svar', 'Responder'),
            busy || !_canSend ? null : () => _compose(reply: true)),
        if (all.isNotEmpty && all.toLowerCase() != direct.toLowerCase())
          action(
              Icons.reply_all,
              tr('Reply all', 'Svar alle', 'Responder a todos'),
              busy || !_canSend
                  ? null
                  : () => _compose(reply: true, all: true)),
        action(Icons.forward, tr('Forward', 'Videresend', 'Reenviar'),
            busy || !_canSend ? null : () => _compose(forward: true)),
      ]),
      if (_readerBusy || _writing) const LinearProgressIndicator(minHeight: 2),
      if (_readerFailed) _error(() => _open(row)),
      Expanded(
          child: ListView(
              key: ValueKey(id),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
            SelectableText(_subject(row),
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            SelectableText(_address(row, 'from', name: true),
                style: Theme.of(context).textTheme.titleMedium),
            SelectableText([_address(row, 'from'), _stamp(row)]
                .where((s) => s.isNotEmpty)
                .join(' · ')),
            if (_address(row, 'to').isNotEmpty)
              SelectableText(
                  '${tr("To", "Til", "Para")} ${_address(row, "to")}'),
            if (_address(row, 'cc').isNotEmpty)
              SelectableText(
                  '${tr("Cc", "Kopi", "Cc")} ${_address(row, "cc")}'),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (_translating)
                const Padding(
                    padding: EdgeInsets.all(10),
                    child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2)))
              else if (_translation != null)
                TextButton(
                    onPressed: () => setState(() => _translation = null),
                    child: Text(
                        tr('Show original', 'Vis original', 'Ver original')))
              else if (!busy && _body(row).trim().isNotEmpty)
                PopupMenuButton<String>(
                    position: PopupMenuPosition.under,
                    offset: const Offset(0, 5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant),
                    ),
                    icon: const DesktopIcon(Icons.translate),
                    tooltip: tr('Translate with AI', 'Oversett med KI',
                        'Traducir con IA'),
                    onSelected: (language) => _translate(id, language, ticket),
                    itemBuilder: (_) => const [
                          PopupMenuItem(value: 'en', child: Text('English')),
                          PopupMenuItem(value: 'nb', child: Text('Norsk')),
                          PopupMenuItem(value: 'es', child: Text('Español')),
                        ]),
              _icon(
                  _reminded
                      ? Icons.notifications_active
                      : Icons.add_alert_outlined,
                  tr('Add reminder', 'Legg til påminnelse',
                      'Añadir recordatorio'),
                  busy || _reminded ? null : () => _addReminder(id)),
              _icon(
                  Icons.add_reaction_outlined,
                  tr('React by email', 'Svar med emoji',
                      'Reaccionar por correo'),
                  busy || !canReact
                      ? null
                      : () {
                          if (_showReactions) {
                            setState(() {
                              _showReactions = false;
                            });
                          } else {
                            _loadReactions(id);
                          }
                        }),
            ]),
            if (_showReactions && canReact) _reactionPicker(id, destination),
            const Divider(height: 24),
            if (_translationError != null)
              Text(_translationError == 413
                  ? tr(
                      'Message too long to translate.',
                      'Meldingen er for lang til å oversettes.',
                      'Mensaje demasiado largo para traducir.')
                  : tr(
                      'Translation failed. Try again.',
                      'Oversettelsen mislyktes. Prøv igjen.',
                      'La traducción falló. Inténtalo de nuevo.')),
            SelectableText(_translation ?? _body(row)),
            for (final file in _rows(row['attachments']))
              ListTile(
                  leading: const DesktopIcon(Icons.attachment),
                  title: Text(_field(file, 'name')),
                  dense: true,
                  trailing: _icon(
                      Icons.download_outlined,
                      tr('Download', 'Last ned', 'Descargar'),
                      busy || _saving
                          ? null
                          : () => _saveAttachment(id, file))),
          ])),
    ]);
  }

  Widget _editor() {
    final labels = <String, String>{
      'to': tr('To', 'Til', 'Para'),
      'cc': tr('Cc', 'Kopi', 'Cc'),
      'bcc': tr('Bcc', 'Blindkopi', 'Cco'),
      'subject': tr('Subject', 'Emne', 'Asunto'),
      'textBody': tr('Message', 'Melding', 'Mensaje')
    };
    return Column(children: [
      Row(children: [
        _icon(
            Icons.arrow_back,
            tr('Save draft', 'Behold utkast', 'Guardar borrador'),
            _sending ? null : _back),
        Expanded(
            child:
                Text(_account, maxLines: 1, overflow: TextOverflow.ellipsis)),
        _icon(
            Icons.attach_file,
            tr('Attach file', 'Legg ved fil', 'Adjuntar archivo'),
            _sending || _picking ? null : _attach),
        _icon(
            Icons.delete_outline,
            tr('Discard draft', 'Forkast utkast', 'Descartar borrador'),
            _sending || _picking
                ? null
                : () async {
                    final ok = await showDialog<bool>(
                        context: context,
                        builder: (d) => AlertDialog(
                                title: Text(tr(
                                    'Discard draft?',
                                    'Forkaste utkast?',
                                    '¿Descartar borrador?')),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(d, false),
                                      child: Text(MaterialLocalizations.of(d)
                                          .cancelButtonLabel)),
                                  TextButton(
                                      onPressed: () => Navigator.pop(d, true),
                                      child: Text(tr(
                                          'Discard', 'Forkast', 'Descartar'))),
                                ]));
                    if (mounted && ok == true && !_sending) {
                      _clearDraft();
                      _back();
                    }
                  }),
        TextButton.icon(
            onPressed: _sending || _picking || !_canSend ? null : _send,
            icon: const DesktopIcon(Icons.send_outlined, size: 18),
            label: Text(tr('Send', 'Send', 'Enviar'))),
      ]),
      if (_sending) const LinearProgressIndicator(),
      if (_uncertain)
        Text(tr(
            'Delivery not confirmed. Check Sent before retrying.',
            'Sending ikke bekreftet. Sjekk Sendt før nytt forsøk.',
            'Envío sin confirmar. Revisa Enviados antes de reintentar.')),
      Expanded(
          child: ListView(children: [
        for (final file in _files)
          ListTile(
              dense: true,
              title: Text(file['name'] as String),
              trailing: _icon(
                  Icons.close,
                  tr('Remove', 'Fjern', 'Quitar'),
                  _sending
                      ? null
                      : () => setState(() {
                            _files.remove(file);
                          }))),
        for (final field in labels.entries)
          TextField(
              key: ValueKey(field.key),
              controller: _draft[field.key],
              enabled: !_sending,
              maxLines: field.key == 'textBody' ? null : 1,
              minLines: field.key == 'textBody' ? 8 : 1,
              decoration: InputDecoration(
                  labelText: field.value, alignLabelWithHint: true)),
      ])),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          for (final meta in [true, false]) ...{
            SingleActivator(LogicalKeyboardKey.keyF,
                meta: meta, control: !meta): _toggleSearch,
            SingleActivator(LogicalKeyboardKey.keyN,
                meta: meta, control: !meta): _compose,
          },
          SingleActivator(LogicalKeyboardKey.escape): () {
            if (_setup ||
                _composing ||
                _reading != null ||
                _showReminders ||
                _selected.isNotEmpty) {
              _back();
            } else if (_showSearch) {
              _toggleSearch();
            }
          },
        },
        child: Focus(
            focusNode: _listFocus,
            onKeyEvent: _listKey,
            onFocusChange: (_) {
              if (mounted) setState(() {});
            },
            autofocus: true,
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: IndexedStack(
                    index: _setup
                        ? 4
                        : _composing
                            ? 2
                            : _reading != null
                                ? 1
                                : _showReminders
                                    ? 3
                                    : 0,
                    children: [
                      _inbox(),
                      if (_reading != null)
                        _reader(_reading!)
                      else
                        const SizedBox.shrink(),
                      if (_composing) _editor() else const SizedBox.shrink(),
                      if (_showReminders)
                        _Reminders(
                            session: widget.session,
                            mailbox: _account,
                            open: _open,
                            back: _back,
                            tr: tr)
                      else
                        const SizedBox.shrink(),
                      if (_setup)
                        _MailSetup(
                            key: ValueKey(_account),
                            session: widget.session,
                            owner: _account,
                            back: _back,
                            tr: tr,
                            active: () => mounted && _active && _setup)
                    ]))));
  }
}
