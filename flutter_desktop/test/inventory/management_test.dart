import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';

class _Fixture {
  final row = <String, dynamic>{
    'name': 'worker',
    'primary_host': 'ovh',
    'failover_host': 'inspur',
    'failover_premium': true,
    'failover_enabled': true,
    'always_running_premium': true,
    'always_running_enabled': false,
    'can_manage': true
  };
  final writes = <String>[];
  final payloads = <Map>[];
  bool mismatch = false;
  Future<void> mount(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VmInventory(
                load: () async => [row],
                get: (path) async => path == 'vms'
                    ? [row]
                    : [
                        {'name': 'worker'}
                      ],
                post: (path, body) async {
                  writes.add(path);
                  payloads.add(body);
                  return {
                    'vm': {...row, if (mismatch) 'name': 'other'}
                  };
                },
                put: (path, body) async {
                  writes.add(path);
                  payloads.add(body);
                  row.addAll(body);
                  return row;
                }))));
    await t.pumpAndSettle();
    await tap(t, 'worker');
  }
}

Future<void> tap(WidgetTester t, String value) async {
  await t.tap(find.text(value));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('no host options for non-premium or read-only users', (t) async {
    for (final edit in [
      {'can_manage': false},
      {'failover_premium': false, 'always_running_premium': false}
    ]) {
      final f = _Fixture();
      f.row.addAll(edit);
      await f.mount(t);
      expect(find.text('Management'), findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });
  testWidgets(
      'feature toggles send one field and refresh before allowing another change',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    await tap(t, 'Management');
    await tap(t, 'Always running');
    await tap(t, 'Enable');
    await tap(t, 'Failover');
    await tap(t, 'Disable');
    expect(f.writes, ['vm/worker/host-features', 'vm/worker/host-features']);
    expect(f.payloads, [
      {'always_running_enabled': true},
      {'failover_enabled': false}
    ]);
    expect(find.text('Switch host…'), findsNothing);
  });
  for (final mode in [
    'cancel',
    'revoked',
    'host changed',
    'entitlement lost',
    'different workspace',
    'mismatched receipt',
    'accepted'
  ]) {
    testWidgets('simulated failover $mode', (t) async {
      final f = _Fixture();
      await f.mount(t);
      await tap(t, 'Management');
      await tap(t, 'Switch host…');
      expect(find.textContaining('stop briefly'), findsOneWidget);
      expect(f.writes, isEmpty);
      if (mode == 'cancel') {
        await tap(t, 'Cancel');
        expect(f.writes, isEmpty);
        return;
      }
      if (mode == 'revoked') f.row['can_manage'] = false;
      if (mode == 'host changed') f.row['failover_host'] = 'changed';
      if (mode == 'entitlement lost') f.row['failover_premium'] = false;
      if (mode == 'different workspace') f.row['organization_id'] = 'other';
      f.mismatch = mode == 'mismatched receipt';
      await t.tap(find.widgetWithText(FilledButton, 'Switch host'));
      await t.pumpAndSettle();
      if (f.mismatch || mode == 'accepted') {
        expect(f.writes, ['vm/worker/failover']);
        expect(f.payloads.single['targetHost'], 'inspur');
        expect(f.payloads.single['requestId'],
            matches(RegExp(r'^[a-f0-9-]{36}$')));
      } else {
        expect(f.writes, isEmpty);
      }
      expect(find.text('Switch host…'), findsNothing);
      expect(
          find.text(mode == 'accepted'
              ? 'Host switch queued'
              : 'Refresh inventory to verify host settings.'),
          findsOneWidget);
    });
  }
}
