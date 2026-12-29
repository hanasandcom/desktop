import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/monitoring/cases.dart';
import 'package:hanasand_desktop/session.dart';

typedef Row = Map<String, dynamic>;

class CaseFixture extends Fake implements DesktopSession {
  @override
  final String organization;
  CaseFixture([this.organization = 'personal']);
  bool allowed = true, foreign = false, timeout = false;
  bool malformed = false;
  final queries = <Map<String, String>>[];
  final writes = <Row>[];
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    queries.add(query);
    final item = {
      'id': 'HA-123',
      'title': 'HA-123 · Checkout',
      'summary': 'Checkout returned HTTP 503.',
      'source': 'monitoring',
      'organizationId': foreign
          ? 'wrong'
          : organization == 'personal'
              ? null
              : organization,
      'assignedOwner': 'demo',
      'updatedAt': '2026-12-26T11:55:00Z',
      'status': 'open',
      'severity': 'high',
      'canManage': allowed,
      'notificationsEnabled': true
    };
    if (path == 'cases/monitoring')
      return {
        'items': [
          item,
          {
            ...item,
            'id': 'HA-122',
            'title': 'HA-122 · Search',
            'summary': 'Elevated latency',
            'severity': 'medium',
            'status': 'in_progress'
          }
        ]
      };
    final page = int.parse(query['eventsPage']!);
    return {
      'case': {
        ...item,
        'eventPage': page,
        'eventSnapshot': '2026-12-26T11:55:00Z',
        'eventTotal': 51,
        'events': [
          if (malformed) null,
          {
            'id': 'recent',
            'message': 'Service unavailable',
            'durationMs': 170,
            'outcome': 'failure',
            'startedAt': '2026-12-26T11:54:00Z'
          },
          if (page > 0)
            {'id': 'early', 'message': 'Earlier sample', 'outcome': 'warning'}
        ],
        'comments': [
          {
            'author': 'demo',
            'body': 'Investigating the latest deploy.',
            'createdAt': '2026-12-26T11:55:00Z'
          }
        ],
        'currentCheck': {
          'checkType': 'https',
          'endpoint': 'https://example.invalid/health',
          'timeoutSeconds': 10,
          'retryCount': 2
        }
      }
    };
  }

  @override
  Future<Object?> patchMonitoringCase(String id, Row body) async {
    writes.add(body);
    if (timeout) throw const SessionFailure(504);
    return {'ok': true};
  }
}

Future<void> selectCase(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  Future<CaseFixture> open(WidgetTester t, {bool foreign = false}) async {
    final f = CaseFixture('team')..foreign = foreign;
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: MonitoringCases(session: f))));
    await t.pumpAndSettle();
    if (!foreign) await selectCase(t, find.text('HA-123 · Checkout'));
    return f;
  }

  testWidgets('malformed check history is not silently truncated', (t) async {
    final f = CaseFixture()..malformed = true;
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: MonitoringCases(session: f))));
    await t.pumpAndSettle();
    await selectCase(t, find.text('HA-123 · Checkout'));
    expect(find.text('Reload cases'), findsOneWidget);
    expect(f.writes, isEmpty);
  });
  testWidgets('cross organization response fails closed', (t) async {
    await open(t, foreign: true);
    expect(find.text('HA-123 · Checkout'), findsNothing);
    expect(find.text('Reload cases'), findsOneWidget);
  });
  testWidgets('older runs use stable snapshot and deduplicate', (t) async {
    final f = await open(t);
    await selectCase(t, find.text('Check runs'));
    await selectCase(t, find.text('Older runs'));
    expect(f.queries.last, {
      'organizationId': 'team',
      'eventsPage': '1',
      'eventsAt': '2026-12-26T11:55:00Z'
    });
    expect(find.text('Service unavailable'), findsOneWidget);
    expect(find.text('Earlier sample'), findsOneWidget);
  });
  for (final mode in ['revoked', 'normal', 'timeout']) {
    testWidgets('review before resolution $mode', (t) async {
      final f = await open(t);
      await selectCase(t, find.byTooltip('Case actions'));
      await selectCase(t, find.text('Status · Resolved'));
      expect(
          t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
      await t.enterText(find.byType(TextField), 'Restored service');
      await t.pumpAndSettle();
      expect(f.writes, isEmpty);
      f.allowed = mode != 'revoked';
      f.timeout = mode == 'timeout';
      await selectCase(t, find.text('Resolve'));
      if (mode == 'revoked') {
        expect(f.writes, isEmpty);
        return;
      }
      expect(f.writes, [
        {'status': 'resolved', 'comment': 'Restored service'}
      ]);
      if (f.timeout) {
        await selectCase(t, find.text('Change unconfirmed. Reload case'));
        expect(f.writes, hasLength(1));
      }
    });
  }
}
