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
          'platform': 'Desktop',
          'input': 11.0,
          'output': 3,
          'tools': 2
        };
    return {
      'quotas': [],
      'history': [],
      'runs': [run(0), run(5), run(18), run(40)]
    };
  }
}

void main() {
  testWidgets(
      'Usage retries invalid data and groups UTC windows without refetching',
      (tester) async {
    final session = _Session();
    await tester
        .pumpWidget(MaterialApp(home: UsageAnalytics(session: session)));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('28'), findsWidgets);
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
