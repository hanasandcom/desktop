import 'package:material_ui/material_ui.dart';

import 'desktop_icon.dart';
import 'desktop_theme.dart';
import 'session.dart';

typedef RateLimitOverview = ({
  bool enabled,
  Map<String, Map<String, dynamic>> defaults,
  List<Map<String, dynamic>> overrides,
  List<Map<String, dynamic>> routes,
  String? updatedAt,
  String? updatedBy,
});

class RateLimitsPane extends StatefulWidget {
  const RateLimitsPane({super.key, required this.session});
  final DesktopSession session;

  static RateLimitOverview parse(Object? value) =>
      _RateLimitsPaneState._parse(value);

  @override
  State<RateLimitsPane> createState() => _RateLimitsPaneState();
}

class _RateLimitsPaneState extends State<RateLimitsPane> {
  RateLimitOverview? overview;
  String error = '';
  bool loading = false;
  bool active = false;
  bool requested = false;
  int request = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.valuesOf(context).enabled;
    if (next == active) return;
    active = next;
    if (!active) {
      request++;
      loading = false;
    }
  }

  @override
  void didUpdateWidget(covariant RateLimitsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      final shouldReload = requested;
      request++;
      loading = false;
      overview = null;
      requested = false;
      if (active && shouldReload) refresh();
    }
  }

  Future<void> refresh() async {
    if (!active || loading) return;
    requested = true;
    final ticket = ++request;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final value = RateLimitsPane.parse(
          await widget.session.getJson('rate-limit/settings'));
      if (!mounted || ticket != request) return;
      setState(() {
        overview = value;
        loading = false;
      });
    } catch (e) {
      if (!mounted || ticket != request) return;
      setState(() {
        error = e is SessionFailure && (e.status == 401 || e.status == 403)
            ? 'Sign in with an account allowed to view rate limits.'
            : 'Rate limit settings could not be loaded. Refresh to try again.';
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    request++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    final data = overview;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Row(children: [
                Text('Rate Limits',
                    style: Theme.of(context).textTheme.headlineMedium),
                const Spacer(),
                if (loading)
                  const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                if (data == null && !loading)
                  TextButton.icon(
                    onPressed: refresh,
                    icon: const DesktopIcon(Icons.speed, size: 16),
                    label: Text(error.isEmpty ? 'Load settings' : 'Retry'),
                  )
                else if (data != null)
                  IconButton(
                      tooltip: 'Refresh',
                      onPressed: loading ? null : refresh,
                      icon: const DesktopIcon(Icons.refresh, size: 18)),
              ]),
              if (error.isNotEmpty) ...[
                const SizedBox(height: 12),
                _notice(error, theme),
              ],
              if (data == null && !loading && error.isEmpty)
                _notice('Rate limits not loaded.', theme),
              if (data != null) ...[
                const SizedBox(height: 16),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  _metric(theme, 'Runtime', data.enabled ? 'Enabled' : 'Paused'),
                  _metric(theme, 'Routes', '${data.routes.length}'),
                  _metric(theme, 'Overrides', '${data.overrides.length}'),
                ]),
                const SizedBox(height: 16),
                _section(theme, 'Defaults', [
                  for (final entry in data.defaults.entries.toList()
                    ..sort((a, b) => a.key.compareTo(b.key)))
                    _row(theme, entry.key, _limitSummary(entry.value),
                        data.enabled ? Icons.key : Icons.pause_circle_outline),
                  if (data.defaults.isEmpty)
                    _quiet('No default policies were returned.', theme),
                ]),
                const SizedBox(height: 12),
                _section(theme, 'Overrides', [
                  for (final row in data.overrides)
                    _row(
                        theme,
                        '${row['method']} ${row['route']}',
                        '${row['scope']} · ${row['maxRequests']} / ${row['windowMs']} ms · ${row['enabled'] == true ? 'Enabled' : 'Paused'}',
                        row['enabled'] == true
                            ? Icons.shield_outlined
                            : Icons.pause_circle_outline),
                  if (data.overrides.isEmpty)
                    _quiet('No route overrides were returned.', theme),
                ]),
                const SizedBox(height: 12),
                _section(theme, 'Routes', [
                  for (final row in data.routes)
                    _row(theme, '${row['method']} ${row['route']}', '',
                        Icons.route),
                  if (data.routes.isEmpty)
                    _quiet('No routes were returned.', theme),
                ]),
                if (data.updatedAt != null || data.updatedBy != null) ...[
                  const SizedBox(height: 10),
                  Text([
                    if (data.updatedAt != null) 'Updated ${data.updatedAt}',
                    if (data.updatedBy != null) 'by ${data.updatedBy}',
                  ].join(' · '),
                      style: TextStyle(color: theme.textSecondary, fontSize: 12)),
                ],
              ],
            ]),
          ),
        ),
      ],
    );
  }

  static RateLimitOverview _parse(Object? value) {
    if (value is! Map || value['settings'] is! Map) {
      throw const FormatException('Invalid rate limit settings response.');
    }
    final settings = value['settings'] as Map;
    if (settings['enabled'] is! bool || settings['defaults'] is! Map ||
        settings['overrides'] is! List || value['routes'] is! List) {
      throw const FormatException('Incomplete rate limit settings response.');
    }
    final rawDefaults = settings['defaults'] as Map;
    final overrides = settings['overrides'] as List;
    final routes = value['routes'] as List;
    if (rawDefaults.length > 256 || overrides.length > 10000 || routes.length > 10000) {
      throw const FormatException('Rate limit response exceeds its row limit.');
    }
    final defaults = <String, Map<String, dynamic>>{};
    for (final entry in rawDefaults.entries) {
      if (entry.key is! String || entry.value is! Map) {
        throw const FormatException('Invalid default rate limit row.');
      }
      final row = Map<String, dynamic>.from(entry.value as Map);
      if (row['windowMs'] is! num || row['maxRequests'] is! num ||
          (row['windowMs'] as num) < 1 || (row['maxRequests'] as num) < 0) {
        throw const FormatException('Invalid default rate limit values.');
      }
      defaults[entry.key as String] = row;
    }
    Map<String, dynamic> checkedRow(Object? raw, String kind) {
      if (raw is! Map) throw FormatException('Invalid $kind rate limit row.');
      return Map<String, dynamic>.from(raw);
    }
    final checkedOverrides = overrides.map((raw) {
      final row = checkedRow(raw, 'override');
      if (row['id'] is! String || row['enabled'] is! bool ||
          row['method'] is! String || row['route'] is! String ||
          row['scope'] is! String || row['windowMs'] is! num ||
          row['maxRequests'] is! num) {
        throw const FormatException('Invalid override rate limit values.');
      }
      return row;
    }).toList(growable: false);
    final checkedRoutes = routes.map((raw) {
      final row = checkedRow(raw, 'route');
      if (row['method'] is! String || row['route'] is! String) {
        throw const FormatException('Invalid rate limit route values.');
      }
      return row;
    }).toList(growable: false);
    return (
      enabled: settings['enabled'] as bool,
      defaults: defaults,
      overrides: checkedOverrides,
      routes: checkedRoutes,
      updatedAt: settings['updatedAt'] is String ? settings['updatedAt'] as String : null,
      updatedBy: settings['updatedBy'] is String ? settings['updatedBy'] as String : null,
    );
  }

  Widget _metric(DesktopTheme theme, String title, String value) => SizedBox(
        width: 195,
        child: _section(theme, title, [Text(value)]),
      );

  Widget _section(DesktopTheme theme, String title, List<Widget> children) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: theme.card,
            border: Border.all(color: theme.divider),
            borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          ...children,
        ]),
      );

  Widget _row(DesktopTheme theme, String title, String subtitle, IconData icon) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          DesktopIcon(icon, size: 16, color: theme.accent),
          const SizedBox(width: 8),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (subtitle.isNotEmpty)
              Text(subtitle,
                  style: TextStyle(color: theme.textSecondary, fontSize: 12)),
          ])),
        ]),
      );

  Widget _quiet(String text, DesktopTheme theme) =>
      Text(text, style: TextStyle(color: theme.textSecondary, fontSize: 13));

  Widget _notice(String text, DesktopTheme theme) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.card,
          border: Border.all(color: theme.divider),
          borderRadius: BorderRadius.circular(10),
        ),
        child: _quiet(text, theme),
      );

  String _limitSummary(Map<String, dynamic> rule) =>
      '${rule['maxRequests']} / ${rule['windowMs']} ms';
}
