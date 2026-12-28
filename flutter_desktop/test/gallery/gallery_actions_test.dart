import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/gallery/gallery_actions.dart';
import 'package:hanasand_desktop/gallery/gallery_library.dart';
import 'package:hanasand_desktop/gallery/gallery_pane.dart';
import 'package:hanasand_desktop/session.dart';

class Cdn extends Fake implements DesktopSession {
  @override
  String get userId => 'me';
  String owner = 'me', role = 'owner';
  bool active = true, created = false;
  final writes = <String>[];
  Map get row => {
        'id': 'one',
        'name': 'Coast',
        'owner': owner,
        'role': role,
        'member_role': role,
        'is_public': false
      };
  @override
  Future<Object?> getCdnJson(String path,
      {Map<String, String> query = const {}}) async {
    if (path == 'albums') return [if (created) row];
    if (path == 'albums/one')
      return {
        ...row,
        'items': [],
        'timeline': [],
        'total': 0,
        'offset': 0,
        'limit': 60,
        'month': ''
      };
    if (path == 'auth/session') return {'id': owner};
    return [];
  }

  @override
  Future<Object?> postCdnJson(String path, Map<String, dynamic> body) async {
    writes.add(path);
    if (path == 'albums') {
      expect(body, {'name': 'Coast'});
      created = true;
      return row;
    }
    expect(body, {
      'fileIds': ['file']
    });
    return {'requested': 1, 'added': 1};
  }

  @override
  Future<String> uploadCdnFile(Uint8List Function(String) encode) async {
    final data = String.fromCharCodes(encode('boundary'));
    expect(data, contains('name="restorePrivate"\r\n\r\ntrue'));
    expect(data, contains('Content-Type: image/png'));
    writes.add('files');
    return 'file';
  }
}

void main() {
  late Cdn cdn;
  late GalleryActions actions;
  late GalleryAlbum album;
  setUp(() {
    cdn = Cdn();
    actions = GalleryActions(cdn, () => cdn.active);
    album = GalleryAlbum.decode(cdn.row, 'me');
  });
  test('album creation validates the returned owner', () async {
    expect(await actions.saveName(' Coast '), 'one');
    cdn.owner = 'other';
    await expectLater(actions.saveName('Coast'), throwsFormatException);
  });
  test('one request for selected photos, blocked after membership change',
      () async {
    expect(await actions.add(album, {'file'}), 1);
    cdn.role = 'viewer';
    await expectLater(actions.add(album, {'file'}), throwsFormatException);
    expect(cdn.writes, ['albums/one/items']);
  });
  test('no album mutation after leaving the active view', () async {
    final result = actions.delete(album);
    cdn.active = false;
    await expectLater(result, throwsStateError);
    expect(cdn.writes, isEmpty);
  });
  test('upload checks session ownership and sanitizes multipart fields',
      () async {
    final file = XFile.fromData(Uint8List.fromList([1, 2]), path: 'photo.png');
    expect(await actions.upload(file), 'file');
    cdn.owner = 'other';
    await expectLater(actions.upload(file), throwsFormatException);
    expect(cdn.writes, ['files']);
    for (final name in ['x.exe', 'x\r\n.jpg', 'x".png', '../x.webp']) {
      expect(() => photoBody('b', name, Uint8List(2)), throwsFormatException);
    }
  });
  testWidgets('album naming cancels on Escape and submits only on Return',
      (t) async {
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: GalleryPane(session: cdn))));
    await t.pumpAndSettle();
    for (final cancel in [true, false]) {
      await t.tap(find.text('New album'));
      await t.pumpAndSettle();
      final field = t.widget<EditableText>(find.descendant(
          of: find.byType(TextFormField), matching: find.byType(EditableText)));
      expect(field.focusNode.hasFocus, isTrue);
      expect(field.controller.text, isEmpty);
      await t.enterText(find.byType(TextFormField), 'Coast');
      if (cancel) {
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await t.testTextInput.receiveAction(TextInputAction.done);
      }
      await t.pumpAndSettle();
      expect(find.text('Create album'), findsNothing);
      expect(cdn.writes, [if (!cancel) 'albums']);
    }
  });

  for (final width in [390.0, 860.0, 1340.0]) {
    testWidgets('create an album at $width', (t) async {
      await t.binding.setSurfaceSize(Size(width, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: GalleryPane(session: cdn))));
      await t.pumpAndSettle();
      if (width < 680) {
        await t.tap(find.byTooltip('Photo actions'));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('New album'));
      await t.pumpAndSettle();
      expect(find.text('Create album'), findsOneWidget);
      expect(find.text('Album name'), findsOneWidget);
      expect(
          t
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Create'))
              .onPressed,
          isNull);
      await t.enterText(find.byType(TextFormField), 'Coast');
      await t.pumpAndSettle();
      await t.tap(find.text('Create'));
      await t.pumpAndSettle();
      expect(cdn.writes, ['albums']);
      expect(find.text('Coast'), findsWidgets);
      expect(t.takeException(), isNull);
    });
  }
}
