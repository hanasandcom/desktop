import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/projects/disk_review.dart';
import 'package:hanasand_desktop/projects/projects_pane.dart';

void main() {
  test('tracks line numbers across separated edits', () {
    final edits =
        compareLines('one\nold\nsame\nold2\nend', 'one\nnew\nsame\nnew2\nend');
    expect(edits.map((e) => e.sign).join(), '-+ -+');
    expect(edits.first.before, 2);
    expect(edits.last.after, 4);
    expect(compareLines('', 'added').single.sign, '+');
    expect(compareLines('old', '').single.sign, '-');
    expect(compareLines('same', 'same'), isEmpty);
    expect(compareLines('a\n' * 2000, 'b\n' * 2000).length, 4000);
    expect(() => compareLines('x' * 20000, 'x'), throwsFormatException);
  });
  testWidgets('reload reconfirms the snapshot before replacing a draft',
      (t) async {
    final dir = Directory.systemTemp.createTempSync('disk-review');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/draft.txt')..writeAsStringSync('old');
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: ProjectsPane(pickFile: () async => file.path))));
    Future<void> tap(Finder f, {bool io = false}) async {
      if (io) {
        await t.runAsync(() async {
          await t.tap(f);
          for (int i = 0; i < 20; i++) {
            await t.pump(const Duration(milliseconds: 80));
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
      } else {
        await t.tap(f);
      }
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }

    await tap(find.byTooltip('Open file'), io: true);
    await t.enterText(find.byType(TextField), 'my draft');
    file.writeAsStringSync('other');
    for (final changed in [true, false]) {
      await tap(find.byType(PopupMenuButton<String>));
      await tap(find.text('Compare with disk'), io: true);
      expect(find.text('File changed on disk'), findsOneWidget);
      await tap(find.text('Reload from disk'));
      if (changed) file.writeAsStringSync('latest');
      await tap(find.text('Discard'), io: true);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
          changed ? 'my draft' : 'latest');
    }
    expect(file.readAsStringSync(), 'latest');
  });
}
