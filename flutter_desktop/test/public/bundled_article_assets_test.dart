import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final bundle = Platform.environment['DESKTOP_RELEASE_ASSETS'];
  test('Native package includes the original Swift article catalog and covers',
      () {
    final source = Directory('../Sources/Hanasand/Resources');
    for (final name in [
      'public-articles.json',
      'abstract.jpg',
      'art.png',
      'city.jpg',
      'project.jpg'
    ]) {
      final path = name.endsWith('.json') ? name : 'images/assets/$name';
      final original = File('${source.path}/$path');
      final packaged = File('$bundle/assets/articles/$name');
      expect(packaged.existsSync(), isTrue, reason: name);
      expect(sha256.convert(packaged.readAsBytesSync()),
          sha256.convert(original.readAsBytesSync()),
          reason: name);
    }
  }, skip: bundle == null ? 'Run with a native release bundle' : false);
}
