import 'gallery/cdn_preview.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:jose/jose.dart';
import 'chat_upload.dart';

const Set<String> reservedSignupUsernames = {
  'abuse',
  'admin',
  'administrator',
  'billing',
  'bookkeeper',
  'cdc',
  'ceo',
  'cfo',
  'chairman',
  'compliance',
  'contact',
  'controller',
  'coo',
  'cto',
  'director',
  'eirikhanasand',
  'executive',
  'facebook',
  'finance',
  'google',
  'hanasand',
  'help',
  'hr',
  'legal',
  'management',
  'manager',
  'meta',
  'microsoft',
  'noreply',
  'owner',
  'paypal',
  'postmaster',
  'president',
  'root',
  'security',
  'soc',
  'spam',
  'staff',
  'support',
  'sysadmin',
  'treasurer',
  'trust',
  'twitter',
  'x',
};

const _visualReviewVmNames = [
  'aaSylh',
  'BAKdod',
  'BPSZMk',
  'CKPGeC',
  'codex-mouiw0',
  'codex-mouiy4',
  'czJEFu',
  'original-cs2',
  'pd-desktop-check-1227',
  'QLmYWM',
  'quickhello1219',
  'QzeOSA',
  'rKXcFL',
  'rULrzt',
  'Smnpva',
  'testchillern',
  'tuatara-one-kingston',
  'turtle-one-duda',
];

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

class AccountSignupFailure implements Exception {
  const AccountSignupFailure(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class AccountSignupOutcome {
  const AccountSignupOutcome.verification(this.challengeId) : session = null;
  const AccountSignupOutcome.authenticated(this.session) : challengeId = null;
  final String? challengeId;
  final DesktopSession? session;
}

class DesktopSession {
  final DeviceIdentity _device;
  final String userId;
  final String _token;
  final String organization;
  final bool _visualReview;
  final bool _reviewHistory;
  final bool _reviewSubscription;
  DesktopSession._(this._device, this.userId, this._token, this.organization,
      {bool visualReview = false,
      bool reviewHistory = false,
      bool reviewSubscription = false})
      : _reviewSubscription = reviewSubscription,
        _reviewHistory = reviewHistory,
        _visualReview = visualReview;

  bool get isVisualReview => _visualReview;

  /// A network-free identity used only by capture builds enabled with the
  /// HANASAND_VISUAL_REVIEW dart define. All write methods fail closed.
  static DesktopSession visualReview(
          {bool history = false, bool subscription = false}) =>
      DesktopSession._(DeviceIdentity(JsonWebKey.generate('ES256')),
          'visual-review', 'visual-review-only', 'personal',
          visualReview: true,
          reviewHistory: history,
          reviewSubscription: subscription);

  DesktopSession forOrganization(String id) =>
      DesktopSession._(_device, userId, _token, id,
          visualReview: _visualReview);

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

  static Future<bool> googleSignInConfigured() async {
    final result = await _send(
        Uri.https('hanasand.com', '/api/auth/social/providers'), const {}, null,
        method: 'GET');
    if (result is! Map || result['providers'] is! List) {
      throw const SessionFailure(502);
    }
    return (result['providers'] as List).any((provider) =>
        provider is Map &&
        provider['provider'] == 'google' &&
        provider['configured'] == true);
  }

  static Future<DesktopSession> exchangeMobileSsoCode(
      String code, String verifier) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(code) ||
        !RegExp(r'^[A-Za-z0-9_-]{43,128}$').hasMatch(verifier)) {
      throw const SessionFailure(400);
    }
    final DeviceIdentity identity;
    try {
      identity = await DeviceIdentity.open();
    } catch (_) {
      throw const DeviceKeyUnavailable();
    }
    final result = await _send(
        Uri.https('hanasand.com', '/api/auth/mobile/sso/exchange'),
        {'x-device-public-jwk': jsonEncode(identity.publicKey)},
        {'code': code, 'verifier': verifier});
    if (result is! Map ||
        result['token'] is! String ||
        (result['token'] as String).isEmpty ||
        result['id'] is! String ||
        (result['id'] as String).isEmpty) {
      throw const SessionFailure(401);
    }
    return DesktopSession._(identity, result['id'] as String,
        result['token'] as String, 'personal');
  }

