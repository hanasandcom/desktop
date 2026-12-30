import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/desktop_icon.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:hanasand_desktop/destinations.dart';
import 'package:pdf/pdf.dart' show TtfParser;

void main() {
  test('Swift destinations and native variants use the shared symbol registry',
      () {
    final swift = File('../Sources/Hanasand/Models/005-DesktopSection.swift')
        .readAsStringSync()
        .split('var icon: String')
        .last;
    for (final entry in {
      Destination.overview: 'dashboard',
      Destination.chat: 'command',
      Destination.control: 'control',
      Destination.workspace: 'browser',
      Destination.projects: 'ide',
      Destination.mail: 'mail',
      Destination.documents: 'documents',
      Destination.gallery: 'images',
      Destination.infra: 'server',
      Destination.updates: 'updates'
    }.entries) {
      final symbol = DesktopIcon.symbols[entry.key.icon]!;
      expect(swift, contains('case .${entry.value}: return "$symbol"'));
      for (final key in ['15s', '15r']) {
        expect(DesktopIcon.requests, contains('$key:$symbol'));
      }
    }
    expect(DesktopIcon.requests.length, lessThanOrEqualTo(300));
    expect(DesktopIcon.symbols[Icons.speed], 'gauge.with.needle');
    expect(DesktopIcon.symbols[Destination.overview.icon], 'square.grid.2x2');
    expect(DesktopIcon.symbols[Icons.radar], 'dot.radiowaves.left.and.right');
    expect(DesktopIcon.symbols[Icons.confirmation_number_outlined], 'ticket');
    expect(DesktopIcon.symbols[Icons.verified_outlined], 'checkmark.shield');
    expect(DesktopIcon.symbols[Icons.pause_circle_outline], 'pause.circle');
    expect(DesktopIcon.symbols[Icons.shield_outlined], 'checkmark.shield');
    expect(DesktopIcon.symbols[Icons.route],
        'point.3.connected.trianglepath.dotted');
    expect(DesktopIcon.symbols[Icons.arrow_upward_rounded], 'arrow.up');
    expect(DesktopIcon.symbols[Icons.arrow_downward], 'arrow.down');
    expect(DesktopIcon.symbols[Icons.arrow_upward], 'paperplane.fill');
    expect(
        DesktopIcon.requests, containsAll(['17m:arrow.up', '17m:arrow.down']));
    expect(DesktopIcon.requests, contains('13s:desktopcomputer'));
    expect(DesktopIcon.requests, contains('13s:server.rack'));
    for (final symbol in ['terminal', 'server.rack', 'play', 'stop']) {
      expect(DesktopIcon.requests, contains('16m:$symbol'));
    }
    expect(DesktopIcon.symbols[Icons.key_outlined], 'key.horizontal');
    expect(DesktopIcon.symbols[Icons.key], 'key.horizontal');
    expect(DesktopIcon.symbols[Icons.public], 'globe');
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    final registered = <String>{};
    final used = <String>{};
    for (final file in files) {
      final source = file.readAsStringSync();
      final keys = RegExp(r'\bIcons\.\w+').allMatches(source).map((m) => m[0]!);
      if (['desktop_icon.dart', 'module_symbols.dart']
          .contains(file.uri.pathSegments.last)) {
        registered.addAll(RegExp(r"\b(Icons\.\w+)\s*:\s*'")
            .allMatches(source)
            .map((m) => m[1]!));
      } else {
        expect(source, isNot(matches(RegExp(r'\bIcon\s*\('))),
            reason: file.path);
        used.addAll(keys);
      }
    }
    expect(used.difference(registered), isEmpty);
  });
  test('system Mac typography and portable Inter resolve on desktop', () {
    for (final theme in DesktopTheme.palettes.values) {
      expect(
          theme.data.textTheme.bodyMedium!.fontFamily,
          Platform.isMacOS
              ? isNot('Hanasand Inter')
              : equals('Hanasand Inter'));
    }
  });
  final assets = Platform.environment['DESKTOP_RELEASE_ASSETS'];
  if (assets != null)
    test('shipped font covers the complete portable icon registry', () {
      final bytes =
          File('$assets/fonts/MaterialIcons-Regular.otf').readAsBytesSync();
      final cmap = TtfParser(ByteData.sublistView(bytes)).charToGlyphIndexMap;
      final missing = DesktopIcon.symbols.entries
          .where((e) => (cmap[e.key.codePoint] ?? 0) == 0)
          .map((e) => e.value);
      expect(missing, isEmpty);
      for (final name in [
        'InterVariable.ttf',
        'InterVariable-Italic.ttf',
        'LICENSE.txt'
      ]) {
        expect(File('$assets/assets/fonts/$name').readAsBytesSync(),
            File('assets/fonts/$name').readAsBytesSync());
      }
    });
  if (Platform.isMacOS && assets != null)
    test('AppKit renders every requested symbol variant with visible pixels',
        () async {
      final directory =
          await Directory.systemTemp.createTemp('desktop-glyphs-');
      addTearDown(() => directory.delete(recursive: true));
      final swift =
          File('macos/Runner/MainFlutterWindow.swift').readAsStringSync();
      final script = File('${directory.path}/symbols.swift');
      await script.writeAsString(
          'import Cocoa\n${swift.substring(swift.indexOf("func desktopSymbol("))}\n' +
              r'''
for name in CommandLine.arguments.dropFirst() {
 guard let data=desktopSymbol(name),let image=NSBitmapImageRep(data:data) else { fatalError("Missing symbol: \(name)") }
 let visible=(0..<image.pixelsHigh).contains { y in
   (0..<image.pixelsWide).contains { x in (image.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0 }
 }
 if !visible { fatalError("Empty symbol: \(name)") }
}
''');
      final result = await Process.run(
          'xcrun', ['swift', script.path, ...DesktopIcon.requests]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }, timeout: const Timeout(Duration(minutes: 2)));
}
