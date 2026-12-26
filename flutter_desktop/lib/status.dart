import 'dart:convert';
import 'dart:io';

const _services = <String>{
  "core",
  "ai",
  "website",
  "threat-intelligence",
  "content",
  "shares",
  "projects",
  "docker",
  "infrastructure",
  "api",
  "authentication",
  "auth",
  "database",
  "production-monitor",
  "workspace",
};
const _checkNames = <String>{
  "api",
  "api health",
  "ai",
  "website",
  "public website",
  "ti",
  "content",
  "shares",
  "projects",
  "authentication",
  "support api",
  "mail",
  "browser api",
  "browser web",
  "browsers",
  "discord bot",
  "ti web",
  "availability",
  "geoip",
  "onion",
  "monitoring",
  "public search",
  "processing backlog",
  "source collection",
  "monitoring workspace",
  "latest activity",
};

typedef RowData = Map<String, dynamic>;

List<RowData> publicChecks(Object? response) {
  if (response is! RowData || response['checks'] is! List) {
    throw const FormatException('Missing status checks');
  }
  return (response['checks'] as List)
      .whereType<RowData>()
      .where((row) =>
          _services.contains(row['service']?.toString().trim().toLowerCase()) &&
          _checkNames
              .contains(row['check_name']?.toString().trim().toLowerCase()) &&
          row['status'] is String)
      .toList();
}

Future<List<RowData>> loadStatus() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request =
        await client.getUrl(Uri.https('status.hanasand.com', '/api/status'));
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 12));
    if (response.statusCode != 200)
      throw const HttpException('Status unavailable');
    final payload = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 12));
    return publicChecks(jsonDecode(payload));
  } finally {
    client.close(force: true);
  }
}
