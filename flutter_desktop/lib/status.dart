import 'public/feed.dart';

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
          safeStatus(row))
      .toList();
}

final _identifier = RegExp(r'\b[0-9a-f]{7,}\b|\b[0-9a-f]{8}-[0-9a-f-]{27,}\b',
    caseSensitive: false);
bool safeStatus(RowData row) {
  bool clean(Object? v) =>
      v == null || v is String && v.length <= 8192 && !_identifier.hasMatch(v);
  if (row['status'] is! String ||
      ![
        'status',
        'title',
        'impact',
        'summary',
        'cause',
        'message',
        'date',
        'checked_at',
        'started_at',
        'resolved_at',
        'uptime_30d',
        'uptime_90d'
      ].every((key) => clean(row[key]))) return false;
  final updates = row['updates'];
  return updates == null ||
      updates is List &&
          updates.every((u) =>
              u is RowData &&
              ['at', 'status', 'message', 'evidence']
                  .every((key) => clean(u[key])));
}

String day(DateTime d) => d.toUtc().toIso8601String().substring(0, 10);

class ServiceReport {
  ServiceReport(this.checks, this.history, this.incidents,
      {this.overall, this.verified});
  final String? overall, verified;
  final List<RowData> checks, history, incidents;
  factory ServiceReport.parse(RowData data) {
    List<RowData> rows(String key) => publicChecks({'checks': data[key] ?? []});
    return ServiceReport(
        publicChecks(data),
        rows('history'),
        rows('incidents')
          ..sort(
              (a, b) => '${b["started_at"]}'.compareTo('${a["started_at"]}')),
        overall: data['overall'] is String ? data['overall'] : null,
        verified: data['last_verified_at'] is String
            ? DateTime.tryParse(data['last_verified_at'])
                ?.toUtc()
                .toIso8601String()
            : null);
  }
  List<RowData> events(RowData check) =>
      incidents.where((r) => same(check, r)).toList();
  bool same(RowData a, RowData b) =>
      a['service'] == b['service'] && a['check_name'] == b['check_name'];
  List<RowData> timeline(RowData check, DateTime now) {
    final byDate = {
      for (final r in history)
        if (same(check, r)) r['date']: r
    };
    return List.generate(90, (i) {
      final date = day(now.toUtc().subtract(Duration(days: 89 - i)));
      return byDate[date] ??
          <String, dynamic>{'date': date, 'status': 'unknown'};
    });
  }
}

Future<ServiceReport> loadReport() async =>
    ServiceReport.parse(await fetchPublic(PublicFeed.history));
Future<List<RowData>> loadStatus() async => (await loadReport()).checks;
