import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/chat/chat_visual.dart';

Map<String, dynamic> artifact(List sections) => {
      'kind': 'visualization',
      'title': 'Weekly orders',
      'data': {'version': 1, 'sections': sections}
    };
Map<String, dynamic> chart(String type) => {
      'type': type,
      'title': type,
      'items': [
        {'label': 'Mon', 'value': 12, 'detail': 'First $type'},
        {
          'label': 'Tue',
          'value': 18,
          'tone': 'positive',
          'detail': 'Second $type'
        },
        {'label': 'Wed', 'value': 15},
      ]
    };
final sketch = {
  'type': 'drawing',
  'title': 'Flight path',
  'width': 180,
  'height': 90,
  'elements': [
    {'type': 'text', 'x': 5, 'y': 4, 'text': 'Start'},
    {
      'type': 'path',
      'commands': [
        ['M', 1, 70],
        ['Q', 15, 15, 50, 40],
        ['C', 70, 70, 120, 35, 160, 30],
        ['L', 150, 22],
        ['L', 150, 38],
        ['Z']
      ],
      'stroke': '#678abc',
      'strokeWidth': 2
    },
  ]
};
void main() {
  test('only bounded v1 plain text and numeric charts pass', () {
    for (final label in [
      'mailto:a',
      'www.test',
      '<style>',
      'abc\u202e',
      'https://x',
      'x.com',
      ''
    ]) {
      expect(
          validVisualization({
            ...artifact([chart('table')]),
            'title': label
          }),
          isFalse);
    }
    for (final value in [double.infinity, double.nan, 1e13, '12', null]) {
      expect(
          validVisualization(artifact([
            {
              'type': 'metrics',
              'items': [
                {'label': 'A', 'value': value}
              ]
            }
          ])),
          isFalse);
    }
    expect(
        validVisualization(artifact([
          {
            'type': 'steps',
            'items': [
              {'label': 'A', 'action': 'del'}
            ]
          }
        ])),
        isFalse);
    expect(validVisualization(artifact(List.filled(7, sketch))), isFalse);
    final many = {
      'type': 'table',
      'items': List.filled(22, {'label': 'ok'})
    };
    expect(validVisualization(artifact([many, many, many])), isFalse);
    expect(validVisualization(artifact([many, many])), isTrue);
  });

  test('repeated paths and arbitrary triangular meshes obey aggregate budgets',
      () {
    final mesh = {
      'type': 'mesh',
      'color': '#223344',
      'vertices': [
        [0, 0, 0],
        [1, 0, 0],
        [0, 1, 0]
      ],
      'faces': [
        [0, 1, 2]
      ]
    };
    final scene = {
      'type': 'scene3d',
      'objects': [mesh]
    };
    expect(
        validVisualization(artifact([sketch, scene, chart('steps'), sketch])),
        isTrue);
    for (final faces in [
      [
        [0, 0, 2]
      ],
      [
        [0, 1, 3]
      ],
      [
        [0, 1, -1]
      ],
      [
        [0, 1, 1.5]
      ],
      List.filled(2049, [0, 1, 2])
    ]) {
      expect(
          validVisualization(artifact([
            {
              'type': 'scene3d',
              'objects': [
                {...mesh, 'faces': faces}
              ]
            }
          ])),
          isFalse);
    }
    for (final commands in [
      [],
      [
        ['L', 1, 2]
      ],
      [
        ['M', 0, 1],
        ['Z', 2]
      ],
      List.filled(520, ['M', 0, 0])
    ]) {
      final path = {
        ...sketch,
        'elements': [
          {'type': 'path', 'stroke': '#445566', 'commands': commands}
        ]
      };
      expect(validVisualization(artifact([path, path])), isFalse);
    }
  });

  testWidgets('narrow mixed sections retain supplied order and expose details',
      (t) async {
    final card = artifact([
      {
        'type': 'metrics',
        'items': [
          {'label': 'Total', 'value': 45}
        ]
      },
      sketch,
      chart('bars'),
      chart('line'),
      chart('steps'),
      chart('table')
    ]);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: SizedBox(width: 275, child: ChatVisual(card))))));
    final positions = [
      for (final name in [
        'Total',
        'Flight path',
        'bars',
        'line',
        'steps',
        'table'
      ])
        t.getTopLeft(find.text(name)).dy
    ];
    expect(positions, orderedEquals([...positions]..sort()));
    expect(find.text('45'), findsOneWidget);
    expect(find.text('Second bars'), findsNothing);
    final tuesday = find.text('Tue').first;
    await t.ensureVisible(tuesday);
    await t.tap(tuesday);
    await t.pumpAndSettle();
    expect(find.text('Second bars'), findsOneWidget);
    expect(find.text('Second steps'), findsOneWidget);
    expect(find.text('Second table'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('only identical adjacent series share a toggle', (t) async {
    final bars = chart('bars');
    final line = {...bars, 'type': 'line'};
    Future<void> render(Map<String, dynamic> other) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: ChatVisual(artifact([bars, other]))))));
    }

    await render(line);
    await t.tap(find.text('Show trend'));
    await t.pumpAndSettle();
    expect(find.text('Show bars'), findsOneWidget);
    expect(find.text('Tue 18'), findsOneWidget);
    await render({...line, 'unit': 'kg'});
    expect(find.text('Show trend'), findsNothing);
    expect(find.text('Show bars'), findsNothing);
    expect(find.text('bars'), findsNWidgets(2));
  });

  testWidgets('long trend wraps peak and edges in chronological order',
      (t) async {
    final data = artifact([
      {
        'type': 'line',
        'items': [
          for (int i = 0; i < 24; i++)
            {'label': 'Long sample label $i', 'value': i == 15 ? 50 : i}
        ]
      }
    ]);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: SizedBox(width: 245, child: ChatVisual(data))))));
    final labels = [
      for (final text in [
        'Long sample label 0 0',
        'Long sample label 15 50',
        'Long sample label 23 23'
      ])
        t.getRect(find.text(text))
    ];
    expect(labels.first.bottom, lessThanOrEqualTo(labels[1].top));
    expect(labels[1].bottom, lessThanOrEqualTo(labels.last.top));
    expect(t.takeException(), isNull);
  });
}
