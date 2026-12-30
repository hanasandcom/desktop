import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:hanasand_desktop/usage_analytics.dart';

class _Session extends Fake implements DesktopSession {
  int calls = 0;
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    expect(path, 'billing/subscription');
    if (++calls == 1) return {'error': 'missing subscription'};
    final now = DateTime.now().toUtc();
    Map run(int days) => {
          'day': now
              .subtract(Duration(days: days))
              .toIso8601String()
              .substring(0, 10),
          'hour': days == 0 ? now.toIso8601String() : null,
          'model': 'Test model',
          'runs': 3,
          'chat': 'chat-1',
          'title': 'Fixture conversation',
          'platform': 'Desktop',
          'input': 11.0,
          'output': 3,
          'tools': 2
        };
    return {
      'subscription': {
        'planId': 'Workspace',
        'status': 'active',
        'cancelAtPeriodEnd': true
      },
      'entitlements': [
        {
          'planId': 'Workspace',
          'features': ['Mail', 'Storage']
        }
      ],
      'quotas': [
        {'key': 'seats', 'used': 2, 'limit': 10},
        {'key': 'logBytes', 'used': null, 'limit': 2000000000}
      ],
      'history': [],
      'runs': [run(0), run(5), run(18), run(40)]
    };
  }
}

void main() {
  testWidgets('analytics and weekly review states open their matching views',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: UsageAnalytics(
            key: const ValueKey('analytics'),
            session: DesktopSession.visualReview(subscription: true),
            initialView: 'analytics')));
    await t.pumpAndSettle();
    expect(
        t.widget<ChoiceChip>(
            find.byKey(const ValueKey('usage-view-analytics'))),
        isA<ChoiceChip>().having((chip) => chip.selected, 'selected', true));
    expect(find.text('Usage summary'), findsNothing);
    expect(find.text('By model'), findsOneWidget);
    expect(find.text('Visual review model'), findsWidgets);

    await t.pumpWidget(MaterialApp(
        home: UsageAnalytics(
            key: const ValueKey('weekly'),
            session: DesktopSession.visualReview(subscription: true),
            initialView: 'weekly')));
    await t.pumpAndSettle();
    expect(
        t.widget<ChoiceChip>(
            find.byKey(const ValueKey('usage-view-weekly'))),
        isA<ChoiceChip>().having((chip) => chip.selected, 'selected', true));
    expect(find.text('Usage summary'), findsNothing);
    expect(find.text('Usage by week'), findsOneWidget);
  });

  testWidgets('subscription review switches between active and empty accounts',
      (t) async {
    Future<void> show(bool active) async {
      await t.pumpWidget(MaterialApp(
          home: UsageAnalytics(
              session: DesktopSession.visualReview(subscription: active),
              subscription: true)));
      await t.pumpAndSettle();
    }

    await show(true);
    expect(find.text('Workspace Package'), findsWidgets);
    expect(find.text('Active'), findsOneWidget);
    await show(false);
    expect(find.text('Workspace Package'), findsNothing);
    expect(find.text('No subscription was reported for this account.'),
        findsOneWidget);
  });
  test('forecast requires a full day and ends at the reset boundary', () {
    final meter = {
      'startsAt': '2026-01-01T00:00:00Z',
      'resetsAt': '2026-02-01T00:00:00Z',
      'used': 3
    };
    expect(projectedUsage(meter, DateTime.utc(2026, 1, 1, 23, 59)), isNull);
    expect(projectedUsage(meter, DateTime.utc(2026, 1, 3)), 47);
    expect(projectedUsage(meter, DateTime.utc(2026, 2)), isNull);
    expect(projectedUsage({...meter, 'used': null}, DateTime.utc(2026, 1, 3)),
        isNull);
  });
  testWidgets('weekly usage counts grouped runs and splits conversations',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(900, 1800);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
        MaterialApp(home: UsageAnalytics(session: _Session()..calls = 1)));
    await t.pumpAndSettle();
    expect(find.text('80% left'), findsOneWidget);
    expect(find.textContaining('Reading unavailable'), findsOneWidget);
    await t.tap(find.text('Analytics'));
    await t.pumpAndSettle();
    await t.tap(find.text('Fixture conversation'));
    await t.pumpAndSettle();
    expect(find.text('Test model'), findsNWidgets(3));
    await t.tap(find.text('24h'));
    await t.pumpAndSettle();
    expect(find.text('Usage by week'), findsNothing);
    await t.tap(find.text('30 days'));
    await t.pumpAndSettle();
    await t.tap(find.text('Weekly'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('week-30-0')));
    await t.pumpAndSettle();
    expect(find.text('6'), findsOneWidget);
    expect(find.byKey(const ValueKey('week-30-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('week-30-1')), findsNothing);
  });
  test('portal response must be an HTTPS Stripe billing URL', () {
    for (final value in [
      null,
      7,
      'http://billing.stripe.com/session',
      'https://billing.stripe.com.evil.invalid/',
      'https://other@billing.stripe.com/',
      'https://billing.stripe.com:456/'
    ]) {
      expect(billingPortalUri({'url': value}), isNull);
    }
    expect(
        billingPortalUri(
            {'url': 'https://billing.stripe.com/p/session/example'})?.host,
        'billing.stripe.com');
  });
  testWidgets('subscription shows plan, cancellation, access and allowances',
      (t) async {
    final account = _Session()..calls = 1;
    await t.pumpWidget(MaterialApp(
        home: UsageAnalytics(session: account, subscription: true)));
    await t.pumpAndSettle();
    expect(find.text('Active'), findsOneWidget);
    expect(
        find.text('Scheduled to end after the current period'), findsOneWidget);
    expect(find.text('Mail · Storage'), findsOneWidget);
    expect(find.text('2 / 10'), findsOneWidget);
    await t.ensureVisible(find.text('Usage analytics'));
    await t.tap(find.text('Usage analytics'));
    await t.pumpAndSettle();
    await t.tap(find.text('Analytics'));
    await t.pumpAndSettle();
    expect(find.text('By platform'), findsOneWidget);
  });
  testWidgets(
      'Usage retries invalid data and groups UTC windows without refetching',
      (tester) async {
    final session = _Session();
    await tester
        .pumpWidget(MaterialApp(home: UsageAnalytics(session: session)));
    await tester.pumpAndSettle();
    expect(find.text('Usage & billing'), findsOneWidget);
    await tester.tap(find.textContaining('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('28'), findsWidgets);
    expect(find.text('Usage summary'), findsOneWidget);
    await tester.tap(find.text('Analytics'));
    await tester.pumpAndSettle();
    expect(find.text('Test model'), findsWidgets);
    for (final (label, value) in [
      ('By platform', 'Desktop'),
      ('24h', '14'),
      ('30 days', '42')
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text(value), findsWidgets);
    }
    expect(session.calls, 2);
  });
}
