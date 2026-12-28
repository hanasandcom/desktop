import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/main.dart' as app;

void main() {
  test('in-app update version matches the Flutter package version', () {
    final manifest = File('pubspec.yaml').readAsStringSync();
    final packageVersion =
        RegExp(r'^version:\s+(\d+\.\d+\.\d+)\+', multiLine: true)
            .firstMatch(manifest)
            ?.group(1);

    expect(packageVersion, isNotNull);
    expect(app.version, packageVersion);
  });
}
