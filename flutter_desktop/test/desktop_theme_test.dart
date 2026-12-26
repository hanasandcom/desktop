import 'dart:io';
import 'package:hanasand_desktop/destinations.dart';
import 'package:hanasand_desktop/module_symbols.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:hanasand_desktop/desktop_icon.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('all Swift palette components, including fractional alpha, match', () {
    final source = File('../Sources/Hanasand/Theme/008-DesktopTheme.swift')
        .readAsStringSync();
    for (final entry in DesktopTheme.palettes.entries) {
      final section = source
          .split('case .${entry.key.toLowerCase()}:')
          .last
          .split('case .')
          .first;
      final matches = RegExp(r'(\w+) = rgb\(0x([\da-f]{6})(?:, ([\d.]+))?\)')
          .allMatches(section);
      expect(matches.length, 25);
      final theme = entry.value;
      expect(theme.tokens.length, 25);
      for (final match in matches) {
        final token = theme.tokens[match[1]]!;
        expect(token.toARGB32() & 0xffffff, int.parse(match[2]!, radix: 16),
            reason: match[1]);
        expect(token.a, double.parse(match[3] ?? '1'), reason: match[1]);
      }
      expect(theme.data.colorScheme.onSurfaceVariant, theme.textMuted);
      expect(theme.data.colorScheme.surfaceTint, Colors.transparent);
      expect(theme.data.disabledColor, theme.textSoft);
      expect(theme.data.hoverColor, theme.accentSoft);
      expect(theme.sidebar, theme.backgroundAlt);
    }
  });
  test('Mac sidebar uses the original left panel symbol and logo', () {
    expect(DesktopIcon.symbols[Icons.view_sidebar_outlined], 'sidebar.left');
    expect(
        File('assets/hanasand-logo.png').readAsBytesSync(),
        File('../Sources/Hanasand/Resources/hanasand-logo.png')
            .readAsBytesSync());
  });
  test('IDE stays searchable under all previous names', () {
    for (final name in [
      'Projects',
      'Prosjekter',
      'Proyectos',
      'IDE',
      'editor'
    ]) {
      expect(Destination.matches(Destination.values, name).first,
          Destination.projects);
    }
  });
  test('Native symbol registration includes all module keys without collisions',
      () {
    for (final item in moduleSymbols.entries) {
      expect(DesktopIcon.symbols[item.key], item.value);
    }
  });
  for (final theme in DesktopTheme.palettes.values) {
    testWidgets(
        'Disabled controls mute even explicitly tinted glyphs in ${theme.name}',
        (t) async {
      Widget icon() =>
          DesktopIcon(Icons.picture_as_pdf_outlined, color: theme.accent);
      await t.pumpWidget(MaterialApp(
          theme: theme.data,
          home: Scaffold(
              body: Column(children: [
            IconButton(onPressed: null, icon: icon()),
            TextButton.icon(
                onPressed: null, icon: icon(), label: const Text('Export')),
            FilledButton.icon(
                onPressed: null, icon: icon(), label: const Text('Run')),
            IconButton(onPressed: () {}, icon: icon()),
            const DesktopIcon(Icons.picture_as_pdf_outlined)
          ]))));
      expect(
          t
              .widgetList<Icon>(find.byIcon(Icons.picture_as_pdf_outlined))
              .map((i) => i.color),
          [
            theme.textSoft,
            theme.textSoft,
            theme.textSoft,
            theme.accent,
            theme.textMuted
          ]);
    });
  }
}
