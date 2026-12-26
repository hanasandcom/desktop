import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/control.dart';
import 'package:hanasand_desktop/status.dart';
import 'package:hanasand_desktop/destinations.dart';

void main() {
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
    expect(find.text('Operational'), findsOneWidget);
    expect(find.text('Copy diagnostics'), findsOneWidget);
    expect(find.text('Service status unavailable'), findsNothing);
    expect(checks, 2);
  });
}
