import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:jose/jose.dart';

// Exercise dart:io's actual conversion without opening a network connection.
class _UpgradeProbe extends Fake implements HttpClient {
  late String method;
  late Uri url;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    this.method = method;
    this.url = url;
    throw StateError('Upgrade captured');
  }
}

void main() {
  test('visual review session is local, deterministic and read-only', () async {
    final session = DesktopSession.visualReview();
    final machines = await session.getJson('vms') as List;
    expect(machines, hasLength(18));
    expect((machines.first as Map)['name'], 'aaSylh');
    expect((machines[8] as Map)['status'], 'running');
    expect(await session.getJson('vm/metrics'), isEmpty);
    final mail = await session.getJson('mail/overview') as Map;
    expect(mail['mailboxes'], isNotEmpty);
    expect(mail['messages'], hasLength(2));
    expect(mail['actor']['id'], session.userId);
    expect(await session.getJson('notes'), isEmpty);
    final workspaceFiles =
        await session.getJson('share/user/${session.userId}') as List;
    expect(workspaceFiles, hasLength(1));
    expect((workspaceFiles.single as Map)['alias'], 'review-workspace-note.md');
    expect(await session.getCdnJson('albums'), isEmpty);
    final galleryPage = await session.getCdnJson(
      'files/user/${session.userId}',
      query: const {'offset': '0', 'limit': '60', 'media': 'images'},
    ) as List;
    expect(galleryPage, hasLength(60));
    expect((galleryPage.first as Map)['id'], 'review-photo-000');
    final galleryTail = await session.getCdnJson(
      'files/user/${session.userId}',
      query: const {'offset': '60', 'limit': '60', 'media': 'images'},
    ) as List;
    expect(galleryTail, hasLength(1));
    expect((galleryTail.single as Map)['id'], 'review-photo-060');
    final reviewThumbnail = await session.getCdnBytes(
      'files/review-photo-000',
      query: const {'variant': 'thumbnail'},
    );
    expect(reviewThumbnail, isNotEmpty);
    final logs = await session.getJson('logs/search') as Map;
    expect(logs['rows'], isEmpty);
    expect(logs['next_cursor'], isNull);
    expect(logs['counts'], hasLength(4));
    expect(await session.getPublicLogsMetrics(), containsPair('current', isA<Map>()));
    expect(await session.getJson('cases/monitoring'), {'items': []});
    expect(await session.memberships(), isEmpty);
    final org = session.forOrganization('visual-review-org');
    final members =
        await org.getJson('organizations/visual-review-org/members') as Map;
    expect(members['members'], hasLength(1));
    final settings =
        await org.getJson('organizations/visual-review-org/settings') as Map;
    expect((settings['organization'] as Map)['id'], org.organization);
    final workspace = await session.getJson('ai/workspace') as Map;
    final conversations = workspace['conversations'] as List;
    final messages = (conversations.single as Map)['messages'] as List;
    final metadata = (messages.last as Map)['metadata'] as Map;
    final activities = metadata['toolActivities'] as List;
    expect(((activities.single as Map)['targets'] as List), hasLength(18));
    await expectLater(session.postJson('vm/aaSylh/start', {}),
        throwsA(isA<SessionFailure>().having((e) => e.status, 'status', 403)));
    final blocked = <Future<Object?> Function()>[
      () =>
          session.putJson('vm/aaSylh/display-name', {'displayName': 'changed'}),
      () => session.deleteJson('vm/aaSylh'),
      () => session.deleteWithBody('vm/aaSylh', {'confirmation': 'aaSylh'}),
      () => session.patchMonitoringCase('HA-123', {'status': 'resolved'}),
      () => session.postCdnJson('albums', {'name': 'fixture'}),
      () => session.getBytes('files/fixture'),
      () => session.uploadCdnFile((_) => Uint8List.fromList([1, 2, 3])),
    ];
    for (final request in blocked) {
      await expectLater(
          Future<Object?>.sync(request),
          throwsA(
              isA<SessionFailure>().having((e) => e.status, 'status', 403)));
    }
    await expectLater(Future<void>.sync(session.logout),
        throwsA(isA<SessionFailure>().having((e) => e.status, 'status', 403)));
    await expectLater(Future<Object?>.sync(session.openChatSocket),
        throwsA(isA<SessionFailure>().having((e) => e.status, 'status', 403)));
  });

  test('dart:io upgrades the signed chat URI through the exact endpoint',
      () async {
    final endpoint = Uri.https('api.hanasand.com', '/api/client/ws/gpt');
    final probe = _UpgradeProbe();
    await expectLater(
        WebSocket.connect(chatSocketUri(endpoint).toString(),
            customClient: probe),
        throwsStateError);
    expect(matchesSocketUpgrade(endpoint, probe.method, probe.url), isTrue);
  });
  test(
      'SDK upgrade delimiters are accepted only on the exact GPT socket endpoint',
      () {
    final endpoint = Uri.https('api.hanasand.com', '/api/client/ws/gpt');
    final ws = Uri.parse(chatSocketUri(endpoint).toString());
    expect(ws.port, 443);
    final rebuilt = Uri(
        scheme: 'https',
        userInfo: ws.userInfo,
        host: ws.host,
        port: ws.port,
        path: ws.path,
        query: ws.query,
        fragment: ws.fragment);
    expect(matchesSocketUpgrade(endpoint, 'GET', rebuilt), isTrue);
    expect(matchesSocketUpgrade(endpoint, 'GET', endpoint), isTrue);
    for (final other in [
      rebuilt.replace(scheme: 'http'),
      rebuilt.replace(host: 'example.invalid'),
      rebuilt.replace(port: 444),
      rebuilt.replace(port: 0),
      rebuilt.replace(userInfo: 'other'),
      rebuilt.replace(path: '/api/other'),
      rebuilt.replace(query: 'guest=1'),
      rebuilt.replace(fragment: 'other')
    ]) {
      expect(matchesSocketUpgrade(endpoint, 'GET', other), isFalse);
    }
    expect(matchesSocketUpgrade(endpoint, 'POST', rebuilt), isFalse);
  });
  test(
      'Mailbox reads and writes use the Mail service, keeping translation on the main API',
      () {
    for (final route in [
      'overview',
      'send',
      'search',
      'message/m/action',
      'message/m/reputation',
      'blob/me/blob/file.pdf',
      'image-preview/me/blob/file.png',
      'filters',
      'mailboxes'
    ]) {
      expect(desktopApiHost('mail/$route', cdn: false), 'mail.hanasand.com');
    }
    expect(desktopApiHost('mail/message/m/translate', cdn: false),
        'api.hanasand.com');
    expect(desktopApiHost('mail/send', cdn: true), 'cdn.hanasand.com');
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  test('concurrent sign-ins share one device key and subsequent reads reuse it',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final first = DeviceIdentity.open();
    final second = DeviceIdentity.open();
    expect(identical(first, second), isTrue);
    final original = await first;
    final reopened = await DeviceIdentity.open();
    expect(reopened.publicKey, original.publicKey);
    expect(identical(original, reopened), isFalse);
  });

  test('a failed key read preserves storage and can recover on retry',
      () async {
    const name = 'hanasand.desktop.device.v1';
    FlutterSecureStorage.setMockInitialValues({name: 'unreadable'});
    await expectLater(DeviceIdentity.open(), throwsFormatException);
    await expectLater(DesktopSession.login('demo', 'example'),
        throwsA(isA<DeviceKeyUnavailable>()));
    const storage = FlutterSecureStorage();
    expect(await storage.read(key: name), 'unreadable');
    final original = JsonWebKey.generate('ES256');
    await storage.write(key: name, value: jsonEncode(original.toJson()));
    expect((await DeviceIdentity.open()).publicKey,
        DeviceIdentity(original).publicKey);
  });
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
    final header = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts.first))));
    expect(header['jwk'], jsonDecode(headers['x-device-public-jwk']!));
    for (final name in ['x', 'y']) {
      expect(header['jwk'][name], matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    }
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
