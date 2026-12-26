import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/logs.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:material_ui/material_ui.dart';

class _Session extends Fake implements DesktopSession {
  @override
  String organization = logsOrganization;
  final requests = <Map<String, String>>[];
  bool denied = false;
  final slow = Completer<Object?>();
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    requests.add(query);
    if (denied) throw const SessionFailure(403);
    if (query['search'] == 'slow') return slow.future;
    if (path == 'logs/errors')
      return {
        'errors': [
          {'id': 'api-1', 'message': 'Missing file'}
        ]
      };
    expect(path, 'logs/search');
    return {
      'rows': [
        {
          'id': 1,
          'normalized': {'message': 'Started'}
        },
        if (query['cursor'] == 'next')
          {
            'id': 2,
            'normalized': {'message': 'Older'}
          }
      ],
      if (query['cursor'] == null) 'next_cursor': 'next'
    };
  }
}

void main() {
  late _Session session;
  setUp(() => session = _Session());
  Widget view({bool visible = true}) => MaterialApp(
      home: Scaffold(
          body:
              TickerMode(enabled: visible, child: LogPane(session: session))));
  testWidgets('other workspaces cannot read internal events', (t) async {
    session.organization = 'personal';
    await t.pumpWidget(view());
    expect(session.requests, isEmpty);
  });
  testWidgets('deduplicates pages and drops cached events on denial',
      (t) async {
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    await t.tap(find.text('Older events'));
    await t.pumpAndSettle();
    expect(find.text('Started'), findsOneWidget);
    expect(find.text('Older'), findsOneWidget);
    expect(find.text('Older events'), findsNothing);
    session.denied = true;
    await t.tap(find.byIcon(Icons.refresh));
    await t.pumpAndSettle();
    expect(find.text('Started'), findsNothing);
    expect(find.text('Older'), findsNothing);
    expect(find.textContaining('Retry'), findsOneWidget);
  });
  testWidgets('late search cannot replace errors', (t) async {
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'slow');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    await t.tap(find.text('Search'));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Errors').last);
    await t.pumpAndSettle();
    expect(session.requests.last['q'], 'slow');
    session.slow.complete({'rows': []});
    await t.pumpAndSettle();
    expect(find.text('Missing file'), findsOneWidget);
  });
  testWidgets('live reads pause when hidden and resume on return', (t) async {
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    await t.tap(find.text('Search'));
    await t.pumpAndSettle();
    await t.tap(find.text('Realtime').last);
    await t.pumpAndSettle();
    expect(session.requests.last['realtime'], '1');
    await t.pump(const Duration(seconds: 11));
    expect(session.requests.length, 3);
    await t.pumpWidget(view(visible: false));
    await t.pump(const Duration(seconds: 22));
    expect(session.requests.length, 3);
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    expect(session.requests.length, 4);
    await t.pumpWidget(const SizedBox());
  });
}
