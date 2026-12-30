import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';

void main() {
  for (final id in ['ovh', 'inspur']) {
    testWidgets(
        '$id keeps its own metrics, updates and a fixed tab strip without power access',
        (t) async {
      final key = id == 'ovh' ? 'ovhcloud' : id;
      final name = id == 'ovh' ? 'OVH' : 'Inspur';
      const ts = '2026-01-10T13:30:00';
      var mismatch = false;
      final requested = <String>[];
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: VmInventory(
                  load: () async => [],
                  get: (path) async {
                    if (path == 'host-overview')
                      return {
                        'hosts': [
                          {
                            'id': id,
                            'name': name,
                            'status': 'online',
                            'username': 'operator'
                          }
                        ],
                        'users': [
                          {'username': 'demo', 'keyCount': 2}
                        ]
                      };
                    if (path == 'metrics')
                      return {
                        'data': {
                          if (!mismatch || id == 'ovh')
                            'host': {'sampledAt': ts, 'cpuPercent': 31},
                          if (!mismatch || id == 'inspur')
                            'hosts': {
                              'ovhcloud': {'sampledAt': ts, 'cpuPercent': 24}
                            }
                        }
                      };
                    throw StateError('impact unavailable');
                  },
                  updates: (host) async {
                    requested.add(host);
                    return {
                      'host': mismatch ? 'other' : host,
                      'status': {
                        'checked_at': ts,
                        'pending_updates': [
                          {'package': 'sample', 'version': '1'}
                        ]
                      },
                      'history': []
                    };
                  },
                  post: (_, __) async => fail('unexpected write')))));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Hosts'));
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
      }

      await tap(name);
      expect(find.text('Restart'), findsNothing);
      final anchor = t.getTopLeft(find.text('Overview'));
      await tap('Analytics');
      expect(find.text(id == 'ovh' ? '24.0%' : '31.0%'), findsOneWidget);
      expect(find.text('10.01.26 13:30'), findsOneWidget);
      await tap('Updates');
      expect(requested, [key]);
      await tap('Pending · 1');
      expect(find.text('sample'), findsOneWidget);
      expect(t.getTopLeft(find.text('Overview')), anchor);
      await tap('Access');
      expect(find.text('SSH keys · 2'), findsOneWidget);
      mismatch = true;
      for (final label in ['Analytics', 'Updates']) {
        await tap(label);
        expect(find.text('Unavailable'), findsOneWidget);
      }
    });
  }
  testWidgets('idle host gaining a service during review blocks the write',
      (t) async {
    int checks = 0, writes = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VmInventory(
                load: () async => [],
                get: (path) async => path == 'host-overview'
                    ? {
                        'hosts': [
                          {'id': 'ovh', 'name': 'OVH', 'status': 'online'}
                        ]
                      }
                    : {
                        'host': 'ovh',
                        'displayName': 'OVH',
                        'hostStatus': 'online',
                        'runningVmCount': 0,
                        'runningServiceCount': checks++,
                        'unverifiedVmCount': 0
                      },
                post: (_, __) async => writes++))));
    await t.pumpAndSettle();
    for (final f in [
      find.byTooltip('Hosts'),
      find.text('OVH'),
      find.text('Restart')
    ]) {
      await t.tap(f);
      await t.pumpAndSettle();
    }
    expect(checks, 2);
    expect(writes, 0);
    expect(find.textContaining('Could not confirm'), findsOneWidget);
  });
}
