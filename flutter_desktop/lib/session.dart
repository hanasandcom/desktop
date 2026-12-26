import 'gallery/cdn_preview.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:jose/jose.dart';
import 'chat_upload.dart';

String _encode(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
String _part(Object data) => _encode(utf8.encode(jsonEncode(data)));

class DeviceIdentity {
  final JsonWebKey _key;
  DeviceIdentity(this._key);

  // The main window and shortcut can request an identity concurrently.
  // Coalesce only in-flight access so failures never poison a later attempt.
  static Future<DeviceIdentity>? _opening;
  static Future<DeviceIdentity> open() =>
      _opening ??= _readOrCreate().whenComplete(() {
        _opening = null;
      });

  static Future<DeviceIdentity> _readOrCreate() async {
    const storage = FlutterSecureStorage();
    const name = 'hanasand.desktop.device.v1';
    var saved = await storage.read(key: name);
    if (saved == null) {
      final created = JsonWebKey.generate('ES256');
      await storage.write(key: name, value: jsonEncode(created.toJson()));
      saved = await storage.read(key: name);
      if (saved == null) throw StateError('Key storage unavailable');
    }
    return DeviceIdentity(JsonWebKey.fromJson(jsonDecode(saved)));
  }

  Map<String, dynamic> get publicKey {
    final key = _key.toJson();
    // Identity expects fixed-width P-256 coordinates, without base64 padding.
    // Preserve the secure-store representation and normalize only the public wire key.
    String coordinate(String name) {
      final bytes = base64Url.decode(base64Url.normalize(key[name] as String));
      if (bytes.isEmpty || bytes.length > 32)
        throw const FormatException('Invalid device coordinate');
      return _encode([...List<int>.filled(32 - bytes.length, 0), ...bytes]);
    }

    return {
      'kty': key['kty'],
      'crv': key['crv'],
      'x': coordinate('x'),
      'y': coordinate('y')
    };
  }

  Map<String, String> headers(Uri uri, String method, String token) {
    if (!const {
          'https://api.hanasand.com',
          'https://cdn.hanasand.com',
          'https://mail.hanasand.com',
          'https://identity.hanasand.com'
        }.contains(uri.origin) ||
        uri.userInfo.isNotEmpty ||
        !uri.path.startsWith('/api/') ||
        token.isEmpty ||
        token.trim() != token) {
      throw ArgumentError('Invalid authenticated request');
    }
    final target = uri
        .toString()
        .split(RegExp('[?#]'))
        .first
        .replaceFirst(RegExp(r'/+$'), '');
    final random = Random.secure();
    final header = _part({'typ': 'dpop+jwt', 'alg': 'ES256', 'jwk': publicKey});
    final claims = _part({
      'htm': method,
      'htu': target,
      'iat': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'jti': _encode(List.generate(24, (_) => random.nextInt(256))),
      'ath': _encode(sha256.convert(utf8.encode(token)).bytes),
    });
    final input = '$header.$claims';
    final signature = _key.sign(ascii.encode(input), algorithm: 'ES256');
    if (signature.length != 64) throw StateError('Invalid device signature');
    return {
      'x-device-public-jwk': jsonEncode(publicKey),
      'dpop': '$input.${_encode(signature)}',
      'x-device-proof-url': target,
      'x-device-proof-method': method,
      'Authorization': 'Bearer $token',
    };
  }
}

class DeviceKeyUnavailable implements Exception {
  const DeviceKeyUnavailable();
}

class SessionFailure implements Exception {
  final int status;
  const SessionFailure(this.status);
}

class DesktopSession {
  final DeviceIdentity _device;
  final String userId;
  final String _token;
  final String organization;
  DesktopSession._(this._device, this.userId, this._token, this.organization);

  DesktopSession forOrganization(String id) =>
      DesktopSession._(_device, userId, _token, id);

  static Future<DesktopSession> login(String username, String password) async {
    final name = username.trim();
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains('/') ||
        password.isEmpty) {
      throw const SessionFailure(400);
    }
    final DeviceIdentity identity;
    final String publicKey;
    try {
      identity = await DeviceIdentity.open();
      publicKey = jsonEncode(identity.publicKey);
    } catch (_) {
      // Never replace a key that failed to load or start an unbound login.
      throw const DeviceKeyUnavailable();
    }
    final uri = Uri(
        scheme: 'https',
        host: 'identity.hanasand.com',
        pathSegments: ['api', 'auth', 'login', name]);
    final data = await _send(
        uri, {'x-device-public-jwk': publicKey}, {'password': password});
    if (data is! Map ||
        data['token'] is! String ||
        data['id'] is! String ||
        data['token'].isEmpty ||
        data['id'].isEmpty) throw const SessionFailure(401);
    return DesktopSession._(identity, data['id'], data['token'], 'personal');
  }

  Future<void> logout() async {
    if (userId.isEmpty ||
        userId == '.' ||
        userId == '..' ||
        userId.contains('/')) {
      throw const SessionFailure(400);
    }
    final uri = Uri(
        scheme: 'https',
        host: 'identity.hanasand.com',
        pathSegments: ['api', 'auth', 'logout', userId]);
    await _send(
        uri, {..._device.headers(uri, 'GET', _token), 'id': userId}, null,
        method: 'GET');
  }

  Future<List> _organizations() async {
    final uri = Uri.https('identity.hanasand.com', '/api/organizations');
    final response = await _send(
        uri, {..._device.headers(uri, 'GET', _token), 'id': userId}, null,
        method: 'GET');
    if (response is! Map || response['organizations'] is! List)
      throw const SessionFailure(502);
    return response['organizations'] as List;
  }

  Future<void> authorizeVmCreation() async {
    if (organization.isEmpty || organization == 'personal') return;
    final rows = await _organizations();
    if (!rows.whereType<Map>().any((row) =>
        row['id'] == organization &&
        (row['lifecycleStatus'] ?? row['lifecycle_status']) == 'active' &&
        const {'owner', 'admin'}.contains(row['role'])))
      throw const SessionFailure(403);
  }

  Future<Map<String, String>> memberships() async {
    return {
      for (final org in (await _organizations()).whereType<Map>())
        if (org['name'] is String &&
            org['id'] is String &&
            RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(org['id']) &&
            org['id'] != 'personal' &&
            (org['lifecycleStatus'] ?? org['lifecycle_status']) == 'active')
          org['id'] as String: org['name'] as String
    };
  }

  Future<WebSocket> openSupportSocket(bool Function() active) =>
      _supportSocket({'id': userId, 'token': _token}, active);

  Future<WebSocket> openChatSocket() =>
      _openSocket(Uri.https('api.hanasand.com', '/api/client/ws/gpt'));

  Future<String> vmConsoleTicket(String vm) async {
    final uri = consoleTicketUri(vm);
    final response = await _send(
            uri,
            {
              'Cookie': consoleWorkspaceCookie(userId, _token, organization),
              'Cache-Control': 'no-store',
            },
            null,
            method: 'GET')
        .timeout(const Duration(seconds: 10));
    if (response is! Map) throw const FormatException();
    final ticket = response['ticket'];
    if (ticket is! String ||
        ticket.length > 8192 ||
        !RegExp(r'^[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+$').hasMatch(ticket))
      throw const FormatException();
    return ticket;
  }

  Future<WebSocket> openVmConsole(String vm, bool Function() active) async {
    final ticket = await vmConsoleTicket(vm);
    if (!active()) throw const SessionFailure(403);
    return _openSocket(Uri.https('api.hanasand.com', '/api/ws/vm/$vm/console'),
        ticket: ticket, active: active);
  }

  Future<WebSocket> openHostConsole(String host, bool Function() active) {
    if (!const {'ovh', 'inspur'}.contains(host) || !active())
      throw const SessionFailure(403);
    return _openSocket(
        Uri.https('api.hanasand.com', '/api/ws/host/$host/console'),
        active: active);
  }

  Future<WebSocket> _openSocket(Uri uri,
      {String? ticket, bool Function()? active}) async {
    final headers = {
      ..._device.headers(uri, 'GET', _token),
      'id': userId,
      if (organization.isNotEmpty && organization != 'personal')
        'x-organization-id': organization,
    };
    final client = _SocketClient(uri);
    try {
      final socket = await WebSocket.connect(chatSocketUri(uri).toString(),
              headers: active == null
                  ? headers
                  : const {"Origin": "https://hanasand.com"},
              customClient: client)
          .timeout(const Duration(seconds: 25));
      if (active != null && !active()) {
        await socket.close();
        throw const SessionFailure(403);
      }
      socket.pingInterval = const Duration(seconds: 20);
      socket.add(jsonEncode({
        'type': 'auth',
        if (ticket != null) 'workspaceTicket': ticket,
        'token': _token,
        'id': userId,
        'dpop': headers['dpop']
      }));
      return socket;
    } finally {
      client.close(force: true);
    }
  }

  Future<CdnPreview> previewFile(String id) async {
    final uri = fileUri(id);
    final result = await fetchCdn(uri, fileLimit, headers: {
      ..._device.headers(uri, 'GET', _token),
      'id': userId,
      'Origin': 'https://cdn.hanasand.com',
      'Cookie':
          'id=${Uri.encodeComponent(userId)}; access_token=${Uri.encodeComponent(_token)}',
    });
    return CdnPreview.decode(id, result);
  }

  Future<Object?> getCdnJson(String path,
          {Map<String, String> query = const {}}) =>
      _request(path, query, null, null, 'GET', false, true);

  Future<Uint8List> getCdnBytes(String path,
          {Map<String, String> query = const {}}) async =>
      await _request(path, query, null, null, 'GET', true, true) as Uint8List;

  Future<Object?> getJson(String path,
          {Map<String, String> query = const {}}) =>
      _request(path, query, null);

  Future<Object?> postJson(String path, Map<String, dynamic> body,
          {String? idempotencyKey}) =>
      _request(path, const {}, body, idempotencyKey);

  Future<Object?> putJson(String path, Map<String, dynamic> body) =>
      _request(path, const {}, body, null, 'PUT');

  Future<Uint8List> getBytes(String path,
          {Map<String, String> query = const {}}) async =>
      await _request(path, query, null, null, 'GET', true) as Uint8List;

  Future<Object?> patchMemberRole(String member, Map<String, dynamic> body) {
    if (organization == 'personal' || member.contains('/') || member == userId)
      throw const SessionFailure(403);
    return _request('organizations/$organization/members/$member/role',
        const {}, body, null, 'PATCH');
  }

  Future<Object?> patchMonitoringCase(String id, Map<String, dynamic> body) {
    if (!RegExp(r'^HA-[1-9][0-9]{0,18}$').hasMatch(id))
      throw const FormatException();
    return _request(
        'cases/monitoring/$id',
        {
          if (organization.isNotEmpty && organization != 'personal')
            'organizationId': organization
        },
        body,
        null,
        'PATCH');
  }

  Future<Object?> deleteJson(String path,
          {Map<String, String> query = const {}}) =>
      _request(path, query, null, null, 'DELETE');

  Future<Object?> deleteWithBody(String path, Map<String, dynamic> body) =>
      _request(path, const {}, body, null, 'DELETE');

  Future<Object?> patchCdnJson(String path, Map<String, dynamic> body) =>
      _request(path, const {}, body, null, 'PATCH', false, true);

  Future<Object?> postCdnJson(String path, Map<String, dynamic> body) =>
      _request(path, const {}, body, null, 'POST', false, true);

  Future<Object?> deleteCdn(String path) =>
      _request(path, const {}, null, null, 'DELETE', false, true);

  Future<Object?> putCdnJson(String path, Map<String, dynamic> body) =>
      _request(path, const {}, body, null, 'PUT', false, true);

  Future<String> uploadPrivateChatImage(String name, Uint8List jpeg) =>
      uploadCdnFile((boundary) => chatUploadBody(boundary, name, jpeg));

  Future<String> uploadCdnFile(Uint8List Function(String) encode) async {
    final uri = Uri.https('cdn.hanasand.com', '/api/files');
    final random = Random.secure();
    final boundary = _encode(List.generate(24, (_) => random.nextInt(256)));
    final bytes = encode(boundary);
    final result = await _send(
        uri,
        {
          ..._device.headers(uri, 'POST', _token),
          'id': userId,
          'Origin': 'https://cdn.hanasand.com',
          'Cache-Control': 'no-store',
          'Content-Type': 'multipart/form-data; boundary=$boundary',
        },
        null,
        upload: bytes);
    return privateUploadId(result, userId);
  }

  Future<Object?> _request(
      String path, Map<String, String> query, Map<String, dynamic>? body,
      [String? idempotencyKey,
      String? verb,
      bool binary = false,
      bool cdn = false]) {
    final method = verb ?? (body == null ? 'GET' : 'POST');
    final parts = path.replaceFirst(RegExp('^/'), '').split('/');
    if (parts.any((p) => p == '..' || p == '.' || p.isEmpty))
      throw ArgumentError('Invalid API path');
    final uri = Uri(
        scheme: 'https',
        host: desktopApiHost(parts.join('/'), cdn: cdn),
        pathSegments: ['api', ...parts],
        queryParameters: query.isEmpty ? null : query);
    return _send(
        uri,
        {
          ..._device.headers(uri, method, _token),
          'id': userId,
          if (cdn) 'Origin': 'https://cdn.hanasand.com',
          if (uri.host == 'support.hanasand.com' &&
              uri.path == '/api/support/discord/link-code' &&
              method == 'POST')
            'Origin': 'https://hanasand.com',
          if (cdn || uri.host == 'support.hanasand.com')
            'Cache-Control': 'no-store',
          if (cdn && needsCdnCookie(uri))
            'Cookie':
                'id=${Uri.encodeComponent(userId)}; access_token=${Uri.encodeComponent(_token)}',
          if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
          if (!cdn &&
              uri.host != 'support.hanasand.com' &&
              organization.isNotEmpty &&
              organization != 'personal')
            'x-organization-id': organization,
        },
        body,
        method: method,
        binary: binary);
  }

  static Future<Object?> _send(
      Uri uri, Map<String, String> headers, Map<String, dynamic>? body,
      {String method = "POST", bool binary = false, Uint8List? upload}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.openUrl(method, uri);
      req.followRedirects = false;
      final image = binary && uri.host == 'cdn.hanasand.com';
      req.headers.set(
          'Accept',
          image
              ? 'image/*'
              : binary
                  ? '*/*'
                  : 'application/json');
      headers.forEach((key, value) => req.headers.set(key, value));
      if (upload != null) {
        req.contentLength = upload.length;
        req.add(upload);
      } else if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final hostSwitch = method == 'POST' &&
          RegExp(r'^/api/vm/[^/]+/failover$').hasMatch(uri.path);
      final hostPower = method == 'POST' &&
          RegExp(r'^/api/host-overview/[^/]+/power$').hasMatch(uri.path);
      final createVm = method == 'POST' && uri.path == '/api/vm';
      final resumeVm = method == 'POST' && uri.path == '/api/vm/resume-setup';
      final planVm = method == 'POST' && uri.path == '/api/vm/setup-plan';
      final power = resumeVm ||
          hostPower ||
          hostSwitch ||
          createVm ||
          (method == 'DELETE' && uri.path.startsWith('/api/vm/')) ||
          method == 'POST' &&
              RegExp(r'^/api/vm/[^/]+/(start|stop|restart)$')
                  .hasMatch(uri.path);
      final response = await req.close().timeout(Duration(
          seconds: method == 'POST' &&
                  RegExp(r'^/api/mail/message/[^/]+/translate$')
                      .hasMatch(uri.path)
              ? 360
              : power
                  ? 180
                  : upload != null
                      ? 90
                      : planVm
                          ? 30
                          : 20));
      if ((createVm && response.statusCode != 201) ||
          (planVm && response.statusCode != 200) ||
          ((resumeVm || hostPower || hostSwitch) &&
              response.statusCode != 202) ||
          response.statusCode < 200 ||
          response.statusCode >= 300) throw SessionFailure(response.statusCode);
      if (binary) {
        if (image &&
            !const {
              'image/jpeg',
              'image/png',
              'image/webp',
              'image/gif',
              'image/bmp',
              'image/avif',
              'image/heic',
              'image/heif'
            }.contains(response.headers.contentType?.mimeType))
          throw const SessionFailure(415);
        final limitMb = image
            ? (uri.queryParameters['variant'] == 'thumbnail' ? 5 : 50)
            : 100;
        final bytes = BytesBuilder(copy: false);
        await for (final chunk
            in response.timeout(const Duration(seconds: 20))) {
          if (bytes.length + chunk.length > limitMb * 1024 * 1024)
            throw const SessionFailure(413);
          bytes.add(chunk);
        }
        return bytes.takeBytes();
      }
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 20));
      return text.isEmpty ? null : jsonDecode(text);
    } finally {
      client.close(force: true);
    }
  }
}

