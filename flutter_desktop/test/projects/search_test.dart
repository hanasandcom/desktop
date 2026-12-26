import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/projects/project_files.dart';
import 'package:hanasand_desktop/projects/project_search.dart';

void main() {
  test(
      'scan includes open buffers, skips binary files and preserves literal paths',
      () async {
    final dir = Directory.systemTemp.createTempSync('search project');
    addTearDown(() => dir.deleteSync(recursive: true));
    final root = dir.resolveSymbolicLinksSync();
    final file = File('$root/a#1.txt')..writeAsStringSync('old');
    File('$root/b')..writeAsStringSync('FIXME now\n// TODO 1\n// TODO 2');
    File('$root/c')..writeAsBytesSync([0, 1]);
    final idx = await ProjectIndex.scan(root);
    final result = await searchProject(
        root, idx, {file.path: 'TODO + TODO'}, null, () => true);
    expect(result.hits.map((e) => e.line), [1, 1, 1, 2, 3]);
    expect(result.hits[1].offset, 7);
    expect(result.skipped, 1);
    expect((await searchProject(root, idx, {}, 'TODO', () => true)).hits.length,
        2);
    expect(
        (await searchProject(root, idx, {}, null, () => false)).hits, isEmpty);
    final limited = await searchProject(
        root, idx, {file.uri.toFilePath(): 'a' * 400}, 'a', () => true);
    expect(limited.hits.length, 300);
    expect(limited.limited, isTrue);
  });
}
