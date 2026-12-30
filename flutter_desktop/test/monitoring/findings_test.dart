import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/destinations.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:hanasand_desktop/monitoring/findings.dart';
import 'package:hanasand_desktop/session.dart';

class _FindingSession extends Fake implements DesktopSession {
  _FindingSession({this.user = 'review-user', this.org = 'personal', this.alerts});
  final String user;
  final String org;
  final List<Map<String, dynamic>>? alerts;
  (String, Map<String, String>)? request;
  @override
  String get userId => user;
  @override
  String get organization => org;
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    request = (path, Map.of(query));
    return {
      'visibilityDecision': {'allowed': true},
      'total': alerts?.length ?? 1,
      'nextCursor': null,
      'alerts': alerts ?? [
        {
          'id': 'finding-1',
          'tenantId': 'review-user',
          'organizationId': null,
          'company': 'Example Corp',
          'actor': 'An example actor',
          'matchedTerm': {'value': 'example.invalid'},
          'severity': 'high',
          'reviewState': 'needs_review',
          'deliveryState': 'queued',
          'observedMatchSummary': 'A source-backed report.',
          'recommendedAction': 'Review the source metadata.',
          'lastSeenAt': '2026-12-29T12:00:00Z',
          'evidence': [],
        }
      ],
    };
  }
}

void main() {
  test('Findings route resolves and is session protected', () {
    expect(Destination.matches(Destination.values, '/findings').first,
        Destination.findings);
    expect(Destination.findings.requiresSession, isTrue);
    expect(Destination.visualReviewDestination('top-findings'),
        Destination.findings);
  });

  testWidgets('loads findings with the personal tenant and exposes review details',
      (tester) async {
    final session = _FindingSession();
    await tester.pumpWidget(MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data,
      home: Scaffold(body: FindingsPane(session: session)),
    ));
    await tester.pumpAndSettle();
    expect(session.request?.$1, 'findings/alerts');
    expect(session.request?.$2, {'tenantId': 'review-user', 'limit': '50'});
    expect(find.text('Example Corp'), findsOneWidget);
    expect(find.textContaining('1 matches in 1 loaded findings'), findsOneWidget);
    await tester.tap(find.text('Example Corp'));
    await tester.pumpAndSettle();
    expect(find.text('Matched example.invalid'), findsOneWidget);
    expect(find.text('A source-backed report.'), findsOneWidget);
  });

  testWidgets('rejects findings from another tenant', (tester) async {
    final session = _FindingSession(alerts: [
      {
        'id': 'finding-1',
        'tenantId': 'other-user',
        'organizationId': null,
        'company': 'Wrong tenant',
        'matchedTerm': {'value': 'wrong.invalid'},
        'evidence': [],
      }
    ]);
    await tester.pumpWidget(MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data,
      home: Scaffold(body: FindingsPane(session: session)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Wrong tenant'), findsNothing);
    expect(find.text('Findings could not be loaded. Check access and retry.'),
        findsOneWidget);
  });
}
