import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/releases/desktop_release_client.dart';

void main() {
  for (final entry in DesktopReleaseClient.packages.entries) {
    test('Only accept verified metadata for ${entry.key}', () {
      final data = <String, dynamic>{
        'app': 'hanasand-desktop',
        'platform': entry.key,
        'latest_version': '1.2.3',
        'update_available': true,
        'package_size': 300,
        'sha256': 'a' * 64,
        'download_url':
            'https://api.hanasand.com/api/app/download/${entry.value}'
      };
      DesktopRelease? read(Map<String, dynamic> change) =>
          DesktopReleaseClient.parse({...data, ...change}, entry.key);
      expect(read({})?.version, '1.2.3');
      expect(read({'update_available': false}), isNull);
      for (final mutation in [
        {'sha256': 'bad'},
        {'platform': 'macos'},
        {'package_size': 0},
        {'download_url': 'https://example.org/pkg'}
      ]) {
        expect(() => read(mutation), throwsFormatException);
      }
    });
  }
}
