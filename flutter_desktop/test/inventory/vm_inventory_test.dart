import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';
import 'package:hanasand_desktop/inventory/machine.dart';

void main() {
  final data = [
    {
      'name': 'id1',
      'display_name': 'bakery',
      'status': 'Running',
      'owner': 'sam',
      'device_eth0_ipv4_address': '10.0.0.1',
      'limits_cpu': '2',
      'limits_memory': '8GiB'
    },
    {'name': 'beta', 'status': 'Stopped'},
    {'name': 'deleted', 'deleted_at': '2026-01-02'}
  ];
  test('Filters and malformed data', () {
    final rows = Machine.parse(data);
    expect(rows.length, 2);
    expect(rows.first.matches('BAK 10.0 sam', MachineFilter.running), isTrue);
    expect(rows.first.matches('id1', MachineFilter.stopped), isFalse);
    expect(() => Machine.parse({'error': 'Forbidden'}), throwsFormatException);
  });
  testWidgets('Search, status and workspace isolation', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Widget view(String key, Object rows) => MaterialApp(
        home: Scaffold(
            body: VmInventory(key: ValueKey(key), load: () async => rows)));
    await tester.pumpWidget(view('one', data));
    await tester.pumpAndSettle();
    expect(find.text('bakery'), findsOneWidget);
    await tester.tap(find.text('Stopped'));
    await tester.pumpAndSettle();
    expect(find.text('bakery'), findsNothing);
    await tester.enterText(find.byType(TextField), 'none');
    await tester.pumpAndSettle();
    expect(find.text('No matching machines'), findsOneWidget);
    await tester.pumpWidget(view('two', []));
    await tester.pumpAndSettle();
    expect(find.text('No virtual machines'), findsOneWidget);
    expect(find.text('beta'), findsNothing);
  });

  testWidgets('a requested VM opens its filtered inventory detail',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VmInventory(
      targetID: 'id1',
      targetRequest: 1,
      load: () async => data,
    ))));
    await tester.pumpAndSettle();
    expect(find.text('bakery'), findsOneWidget);
    expect(find.text('beta'), findsNothing);
    final row = tester.widget<ExpansionTile>(find.byType(ExpansionTile));
    expect(row.initiallyExpanded, isTrue);
    expect(tester.takeException(), isNull);
  });
}
