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

  testWidgets(
      'five visible at first, lazy scrolling, filter and explicit navigation',
      (t) async {
    int opens = 0;
    final rows =
        List.generate(100, (i) => {...vm, 'id': 'node-$i', 'name': 'Node $i'});
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 290, child: ChatTargets(rows, open: () => opens++)))));
    await t.pumpAndSettle();
    expect(find.text('Node 0'), findsOneWidget);
    expect(find.text('Node 4'), findsOneWidget);
    expect(find.text('Node 5'), findsNothing);
    expect(find.text('Node 9'), findsNothing);
    await t.drag(find.byType(ListView), const Offset(0, -155));
    await t.pumpAndSettle();
    expect(find.text('Node 0'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(t.widget<Scrollbar>(find.byType(Scrollbar)).thumbVisibility, isTrue);
    await t.tap(find.byIcon(Icons.search));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'NODE-99');
    await t.pumpAndSettle();
    expect(find.text('Node 99'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'no such host');
    await t.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
    await t.tap(find.byTooltip('Clear search'));
    await t.pumpAndSettle();
    expect(find.text('Node 0'), findsOneWidget);
    expect(opens, 0);
    await t.tap(find.byTooltip('Open infrastructure'));
    expect(opens, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('initial scroll offset opens the next five-row page', (t) async {
    final rows =
        List.generate(12, (i) => {...vm, 'id': 'node-$i', 'name': 'Node $i'});
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 290,
                child: ChatTargets(rows, initialScrollOffset: 5 * 58)))));
    await t.pumpAndSettle();
    expect(find.text('Node 0'), findsNothing);
    expect(find.text('Node 5'), findsOneWidget);
    expect(find.text('Node 9'), findsOneWidget);
    expect(find.text('Node 10'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('a pointer drag scrolls from the first five VMs to the rest',
      (t) async {
    final rows =
        List.generate(12, (i) => {...vm, 'id': 'node-$i', 'name': 'Node $i'});
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SizedBox(width: 290, child: ChatTargets(rows)))));
    await t.pumpAndSettle();
    expect(find.text('Node 0'), findsOneWidget);
    expect(find.text('Node 4'), findsOneWidget);
    expect(find.text('Node 5'), findsNothing);

    await t.drag(find.byType(ListView), const Offset(0, -330));
    await t.pumpAndSettle();
    expect(find.text('Node 0'), findsNothing);
    expect(find.text('Node 5'), findsOneWidget);
    expect(find.text('Node 6'), findsOneWidget);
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
      expect(
          find.byWidgetPredicate((widget) =>
              widget is Text &&
              widget.data?.contains(lang == 'es' ? 'En ejecución' : 'Kjører') ==
                  true),
          findsOneWidget);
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
    expect(find.text('VM · Running'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('VM result shows resources and owner in the compact row',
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
                ])))));
    await t.pumpAndSettle();
    expect(find.text('1 CPU'), findsOneWidget);
    expect(find.text('1 GiB'), findsOneWidget);
    expect(find.text('Hanasand'), findsNWidgets(2));
    expect(find.text('eirikhanasand'), findsOneWidget);
    expect(find.text('VM · Running'), findsNothing);
    final nameRect = t.getRect(find.text('Build VM'));
    final cpuBadge = find
        .ancestor(of: find.text('1 CPU'), matching: find.byType(Container))
        .first;
    final cpuRect = t.getRect(cpuBadge);
    expect(cpuRect.left - nameRect.right, lessThan(16));
    expect(DesktopIcon.symbols[Icons.memory], 'cpu');
    expect(DesktopIcon.symbols[Icons.sd_storage], 'memorychip');
    expect(t.takeException(), isNull);
  });
}
