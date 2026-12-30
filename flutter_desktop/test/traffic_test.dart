import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/destinations.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:hanasand_desktop/traffic.dart';

void main() {
  test('Swift /traffic route resolves to authenticated Traffic destination', () {
    expect(Destination.matches(Destination.values, '/traffic').first,
        Destination.traffic);
    expect(Destination.traffic.requiresSession, isTrue);
    expect(Destination.visualReviewDestination('top-traffic'), Destination.traffic);
    expect(Destination.visualReviewDestination('top-traffic-loaded'),
        Destination.traffic);
  });

  test('traffic view reads the documented domains, metrics and records shapes',
      () async {
    final session = DesktopSession.visualReview();
    final domains = await session.getJson('traffic/domains');
    final metrics = await session.getJson('traffic/metrics');
    final records = await session.getJson('traffic/records', query: {
      'page': '1',
      'limit': '12',
    });
    final parsed = TrafficPane.parse(metrics);
    expect((domains as Map)['domains'], contains('api.hanasand.com'));
    expect(parsed.totalRequests, 1842);
    expect(parsed.averageRequestTime, 84.6);
    expect(parsed.topPaths.first.key, '/api/status');
    expect((records as Map)['result'], hasLength(1));
  });

  test('rejects incomplete traffic payloads instead of showing fake zeros', () {
    expect(() => TrafficPane.parse(const {}), throwsFormatException);
    expect(
        () => TrafficPane.parse({
              'total_requests': 1,
              'avg_request_time': 2,
              'error_rate': 3,
              'top_methods': [],
              'top_status_codes': [],
              'top_domains': [],
              'top_os': [],
              'top_browsers': [],
              'requests_over_time': [],
              'top_error_paths': [],
              'top_slow_paths': [],
              'top_paths': [],
            }),
        throwsFormatException);
  });

  testWidgets('Traffic refresh renders returned values and 30 second cadence',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data,
      home: Scaffold(
          body: TrafficPane(session: DesktopSession.visualReview())),
    ));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Traffic summary'), findsOneWidget);
    expect(find.text('1842 tracked requests'), findsOneWidget);
    expect(find.textContaining('refreshes every 30 seconds while open.'),
        findsOneWidget);
    expect(find.text('/api/status'), findsWidgets);
  });
}
