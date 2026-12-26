import 'dart:io';
import 'package:crypto/crypto.dart';
import 'desktop_release_client.dart';

bool newer(String candidate, String installed) {
  List<int> parse(String version) {
    if (!RegExp(r'^\d{1,6}\.\d{1,6}\.\d{1,6}$').hasMatch(version))
      throw const FormatException();
    return version.split('.').map(int.parse).toList();
  }

  final a = parse(candidate), b = parse(installed);
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

class PackageDownload {
  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..autoUncompress = false;
  bool _cancelled = false;
  void cancel() {
    _cancelled = true;
    _client.close(force: true);
  }

  Future<void> download(DesktopRelease release, String installed,
      File destination, void Function(double) progress) async {
    try {
      final platform =
          Platform.isMacOS ? 'flutter-macos' : Platform.operatingSystem;
      final name = DesktopReleaseClient.packages[platform];
      if (name == null ||
          release.download !=
              Uri.https('api.hanasand.com', '/api/app/download/$name') ||
          !newer(release.version, installed)) throw const FormatException();
      final request = await _client.getUrl(release.download);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final response =
          await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 ||
          (response.contentLength != -1 &&
              response.contentLength != release.bytes))
        throw const HttpException('Invalid package response');
      await saveVerified(release, response.timeout(const Duration(seconds: 30)),
          destination, progress);
    } finally {
      _client.close(force: true);
    }
  }

  Future<void> saveVerified(DesktopRelease release, Stream<List<int>> stream,
      File destination, void Function(double) progress) async {
    if (release.bytes <= 0 || release.bytes > 1024 * 1024 * 1024)
      throw const FormatException();
    final folder = await Directory.systemTemp.createTemp('hanasand-update-');
    final staged = File('${folder.path}/download');
    try {
      var count = 0;
      final output = await staged.open(mode: FileMode.write);
      try {
        await for (final chunk in stream) {
          count += chunk.length;
          if (_cancelled || count > release.bytes)
            throw const FormatException();
          await output.writeFrom(chunk);
          progress(count / release.bytes);
        }
      } finally {
        await output.close();
      }
      if (count != release.bytes ||
          _cancelled ||
          (await sha256.bind(staged.openRead()).single).toString() !=
              release.sha256 ||
          _cancelled) throw const FormatException();
      // A pre-existing installer must never be replaced by a stale update.
      await destination.create(exclusive: true);
      try {
        final target = await destination.open(mode: FileMode.writeOnly);
        try {
          await for (final chunk in staged.openRead()) {
            if (_cancelled) throw const FormatException();
            await target.writeFrom(chunk);
          }
          await target.flush();
        } finally {
          await target.close();
        }
      } catch (_) {
        await destination.delete();
        rethrow;
      }
    } finally {
      await folder.delete(recursive: true);
    }
  }
}
