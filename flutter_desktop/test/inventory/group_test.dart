import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';

void main() {
  testWidgets(
      'Only eligible targets are sent; deletion requires explicit count',
      (t) async {
    final calls = <String>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VmInventory(
                load: () async => [
                      {
                        'name': 'alpha',
                        'status': 'Stopped',
                        'can_manage': true,
                        'can_delete': true
                      },
                      {
                        'name': 'beta',
                        'status': 'Running',
                        'can_manage': true,
                        'can_delete': true
                      },
                      {
                        'name': 'gamma',
                        'status': 'Running',
                        'can_manage': false,
                        'can_delete': false
                      }
                    ],
                post: (path, body) async => calls.add(path),
                remove: (path, body) async =>
                    calls.add('remove $path ${body["confirmation"]}')))));
    await t.pumpAndSettle();
    Future<void> tap(String text) async {
      await t.tap(find.text(text).last);
      await t.pumpAndSettle();
    }

    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    expect(find.text('Stop'), findsNothing);
    expect(find.text('Restart'), findsNothing);
    await tap('Clear (1)');
    await tap('Select all');
    await tap('Start');
    expect(find.text('1 ineligible and excluded.'), findsOneWidget);
    await tap('Start');
    expect(calls, ['vm/alpha/start']);
    await tap('Select all');
    await tap('Delete');
    await t.enterText(find.byType(TextFormField), 'DELETE 3');
    await t.pumpAndSettle();
    expect(
        t
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Schedule deletion'))
            .onPressed,
        isNull);
    await t.enterText(find.byType(TextFormField), 'DELETE 2');
    await t.pumpAndSettle();
    await tap('Schedule deletion');
    expect(calls,
        ['vm/alpha/start', 'remove vm/alpha alpha', 'remove vm/beta beta']);
  });
}
