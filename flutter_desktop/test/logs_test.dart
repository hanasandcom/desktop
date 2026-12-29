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
  bool many = false;
  Map<String, dynamic>? page;
  final slow = Completer<Object?>();
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    requests.add(query);
    if (page != null) return page;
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
        if (many)
          for (int i = 3; i < 34; i++)
            {
              'id': i,
              'normalized': {'message': 'row-$i'}
            },
        if (query['cursor'] == 'next')
          {
            'id': 2,
            'normalized': {'message': 'Older'}
          }
      ],
      if (query['cursor'] == null && query['hours'] == '24')
        'next_cursor': 'next'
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
  testWidgets('log analytics refreshes while open and stops on dismissal',
      (t) async {
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    session.page = {
      'current': {
        'pps': 245,
        'eps': 13,
        'historical_eps': 2,
        'npps': 0.8,
        'remaining': 54
      },
      'history': [
        for (int i = 0; i < 288; i++)
          {'sampled_at': 'sample-$i', 'pps': i, 'eps': 5, 'npps': 0.2}
      ]
    };
    await t.tap(find.byTooltip('Log analytics'));
    await t.pumpAndSettle();
    expect(find.text('245'), findsOneWidget);
    final before = session.requests.length;
    await t.pump(const Duration(seconds: 6));
    expect(session.requests.length, before + 1);
    await t.tap(find.byType(CloseButton));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 6));
    expect(session.requests.length, before + 1);
  });
  testWidgets('invalid log pages offer retry instead of reporting no events',
      (t) async {
    session.page = {
      'rows': [
        {'normalized': {}}
      ]
    };
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    expect(find.text('No events'), findsNothing);
    session.page = {'rows': [], 'next_cursor': 1};
    await t.tap(find.textContaining('Retry'));
    await t.pumpAndSettle();
    session.page = {'rows': []};
    await t.tap(find.textContaining('Retry'));
    await t.pumpAndSettle();
    expect(find.text('No events'), findsOneWidget);
  });
  testWidgets('other workspaces cannot read internal events', (t) async {
    session.organization = 'personal';
    await t.pumpWidget(view());
    expect(session.requests, isEmpty);
  });
  testWidgets('deduplicates pages and drops cached events on denial',
      (t) async {
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    expect(session.requests.last['cursor'], 'next');
    await t.pumpAndSettle();
    expect(find.text('Started'), findsOneWidget);
    expect(find.text('Older'), findsOneWidget);
    expect(find.text('Older events'), findsNothing);
    session.denied = true;
    await t.tap(find.byIcon(Icons.refresh_rounded));
    await t.pumpAndSettle();
    expect(find.text('Started'), findsNothing);
    expect(find.text('Older'), findsNothing);
    expect(find.textContaining('Retry'), findsOneWidget);
  });
  testWidgets('scroll loads history and keeps viewport on resume', (t) async {
    session.many = true;
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    expect(session.requests.length, 1);
    final controller = t.widget<ListView>(find.byType(ListView)).controller!;
    controller.jumpTo(controller.position.maxScrollExtent);
    await t.pumpAndSettle();
    expect(session.requests.last['cursor'], 'next');
    final offset = controller.offset;
    await t.pumpWidget(view(visible: false));
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    expect(controller.offset, offset);
    controller.jumpTo(controller.position.maxScrollExtent);
    await t.pumpAndSettle();
    expect(find.text('Older'), findsOneWidget);
  });
  testWidgets('exact nested error route opens the error feed', (t) async {
    final feed = LogFeed.fromPath('/dashboard/logs/errors/')!;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: LogPane(session: session, initialFeed: feed))));
    await t.pumpAndSettle();
    expect(find.text('Missing file'), findsOneWidget);
    expect(LogFeed.fromPath('/logs/realtime'), LogFeed.realtime);
    expect(LogFeed.fromPath('analyze logs'), isNull);
  });
  testWidgets('late search cannot replace errors', (t) async {
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'slow');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    await t.tap(find.text('Events'));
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
    await t.tap(find.text('Events'));
    await t.pumpAndSettle();
    await t.tap(find.text('Realtime').last);
    await t.pumpAndSettle();
    expect(session.requests.last.containsKey('realtime'), isFalse);
    expect(session.requests.last['hours'], '1');
    await t.pump(const Duration(seconds: 11));
    expect(session.requests.length, 4);
    await t.pumpWidget(view(visible: false));
    await t.pump(const Duration(seconds: 22));
    expect(session.requests.length, 4);
    await t.pumpWidget(view());
    await t.pumpAndSettle();
    expect(session.requests.length, 5);
    await t.pumpWidget(const SizedBox());
  });
}
