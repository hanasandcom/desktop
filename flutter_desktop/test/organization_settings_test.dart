import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/organization_settings.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:hanasand_desktop/destinations.dart';

class _Session extends Fake implements DesktopSession {
  @override
  String organization = 'demo-org';
  @override
  final userId = 'admin1';
  String role = 'admin', actor = 'admin1', id = 'demo-org';
  int days = 365, reads = 0;
  List<String> fields = ['retentionDays', 'slug', 'name'];
  final writes = <Map<String, dynamic>>[];
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    expect(path, 'organizations/demo-org/settings');
    reads++;
    return page;
  }

  Map<String, dynamic> get page => {
        'organization': {
          'id': id,
          'name': 'Studio',
          'slug': 'studio',
          'role': role,
          'lifecycleStatus': 'active'
        },
        'settings': {
          'lifecycleStatus': 'active',
          'retentionDays': days,
          'alertVisibilityPolicy': 'admins',
          'defaultWebhookPolicy': 'disabled'
        },
        'permissions': {'canEdit': true, 'editableFields': fields}
      };
  @override
  Future<Object?> putJson(String path, Map<String, dynamic> body) async {
    expect(path, 'organizations/demo-org/settings');
    writes.add(body);
    days = body['retentionDays'];
    return {
      ...page,
      'settingsMutationReceipt': {
        'schemaVersion': 'organization.lifecycle_settings_mutation_receipt.v1',
        'actorId': actor,
        'organizationId': id,
        'tenantId': id,
        'mutatedFields': body.keys.toList()
      }
    };
  }
}

void main() {
  test('local route only, no personal requests or foreign results', () async {
    expect(Destination.orgSettings.wireId, isNull);
    final s = _Session()..organization = 'personal';
    await expectLater(
        OrganizationPolicy.read(s), throwsA(isA<SessionFailure>()));
    expect(s.reads, 0);
    s.organization = 'demo-org';
    s.id = 'other';
    await expectLater(
        OrganizationPolicy.read(s), throwsA(isA<SessionFailure>()));
  });
  test(
      'reject forbidden fields, invalid values and stale settings before writes',
      () async {
    final s = _Session();
    final p = await OrganizationPolicy.read(s);
    for (final patch in [
      {'retentionDays': 29},
      {'retentionDays': 2556},
      {'slug': '/invalid'},
      {'name': ''},
      {'lifecycleStatus': 'archived'}
    ]) {
      await expectLater(
          p.save(s, patch, () => true), throwsA(isA<SessionFailure>()));
    }
    expect(s.reads, 1);
    s.days = 180;
    await expectLater(p.save(s, {'retentionDays': 90}, () => true),
        throwsA(isA<SessionFailure>()));
    s.days = 365;
    s.role = 'reader';
    expect((await OrganizationPolicy.read(s)).editable, isEmpty);
    await expectLater(p.save(s, {'retentionDays': 90}, () => true),
        throwsA(isA<SessionFailure>()));
    s.role = 'admin';
    s.fields = [];
    await expectLater(p.save(s, {'retentionDays': 90}, () => true),
        throwsA(isA<SessionFailure>()));
    s.fields = ['retentionDays'];
    int checks = 0;
    await expectLater(p.save(s, {'retentionDays': 90}, () => ++checks == 1),
        throwsA(isA<SessionFailure>()));
    expect(s.writes, isEmpty);
  });
  test('mismatched actor is unconfirmed, no retry', () async {
    final s = _Session()..actor = 'other';
    final p = await OrganizationPolicy.read(s);
    await expectLater(
        p.save(s, {'retentionDays': 90}, () => true), throwsFormatException);
    expect(s.writes, hasLength(1));
  });
  for (final width in [320, 860, 1340]) {
    testWidgets(
        'review, cancel and confirm only the changed retention at $width',
        (t) async {
      await t.binding.setSurfaceSize(Size(width.toDouble(), 750));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final s = _Session();
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: OrganizationSettings(session: s))));
      await t.pumpAndSettle();
      final save = find.text('Save settings');
      await t.enterText(find.widgetWithText(TextFormField, '365'), '180');
      await t.pumpAndSettle();
      for (final action in ['Cancel', 'Save']) {
        await t.ensureVisible(save);
        await t.pumpAndSettle();
        await t.tap(save);
        await t.pumpAndSettle();
        expect(find.textContaining('365 → 180'), findsOneWidget);
        expect(s.writes, isEmpty);
        await t.tap(find.text(action));
        await t.pumpAndSettle();
      }
      expect(s.writes, [
        {'retentionDays': 180}
      ]);
      expect(s.reads, 2);
      expect(find.text('Saved'), findsOneWidget);
    });
  }
}
