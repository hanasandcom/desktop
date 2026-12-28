import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/inventory/vm_details.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';

const machine = {
  'name': 'vm1',
  'display_name': 'Worker',
  'status': 'running',
  'limits_cpu': '4',
  'limits_memory': '8 GB',
  'config_image_os': 'Ubuntu'
};
const sample = {
  'name': 'vm1',
  'cpu_usage_percent': '3.4',
  'ram_used_mb': '3482',
  'ram_total_mb': '8192',
  'created_at': '2026-02-05T10:30:00Z'
};

void main() {
  testWidgets(
      'timestamps show local time, yesterday across New Year and older dates',
      (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('sample'))));
    final context = t.element(find.text('sample'));
    String stamp(DateTime date) => VmSample('vm1', date, 1, 1, 1)
        .timestamp(context, now: DateTime(2026, 1, 1, 10));
    expect(stamp(DateTime(2026, 1, 1, 8, 4)), '08:04');
    expect(stamp(DateTime(2025, 12, 31, 23, 59)), 'Yesterday 23:59');
    expect(stamp(DateTime(2025, 12, 30, 6, 1)), '30.12.25 06:01');
  });

  test('samples are scoped, finite, dated and sorted', () {
    final rows = VmSample.parse([
      {...sample, 'created_at': '2025-01-02T05:00:00Z'},
      {...sample, 'name': 'other'},
      {...sample, 'created_at': 'bad date'},
      {...sample, 'cpu_usage_percent': 'Infinity', 'ram_used_mb': -2},
      sample
    ], {
      'vm1'
    });
    expect(rows.length, 2);
    expect(rows.first.time.year, 2026);
    expect(rows.first.used, 3482);
    expect(rows.first.cpu, 3.4);
  });

  testWidgets(
      'details are lazy and scoped, with retry and service and metrics tabs',
      (t) async {
    final calls = <String>[];
    var mismatch = true;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VmInventory(
                load: () async => [
                      {
                        ...machine,
                        'organization_name': 'Workspace A',
                        'owner': 'Owner A'
                      }
                    ],
                get: (path) async {
                  calls.add(path);
                  return switch (path) {
                    'vm/metrics' => [sample],
                    'vm/details/vm1' => mismatch
                        ? {'name': 'other', 'architecture': 'wrong'}
                        : {...machine, 'architecture': 'x86_64'},
                    'vm/metrics/vm1' => [
                        sample,
                        {...sample, 'name': 'other', 'cpu_usage_percent': 97}
                      ],
                    'vm/vm1/public-services' => {
                        'services': [
                          {
                            'name': 'demo',
                            'port': 8080,
                            'type': 'http',
                            'hostname': 'demo.example.test'
                          }
                        ]
                      },
                    _ => throw StateError(path)
                  };
                }))));
    await t.pumpAndSettle();
    expect(calls, ['vm/metrics']);
    expect(find.text('Workspace A'), findsOneWidget);
    expect(find.text('Owner A'), findsOneWidget);
    expect(find.textContaining('CPU 3.4%  ·  RAM 3.4/8 GB'), findsOneWidget);
    Future<void> tap(String name) async {
      await t.tap(find.text(name));
      await t.pumpAndSettle();
    }

    await tap('Worker');
    expect(find.text('wrong'), findsNothing);
    mismatch = false;
    await tap('Could not load. Retry');
    expect(find.text('x86_64'), findsOneWidget);
    await tap('Metrics');
    expect(find.textContaining('CPU 97%'), findsNothing);
    expect(find.textContaining('CPU 3.4%'), findsNWidgets(2));
    await tap('Public services');
    expect(find.text('HTTP · 8080 · demo.example.test'), findsOneWidget);
    expect(calls.last, 'vm/vm1/public-services');
  });

  testWidgets(
      'old telemetry cannot overwrite a newer failed refresh or offline inventory',
      (t) async {
    final pending = Completer<Object?>();
    var loads = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VmInventory(
                load: () async => [
                      {
                        ...machine,
                        'status': ++loads == 3 ? 'offline' : 'running'
                      }
                    ],
                get: (path) async {
                  if (loads == 1) return pending.future;
                  throw const FormatException();
                }))));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Refresh'));
    await t.pumpAndSettle();
    pending.complete([sample]);
    await t.pumpAndSettle();
    expect(find.textContaining('CPU 3.4%'), findsNothing);
    expect(find.text('Worker'), findsOneWidget);
    await t.tap(find.byTooltip('Refresh'));
    await t.pumpAndSettle();
    expect(find.byTooltip('offline'), findsOneWidget);
    expect(find.textContaining('CPU 3.4%'), findsNothing);
  });
}
