import '../desktop_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Decorative coloring only. The document stays plain text, including IME input.
class CodeController extends TextEditingController {
  CodeController({super.text});
  static final _token = RegExp(
      r'''(//[^\n]*|/\*[\s\S]*?\*/)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|\b(class|enum|struct|interface|var|let|const|final|return|fn|func|def|void|async|await|if|else|for|while|switch|case|import|export|function|try|catch|throw|new|extends|public|private|static|from|in|break|continue)\b|\b(true|false|null|nil|\d+(?:\.\d+)?)\b''');
  @override
  TextSpan buildTextSpan(
      {required BuildContext context,
      TextStyle? style,
      required bool withComposing}) {
    if (text.length > 64000 || (withComposing && !value.composing.isCollapsed))
      return super.buildTextSpan(
          context: context, style: style, withComposing: withComposing);
    final theme = DesktopTheme.of(context);
    final colors = [
      theme.textTertiary,
      theme.green,
      theme.accent,
      theme.danger
    ];
    var start = 0;
    final spans = <TextSpan>[];
    for (final m in _token.allMatches(text)) {
      if (spans.length >= 4096) break;
      if (m.start > start)
        spans.add(TextSpan(text: text.substring(start, m.start)));
      final i = m[1] != null
          ? 0
          : m[2] != null
              ? 1
              : m[3] != null
                  ? 2
                  : 3;
      spans.add(TextSpan(text: m[0], style: TextStyle(color: colors[i])));
      start = m.end;
    }
    return TextSpan(
        style: style?.copyWith(color: theme.textSecondary) ??
            TextStyle(color: theme.textSecondary),
        children: [...spans, TextSpan(text: text.substring(start))]);
  }
}
