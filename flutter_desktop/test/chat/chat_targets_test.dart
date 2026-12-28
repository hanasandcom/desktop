import 'dart:convert';
import 'package:hanasand_desktop/chat/chat_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/chat/chat_targets.dart';
import 'package:hanasand_desktop/desktop_icon.dart';
import 'package:hanasand_desktop/desktop_theme.dart';

const vm = {
  'type': 'vm',
  'id': 'vm-1',
  'name': 'Build VM',
  'state': 'running',
  'canManage': true
};
const host = {
  'type': 'host',
  'id': 'vm-1',
  'name': 'Host 1',
  'state': 'online'
};

void main() {
  test('finished targets survive persistence with only display fields', () {
    final line =
        ChatLine.read({'role': 'assistant', 'id': 'reply', 'pending': true})!;
    line.tool({
      'toolId': 'inventory.1',
      'toolState': 'running',
      'toolProgressLabel': 'Checking VMs',
      'toolTargets': [
        {...vm, 'detail': 'private'}
      ]
    });
    expect(line.targets, isEmpty);
    line.tool({
      'toolId': 'inventory.1',
      'toolState': 'completed',
      'toolProgressLabel': 'Checked VMs',
      'toolDetail': 'private'
    });
    line.pending = false;
    final wire = jsonEncode(line.toJson());
    expect(wire, isNot(contains('private')));
    final row = jsonDecode(wire);
    expect(ChatLine.read(row)!.targets, [vm]);
    expect(ChatLine.read({...row, 'role': 'user'})!.targets, isEmpty);
    expect(ChatLine.read({...row, 'error': true})!.targets, isEmpty);
  });
  test('live and replay projections discard non-display details', () {
    final targets = [
      {
        ...vm,
        'detail': 'terminal output',
        'stdout': 'commands',
        'arguments': []
      },
      {...host, 'canManage': 'true', 'toolLabel': 'internal'},
      {'type': 'mail', 'name': 'Msg', 'id': 'abc'},
      {...vm, 'name': 'https://invalid.example'},
      {...vm, 'name': 'token abc'},
      {...vm, 'name': 'bad\nline'},
      {...vm, 'id': '../test'},
      {...vm, 'id': true},
      null
    ];
    expect(safeTargets({'toolTargets': targets}), [vm, host]);
    expect(safeTargets({'targets': targets}), [vm, host]);
    expect(safeTargets(targets), [vm, host]);
    expect(safeTargets({'targets': false}), isEmpty);
  });

  test('VM result keeps only compact safe resource and ownership labels', () {
    expect(
      safeTargets({
        'toolTargets': [
          {
            ...vm,
            'cpu': '1',
            'memory': '1 GiB',
            'organization': 'Hanasand',
            'owner': 'eirikhanasand',
            'detail': 'private data',
          },
          {
            ...host,
            'cpu': 'Bearer secret',
            'memory': '2 GiB\nsecret',
            'organization': 'secret token',
            'owner': 'bad/name',
          },
        ],
      }),
      [
        {
          ...vm,
          'cpu': '1',
          'memory': '1 GiB',
          'organization': 'Hanasand',
          'owner': 'eirikhanasand',
        },
        host,
      ],
    );
  });

  test(
      'newer state supersedes older entries, never grants a missing capability',
      () {
    expect(
        safeTargets([
          vm,
          host,
          {
            'type': 'vm',
            'id': 'vm-1',
            'name': 'Build VM',
            'state': 'stdout: secret'
          }
        ]),
        [
          {'type': 'vm', 'id': 'vm-1', 'name': 'Build VM'},
          host
        ]);
    expect(safeTargets(List.generate(120, (i) => {...vm, 'id': 'vm-$i'})),
        hasLength(100));
  });

  for (final language in ['en', 'nb']) {
    testWidgets(
        'VM results follow $language ordering without changing stored targets',
        (t) async {
      const names = ['zulu', 'Bravo', 'aaSylh', 'charlie', 'Delta'];
      final rows = [
        for (final name in names) {...vm, 'name': name, 'id': name}
      ];
      await t.pumpWidget(MaterialApp(
          locale: Locale(language),
          supportedLocales: const [Locale('en'), Locale('nb')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(body: ChatTargets(rows))));
      await t.pumpAndSettle();
      final visible = names.toList()
        ..sort((a, b) => t
            .getTopLeft(find.text(a))
            .dy
            .compareTo(t.getTopLeft(find.text(b)).dy));
      expect(
          visible,
          language == 'nb'
              ? ['Bravo', 'charlie', 'Delta', 'zulu', 'aaSylh']
              : ['aaSylh', 'Bravo', 'charlie', 'Delta', 'zulu']);
      expect(rows.map((row) => row['name']), names);
    });
  }

  testWidgets('five visible at first and lazy scrolling to later targets',
      (t) async {
    int opens = 0;
    final rows = List.generate(
        100,
        (i) => {
              ...vm,
              'id': 'node-$i',
              'name': 'Node ${i.toString().padLeft(2, '0')}'
            });
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 290, child: ChatTargets(rows, open: () => opens++)))));
    await t.pumpAndSettle();
    expect(find.text('Node 00'), findsOneWidget);
    expect(find.text('Node 04'), findsOneWidget);
    expect(find.text('Node 05'), findsNothing);
    expect(find.text('Node 09'), findsNothing);
    await t.tap(find.byTooltip('Open Node 00'));
    expect(opens, 1);
    await t.drag(find.byType(ListView), const Offset(0, -155));
    await t.pumpAndSettle();
    expect(find.text('Node 00'), findsNothing);
    expect(t.widget<Scrollbar>(find.byType(Scrollbar)).thumbVisibility, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('initial scroll offset opens the next five-row page', (t) async {
    final rows = List.generate(
        12,
        (i) => {
              ...vm,
              'id': 'node-$i',
              'name': 'Node ${i.toString().padLeft(2, '0')}'
            });
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 290,
                child: ChatTargets(rows, initialScrollOffset: 5 * 58)))));
    await t.pumpAndSettle();
    expect(find.text('Node 00'), findsNothing);
    expect(find.text('Node 05'), findsOneWidget);
    expect(find.text('Node 09'), findsOneWidget);
    expect(find.text('Node 10'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('a pointer drag scrolls from the first five VMs to the rest',
      (t) async {
    final rows = List.generate(
        12,
        (i) => {
              ...vm,
              'id': 'node-$i',
              'name': 'Node ${i.toString().padLeft(2, '0')}'
            });
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SizedBox(width: 290, child: ChatTargets(rows)))));
    await t.pumpAndSettle();
    expect(find.text('Node 00'), findsOneWidget);
    expect(find.text('Node 04'), findsOneWidget);
    expect(find.text('Node 05'), findsNothing);

    await t.drag(find.byType(ListView), const Offset(0, -330));
    await t.pumpAndSettle();
    expect(find.text('Node 00'), findsNothing);
    expect(find.text('Node 05'), findsOneWidget);
    expect(find.text('Node 06'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final lang in ['es', 'nb']) {
    testWidgets('localized $lang with no available destination', (t) async {
      await t.pumpWidget(MaterialApp(
          locale: Locale(lang),
          supportedLocales: const [Locale('en'), Locale('es'), Locale('nb')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Scaffold(body: ChatTargets([vm, host]))));
      await t.pumpAndSettle();
      expect(find.text('VM · running'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_outward), findsNothing);
    });
  }

  testWidgets('VM result controls use compact icon actions with clear labels',
      (t) async {
    var managed = '';
    var opened = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ChatTargets(
      [
        vm,
        {...host, 'canManage': true}
      ],
      manage: (id) => managed = id,
      open: () {},
      openTarget: (id) {
        expect(id, 'vm-1');
        opened++;
      },
    ))));
    await t.pumpAndSettle();
    expect(find.text('Manage'), findsNothing);
    expect(find.byTooltip('Power options for Build VM'), findsOneWidget);
    expect(find.byTooltip('Open Build VM'), findsOneWidget);
    for (final label in ['Open Build VM', 'Power options for Build VM']) {
      final icon = find.descendant(
        of: find.byTooltip(label),
        matching: find.byType(DesktopIcon),
      );
      expect(
          t.widget<DesktopIcon>(icon).style, SymbolStyle.resultTargetControl);
      expect(t.widget<DesktopIcon>(icon).size, 16);
      expect(
        IconTheme.of(t.element(icon)).color,
        DesktopTheme.of(t.element(icon)).textSecondary,
      );
    }
    final hostIcon = t.widget<DesktopIcon>(find.descendant(
      of: find.byTooltip('Open Host 1'),
      matching: find.byType(DesktopIcon),
    ));
    expect(hostIcon.icon, Icons.dns_outlined);
    expect(hostIcon.style, SymbolStyle.resultTargetControl);
    await t.tap(find.byTooltip('Power options for Build VM'));
    expect(managed, 'vm-1');
    await t.tap(find.byTooltip('Open Host 1'));
    expect(opened, 1);
    expect(find.text('VM · running'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('VM result cards match Swift identity and status content',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 520,
                child: ChatTargets([
                  {
                    ...vm,
                    'cpu': '1',
                    'memory': '1 GiB',
                    'organization': 'Hanasand',
                    'owner': 'eirikhanasand',
                  },
                  {
                    ...vm,
                    'id': 'very-long-machine-name',
                    'name': 'very-long-machine-name-with-resources',
                    'cpu': '2',
                    'memory': '8 GiB',
                    'organization': 'Hanasand',
                    'owner': 'another-user',
                  },
                ], openTarget: (_) {}, manage: (_) {})))));
    await t.pumpAndSettle();
    // Swift's AIResultTargetCard in 227-AIMessageBubble.swift shows the
    // resource and ownership details in the VM workspace, not in chat results.
    expect(find.text('Build VM'), findsOneWidget);
    expect(find.text('VM · running'), findsNWidgets(2));
    expect(find.text('1 CPU'), findsNothing);
    expect(find.text('1 GiB'), findsNothing);
    expect(find.text('2 CPU'), findsNothing);
    expect(find.text('8 GiB'), findsNothing);
    expect(find.text('Hanasand · eirikhanasand'), findsNothing);
    expect(find.text('Hanasand · another-user'), findsNothing);
    expect(find.byTooltip('Open Build VM'), findsOneWidget);
    expect(find.byTooltip('Power options for Build VM'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('long VM names stay contained in narrow chat result cards',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 290,
                child: ChatTargets([
                  {
                    ...vm,
                    'name': 'very-long-machine-name-with-resources',
                    'cpu': '2',
                    'memory': '8 GiB',
                    'organization': 'Hanasand',
                    'owner': 'eirikhanasand',
                  }
                ], openTarget: (_) {}, manage: (_) {})))));
    await t.pumpAndSettle();
    expect(find.text('2 CPU'), findsNothing);
    expect(find.text('8 GiB'), findsNothing);
    expect(find.text('VM · running'), findsOneWidget);
    expect(find.byTooltip('Open very-long-machine-name-with-resources'),
        findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
