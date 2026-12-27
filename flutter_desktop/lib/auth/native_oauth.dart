import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

enum NativeOAuthProvider { google, sso }

class NativeOAuthAttempt {
  NativeOAuthAttempt._(this.provider, this.verifier, this.startedAt);

  final NativeOAuthProvider provider;
  final String verifier;
  final DateTime startedAt;

  static NativeOAuthAttempt create(NativeOAuthProvider provider, DateTime now) {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final verifier = base64Url.encode(bytes).replaceAll('=', '');
    return NativeOAuthAttempt._(provider, verifier, now);
  }

  String get challenge => base64Url
      .encode(sha256.convert(utf8.encode(verifier)).bytes)
      .replaceAll('=', '');

  bool isExpired(DateTime now) =>
      !now.isBefore(startedAt.add(const Duration(minutes: 10)));

  Uri get authorizationUri => switch (provider) {
        NativeOAuthProvider.google => Uri.https('hanasand.com',
            '/api/auth/social/google/start', {'mobile_challenge': challenge}),
        NativeOAuthProvider.sso => Uri.https(
            'hanasand.com',
            '/api/auth/mobile/sso/start',
            {'code_challenge': challenge, 'client': 'desktop'}),
      };

  NativeOAuthCallback? callbackFrom(Uri uri, DateTime now) {
    if (isExpired(now) ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.fragment.isNotEmpty ||
        uri.path.isNotEmpty) return null;

    final expected = switch (provider) {
      NativeOAuthProvider.google => (scheme: 'hanasand', host: 'social'),
      NativeOAuthProvider.sso => (scheme: 'hanasand-desktop', host: 'sso'),
    };
    if (uri.scheme.toLowerCase() != expected.scheme ||
        uri.host.toLowerCase() != expected.host) return null;

    final fields = uri.queryParametersAll;
    if (fields.length != 1 || fields.values.single.length != 1) return null;
    final field = fields.entries.single;
    if (field.key == 'code' &&
        RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(field.value.single)) {
      return NativeOAuthCallback.code(field.value.single);
    }
    if (field.key == 'error' && field.value.single.isNotEmpty) {
      return const NativeOAuthCallback.failure();
    }
    return null;
  }
}

class NativeOAuthCallback {
  const NativeOAuthCallback.code(this.value) : failed = false;
  const NativeOAuthCallback.failure()
      : value = null,
        failed = true;

  final String? value;
  final bool failed;
}
