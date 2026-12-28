import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';
import 'package:hanasand_desktop/inventory/machine.dart';

import 'package:hanasand_desktop/inventory/vm_console.dart';
import 'package:hanasand_desktop/desktop_theme.dart';

void main() {
  testWidgets('compact VM cards preserve the console, power and menu controls',
      (t) async {
    await t.binding.setSurfaceSize(const Size(360, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data,
      home: Scaffold(
          body: VmInventory(
        load: () async => [
          {
            'name': 'node-with-a-long-name',
            'status': 'running',
            'can_manage': true,
            'owner': 'owner-with-a-long-name',
            'organization_name': 'a long organization',
            'limits_cpu': '8',
            'limits_memory': '16 GiB'
          }
        ],
        get: (path) async => [],
        post: (path, body) async => throw StateError('Unexpected write'),
        console: ConsoleTransport(
            (_, __) async => throw StateError('Unexpected open'),
            (_) async => throw StateError('Unexpected ticket')),
      )),
    ));
    await t.pumpAndSettle();
    final console = find.byTooltip('Open node-with-a-long-name console');
    final power = find.byTooltip('Stop node-with-a-long-name');
    final more = find.byTooltip('More actions for node-with-a-long-name');
    expect(t.getCenter(console).dy, t.getCenter(power).dy);
    expect(t.getCenter(power).dy, t.getCenter(more).dy);
    expect(t.getCenter(power).dx - t.getCenter(console).dx, 40);
    expect(find.text('8 CPU'), findsOneWidget);
    expect(find.text('16 GiB'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  final data = [
    {
      'name': 'id1',
      'display_name': 'bakery',
      'status': 'Running',
      'owner': 'sam',
      'device_eth0_ipv4_address': '10.0.0.1',
      'limits_cpu': '2',
      'limits_memory': '8GiB',
    },
    {'name': 'beta', 'status': 'Stopped'},
    {'name': 'deleted', 'deleted_at': '2026-01-02'},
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
            body: VmInventory(key: ValueKey(key), load: () async => rows),
          ),
        );
    await tester.pumpWidget(view('one', data));
    await tester.pumpAndSettle();
    expect(find.text('bakery'), findsOneWidget);
    await tester.tap(find.text('Stopped').first);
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

  testWidgets('VM inventory shows five compact rows then scrolls', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(860, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final rows = List.generate(
      12,
      (index) => {
        'name': 'node-${index.toString().padLeft(2, '0')}',
        'display_name': 'Node ${index.toString().padLeft(2, '0')}',
        'status': 'Stopped',
        'organization_name': 'Hanasand',
        'owner': 'eirikhanasand',
        'limits_cpu': '1',
        'limits_memory': '1GB',
        'can_manage': true,
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VmInventory(
            load: () async => rows,
            post: (path, body) async => <String, Object?>{},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Node 00'), findsOneWidget);
    expect(find.text('Node 04'), findsOneWidget);
    expect(find.text('Node 05'), findsNothing);
    final cards = find.byType(ExpansionTile);
    expect(
        tester.getTopLeft(cards.at(1)).dy - tester.getTopLeft(cards.first).dy,
        90);
    expect(tester.getCenter(find.byTooltip('Start Node 00')).dy,
        closeTo(tester.getCenter(cards.first).dy, 0.5));
    expect(find.text('1 CPU'), findsNWidgets(5));
    expect(find.text('1GB'), findsNWidgets(5));
    expect(find.byTooltip('Start Node 00'), findsOneWidget);
    expect(
      tester.getCenter(find.byTooltip('Start Node 00')).dx,
      greaterThan(tester.getCenter(find.text('1GB').first).dx),
      reason: 'Power controls should trail the two-line VM summary.',
    );
    expect(
      tester.widget<Scrollbar>(find.byType(Scrollbar)).thumbVisibility,
      isTrue,
    );

    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('Node 00'), findsNothing);
    expect(find.text('Node 05'), findsOneWidget);
    expect(find.text('Node 06'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VmInventory(
            key: const ValueKey('restore-initial-scroll'),
            initialScrollOffset: 5 * 90.0,
            load: () async => rows,
            post: (path, body) async => <String, Object?>{},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Node 00'), findsNothing);
    expect(find.text('Node 05'), findsOneWidget);
    expect(find.text('Node 09'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a requested VM opens its filtered inventory detail', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VmInventory(
            targetID: 'id1',
            targetRequest: 1,
            load: () async => data,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('bakery'), findsOneWidget);
    expect(find.text('beta'), findsNothing);
    final row = tester.widget<ExpansionTile>(find.byType(ExpansionTile));
    expect(row.initiallyExpanded, isTrue);
    expect(tester.takeException(), isNull);
  });
}
