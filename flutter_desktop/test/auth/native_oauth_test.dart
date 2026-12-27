import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/auth/native_oauth.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27);

  test('creates a PKCE verifier and exact Google and SSO start addresses', () {
    final google = NativeOAuthAttempt.create(NativeOAuthProvider.google, now);
    final sso = NativeOAuthAttempt.create(NativeOAuthProvider.sso, now);

    expect(google.verifier, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    expect(google.challenge, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    expect(google.challenge.length, 43);
    expect(google.authorizationUri.scheme, 'https');
    expect(google.authorizationUri.host, 'hanasand.com');
    expect(google.authorizationUri.path, '/api/auth/social/google/start');
    expect(google.authorizationUri.queryParameters.keys,
        unorderedEquals(['mobile_challenge']));
    expect(google.authorizationUri.queryParameters['mobile_challenge'],
        google.challenge);

    expect(sso.authorizationUri.scheme, 'https');
    expect(sso.authorizationUri.host, 'hanasand.com');
    expect(sso.authorizationUri.path, '/api/auth/mobile/sso/start');
    expect(sso.authorizationUri.queryParameters, {
      'code_challenge': sso.challenge,
      'client': 'desktop',
    });
  });

  test('accepts only the provider callback matching the active attempt', () {
    final google = NativeOAuthAttempt.create(NativeOAuthProvider.google, now);
    final sso = NativeOAuthAttempt.create(NativeOAuthProvider.sso, now);
    final code = List.filled(43, 'a').join();

    expect(google.callbackFrom(Uri.parse('hanasand://social?code=$code'), now),
        isNotNull);
    expect(
        sso.callbackFrom(Uri.parse('hanasand-desktop://sso?code=$code'), now),
        isNotNull);
    expect(
        google.callbackFrom(
            Uri.parse('hanasand-desktop://sso?code=$code'), now),
        isNull);
    expect(sso.callbackFrom(Uri.parse('hanasand://social?code=$code'), now),
        isNull);
  });

  test('rejects malformed, ambiguous and expired callback data', () {
    final attempt = NativeOAuthAttempt.create(NativeOAuthProvider.google, now);
    final code = List.filled(43, 'a').join();

    expect(attempt.callbackFrom(Uri.parse('hanasand://social?code=short'), now),
        isNull);
    expect(
        attempt.callbackFrom(
            Uri.parse('hanasand://social?code=$code&extra=1'), now),
        isNull);
    expect(
        attempt.callbackFrom(
            Uri.parse('hanasand://social?code=$code&code=$code'), now),
        isNull);
    expect(
        attempt.callbackFrom(
            Uri.parse('hanasand://social/path?code=$code'), now),
        isNull);
    expect(
        attempt.callbackFrom(
            Uri.parse('hanasand://user@social?code=$code'), now),
        isNull);
    expect(
        attempt.callbackFrom(
            Uri.parse('hanasand://social:443?code=$code'), now),
        isNull);
    expect(
        attempt.callbackFrom(
            Uri.parse('hanasand://social?error=cancelled'), now),
        isA<NativeOAuthCallback>()
            .having((result) => result.failed, 'failed', true));
    expect(
        attempt.callbackFrom(Uri.parse('hanasand://social?code=$code'),
            now.add(const Duration(minutes: 10))),
        isNull);
  });
}
