import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/projects/project_terminal.dart';
import 'package:hanasand_desktop/projects/workspace_tasks.dart';

void main() {
  testWidgets('Selecting a file action at 320px only fills the prompt',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 530));
    addTearDown(() => t.binding.setSurfaceSize(null));
    const path = 'a very long project file name with spaces.py';
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: ProjectTerminal(
                root: 'sample', paths: [path], selected: path))));
    await t.tap(find.byTooltip('Workspace tasks'));
    await t.pumpAndSettle();
    final action = find.textContaining('project file name');
    expect(action, findsOneWidget);
    await t.tap(action);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
        endsWith('"./$path"'));
    expect(find.byTooltip('Stop'), findsNothing);
    expect(t.takeException(), isNull);
  });
  test('Only indexed paths safe in the platform shell can prefill commands',
      () {
    for (final bad in [
      '../file.py',
      '/file.py',
      'file%.py',
      'file;.py',
      r'$(date).py',
      'a&b.py',
      'a"b.py',
      'a\nb.py',
      'a!.py',
      'a|b.py'
    ]) {
      for (final windows in [true, false]) {
        expect(currentFileTasks([bad], bad, windows: windows), isEmpty);
      }
    }
    expect(currentFileTasks([], 'test.py', windows: false), isEmpty);
    expect(currentFileTasks(['test.py'], null, windows: false), isEmpty);
    expect(
        currentFileTasks([r'src\one two.py'], r'src\one two.py', windows: true),
        ['python "./src/one two.py"']);
    expect(currentFileTasks(['-sample.sh'], '-sample.sh', windows: false),
        contains('sh -n "./-sample.sh"'));
    expect(
        currentFileTasks(['bun.lock', 'src/main.ts'], 'src/main.ts',
            windows: false),
        ['bun "./src/main.ts"']);
  });
  test('Use exact root manifests and never interpolate paths', () {
    expect(
        workspaceTasks(
            ['nested/package.json', 'package.json; echo', 'demo\\compose.yml']),
        ['git pull --ff-only', 'git push']);
    expect(
        workspaceTasks([
          'package.json',
          'bun.lock',
          'compose.yaml',
          'Package.swift',
          'pubspec.yaml'
        ]),
        containsAll([
          'swift test',
          'bun run build',
          'docker compose up --build',
          'flutter test'
        ]));
    expect(workspaceTasks(['package.json', 'pnpm-lock.yaml']),
        contains('pnpm install'));
    expect(workspaceTasks(['package.json']), contains('npm test'));
  });
  testWidgets('Picking a build task fills the terminal without starting it',
      (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: ProjectTerminal(root: 'sample', paths: ['package.json']))));
    await t.tap(find.byTooltip('Workspace tasks'));
    await t.pumpAndSettle();
    await t.tap(find.text('npm run build'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
        'npm run build');
    expect(find.byTooltip('Run'), findsOneWidget);
    expect(find.byTooltip('Stop'), findsNothing);
  });
}
