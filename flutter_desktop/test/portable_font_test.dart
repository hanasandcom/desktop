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
  const serifFiles = {
    'PT_Serif-Web-Regular.ttf':
        'a4951fade06ff8f09b7673aa81ffb65a8cd409e24d3289a6dc670bc4dda2557a',
    'PT_Serif-Web-Bold.ttf':
        '038ba7336bd7ea14f12ad155bed51a4345cac5153275d521dec3ba04021c526e',
    'PT-Serif-OFL.txt':
        'ddf311c28ddf5a5ad9747649837346b67bed9d356789c3072bb27dbce49e514d',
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
  test('PT Serif wordmark font and license ship with Swift-matched metrics',
      () async {
    final loader = FontLoader('Hanasand Serif');
    for (final entry in serifFiles.entries) {
      final data = await rootBundle.load('assets/fonts/${entry.key}');
      expect(
          sha256
              .convert(data.buffer
                  .asUint8List(data.offsetInBytes, data.lengthInBytes))
              .toString(),
          entry.value,
          reason: entry.key);
      if (entry.key.endsWith('.ttf')) {
        final glyphs = TtfParser(data).charToGlyphIndexMap;
        const localized = 'Hanasand ÆØÅæøåÉéÁáÍíÓóÚúÜüÑñ';
        expect(localized.runes.where((r) => (glyphs[r] ?? 0) == 0), isEmpty,
            reason: entry.key);
        loader.addFont(Future.value(data));
      }
    }
    await loader.load();
    final painter = TextPainter(
        text: const TextSpan(
            text: 'Hanasand',
            style: TextStyle(
                fontFamily: 'Hanasand Serif',
                fontSize: 46,
                fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr)
      ..layout();
    addTearDown(painter.dispose);
    // Swift's 46pt system serif measures 218pt locally. PT Serif is within
    // 2pt at the same point size and keeps Windows/Linux independent of host
    // installed fonts.
    expect(painter.width, closeTo(218, 3));
  });
}
