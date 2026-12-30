import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/dashboard_overview.dart';
import 'package:hanasand_desktop/destinations.dart';
import 'package:hanasand_desktop/session.dart';

class _OverviewSession extends Fake implements DesktopSession {
  _OverviewSession({this.user = 'review-user', this.org = 'personal'});
  final String user;
  final String org;
  @override
  String get userId => user;
  @override
  String get organization => org;
  final requests = <(String, Map<String, String>)>[];
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    requests.add((path, Map.of(query)));
    if (path == 'findings/product') {
      return _snapshot(org == 'personal' ? user : org);
    }
    if (path == 'cases') return const {'total': 3};
    throw StateError('Unexpected request: $path');
  }
}

Map<String, dynamic> _snapshot(String tenantId) => {
      'schemaVersion': 'dwm.product.v1',
      'generatedAt': '2026-12-30T12:00:00Z',
      'tenantId': tenantId,
      'watchlist': [
        {'value': 'example.invalid', 'kind': 'domain'}
      ],
      'alerts': [
        {
          'reviewState': 'open',
          'firstSeenAt': DateTime.now().toUtc().toIso8601String(),
          'evidence': [
            {'sourceName': 'Example source'}
          ]
        },
        {
          'reviewState': 'resolved',
          'firstSeenAt': '2026-10-01T12:00:00Z',
          'evidence': []
        }
      ],
      'sourceCoverage': [
        {
          'family': 'index',
          'label': 'Index',
          'sourceCount': 1,
          'activeCount': 1,
          'health': 'healthy',
          'detail': 'Review source'
        },
        {
          'family': 'archive',
          'label': 'Archive',
          'sourceCount': 1,
          'activeCount': 0,
          'health': 'degraded',
          'detail': 'Review source'
        }
      ],
      'readiness': {'decision': 'production_ready_with_live_sources', 'blockers': []}
    };

void main() {
  test('dashboard and analytics aliases resolve to Overview', () {
    for (final route in ['/dashboard', '/dashboard/overview', 'overview']) {
      expect(Destination.matches(Destination.values, route).first,
          Destination.overview);
    }
    expect(Destination.overview.requiresSession, isTrue);
  });

  test('monitoring overview validates tenant and counts only open/recent data',
      () {
    final parsed = DashboardOverviewPane.parseSnapshot(
        _snapshot('review-user'),
        expectedTenant: 'review-user');
    expect(parsed.watchTerms, 1);
    expect(parsed.openAlerts, 1);
    expect(parsed.recentMatches, 1);
    expect(parsed.healthySources, 1);
    expect(parsed.latestEvidenceSource, 'Example source');
    expect(
        () => DashboardOverviewPane.parseSnapshot(_snapshot('other-user'),
            expectedTenant: 'review-user'),
        throwsFormatException);
    expect(
        () => DashboardOverviewPane.parseSnapshot(
            {..._snapshot('review-user'), 'sourceCoverage': [null]},
            expectedTenant: 'review-user'),
        throwsFormatException);
  });

  test('case summary rejects booleans, fractional and negative totals', () {
    expect(DashboardOverviewPane.parseOpenCaseCount({'total': 4}), 4);
    for (final total in [true, -1, 1.5, double.infinity]) {
      expect(() => DashboardOverviewPane.parseOpenCaseCount({'total': total}),
          throwsFormatException);
    }
  });

  testWidgets('overview requests the two scoped data contracts and renders them',
      (tester) async {
    final session = _OverviewSession();
    await tester.pumpWidget(MaterialApp(
        home: DashboardOverviewPane(session: session)));
    await tester.pumpAndSettle();
    expect(session.requests.map((request) => request.$1),
        ['findings/product', 'cases']);
    expect(session.requests.last.$2,
        {'summary': 'true', 'openOnly': 'true'});
    expect(find.text('ACTIVE WATCH TERMS'), findsOneWidget);
    expect(find.text('OPEN CASES'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Collection is active'), findsOneWidget);
  });

  testWidgets('organization overview carries and verifies the selected scope',
      (tester) async {
    final session = _OverviewSession(user: 'review-user', org: 'org-123');
    await tester.pumpWidget(MaterialApp(
        home: DashboardOverviewPane(session: session)));
    await tester.pumpAndSettle();
    expect(session.requests.first.$2, {'organizationId': 'org-123'});
    expect(session.requests.last.$2,
        {'organizationId': 'org-123', 'summary': 'true', 'openOnly': 'true'});
    expect(find.text('Organization monitoring'), findsOneWidget);
    expect(find.text('ACTIVE WATCH TERMS'), findsOneWidget);
  });
}
