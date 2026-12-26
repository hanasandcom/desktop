import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/gallery/local_review.dart';

void main() {
  final data = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
  late Directory dir;
  late File original;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('review-');
    original = File('${dir.path}/sample.png')..writeAsBytesSync(data);
  });
  tearDown(() => dir.deleteSync(recursive: true));
  if (Platform.isLinux)
    test('GIO keeps reviewed bytes recoverable under a private temporary home',
        () async {
      final root = Directory(dir.resolveSymbolicLinksSync());
      final source = original.renameSync('${root.path}/review sample.png');
      await Directory('${root.path}/data').create();
      final photo = ReviewedPhoto(XFile(source.path), sha256.convert(data));
      await photo.recycle(
          (path) => movePhotoToTrash(path, isolatedHome: root), () => true);
      expect(await source.exists(), isFalse);
      final files = await Directory('${root.path}/data/Trash/files')
          .list()
          .where((f) => f is File)
          .toList();
      expect(files, hasLength(1));
      final recycled = File(files.single.path);
      final info = File(
          '${root.path}/data/Trash/info/${recycled.uri.pathSegments.last}.trashinfo');
      expect(Uri.decodeFull(await info.readAsString()),
          contains('Path=${source.path}'));
      await recycled.rename(source.path);
      expect(await source.readAsBytes(), data);
    });
  test('rechecks actual bytes, active scope, and file type before recycling',
      () async {
    final photo = ReviewedPhoto(XFile(original.path), sha256.convert(data));
    final calls = <String>[];
    Future<void> move(String path) async {
      calls.add(path);
    }

    await expectLater(photo.recycle(move, () => false), throwsFormatException);
    original.writeAsBytesSync(data.reversed.toList());
    await expectLater(photo.recycle(move, () => true), throwsFormatException);
    original.writeAsBytesSync(data);
    if (!Platform.isWindows) {
      final link = Link('${dir.path}/link.png')..createSync(original.path);
      await expectLater(
          ReviewedPhoto(XFile(link.path), sha256.convert(data))
              .recycle(move, () => true),
          throwsFormatException);
    }
    expect(calls, isEmpty);
    await photo.recycle(move, () => true);
    expect(calls, [original.path]);
  });
  testWidgets('discard is reversible and requires separate confirmation',
      (t) async {
    final calls = <String>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => LocalReview(
                            files: [XFile(original.path)],
                            active: () => true,
                            recycle: (path) async {
                              calls.add(path);
                            })),
                    child: const Text('Open'))))));
    Future<void> step(Finder button, Finder target,
        {bool waitForMove = false}) async {
      await t.runAsync(() async {
        await t.tap(button);
        for (var n = 0; n < 150; n++) {
          await t.pump(const Duration(milliseconds: 100));
          if (target.evaluate().isNotEmpty &&
              (!waitForMove || calls.isNotEmpty)) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await t.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2));
      expect(target, findsOneWidget);
    }

    await step(find.text('Open'), find.byType(RawImage));
    await step(find.text('Keep'), find.text('Done'));
    await step(find.byTooltip('Undo last'), find.byType(RawImage));
    await step(find.text('Discard'), find.text('Review marked files'));
    await step(find.text('Review marked files'), find.text('Cancel'));
    await step(find.text('Cancel'), find.text('Review marked files'));
    expect(calls, isEmpty);
    await step(find.text('Review marked files'), find.text('Move to Trash'));
    await step(find.text('Move to Trash'), find.text('Open'),
        waitForMove: true);
    expect(calls, [original.path]);
  });
}
