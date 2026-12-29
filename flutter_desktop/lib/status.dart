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

bool _publicCheck(RowData row) {
  final service = row['service'], name = row['check_name'];
  if (service is! String || name is! String) return false;
  final group = service.trim().toLowerCase();
  final check = name.trim().toLowerCase();
  // Only admit the published pairs, never arbitrary host or worker checks.
  return (_services.contains(group) && _checkNames.contains(check)) ||
      const {
        ('infrastructure', 'regions'),
        ('repositories', 'repositories'),
        ('virtual-machines', 'virtual machines'),
      }.contains((group, check));
}

List<RowData> publicChecks(Object? response) {
  if (response is! RowData || response['checks'] is! List) {
    throw const FormatException('Missing status checks');
  }
  return (response['checks'] as List)
      .whereType<RowData>()
      .where((row) => _publicCheck(row) && safeStatus(row))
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

// Mirror PublicStatusSuite.overall in 303-PublicStatus.swift. A retained
// snapshot can carry a healthy aggregate while its monitor is unavailable.
String _overall(List<RowData> checks, Object? monitoring) {
  if (monitoring == 'unavailable' || checks.isEmpty) return 'unknown';
  final down = <String>{};
  var degraded = false, up = false;
  for (final row in checks) {
    switch ((row['status'] as String).toLowerCase()) {
      case 'down':
        down.add((row['check_name'] as String).trim().toLowerCase());
      case 'degraded':
        degraded = true;
      case 'up':
        up = true;
    }
  }
  if ((down.contains('api') || down.contains('api health')) &&
      (down.contains('website') || down.contains('public website')) &&
      down.contains('authentication')) return 'down';
  if (degraded || down.isNotEmpty) return 'degraded';
  return up ? 'up' : 'unknown';
}

class ServiceReport {
  ServiceReport(this.checks, this.history, this.incidents,
      {this.overall, this.verified});
  final String? overall, verified;
  final List<RowData> checks, history, incidents;
  factory ServiceReport.parse(RowData data) {
    List<RowData> rows(String key) => publicChecks({'checks': data[key] ?? []});
    final checks = publicChecks(data);
    return ServiceReport(
        checks,
        rows('history'),
        rows('incidents')
          ..sort(
              (a, b) => '${b["started_at"]}'.compareTo('${a["started_at"]}')),
        overall:
            data['overall'] is String || data['monitoring'] == 'unavailable'
                ? _overall(checks, data['monitoring'])
                : null,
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
