import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';
import 'package:hanasand_desktop/inventory/vm_create.dart';
import 'package:hanasand_desktop/inventory/vm_resume.dart';

const row = <String, dynamic>{
  'name': 'vm1',
  'display_name': 'Demo VM',
  'owner': 'demo',
  'organization_id': 'team',
  'created': '2026-10-02T10:04:00.000000Z',
  'primary_host': 'ovh',
  'status': 'offline',
  'can_resume_setup': true
};

void main() {
  test(
      'Only a single explicitly eligible instance in the active scope qualifies',
      () async {
    for (final wrong in [
      {'owner': 'other'},
      {'organization_id': null},
      {'name': 'vm2'},
      {'can_resume_setup': 1},
      {'can_resume_setup': false},
      {'created': ''},
      {'primary_host': null},
      {'deleted_at': 'date'},
      {'delete_after': 'date'},
      {'instance_missing': true}
    ]) {
      expect(
          await resumeTarget(
              (_) async => [
                    {...row, ...wrong}
                  ],
              'vm1',
              'demo',
              'team'),
          isNull,
          reason: wrong.toString());
    }
    for (final rows in [
      [],
      [row, row],
      row
    ]) {
      expect(
          await resumeTarget((_) async => rows, 'vm1', 'demo', 'team'), isNull);
    }
    final personal = await resumeTarget(
        (_) async => [
              {...row, 'organization_id': null}
            ],
        'vm1',
        'demo',
        'personal');
    expect(
        resumeBody(personal!, {
          'name': 'vm1',
          'owner': 'demo',
          'created_by': 'demo',
          'access_users': [],
          'provision_local': true
        }),
        {
          'name': 'vm1',
          'organization_id': null,
          'expected_created': row['created'],
          'expected_primary_host': 'ovh'
        });
  });
  for (final scenario in [
    'success',
    'replaced',
    'moved',
    'missing',
    'details',
    'denied',
    'bad receipt'
  ]) {
    testWidgets('Resume setup $scenario', (t) async {
      final bodies = <Map<String, dynamic>>[];
      final calls = <String>[];
      var checks = 0;
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: VmInventory(
                  userId: 'demo',
                  organization: 'team',
                  load: () async => [row],
                  authorizeCreation: () async {
                    checks++;
                    if (scenario == 'denied') throw StateError('denied');
                  },
                  get: (path) async {
                    if (path == 'vm/details/vm1')
                      return checks > 0 && scenario == 'details' ? [row] : [];
                    if (path == 'vm/vm1') {
                      if (checks > 0 && scenario == 'missing') return [];
                      return [
                        {
                          ...row,
                          if (checks > 0 && scenario == 'replaced')
                            'created': 'new',
                          if (checks > 0 && scenario == 'moved')
                            'primary_host': 'inspur'
                        }
                      ];
                    }
                    return [];
                  },
                  post: (path, body) async {
                    calls.add(path);
                    bodies.add(body);
                    return {'name': 'vm1', 'queued': scenario == 'success'};
                  }))));
      await t.pumpAndSettle();
      for (final label in ['Demo VM', 'Resume setup', 'Review']) {
        await t.tap(find.text(label).first);
        await t.pumpAndSettle();
      }
      final button = find.widgetWithText(FilledButton, 'Resume');
      expect(t.widget<FilledButton>(button).onPressed, isNull);
      await t.enterText(find.byType(TextField).last, 'vm1');
      await t.pump();
      final action = t.widget<FilledButton>(button).onPressed!;
      action();
      action();
      await t.pumpAndSettle();
      expect(checks, 1);
      expect(
          calls,
          ['success', 'bad receipt'].contains(scenario)
              ? ['vm/resume-setup']
              : []);
      for (final body in bodies) {
        expect(body['expected_created'], row['created']);
        expect(body['expected_primary_host'], 'ovh');
        expect(body['organization_id'], 'team');
        expect(
            body.keys.toSet().intersection(
                {'owner', 'created_by', 'access_users', 'provision_local'}),
            isEmpty);
      }
      expect(find.byType(VmCreate),
          scenario == 'success' ? findsNothing : findsOneWidget);
    });
  }
}
