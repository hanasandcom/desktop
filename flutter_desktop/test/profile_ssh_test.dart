import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/profile_ssh.dart';
import 'package:hanasand_desktop/session.dart';

final example = 'ssh-ed25519 ${base64Encode([
      0,
      0,
      0,
      11,
      ...ascii.encode('ssh-ed25519'),
      0,
      0,
      0,
      32,
      ...List.generate(32, (i) => i)
    ])}';

class KeysFixture extends Fake implements DesktopSession {
  @override
  String get organization => 'personal';
  @override
  String get userId => 'demo';
  bool changed = false;
  int reads = 0;
  final deletes = <String>[];
  final writes = <Map>[];
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    expect(path, 'user/self/ssh-keys');
    reads++;
    return {
      'keys': [
        {
          'id': 12,
          'name': 'Studio',
          'fingerprint': changed ? 'SHA256:different' : 'SHA256:${'X' * 43}'
        }
      ]
    };
  }

  @override
  Future<Object?> postJson(String path, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    writes.add(body);
    return {
      'key': {
        'id': 13,
        'name': body['name'],
        'fingerprint': profilePublicKey(example)!.fingerprint
      }
    };
  }

  @override
  Future<Object?> deleteJson(String path,
      {Map<String, String> query = const {}}) async {
    deletes.add(path);
    return {'ok': true};
  }
}

Future<void> tapKey(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> enterSample(WidgetTester t) async {
  await tapKey(t, find.text('Add SSH key'));
  await t.enterText(find.byType(TextField).first, 'Laptop');
  await t.enterText(
      find.byType(TextField).last, '$example local@example.invalid');
  await t.pumpAndSettle();
}

void main() {
  test('rejects private, multiline and wrong type input', () {
    for (final input in [
      '-----BEGIN PRIVATE KEY-----',
      '$example\n$example',
      example.replaceFirst('ssh-ed25519', 'ssh-rsa'),
      'ssh-ed25519 AAAA',
      'ssh-ed25519 AAAABBBB'
    ]) {
      expect(profilePublicKey(input), isNull);
    }
  });
  Future<KeysFixture> open(WidgetTester t) async {
    final f = KeysFixture();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: ProfileSsh(session: f)))));
    expect(f.reads, 0);
    await tapKey(t, find.text('SSH keys'));
    return f;
  }

  testWidgets('full fingerprints wrap and remain selectable beside remove',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 720);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await open(t);
    final field = find.byType(SelectableText);
    expect(t.widget<SelectableText>(field).data, 'SHA256:${'X' * 43}');
    expect(t.getSize(field).height, greaterThan(28));
    expect(t.getRect(field).right,
        lessThanOrEqualTo(t.getRect(find.byTooltip('Remove SSH key')).left));
    await tapKey(t, field);
    expect(find.byType(EditableText), findsOneWidget);
  });
  testWidgets('no key sent until reviewed, comment stays local', (t) async {
    final f = await open(t);
    await enterSample(t);
    await tapKey(t, find.text('Review'));
    expect(f.writes, isEmpty);
    expect(find.text('Add this key to Inspur and OVH?'), findsOneWidget);
    await tapKey(t, find.text('Add SSH key'));
    expect(f.writes, [
      {'name': 'Laptop', 'publicKey': example}
    ]);
    expect(f.reads, 2);
    expect(find.text('Laptop'), findsOneWidget);
  });
  for (final changed in [true, false]) {
    testWidgets('recheck key identity before removal changed=$changed',
        (t) async {
      final f = await open(t);
      await tapKey(t, find.byTooltip('Remove SSH key'));
      expect(f.deletes, isEmpty);
      f.changed = changed;
      await tapKey(t, find.text('Remove SSH key'));
      expect(f.deletes, changed ? [] : ['user/self/ssh-keys/12']);
      expect(find.text('Reload SSH keys'),
          changed ? findsOneWidget : findsNothing);
    });
  }
}
