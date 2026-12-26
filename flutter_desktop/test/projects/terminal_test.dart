import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/projects/project_terminal.dart';

void main() {
  late Directory folder;
  late String root;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('terminal test ');
    root = folder.resolveSymbolicLinksSync();
  });
  tearDown(() => folder.deleteSync(recursive: true));
  test('run in chosen directory, stream output and return failing exit status',
      () async {
    final buffer = StringBuffer();
    final result = await ProjectProcess(root).run(
        Platform.isWindows
            ? 'cd & echo output & echo problem 1>&2 & exit /b 7'
            : 'pwd; echo output; echo problem >&2; exit 7',
        buffer.write);
    expect(result, 7);
    expect(buffer.toString().toLowerCase(), contains(root.toLowerCase()));
    expect(buffer.toString(), contains('output'));
    expect(buffer.toString(), contains('problem'));
  });
  test('cancel before launch', () async {
    final job = ProjectProcess(root)..stop();
    await expectLater(
        job.run('echo hello', (_) {
          fail('started');
        }),
        throwsStateError);
  });
  testWidgets('terminal opens idle with controls at 320 pixels', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 530));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: ProjectTerminal(root: root))));
    expect(find.textContaining('Commands run locally'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'echo test');
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Run'));
      for (int i = 0; i < 150; i++) {
        await t.pump(const Duration(milliseconds: 100));
        if (find.textContaining('Exit 0').evaluate().isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await t.pumpAndSettle();
    expect(find.textContaining('Exit 0'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
