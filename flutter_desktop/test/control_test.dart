import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/control.dart';
import 'package:hanasand_desktop/status.dart';
import 'package:hanasand_desktop/destinations.dart';

void main() {
  test('Control derives health from visible checks and monitoring availability',
      () {
    final checks = [
      for (final name in ['API', 'Website', 'Authentication'])
        <String, dynamic>{
          'service': 'core',
          'check_name': name,
          'status': 'down'
        }
    ];
    final data = {'checks': checks, 'overall': 'up'};
    expect(ServiceReport.parse(data).overall, 'down');
    checks.removeLast();
    expect(ServiceReport.parse(data).overall, 'degraded');
    checks.singleWhere((r) => r['check_name'] == 'API')['status'] = 'up';
    checks.removeLast();
    expect(ServiceReport.parse(data).overall, 'up');
    expect(ServiceReport.parse({...data, 'monitoring': 'unavailable'}).overall,
        'unknown');
    checks.clear();
    expect(ServiceReport.parse(data).overall, 'unknown');
  });

  test('public service pairs survive check, history and incident filtering',
      () {
    final published = [
      for (final (group, name) in [
        ('infrastructure', 'Regions'),
        ('repositories', 'Repositories'),
        ('virtual-machines', 'Virtual Machines'),
      ])
        <String, dynamic>{'service': group, 'check_name': name, 'status': 'up'}
    ];
    final rows = [
      ...published,
      {...published.first, 'check_name': 'Host storage'},
      {...published.last, 'service': 'core'},
      {...published.first, 'message': 'worker abc12345'},
    ];
    final report = ServiceReport.parse({
      'checks': rows,
      'history': rows,
      'incidents': rows,
    });
    expect(report.checks, published);
    expect(report.history, published);
    expect(report.incidents, unorderedEquals(published));
  });

  testWidgets(
      'Control respects scope, requires folder selection, and recovers after failed service reads',
      (t) async {
    int checks = 0, picks = 0;
    final next = Completer<ServiceReport>();
    final visits = <Destination>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ControlPane(
                allowed: {Destination.chat, Destination.infra},
                open: visits.add,
                pick: () async {
                  picks++;
                  return null;
                },
                load: () async {
                  if (++checks == 1) throw StateError('private');
                  return next.future;
                }))));
    expect(find.text('Logs'), findsNothing);
    expect(checks, 0);
    await t.tap(find.text('Open terminal in folder…'));
    await t.pumpAndSettle();
    expect(picks, 1);
    expect(find.byType(Dialog), findsNothing);
    await t.tap(find.text('Infrastructure'));
    expect(visits, [Destination.infra]);
    await t.tap(find.text('Health'));
    await t.pumpAndSettle();
    expect(find.text('Service status unavailable'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
    await t.tap(find.text('Health'));
    await t.pump();
    expect(find.text('Checking…'), findsOneWidget);
    next.complete(ServiceReport([], [], [], overall: 'up'));
    await t.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is Text && w.data == 'Operational'),
        findsOneWidget);
    expect(find.text('Check failed'), findsOneWidget);
    expect(find.text('Run history'), findsOneWidget);
    expect(find.text('Copy diagnostics'), findsOneWidget);
    expect(find.text('Service status unavailable'), findsNothing);
    expect(checks, 2);
  });
  testWidgets(
      'History restores only the current scope and clears without exposing raw status',
      (t) async {
    SharedPreferences.setMockInitialValues({
      'org-a': <String>['bad record']
    });
    final prefs = await SharedPreferences.getInstance();
    Widget app(String scope) => MaterialApp(
        home: Scaffold(
            body: ControlPane(
                key: ValueKey(scope),
                preferences: prefs,
                historyKey: scope,
                allowed: {},
                open: (_) {},
                load: () async =>
                    ServiceReport([], [], [], overall: 'private details'))));
    await t.pumpWidget(app('org-a'));
    await t.tap(find.text('Health'));
    await t.pumpAndSettle();
    expect(prefs.getStringList('org-a').toString(), isNot(contains('private')));
    await t.pumpWidget(app('org-b'));
    await t.pumpAndSettle();
    expect(find.text('Run history'), findsNothing);
    await t.pumpWidget(app('org-a'));
    await t.pumpAndSettle();
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Copy diagnostics'), findsNothing);
    await t.tap(find.text('Clear'));
    await t.pumpAndSettle();
    expect(prefs.getStringList('org-a'), isEmpty);
    expect(find.text('Run history'), findsNothing);
  });
}
