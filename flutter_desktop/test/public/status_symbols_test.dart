import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/desktop_icon.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:hanasand_desktop/public/status_pane.dart';

void main() {
  for (final theme in DesktopTheme.palettes.values) {
    test('Swift service symbols and semantic colors in ${theme.name}', () {
      for (final (states, name, tint) in [
        (['UP', 'normal', 'resolved'], 'checkmark.circle.fill', theme.success),
        (
          ['degraded', 'investigating'],
          'exclamationmark.triangle.fill',
          theme.accent
        ),
        (['outage', 'down'], 'xmark.circle.fill', theme.danger),
        (['unknown', '', null], 'questionmark.circle', theme.textSoft),
      ]) {
        for (final state in states) {
          final result = serviceIndicator(theme, state);
          expect(DesktopIcon.symbols[result.icon], name);
          expect(result.color, tint);
        }
      }
    });
  }
}
