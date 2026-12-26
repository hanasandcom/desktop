import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/chat/chat_scene.dart';

void main() {
  testWidgets(
      'a tower with primitive and arbitrary mesh surfaces orbits on drag',
      (tester) async {
    final section = {
      'type': 'scene3d',
      'objects': [
        for (final part in [
          ('box', [0, 0, 0], [3, .5, 3]),
          ('cylinder', [0, 1, 0], [2, 2, 2]),
          ('sphere', [0, 2, 0], [2, 1, 2]),
          ('cone', [0, 3, 0], [1, 1, 1])
        ])
          {
            'type': part.$1,
            'position': part.$2,
            'size': part.$3,
            'rotation': [0, 15, 0],
            'color': '#50bbdd'
          },
        {
          'type': 'mesh',
          'vertices': [
            [0, 3, 0],
            [2, 3, 0],
            [0, 4, 0]
          ],
          'faces': [
            [0.0, 1, 2]
          ],
          'color': '#ee7700'
        },
      ]
    };
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SizedBox(width: 330, child: ChatScene(section)))));
    expect(tester.getSize(find.byType(ChatScene)), const Size(330, 260));
    Future<Uint8List> pixels(ui.Image? old) async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump();
        final raw = find.descendant(
            of: find.byType(ChatScene), matching: find.byType(RawImage));
        if (raw.evaluate().isEmpty) continue;
        final image = tester.widget<RawImage>(raw).image!;
        if (image == old || image.width != 660) continue;
        final data = await tester.runAsync(() => image.toByteData());
        return data!.buffer.asUint8List();
      }
      throw StateError('Missing scene pixels');
    }

    final before = await pixels(null);
    final image = tester.widget<RawImage>(find.byType(RawImage)).image;
    var blue = 0, orange = 0;
    for (var i = 0; i < before.length; i += 4) {
      if (before[i + 2] > before[i]) blue++;
      if (before[i] > before[i + 2]) orange++;
    }
    expect(blue, greaterThan(5000));
    expect(orange, greaterThan(100));
    await tester.drag(find.byType(ChatScene), const Offset(90, 30));
    await tester.pump();
    final after = await pixels(image);
    expect(after, isNot(orderedEquals(before)));
  });
}