// Dart defaults wss to port 0. Supply the HTTPS port before dart:io
// reconstructs the HTTP upgrade URL, which also adds an empty fragment.
Uri chatSocketUri(Uri endpoint) =>
    endpoint.replace(scheme: 'wss', port: endpoint.port);

bool matchesSocketUpgrade(Uri endpoint, String method, Uri request) =>
    method == 'GET' &&
    endpoint.userInfo.isEmpty &&
    !endpoint.hasQuery &&
    !endpoint.hasFragment &&
    (request == endpoint || request == endpoint.replace(fragment: ''));

// The WebSocket upgrade must never forward authenticated headers to a redirect.
class _SocketClient implements HttpClient {
  final Uri endpoint;
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  _SocketClient(this.endpoint);
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (!matchesSocketUpgrade(endpoint, method, url))
      throw const SessionFailure(403);
    return await _client.openUrl(method, endpoint)
      ..followRedirects = false;
  }

  @override
  void close({bool force = false}) => _client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String desktopApiHost(String path, {required bool cdn}) {
  if (cdn) return 'cdn.hanasand.com';
  if (path == 'support/discord/link-code' ||
      path == 'support/my-tickets' ||
      path == 'support/tickets' ||
      RegExp(r'^support/tickets/[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}/(?:messages|feedback|status)$')
          .hasMatch(path)) return 'support.hanasand.com';
  if (RegExp(
          r'^mail/(overview|search|send|mailboxes|filters(/[^/]+)?|reminders(/[0-9]{1,18})?|'
          r'message/[^/]+/(action|reputation|reactions)|(blob|image-preview)/[^/]+/[^/]+/[^/]+)$')
      .hasMatch(path)) {
    return 'mail.hanasand.com';
  }
  return 'api.hanasand.com';
}

