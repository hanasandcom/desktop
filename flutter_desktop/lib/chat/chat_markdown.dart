import 'dart:collection';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:material_ui/material_ui.dart';

/// Text-only chat formatting. No URL handlers, HTML interpreter, or media loads.
class ChatMarkdown extends StatelessWidget {
  const ChatMarkdown(this.content, {super.key});

  final String content;

  // Chat rows are lazily built, so a long answer can be parsed again whenever
  // it re-enters the viewport. Keep a small LRU of the immutable rendered
  // description; this moves markdown scanning/table parsing off repeated
  // scroll builds while bounding retained transcript memory.
  static const _maxCachedEntries = 48;
  static const _maxCachedCodeUnits = 750000;
  static final _rendered = LinkedHashMap<(String, ColorScheme), Widget>();
  static int _cachedCodeUnits = 0;
  @visibleForTesting
  static int _parseCount = 0;
  @visibleForTesting
  static int get debugParseCount => _parseCount;

  static final _inline = RegExp(r'`[^`\n]+`|\*\*[^*\n]+\*\*|\b__[^_\n]+__\b');
  static final _bullet = RegExp(r'^([ \t]*)[-*+] +(?=\S)');
  static final _divider = RegExp(r'^:?-{3,}:?$');
  static final _cellTokens = RegExp(r'\\\||`[^`\n]+`|\|');

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final key = (content, colors);
    final hit = _rendered.remove(key);
    if (hit != null) {
      _rendered[key] = hit;
      return hit;
    }
    _parseCount++;
    final rendered = _render(content, colors);
    if (content.length <= 65536 && content.length <= _maxCachedCodeUnits) {
      _rendered[key] = rendered;
      _cachedCodeUnits += content.length;
      while (_rendered.length > _maxCachedEntries ||
          _cachedCodeUnits > _maxCachedCodeUnits) {
        final oldest = _rendered.keys.first;
        _cachedCodeUnits -= oldest.$1.length;
        _rendered.remove(oldest);
      }
    }
    return rendered;
  }

  Widget _render(String content, ColorScheme colors) {
    // Bound the number of editable widgets and spans for long streamed answers.
    if (content.length > 65536) return SelectableText(content);
    final lines = content.replaceAll('\r\n', '\n').split('\n');
    if (lines.length > 400) return SelectableText(content);

    final blocks = <Widget>[];
    final paragraph = <String>[];
    var cellCount = 0;
    void flush() {
      if (paragraph.isEmpty) return;
      blocks.add(_text(paragraph.join('\n'), colors));
      paragraph.clear();
    }

    for (var i = 0; i < lines.length;) {
      final line = lines[i];
      if (line.trimLeft().startsWith('```')) {
        flush();
        final end = lines.indexWhere((s) => s.trim() == '```', i + 1);
        if (end < 0) {
          blocks.add(SelectableText(lines.sublist(i).join('\n')));
          break;
        }
        blocks.add(Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(6),
          ),
          child: SelectableText(lines.sublist(i + 1, end).join('\n'),
              style: const TextStyle(fontFamily: 'monospace')),
        ));
        i = end + 1;
        continue;
      }
      if (line.contains('|') &&
          i + 1 < lines.length &&
          lines[i + 1].contains('|')) {
        final headers = _cells(line);
        final dividers = _cells(lines[i + 1]);
        if (headers.length >= 2 &&
            headers.length == dividers.length &&
            dividers.every(_divider.hasMatch)) {
          flush();
          final rows = [headers];
          i += 2;
          while (i < lines.length && lines[i].contains('|')) {
            final row = _cells(lines[i]);
            if (row.length != headers.length) break;
            rows.add(row);
            i++;
          }
          cellCount += rows.length * headers.length;
          if (cellCount > 200) return SelectableText(content);
          blocks.add(_table(rows, dividers, colors));
          continue;
        }
      }
      paragraph.add(line.replaceFirstMapped(_bullet, (m) => m[1]! + '• '));
      i++;
    }
    flush();
    if (blocks.length == 1) return blocks.single;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final block in blocks)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 4), child: block),
      ],
    );
  }

  static List<String> _cells(String line) {
    final source = line.trim();
    final cells = <String>[];
    var start = 0;
    for (final token in _cellTokens.allMatches(source)) {
      if (token[0] != '|') continue;
      if (token.start > 0) cells.add(source.substring(start, token.start));
      start = token.end;
    }
    if (start < source.length) cells.add(source.substring(start));
    return [for (final cell in cells) cell.trim().replaceAll(r'\|', '|')];
  }

  static Widget _table(
      List<List<String>> rows, List<String> dividers, ColorScheme colors) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const FixedColumnWidth(156),
        border: TableBorder.all(color: colors.outlineVariant),
        children: [
          for (var r = 0; r < rows.length; r++)
            TableRow(
              decoration: r == 0
                  ? BoxDecoration(color: colors.surfaceContainerHighest)
                  : null,
              children: [
                for (var c = 0; c < dividers.length; c++)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: _text(rows[r][c], colors,
                        header: r == 0,
                        align: !dividers[c].endsWith(':')
                            ? TextAlign.start
                            : dividers[c].startsWith(':')
                                ? TextAlign.center
                                : TextAlign.end),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  static Widget _text(String value, ColorScheme colors,
      {bool header = false, TextAlign align = TextAlign.start}) {
    final style = header ? const TextStyle(fontWeight: FontWeight.bold) : null;
    var start = 0;
    final spans = <TextSpan>[];
    for (final match in _inline.allMatches(value)) {
      if (spans.length >= 512) {
        return SelectableText(value, style: style, textAlign: align);
      }
      if (start < match.start) {
        spans.add(TextSpan(text: value.substring(start, match.start)));
      }
      final code = match[0]!.startsWith('`');
      final edge = code ? 1 : 2;
      spans.add(TextSpan(
        text: value.substring(match.start + edge, match.end - edge),
        style: code
            ? TextStyle(
                fontFamily: 'monospace',
                backgroundColor: colors.surfaceContainerHighest)
            : const TextStyle(fontWeight: FontWeight.bold),
      ));
      start = match.end;
    }
    if (spans.isEmpty) {
      return SelectableText(value, style: style, textAlign: align);
    }
    if (start < value.length) spans.add(TextSpan(text: value.substring(start)));
    return SelectableText.rich(TextSpan(children: spans),
        style: style, textAlign: align);
  }
}
