import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'desktop_icon.dart';
import 'desktop_style.dart';
import 'desktop_theme.dart';
import 'session.dart';

class DashboardOverviewPane extends StatefulWidget {
  const DashboardOverviewPane(
      {super.key, required this.session, this.openCases});

  final DesktopSession session;
  final VoidCallback? openCases;

  @override
  State<DashboardOverviewPane> createState() => _DashboardOverviewPaneState();

  static DashboardOverviewSnapshot parseSnapshot(Object? value,
      {required String expectedTenant}) {
    if (value is! Map ||
        value['schemaVersion'] != 'dwm.product.v1' ||
        value['tenantId'] != expectedTenant ||
        value['generatedAt'] is! String ||
        value['watchlist'] is! List ||
        value['alerts'] is! List ||
        value['sourceCoverage'] is! List ||
        value['readiness'] is! Map) {
      throw const FormatException('Invalid monitoring overview response.');
    }
    final watchlist = value['watchlist'] as List;
    if (watchlist.any((row) =>
        row is! Map || row['value'] is! String || row['kind'] is! String)) {
      throw const FormatException('Invalid monitoring watchlist response.');
    }
    var openAlerts = 0;
    var recentMatches = 0;
    String? latestEvidenceSource;
    DateTime? latestEvidenceAt;
    final now = DateTime.now().toUtc();
    for (final row in value['alerts'] as List) {
      if (row is! Map ||
          row['reviewState'] is! String ||
          row['firstSeenAt'] is! String ||
          row['evidence'] is! List) {
        throw const FormatException('Invalid monitoring alert response.');
      }
      final reviewState = (row['reviewState'] as String).toLowerCase();
      if (!const {'closed', 'resolved', 'false_positive', 'suppressed'}
          .contains(reviewState)) {
        openAlerts++;
      }
      final firstSeen = DateTime.tryParse(row['firstSeenAt'] as String);
      if (firstSeen != null &&
          !firstSeen.isAfter(now) &&
          now.difference(firstSeen) <= const Duration(days: 7)) {
        recentMatches++;
      }
      for (final evidence in row['evidence'] as List) {
        if (evidence is! Map ||
            evidence['sourceName'] is! String ||
            evidence['observedAt'] != null && evidence['observedAt'] is! String ||
            evidence['firstSeenAt'] != null && evidence['firstSeenAt'] is! String ||
            evidence['provenance'] != null && evidence['provenance'] is! Map ||
            evidence['provenance'] is Map &&
                (evidence['provenance'] as Map)['collectedAt'] != null &&
                (evidence['provenance'] as Map)['collectedAt'] is! String) {
          throw const FormatException('Invalid monitoring evidence response.');
        }
        final rawDate = evidence['collectedAt'] ??
            (evidence['provenance'] is Map
                ? (evidence['provenance'] as Map)['collectedAt']
                : null) ??
            evidence['observedAt'] ??
            evidence['firstSeenAt'];
        final date = rawDate is String ? DateTime.tryParse(rawDate) : null;
        if (latestEvidenceAt == null ||
            date != null && date.isAfter(latestEvidenceAt)) {
          latestEvidenceAt = date;
          latestEvidenceSource = evidence['sourceName'] as String;
        }
      }
    }
    var healthySources = 0;
    final sources = value['sourceCoverage'] as List;
    for (final row in sources) {
      if (row is! Map ||
          row['label'] is! String ||
          row['health'] is! String ||
          row['family'] is! String ||
          row['sourceCount'] is! int ||
          row['activeCount'] is! int ||
          row['detail'] is! String) {
        throw const FormatException('Invalid source coverage response.');
      }
      if (row['health'] == 'healthy') healthySources++;
    }
    final readiness = value['readiness'] as Map;
    if (readiness['decision'] is! String || readiness['blockers'] is! List) {
      throw const FormatException('Invalid monitoring readiness response.');
    }
    final blockers = readiness['blockers'] as List;
    if (blockers.any((item) => item is! String)) {
      throw const FormatException('Invalid monitoring readiness response.');
    }
    return DashboardOverviewSnapshot(
      generatedAt: DateTime.tryParse(value['generatedAt'] as String),
      watchTerms: watchlist.length,
      openAlerts: openAlerts,
      recentMatches: recentMatches,
      sourceCount: sources.length,
      healthySources: healthySources,
      latestEvidenceSource: latestEvidenceSource,
      isReady: readiness['decision'] == 'production_ready_with_live_sources',
      firstBlocker: blockers.cast<String>().firstOrNull,
    );
  }