// These CDN handlers still use cookie-based session lookup. Never persist
// cookies or follow redirects, even to another Hanasand service.
bool needsCdnCookie(Uri uri) =>
    uri.origin == 'https://cdn.hanasand.com' &&
    uri.userInfo.isEmpty &&
    RegExp(r'^/api/(auth/session|albums(/[a-zA-Z0-9_-]+)*|albums/[a-zA-Z0-9_-]+/members/[a-zA-Z0-9._-]+|files/[a-zA-Z0-9_-]+/favorite)$')
        .hasMatch(uri.path);

Uri consoleTicketUri(String vm) {
  if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,62}$').hasMatch(vm))
    throw const FormatException();
  return Uri.https('hanasand.com', '/api/vm-console-ticket/$vm');
}

String consoleWorkspaceCookie(String user, String token, String organization) =>
    [
      'id=${Uri.encodeComponent(user)}',
      'access_token=${Uri.encodeComponent(token)}',
      if (organization.isNotEmpty && organization != 'personal')
        'hanasand_workspace=${Uri.encodeComponent(jsonEncode({
              "userId": user,
              "organizationId": organization,
              "name": "Selected workspace"
            }))}'
    ].join('; ');

Future<WebSocket> openGuestSupportSocket(
    String ticket, bool Function() active) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(ticket))
    throw const FormatException();
  return _supportSocket({'ticket': ticket}, active);
}

Future<WebSocket> _supportSocket(
    Map<String, String> auth, bool Function() active) async {
  if (!active()) throw StateError('Inactive');
  final endpoint = Uri.https('support.hanasand.com', '/api/ws/support');
  final client = _SocketClient(endpoint);
  try {
    final socket = await WebSocket.connect(chatSocketUri(endpoint).toString(),
            headers: const {'Origin': 'https://hanasand.com'},
            customClient: client)
        .timeout(const Duration(seconds: 20));
    if (!active()) {
      await socket.close();
      throw StateError('Inactive');
    }
    socket.pingInterval = const Duration(seconds: 20);
    socket.add(jsonEncode({'type': 'auth', ...auth}));
    return socket;
  } finally {
    client.close(force: true);
  }
}
