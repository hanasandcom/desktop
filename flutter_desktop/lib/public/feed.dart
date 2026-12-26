import 'dart:convert';
import 'dart:io';

enum PublicFeed { history, api, activity }

Future<Map<String, dynamic>> fetchPublic(PublicFeed feed,
    {Map<String, String> query = const {}}) async {
  final api = feed == PublicFeed.api;
  final uri = feed == PublicFeed.activity
      ? Uri.https("hanasand.com", "/api/public/exposure-queue", query)
      : api
          ? Uri.https('ti.hanasand.com', '/api/openapi/ti')
          : Uri.https(
              'status.hanasand.com', '/api/status', {'history': 'true'});
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  Future<Map<String, dynamic>> read() async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.set('Accept', 'application/json');
    final response = await request.close();
    if (response.statusCode != 200) throw const HttpException('Unavailable');
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length >
          (api
                  ? 2
                  : feed == PublicFeed.activity
                      ? 4
                      : 8) *
              1024 *
              1024) throw const FormatException();
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic>) throw const FormatException();
    return data;
  }

  try {
    return await read().timeout(const Duration(seconds: 20));
  } finally {
    client.close(force: true);
  }
}
