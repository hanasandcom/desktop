import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'support.dart';

typedef GuestThread = ({
  String? id,
  String channel,
  bool closed,
  bool pending,
  int? version,
  int? rating,
  bool? found,
  Map<String, String> history,
  List<TicketMessage> messages
});
typedef GuestRequest = Future<Map> Function(
    String? selected, Map<String, Object>? body);

class GuestSupport {
  GuestSupport(this._request);
  final GuestRequest _request;
  static final _token = RegExp(r'^[0-9a-f]{64}$');
  static final _uuid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');
  static Future<GuestSupport>? _opening;
  static Future<GuestSupport> open() =>
      _opening ??= _create().whenComplete(() => _opening = null);
  static String renew(String? stored, DateTime now) {
    final saved = stored == null ? null : jsonDecode(stored) as Map;
    final rng = Random.secure();
    final token = saved != null &&
            DateTime.parse(saved['expires']).isAfter(now) &&
            _token.hasMatch(saved['token'])
        ? saved['token']
        : List.generate(
                32, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'))
            .join();
    return jsonEncode({
      'token': token,
      'expires': now.toUtc().add(const Duration(days: 30)).toIso8601String()
    });
  }

  static Future<GuestSupport> _create() async {
    const storage = FlutterSecureStorage();
    const key = 'hanasand.guest.support.v1';
    final value = renew(await storage.read(key: key), DateTime.now());
    await storage.write(key: key, value: value);
    if (await storage.read(key: key) != value)
      throw StateError('Guest storage unavailable');
    final String token = jsonDecode(value)['token'];
    return GuestSupport((selected, body) async {
      final client = HttpClient();
      Future<Map> run() async {
        final uri = Uri.https('support.hanasand.com', '/api/support/chat',
            selected == null ? null : {'conversationId': selected});
        final request =
            await client.openUrl(body == null ? 'GET' : 'POST', uri);
        request.followRedirects = false;
        request.headers.set('x-support-session', token);
        request.headers.set('Cache-Control', 'no-store');
        request.headers.set('Accept', 'application/json');
        if (body != null) {
          request.headers.contentType = ContentType.json;
          request.add(utf8.encode(jsonEncode(body)));
        }
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300)
          throw const HttpException('Support unavailable');
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 8 * 1024 * 1024)
            throw const FormatException();
          bytes.addAll(chunk);
        }
        return jsonDecode(utf8.decode(bytes)) as Map;
      }

      try {
        return await run().timeout(const Duration(seconds: 20));
      } finally {
        client.close(force: true);
      }
    });
  }

  String _id(Object? value) {
    if (value is! String || !_uuid.hasMatch(value))
      throw const FormatException();
    return value;
  }

  GuestThread _parse(Map data, String? selected, {bool writing = false}) {
    final history = <String, String>{};
    for (final item in data['tickets'] as List) {
      final id = _id(item['id']);
      if (history.containsKey(id)) throw const FormatException();
      history[id] = item['subject'] as String;
    }
    final id = data['id'] == null ? null : _id(data['id']);
    if ((selected != null && id != selected) ||
        (writing && (id == null || data['accepted'] == false)) ||
        (id != null && !history.containsKey(id))) throw const FormatException();
    final messages = <TicketMessage>[];
    for (final item in data['messages'] as List) {
      _id(item['id']);
      final String text = item['body'];
      if (id == null ||
          text.isEmpty ||
          item['ticket_id'] != null && item['ticket_id'] != id)
        throw const FormatException();
      messages.add((
        sender: item['sender_name'] as String? ?? 'Support',
        text: text,
        sent: DateTime.parse(item['created_at'])
      ));
    }
    return (
      id: id,
      history: history,
      messages: messages,
      channel: data['channel'] as String,
      closed: data['status'] == 'closed',
      pending: data['pending'] == true,
      version: data['resolution_version'] as int?,
      rating: data['feedback_rating'] as int?,
      found: data['close_feedback_found'] as bool?
    );
  }

  Future<GuestThread> load([String? selected]) async => _parse(
      await _request(selected == null ? null : _id(selected), null), selected);
  Future<GuestThread> send(String? selected, String text, String requestId,
      {bool human = false}) async {
    final message = text.trim();
    if (message.length > 4000 || message.isEmpty && !human)
      throw const FormatException();
    return _parse(
        await _request(null, {
          'requestId': _id(requestId),
          'message': message,
          if (selected != null) 'conversationId': _id(selected),
          if (human) 'handoff': true
        }),
        selected,
        writing: true);
  }

  Future<String> ticket() async {
    final value = (await _request(null, {'action': 'connect'}))['ticket'];
    if (value is! String || !_token.hasMatch(value))
      throw const FormatException();
    return value;
  }

  Future<void> _action(GuestThread thread, Map<String, Object> data) async {
    final result =
        await _request(null, {'conversationId': _id(thread.id), ...data});
    if (result['ok'] != true) throw const FormatException();
  }

  Future<void> resolve(GuestThread thread) async {
    if (thread.closed) throw const FormatException();
    await _action(thread, {'action': 'resolve'});
  }

  Future<void> feedback(GuestThread thread, String comment,
      {int? stars, bool? found}) async {
    if (!thread.closed ||
        (thread.version ?? -1) < 0 ||
        comment.length > 2000 ||
        (stars == null) == (found == null)) throw const FormatException();
    if (stars != null && (stars < 1 || stars > 5 || thread.rating != null) ||
        found != null && thread.found != null) throw const FormatException();
    await _action(thread, {
      'resolutionVersion': thread.version!,
      if (stars != null) ...{
        'action': 'feedback',
        'rating': stars,
        'comment': stars <= 4 ? comment.trim() : ''
      } else ...{
        'action': 'close-feedback',
        'foundWhatLookingFor': found!,
        'reason': comment.trim()
      }
    });
  }
}
