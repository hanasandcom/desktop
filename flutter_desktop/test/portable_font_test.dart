import 'dart:io';
import 'package:pdf/pdf.dart' show TtfParser;
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const family = 'Hanasand Inter';
  const files = {
    'InterVariable.ttf':
        '4989b125924991b90d05b2d16e0e388c48f7d5bb8b30539bbf9c755278d0ccaf',
    'InterVariable-Italic.ttf':
        'd6f1f6a172d9e588438db9f986fd5cfad7b30f644374080a8a9d4d91e344586f',
    'LICENSE.txt':
        '262481e844521b326f5ecd053e59b98c8b2da78c8ee1bdbb6e8174305e54935a',
  };
  for (final palette in DesktopTheme.palettes.values) {
    test(
        'Headings, labels and body select the intended face in ${palette.name}',
        () {
      final typography = palette.data.textTheme;
      for (final style in [
        typography.titleMedium,
        typography.labelSmall,
        typography.bodyLarge,
        typography.headlineLarge
      ]) {
        expect(style!.fontFamily,
            Platform.isMacOS ? isNot(family) : equals(family));
      }
    });
  }
  test(
      'Inter 4.1 faces and license ship together and Flutter resolves variable weights',
      () async {
    final loader = FontLoader(family);
    for (final entry in files.entries) {
      final data = await rootBundle.load('assets/fonts/${entry.key}');
      expect(
          sha256
              .convert(data.buffer
                  .asUint8List(data.offsetInBytes, data.lengthInBytes))
              .toString(),
          entry.value,
          reason: entry.key);
      if (entry.key.endsWith('.ttf')) {
        final chars = TtfParser(data).charToGlyphIndexMap;
        const localized =
            'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789ÆØÅæøåÉéÁáÍíÓóÚúÜüÑñ¿¡–—…·';
        expect(localized.runes.where((r) => (chars[r] ?? 0) == 0), isEmpty,
            reason: entry.key);
        loader.addFont(Future.value(data));
      }
    }
    await loader.load();
    double width(String text, double weight, FontStyle style) {
      final p = TextPainter(
          text: TextSpan(
              text: text,
              style: TextStyle(
                  fontFamily: family,
                  fontSize: 13,
                  fontStyle: style,
                  fontVariations: [FontVariation.weight(weight)])),
          textDirection: TextDirection.ltr)
        ..layout();
      addTearDown(p.dispose);
      return p.width;
    }

    for (final style in FontStyle.values) {
      expect(width('iiii', 400, style), lessThan(width('WWWW', 400, style)));
      const sample = 'Repository · Søk i filer · Configuración';
      expect(width(sample, 700, style), greaterThan(width(sample, 400, style)));
    }
  });
}
