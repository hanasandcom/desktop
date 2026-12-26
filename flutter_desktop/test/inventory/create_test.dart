import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/inventory/vm_setup.dart';
import 'package:hanasand_desktop/inventory/vm_inventory.dart';

const os = 'ubuntu-24.04';
const plan = {
  'summary': 'A demo site',
  'services': ['nginx', 'website'],
  'packages': ['curl'],
  'website': {'title': 'Hello', 'tagline': '', 'sections': []},
  'organization_id': 'other',
  'owner': 'other',
  'name': 'other',
  'provision_local': false
};

class _Harness {
  int checks = 0, reads = 0;
  bool deny = false, duplicate = false;
  final sends = <String>[];
  final bodies = <Json>[];
  Object? receipt = {'name': 'demo', 'organization_id': 'team'};
  Future<void> mount(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: VmInventory(
                organization: 'team',
                authorizeCreation: () async {
                  checks++;
                  if (deny) throw StateError('Denied');
                },
                load: () async {
                  reads++;
                  return [
                    if (duplicate) {'name': 'demo'}
                  ];
                },
                post: (path, body) async {
                  sends.add(path);
                  bodies.add(body);
                  return path == 'vm/setup-plan' ? plan : receipt;
                }))));
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('Create VM'));
    await t.enterText(find.widgetWithText(TextField, 'VM name'), 'demo');
    await t.pump();
  }
}

Future<void> tap(WidgetTester t, Finder target) async {
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  test('plan cannot set scope, identity or override provisioning fields', () {
    final setup = VmSetup.fromPlan(plan, os);
    final data = setup.payload('demo', os, allocations.first, 'personal');
    expect(
        data.keys,
        unorderedEquals([
          'name',
          'resources',
          'os',
          'services',
          'custom_apt_packages',
          'website'
        ]));
    expect(data['name'], 'demo');
    expect(data['website']['title'], 'Hello');
    expect(
        setup.payload('demo', os, allocations.first, 'org')['organization_id'],
        'org');
  });
  test('rejects unsupported services, unsafe packages, URLs and project paths',
      () {
    for (final edit in [
      {
        'services': ['unknown']
      },
      {
        'packages': ['-x']
      },
      {
        'packages': ['curl;whoami']
      },
      {
        'website': {
          'title': 'hello',
          'tagline': '',
          'sections': [],
          'gallery': [
            {'url': 'http://example.org/image', 'alt': 'title', 'caption': ''}
          ]
        }
      },
      {
        'projectFiles': [
          {'path': '../package.json', 'content': '{}'}
        ]
      },
      {
        'projectFiles': [
          {'path': '.env', 'content': ''}
        ]
      },
    ]) {
      expect(() => VmSetup.fromPlan({...plan, ...edit}, os),
          throwsFormatException);
    }
  });
  test('allocation, reserved names, loaders and explicit EULA are enforced',
      () {
    final setup = VmSetup();
    for (final id in [
      'x',
      'a-',
      '1a',
      'VM',
      '../bad',
      'warmv-abc123',
      'unclaimed-abc123'
    ]) {
      expect(validVmName(id), isFalse);
    }
    for (final size in [(0, 2, 20), (1, 65, 40), (2, 2, 19), (10, 64, 101)]) {
      expect(() => setup.payload('vm', os, size, ''), throwsFormatException);
    }
    expect(
        () =>
            setup.payload('vm', 'ubuntu-24.04-desktop', allocations.first, ''),
        throwsFormatException);
    setup.services.add('minecraft-java');
    setup.loader = 'FORGE';
    expect(() => setup.payload('vm', os, allocations.last, ''),
        throwsFormatException);
    setup.accepted = true;
    expect(() => setup.payload('vm', os, allocations.first, ''),
        throwsFormatException);
    setup.addons.add('jei');
    expect(setup.payload('vm', os, allocations.last, '')['minecraft_addons'],
        ['jei']);
    setup.loader = 'FABRIC';
    expect(() => setup.payload('vm', os, allocations.last, ''),
        throwsFormatException);
  });
  test('game servers are scoped to supported OS and resources', () {
    final setup = VmSetup()..services.add('game-cs2');
    expect(() => setup.payload('vm', os, allocations.last, ''),
        throwsFormatException);
    expect(() => setup.payload('vm', 'debian-13', (4, 8, 100), ''),
        throwsFormatException);
    expect(setup.payload('vm', os, (4, 8, 100), '')['resources']['disk'],
        '100GiB');
  });
  testWidgets(
      'collapsed manual options, Enter generates only, explicit review before create and refresh',
      (t) async {
    final f = _Harness();
    await f.mount(t);
    expect(find.text('Services'), findsNothing);
    await tap(t, find.text('Or select manually'));
    expect(find.text('Services'), findsOneWidget);
    expect(find.text('Nginx'), findsNothing);
    await t.enterText(
        find.widgetWithText(TextField, 'Describe what you want to build'),
        'A demo site');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(f.sends, ['vm/setup-plan']);
    expect(f.bodies.first, {'prompt': 'A demo site', 'os': os});
    await tap(t, find.text('Review'));
    expect(find.text('demo · team'), findsOneWidget);
    expect(f.sends, ['vm/setup-plan']);
    await tap(t, find.text('Create'));
    expect(f.sends, ['vm/setup-plan', 'vm']);
    expect(f.bodies.last['name'], 'demo');
    expect(f.bodies.last['organization_id'], 'team');
    expect(f.checks, 2);
    expect(f.reads, 4);
    expect(find.byType(AlertDialog), findsNothing);
  });
  for (final mode in ['denied', 'duplicate', 'wrong scope', 'timeout']) {
    testWidgets('preflight and uncertain outcome: $mode', (t) async {
      final f = _Harness();
      await f.mount(t);
      await tap(t, find.text('Review'));
      if (mode == 'denied') f.deny = true;
      if (mode == 'duplicate') f.duplicate = true;
      if (mode == 'wrong scope')
        f.receipt = {'name': 'demo', 'organization_id': 'wrong'};
      if (mode == 'timeout')
        f.receipt = Future<Object?>.delayed(const Duration(milliseconds: 50),
            () => throw TimeoutException('timeout'));
      await tap(t, find.text('Create'));
      if (f.deny || f.duplicate) {
        expect(f.sends, isEmpty);
      } else {
        expect(f.sends, ['vm']);
        expect(find.text('Create'), findsNothing);
        expect(find.textContaining('unconfirmed'), findsOneWidget);
      }
    });
  }
}
