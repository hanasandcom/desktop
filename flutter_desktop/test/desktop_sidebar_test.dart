import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/desktop_sidebar.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final saves = <double>[];
  Widget fixture(bool expanded, {bool reduce = false}) => MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data,
      home: Scaffold(
          body: MediaQuery(
              data: MediaQueryData(disableAnimations: reduce),
              child: Row(children: [
                DesktopSidebar(
                    expanded: expanded,
                    save: saves.add,
                    child: const SizedBox.expand()),
              ]))));
  double width(WidgetTester t) => t.getSize(find.byType(DesktopSidebar)).width;
  testWidgets('Images has independent Swift width limits and storage',
      (t) async {
    final widths = <double>[];
    expect(DesktopSidebar.imagesStorageKey, isNot(DesktopSidebar.storageKey));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Row(children: [
      DesktopSidebar.images(save: widths.add, child: const SizedBox.expand())
    ]))));
    expect(width(t), 229);
    final drag =
        await t.startGesture(t.getCenter(find.byType(VerticalDivider)));
    await drag.moveBy(const Offset(150, 0));
    await t.pump();
    expect(width(t), 329);
    await drag.moveBy(const Offset(-240, 0));
    await t.pump();
    expect(width(t), 179);
    expect(widths, isEmpty);
    await drag.up();
    expect(widths, [170]);
  });
  testWidgets('global movement does not compound and only persists on release',
      (t) async {
    await t.pumpWidget(fixture(true));
    expect(width(t), 269);
    final drag =
        await t.startGesture(t.getCenter(find.byType(VerticalDivider)));
    await drag.moveBy(const Offset(30, 0));
    await t.pump();
    await drag.moveBy(const Offset(15, 0));
    await t.pump();
    expect(width(t), 314);
    await drag.moveBy(const Offset(100, 0));
    await t.pump();
    expect(width(t), 389);
    await drag.moveBy(const Offset(-300, 0));
    await t.pump();
    expect(width(t), 219);
    expect(saves, isEmpty);
    await drag.up();
    await t.pump();
    expect(saves, [210]);
  });
  testWidgets(
      'spring reverses in flight and reduced motion immediately settles',
      (t) async {
    await t.pumpWidget(fixture(true));
    await t.pumpWidget(fixture(false));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    final partial = width(t);
    expect(partial, inExclusiveRange(68, 269));
    await t.pumpWidget(fixture(true));
    expect(width(t), closeTo(partial, .01));
    await t.pumpAndSettle();
    expect(width(t), 269);
    await t.pumpWidget(fixture(false, reduce: true));
    expect(width(t), 68);
    await t.pumpWidget(fixture(true, reduce: true));
    expect(width(t), 269);
  });
}
