import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/chat/chat_markdown.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _show(WidgetTester tester, String answer) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: 240,
        child: SingleChildScrollView(child: ChatMarkdown(answer)),
      ),
    ),
  ));
}

Iterable<SelectableText> _texts(WidgetTester tester) =>
    tester.widgetList<SelectableText>(find.byType(SelectableText));

void main() {
  testWidgets('lists retain ordering, bold emphasis and literal inline code',
      (tester) async {
    await _show(tester, '- **Total** 45\n  * `**raw**`\n1. Ship\n2. Deliver');
    final span = _texts(tester).single.textSpan!;
    expect(span.toPlainText(), '• Total 45\n  • **raw**\n1. Ship\n2. Deliver');
    final children = span.children!.whereType<TextSpan>();
    expect(children.firstWhere((s) => s.text == 'Total').style!.fontWeight,
        FontWeight.bold);
    expect(children.firstWhere((s) => s.text == '**raw**').style!.fontFamily,
        'monospace');
  });

  testWidgets('tables scroll at compact width and preserve escaped pipes',
      (tester) async {
    await _show(tester, r'''| Day | Orders | Notes |
| --- | ---: | :---: |
| Mon | **12** | a\|b |
| Tue | 18 | `a|b` |
After''');
    final table = find.byType(Table);
    expect(table, findsOneWidget);
    final texts = _texts(tester);
    expect(texts.map((w) => w.data ?? w.textSpan!.toPlainText()), [
      'Day',
      'Orders',
      'Notes',
      'Mon',
      '12',
      'a|b',
      'Tue',
      '18',
      'a|b',
      'After'
    ]);
    expect(texts.elementAt(4).textAlign, TextAlign.end);
    final left = tester.getTopLeft(table).dx;
    // Mouse drag selects text. Trackpads scroll across the selectable cells.
    await tester.sendEventToBinding(const PointerScrollEvent(
        position: Offset(110, 55), scrollDelta: Offset(100, 0)));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(table).dx, lessThan(left));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'long addresses wrap inside the table and headings retain bold weight',
      (tester) async {
    final url = 'https://example.com/${'x' * 132}';
    await _show(tester,
        '| URL | Page Title |\n| --- | --- |\n| $url | **Example Domain** |');
    final cells = find.byType(SelectableText);
    expect(tester.getSize(cells.at(2)).height,
        greaterThan(tester.getSize(cells.first).height));
    expect(tester.getSize(cells.at(2)).width, lessThanOrEqualTo(156));
    expect(_texts(tester).first.style!.fontWeight, FontWeight.bold);
    expect(
        _texts(tester)
            .last
            .textSpan!
            .children!
            .whereType<TextSpan>()
            .single
            .style!
            .fontWeight,
        FontWeight.bold);
    expect(tester.takeException(), isNull);
  });

  testWidgets('code fences preserve syntax even during partial streams',
      (tester) async {
    const pending = '```dart\n**literal**\n- example';
    await _show(tester, pending);
    expect(_texts(tester).single.data, pending);
    await _show(tester, '$pending\n```');
    final code = _texts(tester).single;
    expect(code.data, '**literal**\n- example');
    expect(code.style!.fontFamily, 'monospace');
  });

  testWidgets('HTML, image syntax and URLs remain selectable inert text',
      (tester) async {
    const value = '<img src="https://example.org/">\n'
        '![image](https://example.org/)\n[link](file:///tmp/example)';
    await _show(tester, value);
    expect(_texts(tester).single.data, value);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('oversized table falls back without truncation', (tester) async {
    final answer =
        'Day|Count\n---|---\n' + List.filled(110, 'Mon|12').join('\n');
    await _show(tester, answer);
    expect(find.byType(Table), findsNothing);
    expect(_texts(tester).single.data, answer);
  });

  testWidgets('reuses parsed chat markdown when a row returns during scroll',
      (tester) async {
    final answer =
        'scroll-cache-${DateTime.now().microsecondsSinceEpoch}\n' +
            List.filled(40, '| item | **cached** |\n| --- | --- |')
                .join('\n');
    final start = ChatMarkdown.debugParseCount;
    await _show(tester, answer);
    expect(ChatMarkdown.debugParseCount, start + 1);
    await _show(tester, 'different answer to evict nothing');
    expect(ChatMarkdown.debugParseCount, start + 2);
    await _show(tester, answer);
    expect(ChatMarkdown.debugParseCount, start + 2);
    expect(find.byType(Table), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
