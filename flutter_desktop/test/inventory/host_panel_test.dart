import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';

void main() {
  for (final (unverified, vms, services) in [
    (0, 4, 7),
    (1, 4, 7),
    (0, 0, 0),
    (0, 0, 1)
  ]) {
    testWidgets(
        'Host actions require verified impact and typed name ($unverified unverified, $vms VMs, $services services)',
        (t) async {
      final writes = <Map<String, dynamic>>[];
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: VmInventory(
                  load: () async => [],
                  get: (path) async => path == 'host-overview'
                      ? {
                          'hosts': [
                            {
                              'name': 'Inspur',
                              'id': 'inspur',
                              'status': 'online'
                            }
                          ]
                        }
                      : {
                          'host': 'inspur',
                          'displayName': 'Inspur',
                          'hostStatus': 'online',
                          'runningVmCount': vms,
                          'unverifiedVmCount': unverified,
                          'runningServiceCount': services
                        },
                  post: (path, body) async {
                    writes.add({'path': path, ...body});
                    return {
                      'status': 'requested',
                      'host': 'inspur',
                      'action': 'reboot',
                      'requestedAt': '2026-12-10T10:00:00Z'
                    };
                  }))));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Hosts'));
      await t.pumpAndSettle();
      Future<void> tap(String text) async {
        await t.tap(find.text(text).last);
        await t.pumpAndSettle();
      }

      await tap('Inspur');
      expect(find.text('Running VMs: $vms'), findsOneWidget);
      if (unverified > 0) {
        expect(find.text('Restart'), findsNothing);
        expect(find.text('Power off'), findsNothing);
        expect(writes, isEmpty);
        return;
      }
      await tap('Restart');
      final active = vms + services > 0;
      if (active) {
        expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
            isNull);
        await t.enterText(find.byType(TextField).last, 'Inspur');
        await t.pumpAndSettle();
        expect(writes, isEmpty);
        await tap('Restart');
      }
      expect(find.textContaining("Request sent"), findsOneWidget);
      expect(writes, [
        {
          'path': 'host-overview/inspur/power',
          'action': 'reboot',
          if (active) 'confirmation': 'Inspur',
          if (active) 'confirmedImpact': true,
          'runningVmCount': vms,
          'runningServiceCount': services,
          'unverifiedVmCount': 0
        }
      ]);
    });
  }
}
