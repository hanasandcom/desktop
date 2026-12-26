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
  final writes = <Map<String, dynamic>>[];
  String? targetRole;
  @override
  Future<Object?> patchMemberRole(
      String member, Map<String, dynamic> body) async {
    writes.add({...body, 'user': member});
    return {
      'member': {
        'organizationId': organization,
        'userId': member,
        'role': body['role'],
        'status': 'active'
      },
      'roleChange': {
        'organizationId': organization,
        'tenantId': organization,
        'targetUserId': member,
        'actorId': userId,
        'previousRole': targetRole,
        'newRole': body['role'],
        'requestId': wrongReceipt ? 'x' : body['requestId']
      }
    };
  }

  @override
  Future<Object?> deleteWithBody(String path, Map<String, dynamic> body) async {
    writes.add({...body, 'path': path});
    return {
      'member': {
        'organizationId': organization,
        'userId': 'alex',
        'role': targetRole,
        'status': 'removed'
      },
      'memberRemovalCleanup': {
        'organizationId': organization,
        'tenantId': organization,
        'targetUserId': 'alex',
        'targetRole': targetRole
      }
    };
  }

  String inviteId = 'private';
  bool wrongReceipt = false;
  @override
  Future<Object?> postJson(String path, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    writes.add({...body, 'path': path});
    if (path.endsWith('/actions')) {
      final status = body['action'] == 'resend' ? 'pending' : 'revoked';
      return {
        'invite': {'id': inviteId, 'status': status},
        'inviteAction': {
          'inviteId': inviteId,
          'status': status,
          'previousStatus': 'pending',
          'email': 'guest@example.invalid',
          'role': 'reader',
          'organizationId': organization,
          'tenantId': organization,
          'actorId': userId,
          'action': body['action'],
          'requestId': wrongReceipt ? 'other' : body['requestId']
        }
      };
    }
    return {
      'organizationId': organization,
      'actorId': wrongReceipt ? 'other' : userId,
      'invites': [
        for (final email in body['emails'])
          {
            'email': email,
            'organizationId': organization,
            'tenantId': organization,
            'role': body['role'],
            'status': 'pending'
          }
      ]
    };
  }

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
          if (targetRole != null)
            {
              'name': 'Alex Morgan',
              'userId': 'alex',
              'role': targetRole,
              'status': 'active',
              'organizationId': organization
            },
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
            'id': inviteId,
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
  for (final label in ['Resend', 'Revoke']) {
    testWidgets(
        '$label checks target, requires confirmation and verifies receipt',
        (t) async {
      final s = _Team('a', 'admin');
      await t.pumpWidget(app(s));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip(label));
      await t.pumpAndSettle();
      expect(s.writes, isEmpty);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(s.writes, isEmpty);
      await t.tap(find.byTooltip(label));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(
          s.writes.single['path'], 'organizations/a/invites/private/actions');
      expect(s.writes.single['action'], label.toLowerCase());
      expect(
          find.text(
              label == 'Resend' ? 'Invitation resent.' : 'Invitation revoked.'),
          findsOneWidget);
    });
  }
  for (final failure in ['denied', 'replaced', 'receipt', 'scope']) {
    testWidgets('Invite action fails closed on $failure', (t) async {
      final s = _Team('a', 'owner');
      await t.pumpWidget(app(s));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Revoke'));
      await t.pumpAndSettle();
      if (failure == 'denied') s.denied = true;
      if (failure == 'replaced') s.inviteId = 'replacement';
      if (failure == 'receipt') s.wrongReceipt = true;
      if (failure == 'scope') {
        await t.pumpWidget(app(_Team('b', 'reader')));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Revoke'));
      await t.pumpAndSettle();
      expect(s.writes, hasLength(failure == 'receipt' ? 1 : 0));
      expect(find.text('Invitation revoked.'), findsNothing);
      if (failure != 'scope')
        expect(find.text('Invitation change unconfirmed.'), findsOneWidget);
    });
  }
  testWidgets('Owners, self and admin peers cannot be targeted', (t) async {
    for (final actor in ['admin', 'owner', 'reader']) {
      for (final target in ['admin', 'owner', 'reader']) {
        final s = _Team('a', actor)..targetRole = target;
        await t.pumpWidget(app(s));
        await t.pumpAndSettle();
        final can = actor != 'reader' &&
            target != 'owner' &&
            (actor == 'owner' || target != 'admin');
        expect(
            find.byTooltip('Change role'), can ? findsOneWidget : findsNothing);
        expect(find.byTooltip('Remove member'),
            can ? findsOneWidget : findsNothing);
        expect(s.writes, isEmpty);
      }
    }
  });
  for (final action in ['remove', 'change', 'stale', 'receipt', 'cancel']) {
    testWidgets('Team member review: $action', (t) async {
      final s = _Team('a', 'admin')..targetRole = 'reader';
      await t.pumpWidget(app(s));
      await t.pumpAndSettle();
      final remove = action == 'remove' || action == 'cancel';
      await t.tap(find.byTooltip(remove ? 'Remove member' : 'Change role'));
      await t.pumpAndSettle();
      if (!remove) {
        expect(find.text('Admin'), findsOneWidget);
        await t.tap(find.text('Editor'));
        await t.pumpAndSettle();
      }
      expect(find.textContaining('Alex Morgan (alex)'), findsOneWidget);
      expect(s.writes, isEmpty);
      if (action == 'stale') s.targetRole = 'owner';
      if (action == 'receipt') s.wrongReceipt = true;
      await t.tap(find.text(action == 'cancel'
          ? 'Cancel'
          : remove
              ? 'Remove'
              : 'Change role'));
      await t.pumpAndSettle();
      if (action == 'stale' || action == 'cancel')
        expect(s.writes, isEmpty);
      else if (remove)
        expect(s.writes.single['path'], 'organizations/a/members/alex');
      else {
        expect(s.writes.single['role'], 'content');
        expect(s.writes.single['user'], 'alex');
      }
      if (action == 'stale' || action == 'receipt')
        expect(find.text('Membership change unconfirmed.'), findsOneWidget);
      if (action == 'change')
        expect(find.text('Role updated.'), findsOneWidget);
      if (action == 'remove')
        expect(find.text('Member removed.'), findsOneWidget);
    });
  }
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

  test('Invites limit unique normalized addresses to 25', () {
    expect(inviteAddresses('Demo@example.invalid; demo@example.invalid'),
        ['demo@example.invalid']);
    expect(inviteAddresses('bad'), isEmpty);
    expect(
        inviteAddresses(
            List.generate(26, (i) => '$i@example.invalid').join(',')),
        isEmpty);
  });
  for (final scenario in ['admin', 'denied', 'unknown', 'duplicate']) {
    testWidgets('Invite explicit review $scenario', (t) async {
      final s = _Team('a', 'admin')..wrongReceipt = scenario == 'unknown';
      await t.pumpWidget(app(s));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Invite members'));
      await t.pumpAndSettle();
      final email = scenario == 'duplicate'
          ? 'guest@example.invalid'
          : 'new@example.invalid';
      await t.enterText(find.byType(TextFormField), email);
      await t.pump();
      await t.tap(find.text('Editor'));
      await t.pumpAndSettle();
      await t.pumpWidget(app(s, visible: false));
      await t.pump();
      await t.pumpWidget(app(s));
      await t.pumpAndSettle();
      expect(find.text(email), findsOneWidget);
      await t.tap(find.text('Review'));
      await t.pumpAndSettle();
      expect(s.writes, isEmpty);
      s.denied = scenario == 'denied';
      final send = t
          .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Send invitations'))
          .onPressed!;
      send();
      send();
      await t.pumpAndSettle();
      if (s.denied || scenario == 'duplicate') {
        expect(s.writes, isEmpty);
      } else {
        expect(s.writes, [
          {
            'path': 'organizations/a/invites',
            'emails': [email],
            'role': 'content'
          }
        ]);
      }
      if (scenario == 'unknown') {
        expect(find.text('Send invitations'), findsNothing);
        expect(find.text('Check invitations'), findsOneWidget);
      }
    });
  }
}
