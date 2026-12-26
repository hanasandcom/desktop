import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/projects/project_terminal.dart';
import 'package:hanasand_desktop/projects/workspace_tasks.dart';

void main() {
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
