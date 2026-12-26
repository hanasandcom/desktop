import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/chat/chat_browser.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

void main() {
  final jpeg = base64Encode(img.encodeJpg(img.Image(width: 100, height: 50)));
  Map<String, dynamic> event() => {
        'id': 'browser:1.test',
        'state': 'live',
        'title': 'Example Domain',
        'host': 'example.com',
        'frame': {
          'image': jpeg,
          'width': 100,
          'height': 50,
          'encoding': 'jpeg'
        },
        'cursor': {'x': 12, 'y': 40, 'source': 'user', 'clicked': true},
        'favicon': 'https://example.invalid/icon.png',
      };

  test('bounded frames accept cursors and close without an image', () {
    final frame = readBrowserFrame(event())!;
    expect(frame.live, isTrue);
    expect(frame.cursor, const Offset(12, 40));
    expect(frame.clicked, isTrue);
    expect(frame.icon, isNull);
    final bad = event();
    bad['cursor']['x'] = 100;
    expect(readBrowserFrame(bad)!.cursor, isNull);
    for (final field in [
      {'width': 4097},
      {'height': 0},
      {'image': '/9j/aw=='},
      {'encoding': 'png'},
      {'image': '/9j/${'a' * 262144}'}
    ]) {
      final row = event();
      row['frame'].addAll(field);
      expect(readBrowserFrame(row), isNull);
    }
    expect(readBrowserFrame({...event(), 'id': '/root'}), isNull);
    expect(
        readBrowserFrame({'id': frame.id, 'state': 'closed'})!.live, isFalse);
  });

  for (final canSend in [true, false]) {
    testWidgets(
        'inline opens without a click and viewer respects write access $canSend',
        (t) async {
      final frames = ValueNotifier(readBrowserFrame(event())!);
      final sent = <Map<String, dynamic>>[];
      await t.pumpWidget(MaterialApp(
          home:
              Scaffold(body: ChatBrowser(frames, canSend ? sent.add : null))));
      await t.tap(find.text('Example Domain'));
      await t.pumpAndSettle();
      expect(sent, isEmpty);
      expect(find.byType(Dialog), findsOneWidget);
      final target = find.descendant(
          of: find.byType(Dialog), matching: find.byType(AspectRatio));
      await t.tap(target);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      if (canSend) {
        expect(sent, [
          {'type': 'click', 'x': 50, 'y': 25},
          {'type': 'key', 'key': 'Enter'}
        ]);
      } else {
        expect(sent, isEmpty);
      }
      frames.value = BrowserFrame.closed(frames.value.id);
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Example Domain'), findsNothing);
    });
  }
}
