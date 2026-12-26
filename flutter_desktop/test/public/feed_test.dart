import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/status.dart';
import 'package:hanasand_desktop/public/status_pane.dart';
import 'package:hanasand_desktop/public/api_pane.dart';

final service = <String, dynamic>{
  'check_name': 'API',
  'service': 'core',
  'status': 'up',
  'latency_ms': 34,
  'uptime_30d': '99.99',
  'uptime_90d': '99.98'
};
ServiceReport sampleReport() => ServiceReport.parse({
      'checks': [
        service,
        {...service, 'message': 'abc12345'},
        {...service, 'service': 'worker'}
      ],
      'history': [
        {...service, 'date': '2026-12-25', 'samples': 90, 'healthy_samples': 89}
      ],
      'incidents': [
        {
          ...service,
          'title': 'Recovered service',
          'status': 'resolved',
          'started_at': '2026-12-24',
          'summary': 'Service restored'
        },
        {
          ...service,
          'title': 'Hidden worker',
          'updates': [
            {'message': 'debug abcde12345'}
          ]
        }
      ]
    });
ApiReference sampleDocs() => ApiReference.parse({
      'openapi': '3.1.0',
      'paths': {
        '/actors': {
          'get': {
            'summary': 'Find threat actors',
            'responses': {
              '200': {'description': 'Results'}
            }
          }
        },
        '/ti/search': {
          'post': {'summary': 'Search intelligence', 'responses': {}}
        }
      },
      'components': {
        'schemas': {
          'Actor': {'type': 'object'}
        }
      }
    });
void main() {
  testWidgets(
      'Incidents, history and visible-only polling retain verified results',
      (t) async {
    var calls = 0;
    final pane = Services(load: () async {
      calls++;
      if (calls == 2) throw const FormatException();
      return sampleReport();
    });
    Future<void> show(bool active) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: TickerMode(enabled: active, child: pane))));
      await t.pumpAndSettle();
    }

    await show(true);
    expect(calls, 1);
    await t.tap(find.text('Incidents'));
    await t.pumpAndSettle();
    expect(find.text('Recovered service'), findsOneWidget);
    expect(find.text('Hidden worker'), findsNothing);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.textContaining('Refresh failed'), findsOneWidget);
    expect(find.text('Recovered service'), findsOneWidget);
    await t.tap(find.text('Daily history'));
    await t.pumpAndSettle();
    expect(find.textContaining('2026-12-25'), findsOneWidget);
    await show(false);
    await t.pump(const Duration(seconds: 15));
    expect(calls, 2);
    await show(true);
    expect(calls, 3);
    expect(find.textContaining('Refresh failed'), findsNothing);
  });

  test(
      'status keeps only visible checks, matches incident scope and preserves unknown days',
      () {
    final r = sampleReport();
    expect(r.checks.length, 1);
    expect(r.events(service).single['title'], 'Recovered service');
    final series = r.timeline(service, DateTime.utc(2026, 12, 26));
    expect(series.length, 90);
    expect(series[88]['healthy_samples'], 89);
    expect(series.last['status'], 'unknown');
    expect(series.last.containsKey('samples'), isFalse);
  });
  test('application endpoints and response examples survive contract refresh',
      () {
    expect(ApiReference.application.length, 36);
    expect(
        ApiReference.application
            .any((e) => (e.details as Map).containsKey('exampleResponse')),
        isTrue);
    expect(() => ApiReference.parse({'openapi': '2.0', 'paths': {}}),
        throwsFormatException);
  });
  for (final w in [320.0, 860.0, 1340.0]) {
    testWidgets('view history and incident at $w', (t) async {
      await t.binding.setSurfaceSize(Size(w, 650));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: Services(load: () async => sampleReport()))));
      await t.pumpAndSettle();
      await t.tap(find.text('API'));
      await t.pumpAndSettle();
      expect(find.text('Last 90 days'), findsOneWidget);
      await t.ensureVisible(find.text('Recovered service'));
      await t.tap(find.text('Recovered service'));
      await t.pumpAndSettle();
      expect(find.text('Service restored'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
    testWidgets('search, inspect and change reference sections at $w',
        (t) async {
      await t.binding.setSurfaceSize(Size(w, 600));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: ApiPane(load: () async => sampleDocs()))));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'actors');
      await t.pumpAndSettle();
      expect(find.text('POST /ti/search'), findsNothing);
      await t.tap(find.text('GET /actors'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Copy JSON'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '');
      await t.pumpAndSettle();
      for (final key in ['Application API', 'Schemas', 'OpenAPI JSON']) {
        await t.ensureVisible(find.text(key));
        await t.pumpAndSettle();
        await t.tap(find.text(key));
        await t.pumpAndSettle();
      }
      expect(find.byType(TextField), findsNothing);
      expect(find.byTooltip('Copy JSON'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
