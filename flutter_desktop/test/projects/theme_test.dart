import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:hanasand_desktop/projects/code_controller.dart';

void main() {
  for (final palette in DesktopTheme.palettes.values) {
    testWidgets('Swift syntax colors in ${palette.name}', (t) async {
      final code = CodeController(text: 'const greeting = "hi"; 42 // note');
      addTearDown(code.dispose);
      await t.pumpWidget(MaterialApp(
          theme: palette.data, home: const Scaffold(body: SizedBox.shrink())));
      final span = code.buildTextSpan(
          context: t.element(find.byType(Scaffold)), withComposing: false);
      expect(span.toPlainText(), code.text);
      final colors = {
        for (final part in span.children!.whereType<TextSpan>())
          part.text: part.style?.color
      };
      expect(colors['const'], palette.accent);
      expect(colors['"hi"'], palette.green);
      expect(colors['42'], palette.danger);
      expect(colors['// note'], palette.textTertiary);
      expect(span.style?.color, palette.textSecondary);
    });
  }
}
