import 'dart:math';
import '../session.dart';

typedef Ticket = ({
  String id,
  String subject,
  String? preview,
  String status,
  DateTime updated,
  int? version,
  int? rating
});
typedef TicketMessage = ({String sender, String text, DateTime sent});

String submissionId() {
  final rng = Random.secure();
  final bytes = List.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  return [
    for (var i = 0; i < 16; i++)
      '${const [
        4,
        6,
        8,
        10
      ].contains(i) ? '-' : ''}${bytes[i].toRadixString(16).padLeft(2, '0')}'
  ].join();
}

class SupportClient {
  SupportClient(this.session, this.active);
  final DesktopSession session;
  final bool Function() active;
  final _tickets = <String, Ticket>{};
  static final _uuid = RegExp(r'^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$',
      caseSensitive: false);
  String _id(Object? id) {
    if (id is! String || !_uuid.hasMatch(id)) throw const FormatException();
    return id;
  }

  void _check([Ticket? ticket]) {
    if (!active() ||
        session.userId.isEmpty ||
        ticket != null && _tickets[ticket.id] != ticket)
      throw StateError('Support context changed');
  }

  bool _staff = false;
  bool get staff => _staff;

  Future<List<Ticket>> current({Map<String, String> filters = const {}}) async {
    _check();
    _staff = false;
    _tickets.clear();
    Object? raw;
    try {
      raw = await session.getJson('support/tickets', query: filters);
    } on SessionFailure catch (error) {
      if (error.status != 403) rethrow;
      return list();
    }
    _check();
    if (raw is! Map || raw['isSupport'] is! bool) throw const FormatException();
    if (raw['isSupport'] == false) return list();
    final rows = _decode(raw, true);
    _staff = true;
    return rows;
  }

  Future<List<Ticket>> list() async {
    _staff = false;
    _check();
    _tickets.clear();
    final raw = await session.getJson('support/my-tickets');
    _check();
    return _decode(raw, false);
  }

  List<Ticket> _decode(Object? raw, bool staff) {
    if (raw is! Map ||
        raw['isSupport'] != staff ||
        raw['tickets'] is! List ||
        raw['tickets'].length > 100) throw const FormatException();
    final result = <String, Ticket>{};
    for (final item in raw['tickets']) {
      if (!staff && item['user_id'] != session.userId)
        throw const FormatException();
      final id = _id(item['id']);
      final String subject = item['subject'], status = item['status'];
      if (subject.trim().isEmpty || status.isEmpty || result.containsKey(id))
        throw const FormatException();
      result[id] = (
        id: id,
        subject: subject,
        preview: item['last_message'] as String?,
        status: status,
        version: item['resolution_version'] as int?,
        rating: item['feedback_rating'] as int?,
        updated: DateTime.parse(item['updated_at'])
      );
    }
    _tickets.addAll(result);
    return result.values.toList();
  }

  Future<List<TicketMessage>> messages(Ticket ticket) async {
    _check(ticket);
    final raw = await session.getJson('support/tickets/${ticket.id}/messages');
    _check(ticket);
    final out = <TicketMessage>[];
    for (final item in (raw as Map)['messages'] as List) {
      _id(item['id']);
      if (item['ticket_id'] != null && item['ticket_id'] != ticket.id)
        throw const FormatException();
      final String text = item['body'];
      if (text.isEmpty) throw const FormatException();
      out.add((
        sender: item['sender_name'] as String? ?? 'Support',
        text: text,
        sent: DateTime.parse(item['created_at'])
      ));
    }
    return out;
  }

  Future<void> changeStatus(Ticket ticket) async {
    _check(ticket);
    if (!staff || !{'open', 'closed'}.contains(ticket.status))
      throw StateError('Staff access required');
    final raw = await session.postJson('support/tickets/${ticket.id}/status', {
      'status': ticket.status == 'closed' ? 'open' : 'closed',
    });
    _check(ticket);
    if (raw is! Map || raw['ok'] != true) throw const FormatException();
  }

  Future<void> feedback(Ticket ticket, int stars, String comment) async {
    _check(ticket);
    if (staff ||
        ticket.status != 'closed' ||
        ticket.rating != null ||
        (ticket.version ?? -1) < 0 ||
        stars < 1 ||
        stars > 5 ||
        comment.length > 2000) throw const FormatException();
    final result =
        await session.postJson('support/tickets/${ticket.id}/feedback', {
      'rating': stars,
      'comment': stars <= 3 ? comment.trim() : '',
      'resolutionVersion': ticket.version,
    });
    _check(ticket);
    if (result is! Map || result['ok'] != true) throw const FormatException();
  }

  Future<String> send(
      Ticket? ticket, String subject, String message, String requestId) async {
    _check(ticket);
    if (staff && ticket == null) throw StateError('Personal tickets only');
    if (ticket != null && ticket.status != 'open' ||
        message.trim().isEmpty ||
        message.length > 10000 ||
        subject.length > 160) throw const FormatException();
    final raw = await session.postJson(
        ticket == null
            ? 'support/tickets'
            : 'support/tickets/${ticket.id}/messages',
        {
          if (ticket == null)
            'subject':
                subject.trim().isEmpty ? 'Support question' : subject.trim(),
          'message': message.trim(),
          'requestId': _id(requestId)
        });
    _check(ticket);
    if (raw is! Map || ticket != null && raw['ok'] != true)
      throw const FormatException();
    return _id(raw[ticket == null ? 'id' : 'messageId']);
  }
}
