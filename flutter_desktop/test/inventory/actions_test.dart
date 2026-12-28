import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';
import 'package:hanasand_desktop/inventory/machine.dart';

void main() {
  final row = {
    'name': 'stable',
    'display_name': 'Alias',
    'status': 'Running',
    'can_manage': true,
    'can_rename': true
  };
  test('Actions reflect permissions, availability and power state', () {
    List<String> actions(Map<String, dynamic> changes) => Machine.parse([
          {...row, ...changes}
        ]).single.actions;
    expect(actions({}), ['Rename', 'Restart', 'Stop']);
    expect(actions({'status': 'Stopped'}), ['Rename', 'Start']);
    expect(actions({'can_manage': false, 'can_rename': false}), isEmpty);
    expect(actions({'delete_after': 'tomorrow'}), isEmpty);
    expect(actions({'instance_missing': true}), isEmpty);
    expect(actions({'name': '../other'}), isEmpty);
  });
  testWidgets('Confirm before writing and address the canonical machine',
      (t) async {
    final calls = <String>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VmInventory(
                load: () async => [row],
                post: (path, body) async => calls.add('POST $path'),
                put: (path, body) async =>
                    calls.add('PUT $path ${body['displayName']}')))));
    await t.pumpAndSettle();
    Future<void> tap(String s) async {
      await t.tap(find.text(s).last);
      await t.pumpAndSettle();
    }

    Future<void> menu() async {
      await t.tap(find.byTooltip('More actions for Alias'));
      await t.pumpAndSettle();
    }

    final checkbox = t.getCenter(find.byType(Checkbox));
    await tap('Alias');
    expect(t.getCenter(find.byType(Checkbox)), checkbox);
    expect(find.text('Stop'), findsNothing);
    await t.tap(find.byTooltip('Stop Alias'));
    await t.pumpAndSettle();
    await tap('Cancel');
    expect(calls, isEmpty);
    await menu();
    await tap('Rename');
    await t.enterText(find.byType(TextFormField), ' Renamed ');
    await t.pumpAndSettle();
    await tap('Save');
    expect(calls, ['PUT vm/stable/display-name Renamed']);
    await menu();
    await tap('Restart');
    await tap('Restart');
    expect(calls.last, 'POST vm/stable/restart');
  });
}
