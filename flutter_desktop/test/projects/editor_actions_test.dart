import 'package:flutter/services.dart';
import 'package:hanasand_desktop/projects/projects_pane.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/projects/editor_actions.dart';

void main() {
  testWidgets(
      'Palette shortcut filters commands, inserts a snippet and restores focus',
      (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: ProjectsPane())));
    await t.tap(find.byTooltip('New file'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'draft');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyP);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.text('Command palette'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'insert');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    final editor = t.widget<TextField>(find.byType(TextField));
    expect(editor.controller!.text, 'draft\nTODO: ');
    expect(editor.focusNode!.hasFocus, isTrue);
  });

  testWidgets(
      'Insert appends a new line to the active draft and outline navigates it',
      (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: ProjectsPane())));
    await t.tap(find.byTooltip('New file'));
    await t.pumpAndSettle();
    final field = find.byType(TextField).last;
    await t.enterText(field, '# Heading');
    Future<void> select(String name, String row) async {
      await t.tap(find.byTooltip('Editor actions'));
      await t.pumpAndSettle();
      await t.tap(find.text(name));
      await t.pumpAndSettle();
      await t.tap(find.text(row).last);
      await t.pumpAndSettle();
    }

    await select('Insert snippet', 'TODO');
    final controller = t.widget<TextField>(field).controller!;
    expect(controller.text, '# Heading\nTODO: ');
    await select('Diagnostics', 'TODO:');
    expect(controller.selection.baseOffset, 10);
    await select('File outline', 'Heading');
    expect(controller.selection.baseOffset, 0);
    expect(controller.text, '# Heading\nTODO: ');
  });

  test('Diagnostics use exact buffer offsets for malformed JSON and TODO lines',
      () {
    String en(String a, String b, String c) => a;
    const text = '{"🌍":0,\r\n "next": }';
    final issue = fileDiagnostics('sample.JSON', text, en).single;
    expect(issue.offset, text.indexOf('}'));
    expect(issue.line, 2);
    expect(fileDiagnostics('ok.json', '[false]', en), isEmpty);
    expect(fileDiagnostics('a', '  ', en).single.line, 1);
    expect(fileDiagnostics('a', '🌍' * 8000, en), isEmpty);
    expect(
        fileDiagnostics('a', 'a' * 8001, en).single.title, contains('Large'));
    final todos = fileDiagnostics('a', 'TODO TODO\nNOTODO\nTODO: next', en);
    expect(todos.map((e) => e.line), [1, 3]);
  });
  test('Outline keeps offsets across line endings and unicode', () {
    const text =
        '🌍\r\n  ## Menu\r\nexport async function order() {\n  pass\n}\n  def price():';
    final items = fileOutline(text);
    expect(items.map((a) => a.title),
        ['Menu', 'export async function order()', 'def price():']);
    expect(items.map((a) => a.line), [2, 3, 6]);
    expect(items.last.offset, text.indexOf('def'));
    expect(fileOutline('#!/bin/sh\n#\n'), isEmpty);
  });
  test('Swift templates match languages and contain literal text', () {
    expect(fileSnippets('demo.swift').first.snippet,
        contains('struct NewView: View'));
    expect(fileSnippets('sample.tsx').first.snippet,
        contains('async function run'));
    expect(fileSnippets('go.sh').last.snippet, contains(r'"$@"'));
    expect(fileSnippets('README.md')[1].title, 'Checklist');
  });
  testWidgets('Filter and choose the last declaration at narrow width',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 500));
    addTearDown(() => t.binding.setSurfaceSize(null));
    EditorAction? chosen;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (ctx) => TextButton(
                    onPressed: () async {
                      chosen = await showDialog<EditorAction>(
                          context: ctx,
                          builder: (_) => EditorActions(
                              title: 'File outline',
                              entries: fileOutline(
                                  List.generate(90, (i) => 'const item$i = $i')
                                      .join('\n'))));
                    },
                    child: const Text('Open'))))));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'item89');
    await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(chosen?.line, 90);
    expect(t.takeException(), isNull);
  });
}
