import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/organization_team.dart';
import 'package:hanasand_desktop/session.dart';

class _Team extends Fake implements DesktopSession {
  _Team(this.organization, this.role);
  @override
  final String organization;
  @override
  final String userId = 'demo';
  final String role;
  final paths = <String>[];
  bool denied = false;
  String? wrong;
  Completer<Object?>? wait;
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    paths.add(path);
    if (denied) throw const SessionFailure(403);
    if (path == 'organizations/$organization/members')
      return {
        'organization': {
          'id': wrong == 'org' ? 'other' : organization,
          'lifecycleStatus': wrong == 'inactive' ? 'paused' : 'active',
          'role': role
        },
        'members': [
          {
            'name': 'Member $organization',
            'organizationId': wrong == 'member' ? 'other' : organization,
            'userId': wrong == 'actor' ? 'other' : userId,
            'role': wrong == 'role' ? 'reader' : role,
            'status': 'active'
          }
        ]
      };
    if (path == 'organizations/$organization/invites') {
      if (wait != null) return wait!.future;
      return {
        'invites': [
          {
            'organizationId': organization,
            'tenantId': wrong == 'tenant' ? 'other' : organization,
            'status': 'pending',
            'email': 'guest@example.invalid',
            'id': 'private',
            'role': 'reader'
          }
        ]
      };
    }
    throw StateError(path);
  }
}

void main() {
  test('Only active managers request pending invites', () async {
    for (final role in ['reader', 'content', 'admin', 'owner']) {
      final s = _Team('demo-org', role);
      final rows = await loadTeam(s);
      final count = ['admin', 'owner'].contains(role) ? 2 : 1;
      expect(s.paths, hasLength(count));
      expect(rows, hasLength(count));
      expect(rows.toString(), isNot(contains('private')));
    }
  });
  test('Personal or invalid scope performs no read', () async {
    for (final id in ['personal', '../x', '']) {
      final s = _Team(id, 'admin');
      await expectLater(loadTeam(s), throwsA(isA<SessionFailure>()));
      expect(s.paths, isEmpty);
    }
  });
  test('Reject mismatched organization, actor, role, member and tenant',
      () async {
    for (final mismatch in [
      'org',
      'inactive',
      'member',
      'actor',
      'role',
      'tenant'
    ]) {
      final s = _Team('org', 'admin')..wrong = mismatch;
      await expectLater(loadTeam(s),
          throwsA(anyOf(isA<SessionFailure>(), isA<FormatException>())));
      expect(s.paths.length, mismatch == 'tenant' ? 2 : 1);
    }
  });
  Widget app(_Team s, {bool visible = true}) => MaterialApp(
      home: Scaffold(
          body: TickerMode(
              enabled: visible, child: OrganizationTeam(session: s))));
  testWidgets('Late admin reads never replace a new workspace', (t) async {
    final first = _Team('a', 'admin')..wait = Completer<Object?>();
    final second = _Team('b', 'reader');
    await t.pumpWidget(app(first));
    await t.pump();
    expect(first.paths, hasLength(2));
    await t.pumpWidget(app(second));
    await t.pumpAndSettle();
    first.wait!.complete({'invites': []});
    await t.pumpAndSettle();
    expect(find.text('Member b'), findsOneWidget);
    expect(find.text('Member a'), findsNothing);
  });
  testWidgets('Visibility rechecks access and removes revoked data', (t) async {
    final s = _Team('a', 'admin');
    await t.pumpWidget(app(s));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'guest');
    await t.pump();
    expect(find.text('Member a'), findsNothing);
    expect(find.text('guest@example.invalid'), findsOneWidget);
    await t.pumpWidget(app(s, visible: false));
    await t.pump();
    expect(find.text('guest@example.invalid'), findsNothing);
    s.denied = true;
    await t.pumpWidget(app(s));
    await t.pumpAndSettle();
    expect(find.text('Team unavailable'), findsOneWidget);
    expect(find.text('guest@example.invalid'), findsNothing);
    s.denied = false;
    await t.tap(find.byTooltip('Refresh'));
    await t.pumpAndSettle();
    expect(find.text('guest@example.invalid'), findsOneWidget);
  });
}
