import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';
import 'package:hanasand_desktop/inventory/vm_services.dart';

void main() {
  for (final mode in [
    'read only',
    'add',
    'remove',
    'revoked',
    'changed',
    'cancel',
    'bad id'
  ]) {
    testWidgets('public services: $mode', (t) async {
      bool allowed = mode != 'read only';
      final writes = <String>[];
      const path = 'vm/worker/public-services';
      final services = <Map<String, dynamic>>[
        {
          'id': mode == 'bad id' ? '../other' : '123',
          'name': 'website',
          'port': 8000,
          'type': 'http'
        }
      ];
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: VmInventory(
                  load: () async => [
                        {'name': 'worker'}
                      ],
                  get: (uri) async {
                    if (uri == 'vm/details/worker') return {'name': 'worker'};
                    expect(uri, path);
                    return {
                      'services': services.map((s) => Map.of(s)).toList(),
                      'canManage': allowed
                    };
                  },
                  services: ServiceControls((uri, body) async {
                    writes.add('POST $uri');
                    expect(
                        body, {'name': 'demo', 'type': 'http', 'port': 8080});
                    services.add({...body, 'id': '124'});
                    return services.last;
                  }, (uri) async {
                    writes.add('DELETE $uri');
                    services.clear();
                    return {'ok': true};
                  })))));
      await t.pumpAndSettle();
      Future<void> tap(String title) async {
        await t.tap(find.text(title).last);
        await t.pumpAndSettle();
      }

      await tap('worker');
      await tap('Public services');
      expect(find.text('website'), findsOneWidget);
      if (mode == 'read only' || mode == 'bad id') {
        expect(find.byTooltip('Remove website'), findsNothing);
        if (!allowed) expect(find.text('Publish service'), findsNothing);
      } else if (mode == 'add') {
        await tap('Publish service');
        bool enabled() =>
            t
                .widget<FilledButton>(
                    find.widgetWithText(FilledButton, 'Publish'))
                .onPressed !=
            null;
        expect(enabled(), isFalse);
        await t.enterText(find.byType(TextFormField).first, 'Demo');
        await t.enterText(find.byType(TextFormField).last, '65536');
        await t.pump();
        expect(enabled(), isFalse);
        expect(writes, isEmpty);
        await t.enterText(find.byType(TextFormField).last, '8080');
        await t.pump();
        expect(enabled(), isTrue);
        await tap('Publish');
        expect(find.text('demo'), findsOneWidget);
      } else {
        await t.tap(find.byTooltip('Remove website'));
        await t.pumpAndSettle();
        expect(writes, isEmpty);
        if (mode == 'revoked') allowed = false;
        if (mode == 'changed') services.first['port'] = 9090;
        await tap(mode == 'cancel' ? 'Cancel' : 'Remove');
        if (mode == 'remove') expect(find.text('website'), findsNothing);
      }
      expect(
          writes,
          switch (mode) {
            'remove' => ['DELETE $path/123'],
            'add' => ['POST $path'],
            _ => []
          });
    });
  }
}
