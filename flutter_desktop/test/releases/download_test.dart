import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/releases/desktop_release_client.dart';
import 'package:hanasand_desktop/releases/download.dart';
import 'package:hanasand_desktop/releases/updates.dart';

final release = DesktopRelease(
    '1.2.10',
    'Workspace improvements',
    Uri.https(
        'api.hanasand.com', '/api/app/download/hanasand-desktop_amd64.deb'),
    sha256.convert([1, 2, 3]).toString(),
    3);

class Feed extends Fake implements DesktopReleaseClient {
  @override
  Future<DesktopRelease?> check(String installedVersion) async => release;
}

void main() {
  test('numeric versions block downgrade, repeats and invalid metadata', () {
    expect(newer('1.2.10', '1.2.9'), isTrue);
    expect(newer('1.2.8', '1.3.0'), isFalse);
    expect(newer('1.2.8', '1.2.8'), isFalse);
    expect(() => newer('1.2.10-alpha', '1.2.8'), throwsFormatException);
  });
  test(
      'verify exact size and digest before creating a destination, never overwrite',
      () async {
    final dir = await Directory.systemTemp.createTemp('update-test-');
    addTearDown(() => dir.delete(recursive: true));
    final out = File('${dir.path}/test');
    final job = PackageDownload();
    addTearDown(job.cancel);
    Future<void> write(List<int> data) =>
        job.saveVerified(release, Stream.value(data), out, (_) {});
    for (final bad in [
      [1, 2],
      [1, 2, 4],
      [1, 2, 3, 4]
    ]) {
      await expectLater(write(bad), throwsFormatException);
      expect(await out.exists(), isFalse);
    }
    await write([1, 2, 3]);
    expect(await out.readAsBytes(), [1, 2, 3]);
    await out.writeAsString('existing');
    await expectLater(write([1, 2, 3]), throwsA(isA<FileSystemException>()));
    expect(await out.readAsString(), 'existing');
  });
  test('cancelled download leaves no installer', () async {
    final dir = await Directory.systemTemp.createTemp('cancel-test-');
    addTearDown(() => dir.delete(recursive: true));
    final job = PackageDownload();
    final target = File('${dir.path}/test');
    await expectLater(
        job.saveVerified(
            release, Stream.value([1, 2, 3]), target, (_) => job.cancel()),
        throwsFormatException);
    expect(await target.exists(), isFalse);
  });
  testWidgets('release metadata and compact details at narrow width',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 560));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: Updates(version: '1.2.9', client: Feed()))));
    await t.pumpAndSettle();
    expect(find.textContaining('Download'), findsOneWidget);
    await t.tap(find.text('Package details'));
    await t.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