  static Future<AccountSignupOutcome> createAccount({
    required String name,
    required String username,
    required String email,
    required String password,
    String? challengeId,
    String? code,
  }) async {
    final cleanName = name.trim();
    final cleanUsername = username.trim().toLowerCase();
    final cleanEmail = email.trim().toLowerCase();
    if (cleanName.isEmpty || cleanName.length > 100) {
      throw const AccountSignupFailure(
          'Enter your name (up to 100 characters).');
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9._-]{2,39}$').hasMatch(cleanUsername)) {
      throw const AccountSignupFailure(
          'Use 3–40 letters, numbers, dots, underscores or hyphens for your username.');
    }
    if (reservedSignupUsernames.contains(cleanUsername)) {
      throw const AccountSignupFailure('Reserved username.');
    }
    if (cleanEmail.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(cleanEmail)) {
      throw const AccountSignupFailure('Enter a valid email address.');
    }
    if (password.length < 16 ||
        !RegExp('[A-Z]').hasMatch(password) ||
        !RegExp('[a-z]').hasMatch(password) ||
        !RegExp('[0-9]').hasMatch(password) ||
        !RegExp(r'[^a-zA-Z0-9\s]').hasMatch(password)) {
      throw const AccountSignupFailure(
          'Use at least 16 characters, including one uppercase letter, one lowercase letter, one number, and one special character.');
    }
    if (challengeId != null || code != null) {
      if (challengeId == null ||
          !RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
                  caseSensitive: false)
              .hasMatch(challengeId) ||
          code == null ||
          !RegExp(r'^\d{6}$').hasMatch(code)) {
        throw const AccountSignupFailure(
            'Enter the six-digit code sent to your email.');
      }
    }

    final DeviceIdentity identity;
    try {
      identity = await DeviceIdentity.open();
    } catch (_) {
      throw const DeviceKeyUnavailable();
    }
    final uri = Uri.https('identity.hanasand.com', '/api/user');
    final payload = <String, String>{
      'id': cleanUsername,
      'name': cleanName,
      'email': cleanEmail,
      'password': password,
      if (challengeId != null) 'challengeId': challengeId,
      if (code != null) 'code': code,
    };
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.postUrl(uri);
      request
        ..followRedirects = false
        ..maxRedirects = 0
        ..headers.set(HttpHeaders.acceptHeader, 'application/json')
        ..headers.set(HttpHeaders.contentTypeHeader, 'application/json')
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
        ..headers.set('x-device-public-jwk', jsonEncode(identity.publicKey))
        ..add(utf8.encode(jsonEncode(payload)));
      final response =
          await request.close().timeout(const Duration(seconds: 20));
      final body = await utf8.decoder.bind(response).join();
      Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on FormatException {
        decoded = null;
      }
      if (decoded is Map &&
          response.statusCode == 202 &&
          decoded['verificationRequired'] == true &&
          decoded['challengeId'] is String &&
          RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
                  caseSensitive: false)
              .hasMatch(decoded['challengeId'] as String)) {
        return AccountSignupOutcome.verification(
            decoded['challengeId'] as String);
      }
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded is Map &&
          decoded['id'] is String &&
          decoded['token'] is String &&
          (decoded['token'] as String).isNotEmpty) {
        return AccountSignupOutcome.authenticated(DesktopSession._(identity,
            decoded['id'] as String, decoded['token'] as String, 'personal'));
      }
      final message = decoded is Map && decoded['error'] is String
          ? (decoded['error'] as String).trim()
          : '';
      throw AccountSignupFailure(
          message.isNotEmpty && response.statusCode < 500
              ? message
              : 'Account creation failed. Try again.',
          statusCode: response.statusCode);
    } catch (error) {
      if (error is AccountSignupFailure || error is DeviceKeyUnavailable) {
        rethrow;
      }
      if (error is TimeoutException) {
        throw const AccountSignupFailure(
            'Account creation timed out. Try again.');
      }
      throw const AccountSignupFailure('Could not reach the account service.');
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> requestRecoveryCode(String identifier) async {
    await _recover('request', {'id': identifier});
  }

  static Future<String> verifyRecoveryCode(
      String identifier, String code) async {
    final result = await _recover('verify', {'id': identifier, 'code': code});
    final token = result['resetToken'];
    if (token is! String || token.isEmpty) throw const FormatException();
    return token;
  }

  static Future<void> completeRecovery(
      String identifier, String token, String password) async {
    await _recover('complete',
        {'id': identifier, 'resetToken': token, 'password': password});
  }

  static Future<Map> _recover(
      String operation, Map<String, dynamic> body) async {
    final result = await _send(
        Uri.https(
            'identity.hanasand.com', '/api/auth/password-reset/$operation'),
        const {},
        body);
    if (result is! Map || result['ok'] != true) throw const FormatException();
    return result;
  }

  Future<void> logout() async {
    if (_visualReview) throw const SessionFailure(403);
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
    if (_visualReview) return const [];
    final uri = Uri.https('identity.hanasand.com', '/api/organizations');
    final response = await _send(
        uri, {..._device.headers(uri, 'GET', _token), 'id': userId}, null,
        method: 'GET');
    if (response is! Map || response['organizations'] is! List)
      throw const SessionFailure(502);
    return response['organizations'] as List;
  }

  Future<void> authorizeVmCreation() async {
    if (_visualReview) throw const SessionFailure(403);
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

  Future<WebSocket> openSupportSocket(bool Function() active) => _visualReview
      ? Future.error(const SessionFailure(403))
      : _supportSocket({'id': userId, 'token': _token}, active);

  Future<WebSocket> openChatSocket() => _visualReview
      ? Future.error(const SessionFailure(403))
      : _openSocket(Uri.https('api.hanasand.com', '/api/client/ws/gpt'));

  Future<String> vmConsoleTicket(String vm) async {
    if (_visualReview) throw const SessionFailure(403);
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
    if (_visualReview) throw const SessionFailure(403);
    final ticket = await vmConsoleTicket(vm);
    if (!active()) throw const SessionFailure(403);
    return _openSocket(Uri.https('api.hanasand.com', '/api/ws/vm/$vm/console'),
        ticket: ticket, active: active);
  }

  Future<WebSocket> openHostConsole(String host, bool Function() active) {
    if (_visualReview) return Future.error(const SessionFailure(403));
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
      {Map<String, String> query = const {}}) async {
    if (_visualReview) return _visualReviewResponse(path, query);
    return _request(path, query, null);
  }

  /// Public, aggregate log throughput only. This fixed endpoint does not use
  /// the signed-in session or send device proof headers.
  Future<Object?> getPublicLogsMetrics() async {
    if (_visualReview) return _visualReviewResponse('logs/metrics/public', const {});
    return _send(
        Uri.https('api.hanasand.com', '/api/logs/metrics/public'),
        const {'Accept': 'application/json', 'Cache-Control': 'no-store'},
        null,
        method: 'GET');
  }

  /// The AI economics endpoint is served by the website backend rather than
  /// api.hanasand.com. Keep this authenticated cross-host request allowlisted
  /// so session proof is never sent to a caller-selected host.
  Future<Object?> getWebsiteAiEconomics() async {
    if (_visualReview) {
      return const {
        'windowDays': 30,
        'reliability': {'promptTiming': {}, 'queueDepth': []}
      };
    }
    final uri = Uri.https(
        'hanasand.com', '/api/backend/ai/economics', const {'days': '30'});
    return _send(
        uri,
        {
          ..._device.headers(uri, 'GET', _token),
          'id': userId,
          if (organization.isNotEmpty && organization != 'personal')
            'x-organization-id': organization,
          'Cache-Control': 'no-store',
        },
        null,
        method: 'GET');
  }

  Object? _visualReviewResponse(String path, Map<String, String> query) {
    if (path == 'billing/subscription') {
      if (_reviewSubscription) {
        final now = DateTime.now().toUtc();
        String day(int daysAgo) => now
            .subtract(Duration(days: daysAgo))
            .toIso8601String()
            .substring(0, 10);
        return {
          'subscription': {
            'planId': 'workspace-package',
            'status': 'active',
            'currentPeriodStart': '2026-11-01T12:00:00Z',
            'currentPeriodEnd': '2026-12-01T12:00:00Z',
            'cancelAtPeriodEnd': true
          },
          'entitlements': [
            {
              'planId': 'workspace-package',
              'features': ['mail', 'storage']
            }
          ],
          'quotas': [
            {'key': 'seats', 'limit': 10, 'used': 2, 'remaining': 8}
          ],
          'history': [
            {
              'key': 'review-event',
              'day': day(0),
              'model': 'Visual review model',
              'platform': 'Desktop',
              'amount': 3
            },
            {
              'key': 'review-event',
              'day': day(4),
              'model': 'Visual review model',
              'platform': 'Desktop',
              'amount': 2
            }
          ],
          'runs': [
            {
              'day': day(0),
              'hour': now.toIso8601String(),
              'model': 'Visual review model',
              'platform': 'Desktop',
              'input': 1200,
              'output': 800,
              'tools': 2,
              'runs': 2,
              'chat': 'visual-review-chat',
              'title': 'Visual review conversation'
            },
            {
              'day': day(4),
              'model': 'Visual review model',
              'platform': 'Desktop',
              'input': 600,
              'output': 400,
              'tools': 1,
              'runs': 1,
              'chat': 'visual-review-chat',
              'title': 'Visual review conversation'
            }
          ],
          'messages': [
            {
              'day': day(0),
              'model': 'Visual review model',
              'platform': 'Desktop',
              'messages': 2
            }
          ]
        };
      }
      return {
        'subscription': null,
        'entitlements': [],
        'quotas': [],
        'history': []
      };
    }
    if (path == 'user/$userId') {
      return {'id': userId, 'name': 'Visual Review'};
    }
    if (path == 'ai/models') {
      return const {'connected': []};
    }
    if (path == 'rate-limit/settings') {
      return const {
        'settings': {
          'enabled': true,
          'defaults': {
            'anonymous': {'windowMs': 60000, 'maxRequests': 60},
            'authenticated': {'windowMs': 60000, 'maxRequests': 600}
          },
          'overrides': [
            {
              'id': 'visual-review-override',
              'enabled': true,
              'method': 'GET',
              'route': '/api/status',
              'scope': 'authenticated',
              'windowMs': 60000,
              'maxRequests': 120
            }
          ],
          'updatedAt': '2026-12-29T12:00:00Z',
          'updatedBy': 'Visual Review'
        },
        'routes': [
          {'method': 'GET', 'route': '/api/status'},
          {'method': 'POST', 'route': '/api/session'}
        ]
      };
    }
    if (path == 'traffic/domains') {
      return const {'domains': ['app.hanasand.com', 'api.hanasand.com']};
    }
    if (path == 'traffic/metrics') {
      final now = DateTime.now().toUtc();
      return {
        'sampled_at': now.toIso8601String(),
        'total_requests': 1842,
        'avg_request_time': 84.6,
        'error_rate': 0.012,
        'top_methods': const [
          {'key': 'GET', 'count': 1501},
          {'key': 'POST', 'count': 341}
        ],
        'top_status_codes': const [
          {'key': '200', 'count': 1660},
          {'key': '404', 'count': 160},
          {'key': '500', 'count': 22}
        ],
        'top_domains': const [
          {'key': 'app.hanasand.com', 'count': 1212},
          {'key': 'api.hanasand.com', 'count': 630}
        ],
        'top_os': const [
          {'key': 'macOS', 'count': 904},
          {'key': 'Linux', 'count': 620}
        ],
        'top_browsers': const [
          {'key': 'Safari', 'count': 870},
          {'key': 'Chrome', 'count': 711}
        ],
        'requests_over_time': const [],
        'top_error_paths': const [
          {'key': '/api/session/refresh', 'count': 22}
        ],
        'top_slow_paths': const [
          {'key': '/api/photos', 'avg_time': 642.4}
        ],
        'top_paths': const [
          {'key': '/api/status', 'count': 512},
          {'key': '/api/photos', 'count': 408}
        ]
      };
    }
    if (path == 'traffic/records') {
      return {
        'total': 1,
        'result': [
          {
            'id': '1842',
            'user_agent': 'Hanasand Desktop visual review',
            'domain': 'api.hanasand.com',
            'path': '/api/status',
            'method': 'GET',
            'referer': '',
            'request_time': 42.3,
            'status': 200,
            'timestamp': DateTime.now().toUtc().toIso8601String(),
            'country_iso': 'NO'
          }
        ]
      };
    }
    if (path == 'findings/product') {
      final now = DateTime.now().toUtc();
      return {
        'schemaVersion': 'dwm.product.v1',
        'generatedAt': now.toIso8601String(),
        'tenantId': query['organizationId'] ?? userId,
        'watchlist': const [
          {'value': 'example.invalid', 'kind': 'domain'},
          {'value': 'Visual Review Vendor', 'kind': 'company'},
        ],
        'alerts': [
          {
            'reviewState': 'open',
            'firstSeenAt': now.subtract(const Duration(hours: 5)).toIso8601String(),
            'evidence': [
              {
                'sourceName': 'Synthetic public source',
                'observedAt': now.subtract(const Duration(hours: 4)).toIso8601String(),
              }
            ]
          },
          {
            'reviewState': 'resolved',
            'firstSeenAt': now.subtract(const Duration(days: 14)).toIso8601String(),
            'evidence': const []
          }
        ],
        'sourceCoverage': const [
          {
            'family': 'public-index',
            'label': 'Public index',
            'sourceCount': 2,
            'activeCount': 2,
            'health': 'healthy',
            'detail': 'Synthetic local review data'
          },
          {
            'family': 'archive',
            'label': 'Archive',
            'sourceCount': 1,
            'activeCount': 0,
            'health': 'degraded',
            'detail': 'Synthetic local review data'
          }
        ],
        'readiness': const {
          'decision': 'production_ready_with_live_sources',
          'blockers': []
        }
      };
    }
    if (path == 'cases' && query['summary'] == 'true') {
      return const {'total': 3};
    }
    if (path == 'docker') {
      return const {
        'data': {'containers': []}
      };
    }
    if (path == 'mail/overview' || path == 'mail/search') {
      final mailbox = query['mailboxId'] ?? 'inbox';
      final messages = [
        {
          'id': 'review-message-1',
          'subject': 'Welcome to Hanasand',
          'preview': 'A local visual review message.',
          'from': [
            {'email': 'review@example.invalid', 'name': 'Visual Review'}
          ],
          'to': [
            {'email': 'visual-review@example.invalid', 'name': 'You'}
          ],
          'isRead': false,
          'receivedAt': '2026-12-28T09:15:00Z',
        },
        {
          'id': 'review-message-2',
          'subject': 'Desktop review notes',
          'preview': 'These messages are synthetic and stay on this device.',
          'from': [
            {'email': 'team@example.invalid', 'name': 'Hanasand Team'}
          ],
          'to': [
            {'email': 'visual-review@example.invalid', 'name': 'You'}
          ],
          'isRead': true,
          'receivedAt': '2026-12-27T15:40:00Z',
        },
      ];
      return {
        'actor': {'id': userId, 'canSend': true},
        'mailboxAddress': 'visual-review@example.invalid',
        'mailboxUser': query['mailboxUser'] ?? userId,
        'selectedMailboxId': mailbox,
        'mailboxes': [
          {'id': 'inbox', 'name': 'Inbox', 'role': 'inbox'},
          {'id': 'sent', 'name': 'Sent', 'role': 'sent'},
        ],
        'accessibleAccounts': const [],
        'messages': mailbox == 'sent' ? const [] : messages,
        'nextCursor': '',
        'filters': const [],
      };
    }
    if (path == 'mail/reminders') return const {'reminders': []};
    if (path == 'support/tickets' || path == 'support/my-tickets') {
      return const {'isSupport': false, 'tickets': []};
    }
    if (path == 'logs/search') {
      return const {
        'rows': [],
        'next_cursor': null,
        'counts': [
          {'severity': 'low', 'count': 18},
          {'severity': 'medium', 'count': 7},
          {'severity': 'high', 'count': 2},
          {'severity': 'critical', 'count': 0}
        ],
        'processing': {
          'updated_at': '2026-12-29T12:00:00Z',
          'skipped_events': 0
        }
      };
    }
    if (path == 'logs/services/summary') {
      return const {
        'last_24h': {
          'services': [
            {'service': 'api', 'count': 12},
            {'service': 'identity', 'count': 7}
          ],
          'severities': {'low': 18, 'medium': 7, 'high': 2, 'critical': 0}
        },
        'total': {
          'services': [
            {'service': 'api', 'count': 82},
            {'service': 'identity', 'count': 41}
          ],
          'severities': {'low': 110, 'medium': 32, 'high': 8, 'critical': 1}
        }
      };
    }
    if (path == 'logs/metrics/public') {
      return {
        'generated_at': '2026-12-29T12:00:00Z',
        'current': const {
          'pps': 8.2,
          'eps': 2.4,
          'historical_eps': 1.1,
          'npps': 0.3,
          'remaining': 0
        },
        'history': [
          for (var i = 0; i < 12; i++)
            {
              'sampled_at': DateTime.utc(2026, 12, 29, 11, i * 5)
                  .toIso8601String(),
              'pps': 6 + i / 2,
              'eps': 1 + i / 10,
              'historical_eps': .8,
              'npps': .2,
              'remaining': 0
            }
        ]
      };
    }
    if (path == 'logs/errors') return const {'errors': []};
    if (path == 'cases/monitoring') return const {'items': []};
    if (path == 'findings/alerts') {
      return {
        'visibilityDecision': const {'allowed': true},
        'total': 1,
        'nextCursor': null,
        'alerts': [
          {
            'id': 'review-finding-1',
            'tenantId': 'visual-review',
            'organizationId': null,
            'company': 'Hanasand review fixture',
            'actor': 'Example source actor',
            'matchedTerm': const {'value': 'hanasand.example'},
            'severity': 'medium',
            'reviewState': 'needs_review',
            'deliveryState': 'queued',
            'observedMatchSummary': 'A synthetic source-backed review finding.',
            'recommendedAction': 'Review the retained source metadata.',
            'lastSeenAt': '2026-12-29T12:00:00Z',
            'evidence': const [],
          }
        ]
      };
    }
    if (path == 'notes') return const [];
    if (path == 'albums') return const [];
    if (path == 'files/trash') return const [];
    if (path == 'files/user/$userId') {
      if (query['media'] == 'videos' ||
          query['favorites'] == 'true' ||
          (query['search'] ?? '').isNotEmpty) return const [];
      final offset = int.tryParse(query['offset'] ?? '0');
      final limit = int.tryParse(query['limit'] ?? '60');
      if (offset == null || offset < 0 || limit != 60 || offset > 60) {
        throw const SessionFailure(400);
      }
      return [
        for (var index = offset; index < (offset == 0 ? 60 : 61); index++)
          {
            'id': 'review-photo-${index.toString().padLeft(3, '0')}',
            'owner': userId,
            'type': 'image/jpeg',
            'name': 'Review photo ${index + 1}',
            'uploaded_at': DateTime.utc(2026, 11, 30)
                .subtract(Duration(days: index))
                .toIso8601String(),
          },
      ];
    }
    if (path.startsWith('projects/user/')) return const [];
    if (path == 'share/user/$userId') {
      return [
        {
          'id': 'review-workspace-note',
          'alias': 'review-workspace-note.md',
          'path': 'Notes/review-workspace-note.md',
          'owner': userId,
          'organization_id': null,
          'timestamp': '2026-12-21T12:00:00.000Z',
          'content': 'A deterministic local workspace share for visual review.',
          'parent': '',
        },
      ];
    }
    if (path == 'organizations/visual-review-org/members') {
      return {
        'organization': {
          'id': organization,
          'lifecycleStatus': 'active',
          'role': 'owner',
        },
        'members': [
          {
            'organizationId': organization,
            'userId': userId,
            'name': 'Visual Review',
            'role': 'owner',
            'status': 'active',
          }
        ],
      };
    }
    if (path == 'organizations/visual-review-org/invites') {
      return const {'invites': []};
    }
    if (path == 'organizations/visual-review-org/settings') {
      return {
        'organization': {
          'id': organization,
          'name': 'Visual Review',
          'slug': 'visual-review',
          'lifecycleStatus': 'active',
          'role': 'owner',
        },
        'settings': {
          'lifecycleStatus': 'active',
          'retentionDays': 90,
          'defaultWebhookPolicy': 'active_destinations',
          'alertVisibilityPolicy': 'members',
        },
        'permissions': const {'canEdit': false, 'editableFields': []},
      };
    }
    if (path == 'host-overview') {
      return {
        'hosts': [
          {
            'id': 'inspur',
            'name': 'Inspur',
            'address': 'inspur.example.invalid',
            'username': 'visual-review',
            'status': 'online',
            'hostname': 'review-host-01',
            'operatingSystem': 'Ubuntu 24.04 LTS',
          },
          {
            'id': 'ovh',
            'name': 'OVH',
            'address': 'ovh.example.invalid',
            'username': 'visual-review',
            'status': 'offline',
            'hostname': 'review-host-02',
            'operatingSystem': 'Ubuntu 24.04 LTS',
          },
        ],
        'users': [
          {
            'id': 'visual-review-user',
            'name': 'Visual Review',
            'username': 'review',
            'keyCount': 2,
          }
        ],
      };
    }
    if (path == 'vms') {
      return [
        for (var i = 0; i < _visualReviewVmNames.length; i++)
          {
            'name': _visualReviewVmNames[i],
            'display_name': _visualReviewVmNames[i],
            'status': i == 8 ? 'running' : 'stopped',
            'primary_host': 'Inspur',
            'owner': 'eirikhanasand',
            'organization_name': 'Hanasand',
            'limits_cpu': i == 8 ? '2' : '1',
            'limits_memory': i == 3 ? '8 GiB' : '1 GiB',
            'access_users': ['eirikhanasand'],
            'config_image_os': i == 8 ? 'PureDarwin' : 'Ubuntu',
            'config_image_version': i == 8 ? '24.04' : '24.04 LTS',
            'device_eth0_ipv4_address': i == 8 ? '192.0.2.122' : 'Not reported',
            'can_manage': true,
            'can_delete': true,
            'can_rename': true,
          }
      ];
    }
    if (path == 'ai/workspace' && _reviewHistory) {
      return {
        'conversations': [
          for (var i = 0; i < 120; i++)
            {
              'id': 'history-$i',
              'title': 'Conversation ${i + 1}',
              'ownerId': userId,
              'updatedAt': DateTime.utc(2026, 11, 30)
                  .subtract(Duration(minutes: i))
                  .toIso8601String(),
              'messages': [
                if (i % 3 != 2)
                  {
                    'id': 'message-$i',
                    'role': 'assistant',
                    'content': 'Preview for conversation ${i + 1}',
                    'createdAt': '2026-11-29T18:00:00Z'
                  }
              ]
            }
        ]
      };
    }
    if (path == 'ai/workspace') {
      return {
        'conversations': [
          {
            'id': 'visual-review-vm-targets',
            'title': 'List my VMs',
            'ownerId': userId,
            'updatedAt': '2026-12-27T19:42:00Z',
            'messages': [
              {
                'id': 'visual-review-question',
                'role': 'user',
                'content': 'which vms do I have access to?',
                'createdAt': '2026-12-27T19:41:59Z',
              },
              {
                'id': 'visual-review-answer',
                'role': 'assistant',
                'content':
                    'I found 18 VMs. Scroll the list below to see the remaining machines.',
                'createdAt': '2026-12-27T19:42:00Z',
                'metadata': {
                  'toolActivities': [
                    {
                      'id': 'visual-vm-inventory',
                      'label': 'VM inventory',
                      'state': 'completed',
                      'targets': [
                        for (var i = 0; i < _visualReviewVmNames.length; i++)
                          {
                            'type': 'vm',
                            'id': _visualReviewVmNames[i],
                            'name': _visualReviewVmNames[i],
                            'state': i == 8 ? 'running' : 'stopped',
                            'canManage': true,
                            'organization': 'Hanasand',
                            'owner': 'eirikhanasand',
                            'cpu': i == 8 ? '2' : '1',
                            'memory': i == 3 ? '8 GiB' : '1 GiB',
                          }
                      ],
                    }
                  ]
                }
              }
            ]
          }
        ]
      };
    }
    if (path == 'vm/metrics') return const [];
    throw const SessionFailure(404);
  }

  Future<Object?> postJson(String path, Map<String, dynamic> body,
      {String? idempotencyKey}) {
    if (_visualReview) return Future.error(const SessionFailure(403));
    return _request(path, const {}, body, idempotencyKey);
  }

  Future<Object?> putJson(String path, Map<String, dynamic> body) {
    if (_visualReview) return Future.error(const SessionFailure(403));
    return _request(path, const {}, body, null, 'PUT');
  }

  Future<Object?> draftRequest(
          String chat, Map<String, String> query, Map<String, dynamic>? body) =>
      _request('ai/conversations/$chat/draft', query, body, null,
          body == null ? 'GET' : 'PUT');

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
      {Map<String, String> query = const {}}) {
    if (_visualReview) return Future.error(const SessionFailure(403));
    return _request(path, query, null, null, 'DELETE');
  }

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
    if (_visualReview) throw const SessionFailure(403);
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
    if (_visualReview) {
      if (method != 'GET') throw const SessionFailure(403);
      if (binary) return _visualReviewBytes(path);
      return Future.value(_visualReviewResponse(path, query));
    }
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

  Future<Uint8List> _visualReviewBytes(String path) async {
    if (!RegExp(r'^files/review-photo-\d{3}$').hasMatch(path)) {
      throw const SessionFailure(403);
    }
    final data = await rootBundle.load('assets/articles/abstract.jpg');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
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
