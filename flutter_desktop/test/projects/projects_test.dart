import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/projects/projects_pane.dart';
import 'package:hanasand_desktop/projects/project_files.dart';
import 'package:hanasand_desktop/projects/project_tab.dart';

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('local-project-test-');
  });
  tearDown(() => tmp.deleteSync(recursive: true));
  test('do not follow links or scan generated output', () async {
    final root = Directory('${tmp.path}/src')..createSync();
    final f = File('${root.path}/test.txt')..writeAsStringSync('hello');
    Directory('${root.path}/.git').createSync();
    File('${root.path}/.git/internal').writeAsStringSync('hidden');
    final outside = File('${tmp.path}/private')..writeAsStringSync('outside');
    if (!Platform.isWindows)
      Link('${root.path}/shortcut').createSync(outside.path);
    expect((await ProjectIndex.scan(root.path)).paths, ['test.txt']);
    await expectLater(
        ProjectFile.read(outside.path, root: root.resolveSymbolicLinksSync()),
        throwsFormatException);
    expect((await ProjectFile.read(f.path)).text, 'hello');
  });
  test('protect existing data and preserve BOM and CRLF', () async {
    final f = File('${tmp.path}/one')
      ..writeAsBytesSync([239, 187, 191, ...utf8.encode('start\r\n')]);
    final doc = await ProjectFile.read(f.path);
    expect(doc.text, 'start\n');
    final next = await doc.save('result\n', doc.path!);
    expect(f.readAsBytesSync(), [239, 187, 191, ...utf8.encode('result\r\n')]);
    f.writeAsStringSync('external edit');
    await expectLater(
        next.save('ours', next.path!), throwsA(isA<FileChanged>()));
    expect(f.readAsStringSync(), 'external edit');
    await expectLater(
        ProjectFile(null, '', false, false).save('ours', next.path!),
        throwsA(isA<FileChanged>()));
  });
  test('Interrupted replacement leaves the original intact and cleans up',
      () async {
    final file = File('${tmp.path}/sample.txt')..writeAsStringSync('original');
    final document = await ProjectFile.read(file.path);
    await expectLater(document.replaceContents((part) async {
      await part.writeAsString('partial');
      throw const FileSystemException('Disk full');
    }), throwsA(isA<FileSystemException>()));
    expect(file.readAsStringSync(), 'original');
    expect(tmp.listSync(), hasLength(1));
    await expectLater(document.replaceContents((part) async {
      await part.writeAsString('complete', flush: true);
      await file.writeAsString('concurrent change');
    }), throwsA(isA<FileChanged>()));
    expect(file.readAsStringSync(), 'concurrent change');
    expect(tmp.listSync(), hasLength(1));
  });
  test('Replacement preserves executable mode', () async {
    final file = File('${tmp.path}/run.sh')..writeAsStringSync('true');
    expect((await Process.run('/bin/chmod', ['750', file.path])).exitCode, 0);
    final document = await ProjectFile.read(file.path);
    await document.save('echo ready', document.path!);
    expect(file.statSync().mode & 511, int.parse('750', radix: 8));
  }, skip: Platform.isWindows);
  test('reject binary and oversized data', () async {
    final f = File('${tmp.path}/one')..writeAsBytesSync([0, 255]);
    await expectLater(ProjectFile.read(f.path), throwsFormatException);
    f.writeAsStringSync('a' * (ProjectFile.limit + 1));
    await expectLater(ProjectFile.read(f.path), throwsFormatException);
  });
  test('find and literal replace, JSON formatting', () {
    final tab = ProjectTab(ProjectFile(null, '{"a":"A.A"}', false, false));
    addTearDown(tab.dispose);
    expect(tab.find('A.'), isTrue);
    expect(tab.editor.selection.textInside(tab.editor.text), 'A.');
    expect(tab.replace('.', '!'), 1);
    tab.formatJson();
    expect(jsonDecode(tab.editor.text), {'a': 'A!A'});
  });
  testWidgets(
      'Local terminal remains reachable with the narrow file list hidden',
      (t) async {
    await t.binding.setSurfaceSize(const Size(620, 550));
    addTearDown(() => t.binding.setSurfaceSize(null));
    File('${tmp.path}/menu.ts').writeAsStringSync('const price = 6;');
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: ProjectsPane(pickFolder: () async => tmp.path))));
    Future<void> load(Finder target, Finder ready) async {
      await t.runAsync(() async {
        await t.tap(target);
        for (var i = 0; i < 60; i++) {
          await t.pump(const Duration(milliseconds: 40));
          if (ready.evaluate().isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await t.pumpAndSettle();
      expect(ready, findsWidgets);
    }

    await load(find.byTooltip('Open folder'), find.text('menu.ts'));
    await load(find.text('menu.ts'),
        find.text('const price = 6;', findRichText: true));
    expect(find.byTooltip('Local terminal'), findsOneWidget);
    expect(find.text('Filter files'), findsNothing);
    await t.tap(find.byTooltip('Local terminal'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Workspace tasks'), findsOneWidget);
  });
  for (final width in [320.0, 860.0, 1340.0]) {
    testWidgets('tabs retain independent drafts and guard close at $width',
        (t) async {
      await t.binding.setSurfaceSize(Size(width, 550));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t
          .pumpWidget(const MaterialApp(home: Scaffold(body: ProjectsPane())));
      Future<void> click(String name) async {
        await t.tap(find.byTooltip(name).first);
        await t.pumpAndSettle();
      }

      await click('New file');
      await t.enterText(find.byType(TextField), 'first');
      await click('New file');
      await t.enterText(find.byType(TextField), 'second');
      await t.pumpAndSettle();
      await click('Close tab');
      expect(find.text('Discard changes?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.text('second'), findsOneWidget);
      await click('Find and replace');
      expect(find.text('Replace'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
