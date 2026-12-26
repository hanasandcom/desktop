import 'dart:convert';
import 'dart:io';

class DesktopRelease {
  const DesktopRelease(
      this.version, this.notes, this.download, this.sha256, this.bytes);
  final String version, notes, sha256;
  final Uri download;
  final int bytes;
}

class DesktopReleaseClient {
  static const packages = {
    'linux': 'hanasand-desktop_amd64.deb',
    'windows': 'Hanasand-Desktop-x64.exe',
    'flutter-macos': 'Hanasand-Desktop-macos.zip',
  };

  Future<DesktopRelease?> check(String installedVersion) async {
    final platform =
        Platform.isMacOS ? 'flutter-macos' : Platform.operatingSystem;
    if (!packages.containsKey(platform)) throw UnsupportedError(platform);
    final uri = Uri.https('api.hanasand.com', '/api/app',
        {'platform': platform, 'version': installedVersion});
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      return await _request(client, uri, platform)
          .timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }

  Future<DesktopRelease?> _request(
      HttpClient client, Uri uri, String platform) async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode == 404 || response.statusCode == 204) return null;
    if (response.statusCode != 200)
      throw HttpException('Update check failed', uri: uri);
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 65536)
        throw const FormatException('Oversized update metadata');
      bytes.addAll(chunk);
    }
    return parse(jsonDecode(utf8.decode(bytes)), platform);
  }

  static DesktopRelease? parse(Object? data, String platform) {
    final name = packages[platform];
    if (name == null ||
        data is! Map<String, dynamic> ||
        data['app'] != 'hanasand-desktop' ||
        data['platform'] != platform) {
      throw const FormatException('Unexpected release channel');
    }
    if (data['update_available'] == false) return null;
    final url = Uri.https('api.hanasand.com', '/api/app/download/$name');
    final hash = data['sha256'],
        size = data['package_size'],
        version = data['latest_version'];
    if (data['update_available'] != true ||
        data['download_url'] != url.toString() ||
        hash is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
        size is! int ||
        size <= 0 ||
        version is! String ||
        !RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) {
      throw const FormatException('Invalid release metadata');
    }
    return DesktopRelease(
        version, data['notes']?.toString() ?? '', url, hash, size);
  }
}
