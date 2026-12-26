import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/desktop_icon.dart';
import 'package:hanasand_desktop/projects/editor_tabs.dart';
import 'package:hanasand_desktop/projects/project_files.dart';
import 'package:hanasand_desktop/projects/project_tab.dart';

void main() {
  test('IDE plugin symbols match Swift Part06 for each file family', () {
    const expected = {
      'swift': 'swift',
      'tsx': 'chevron.left.forwardslash.chevron.right',
      'jsx': 'curlybraces',
      'JSON': 'list.bullet.rectangle',
      'mdx': 'text.alignleft',
      'bash': 'terminal',
      'py': 'ellipsis.curlybraces',
      'css': 'paintpalette',
      'html': 'globe',
      'txt': 'doc.plaintext'
    };
    for (final file in expected.entries) {
      expect(DesktopIcon.symbols[editorLanguage('app.${file.key}').$1],
          file.value);
    }
  });
  for (final width in [320.0, 860.0, 1340.0]) {
    testWidgets('Tab selection, scroll and pin at $width', (t) async {
      await t.binding.setSurfaceSize(Size(width, 500));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final tabs = List.generate(
          24,
          (i) =>
              ProjectTab(ProjectFile('editor-file-$i.ts', '', false, false)));
      addTearDown(() {
        for (final tab in tabs) {
          tab.dispose();
        }
      });
      var current = tabs.last;
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: StatefulBuilder(
                  builder: (_, change) => EditorTabs(
                      tabs: List.of(tabs),
                      active: current,
                      select: (v) => change(() => current = v),
                      pin: (v) => change(() {
                            v.pinned = !v.pinned;
                            tabs.remove(v);
                            tabs.insert(0, v);
                          }),
                      close: (_) {},
                      busy: false)))));
      await t.pumpAndSettle();
      final target = find.text('editor-file-23.ts');
      expect(target.hitTestable(), findsOneWidget);
      expect(t.getSize(find.byType(EditorTabs)).height, 38);
      expect(t.widget<Text>(target).style?.fontSize, 12);
      await t.tap(find.byTooltip('Pin tab'));
      await t.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Unpin tab'), findsOneWidget);
      if (width == 320) {
        await t.timedDrag(
            target, const Offset(-215, 0), const Duration(milliseconds: 800));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('editor-file-0.ts').hitTestable());
      await t.pumpAndSettle();
      expect(current.file.name, 'editor-file-0.ts');
      expect(t.takeException(), isNull);
    });
  }
}
