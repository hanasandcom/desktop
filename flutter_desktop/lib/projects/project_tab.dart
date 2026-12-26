import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'project_files.dart';
import 'code_controller.dart';

class ProjectTab {
  ProjectTab(this.file)
      : editor = CodeController(text: file.text)
          ..selection = const TextSelection.collapsed(offset: 0);
  ProjectFile file;
  final TextEditingController editor;
  final scroll = ScrollController();
  bool pinned = false;
  bool get dirty => editor.text != file.text;
  void dispose() {
    editor.dispose();
    scroll.dispose();
  }

  int replace(String term, String replacement) {
    if (term.isEmpty) return 0;
    final source = editor.text;
    final count = term.allMatches(source).length;
    if (count == 0) return 0;
    if (source.length + count * (replacement.length - term.length) >
        ProjectFile.limit) throw const FormatException();
    editor.value = TextEditingValue(
        text: source.replaceAll(term, replacement),
        selection: const TextSelection.collapsed(offset: 0));
    return count;
  }

  bool find(String term) {
    if (term.isEmpty) return false;
    final text = editor.text;
    var i = text.indexOf(term, editor.selection.end.clamp(0, text.length));
    if (i < 0) i = text.indexOf(term);
    if (i < 0) return false;
    editor.selection =
        TextSelection(baseOffset: i, extentOffset: i + term.length);
    return true;
  }

  void formatJson() {
    final data = jsonDecode(editor.text);
    final formatted = const JsonEncoder.withIndent('  ').convert(data);
    if (formatted.length > ProjectFile.limit) throw const FormatException();
    editor.value = TextEditingValue(text: '$formatted\n');
  }
}
