import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/destinations.dart';
import 'package:hanasand_desktop/rate_limits.dart';
import 'package:hanasand_desktop/session.dart';

void main() {
  test('Swift /system/rates destination is available to signed-in users', () {
    expect(Destination.matches(Destination.values, '/system/rates').first,
        Destination.rateLimits);
    expect(Destination.rateLimits.requiresSession, isTrue);
  });

  test('rate-limit endpoint supplies expected settings and route data',
      () async {
    final response = await DesktopSession.visualReview()
        .getJson('rate-limit/settings');
    final parsed = RateLimitsPane.parse(response);
    expect(parsed.enabled, isTrue);
    expect(parsed.defaults['anonymous']?['maxRequests'], 60);
    expect(parsed.overrides.single['route'], '/api/status');
    expect(parsed.routes, hasLength(2));
  });

  test('rejects incomplete or malformed rate-limit payloads', () {
    expect(() => RateLimitsPane.parse(const {}), throwsFormatException);
    expect(
        () => RateLimitsPane.parse({
              'settings': {
                'enabled': true,
                'defaults': {'anonymous': {'windowMs': 0, 'maxRequests': 10}},
                'overrides': []
              },
              'routes': []
            }),
        throwsFormatException);
  });
}
