import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:jose/jose.dart';

void main() {
  test('Only public JWK is forwarded and proof binds to normalized target', () {
    final key = JsonWebKey.generate('ES256');
    final identity = DeviceIdentity(
        JsonWebKey.fromJson(jsonDecode(jsonEncode(key.toJson()))));
    final uri =
        Uri.parse('https://api.hanasand.com/api/mail/overview/?mailboxId=demo');
    final headers = identity.headers(uri, 'GET', 'fixture');
    final parts = headers['dpop']!.split('.');
    expect(headers['x-device-proof-url'],
        'https://api.hanasand.com/api/mail/overview');
    expect(jsonDecode(headers['x-device-public-jwk']!).keys,
        unorderedEquals(['x', 'y', 'kty', 'crv']));
    expect(parts.length, 3);
    final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    expect(claims['htu'], headers['x-device-proof-url']);
    expect(claims['htm'], 'GET');
    expect(
        JsonWebKey.fromJson(identity.publicKey).verify(
            ascii.encode(parts.take(2).join('.')),
            base64Url.decode(base64Url.normalize(parts.last)),
            algorithm: 'ES256'),
        isTrue);
    expect(identity.headers(uri, 'GET', 'fixture')['dpop'],
        isNot(headers['dpop']));
  });
  test('Credentials cannot follow arbitrary origins', () {
    final identity = DeviceIdentity(JsonWebKey.generate('ES256'));
    for (final origin in [
      'http://api.hanasand.com',
      'https://api.hanasand.com.example',
      'https://api.hanasand.com:8844'
    ]) {
      expect(
          () =>
              identity.headers(Uri.parse('$origin/api/vms'), 'GET', 'fixture'),
          throwsArgumentError);
    }
  });
}