  static int parseOpenCaseCount(Object? value) {
    if (value is! Map) throw const FormatException('Invalid cases summary.');
    final total = value['total'];
    if (total is! num ||
        !total.isFinite ||
        total < 0 ||
        total != total.roundToDouble()) {
      throw const FormatException('Invalid cases summary.');
    }
    return total.toInt();
  }
}

class DashboardOverviewSnapshot {
  const DashboardOverviewSnapshot({
    required this.generatedAt,
    required this.watchTerms,
    required this.openAlerts,
    required this.recentMatches,
    required this.sourceCount,
    required this.healthySources,
    required this.latestEvidenceSource,
    required this.isReady,
    required this.firstBlocker,
  });

  final DateTime? generatedAt;
  final int watchTerms;
  final int openAlerts;
  final int recentMatches;
  final int sourceCount;
  final int healthySources;
  final String? latestEvidenceSource;
  final bool isReady;
  final String? firstBlocker;
}

class _DashboardOverviewPaneState extends State<DashboardOverviewPane>
    with WidgetsBindingObserver {
  DashboardOverviewSnapshot? snapshot;
  int? openCaseCount;
  String? snapshotError;
  String? caseError;
  bool loading = false;
  int generation = 0;
  bool active = false;
  bool requested = false;

  String get tenant => widget.session.organization.isEmpty ||
          widget.session.organization == 'personal'
      ? widget.session.userId
      : widget.session.organization;

  Map<String, String> get scope => widget.session.organization.isEmpty ||
          widget.session.organization == 'personal'
      ? const {}
      : {'organizationId': widget.session.organization};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    active = TickerMode.valuesOf(context).enabled;
    if (active && !requested) unawaited(load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && active && !requested) {
      unawaited(load());
    }
  }

  @override
  void dispose() {
    generation++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> load() async {
    if (loading) return;
    final ticket = ++generation;
    requested = true;
    setState(() {
      loading = true;
      snapshotError = null;
      caseError = null;
    });
    final results = await Future.wait<Object?>([
      widget.session.getJson('findings/product', query: scope),
      widget.session.getJson('cases', query: {...scope, 'summary': 'true', 'openOnly': 'true'}),
    ].map((future) async {
      try {
        return await future;
      } catch (error) {
        return error;
      }
    }));
    if (!mounted || ticket != generation) return;
    DashboardOverviewSnapshot? nextSnapshot = snapshot;
    int? nextCaseCount = openCaseCount;
    String? nextSnapshotError;
    String? nextCaseError;
    try {
      final result = results[0];
      if (result is Exception) throw result;
      nextSnapshot = DashboardOverviewPane.parseSnapshot(result,
          expectedTenant: tenant);
    } catch (error) {
      nextSnapshotError = _errorMessage(error);
    }
    try {
      final result = results[1];
      if (result is Exception) throw result;
      nextCaseCount = DashboardOverviewPane.parseOpenCaseCount(result);
    } catch (error) {
      nextCaseError = _errorMessage(error);
    }
    setState(() {
      snapshot = nextSnapshot;
      openCaseCount = nextCaseCount;
      snapshotError = nextSnapshotError;
      caseError = nextCaseError;
      loading = false;
    });
  }

  String _errorMessage(Object error) => switch (error) {
        SessionFailure(:final status) when status == 401 =>
          'Sign in again to view the monitoring overview.',
        SessionFailure(:final status) when status == 403 =>
          'Your access to this monitoring scope could not be verified.',
        SessionFailure(:final status) =>
          'Monitoring data could not be loaded (HTTP $status).',
        FormatException() => 'The monitoring service returned invalid data.',
        _ => 'The monitoring service is temporarily unavailable.',
      };

  String _age(DateTime? time) {
    if (time == null) return 'recently';
    final minutes = DateTime.now().toUtc().difference(time).inMinutes.clamp(0, 999999);
    if (minutes < 1) return 'just now';
    if (minutes < 60) return '${minutes}m ago';
    final hours = (minutes / 60).round();
    if (hours < 24) return '${hours}h ago';
    return '${(hours / 24).round()}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    final style = DesktopStyle(context);
    final organization = scope.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        desktopGroup(
          context,
          organization ? 'Organization monitoring' : 'Personal monitoring',
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Monitoring snapshot, alerts, source coverage, and readiness',
                style: style.secondary),
            if (widget.openCases != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                  onPressed: widget.openCases,
                  icon: const DesktopIcon(Icons.radar, size: 16),
                  label: const Text('Open monitoring cases')),
            ],
            const SizedBox(height: 10),
            if (loading && snapshot == null)
              const LinearProgressIndicator(minHeight: 2),
            if (snapshotError != null && snapshot == null) ...[
              Text(snapshotError!, style: TextStyle(color: theme.warning)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                  onPressed: load,
                  icon: const DesktopIcon(Icons.refresh, size: 16),
                  label: const Text('Retry overview')),
            ],
            if (snapshot != null) ...[
              LayoutBuilder(builder: (context, constraints) {
                final columns = constraints.maxWidth >= 760
                    ? 3
                    : constraints.maxWidth >= 480
                        ? 2
                        : 1;
                return GridView.count(
                  crossAxisCount: columns,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: columns == 1 ? 3.2 : 2.05,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _Metric('Active watch terms', '${snapshot!.watchTerms}',
                        'companies, domains, brands, and vendors', Icons.radar),
                    _Metric('New matches · 7 days',
                        '${snapshot!.recentMatches}',
                        snapshot!.recentMatches > 0
                            ? 'relevant activity found'
                            : 'no new matches',
                        Icons.shield_outlined),
                    _Metric('Open alerts', '${snapshot!.openAlerts}',
                        snapshot!.openAlerts > 0
                            ? 'ready to review'
                            : 'no new alerts',
                        Icons.notifications_none),
                    _Metric('Open cases', openCaseCount?.toString() ?? '—',
                        caseError ??
                            (openCaseCount == null
                                ? 'Case data unavailable'
                                : openCaseCount! > 0
                                    ? 'active customer work'
                                    : 'no open cases'),
                        Icons.confirmation_number_outlined),
                    _Metric('Source health', snapshot!.sourceCount == 0
                        ? '—'
                        : '${snapshot!.healthySources}/${snapshot!.sourceCount}',
                        snapshot!.sourceCount == 0
                            ? 'No source coverage yet'
                            : 'healthy source families',
                        Icons.verified_outlined),
                    _Metric('Latest evidence',
                        snapshot!.latestEvidenceSource == null
                            ? 'None yet'
                            : 'Available',
                        snapshot!.latestEvidenceSource ?? 'No retained evidence',
                        Icons.description_outlined),
                  ],
                );
              }),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                    color: theme.backgroundAlt,
                    border: Border.all(color: theme.divider),
                    borderRadius: BorderRadius.circular(9)),
                child: Row(children: [
                  DesktopIcon(
                      snapshot!.isReady ? Icons.check_circle : Icons.warning,
                      size: 16,
                      color: snapshot!.isReady ? theme.success : theme.warning),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(
                          snapshot!.isReady
                              ? 'Collection is active'
                              : 'Collection needs setup',
                          style: TextStyle(
                              color: snapshot!.isReady
                                  ? theme.success
                                  : theme.warning,
                              fontWeight: FontWeight.w600))),
                  Text('Updated ${_age(snapshot!.generatedAt)}',
                      style: style.secondary),
                ]),
              ),
              if (!snapshot!.isReady && snapshot!.firstBlocker != null) ...[
                const SizedBox(height: 6),
                Text(snapshot!.firstBlocker!, style: style.secondary),
              ],
            ] else if (snapshotError == null) ...[
              const SizedBox(height: 8),
              Text('Loading monitoring overview…', style: style.secondary),
            ],
            if (snapshot != null && caseError != null) ...[
              const SizedBox(height: 6),
              Text('Open cases: $caseError', style: style.secondary),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                  onPressed: loading ? null : load,
                  icon: DesktopIcon(Icons.refresh,
                      size: 15,
                      color: loading ? theme.textSoft : theme.textSecondary),
                  label: Text(loading ? 'Refreshing…' : 'Refresh overview')),
            ),
          ]),
        ),
        if (snapshot?.watchTerms == 0 && snapshotError == null) ...[
          const SizedBox(height: 12),
          desktopEmptyState(context, 'Start monitoring',
              'Create a watchlist to monitor companies, domains, brands, and vendors.'),
        ],
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value, this.detail, this.icon);
  final String label;
  final String value;
  final String detail;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final t = DesktopTheme.of(context);
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
          color: t.cardRaised,
          border: Border.all(color: t.divider),
          borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(label.toUpperCase(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: t.textTertiary))),
          DesktopIcon(icon, size: 14, color: t.textSecondary),
        ]),
        const SizedBox(height: 5),
        Text(value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w600, color: t.text)),
        Text(detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: t.textSecondary)),
      ]),
    );
  }
}
