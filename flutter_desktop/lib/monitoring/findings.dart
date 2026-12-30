import 'package:material_ui/material_ui.dart';

import '../desktop_icon.dart';
import '../desktop_theme.dart';
import '../session.dart';

typedef _Finding = Map<String, dynamic>;

/// Read-only source findings, matching the Swift Findings panel's endpoint,
/// workspace checks, local filters, and cursor paging.
class FindingsPane extends StatefulWidget {
  const FindingsPane({super.key, required this.session});
  final DesktopSession session;

  @override
  State<FindingsPane> createState() => _FindingsPaneState();
}

class _FindingsPaneState extends State<FindingsPane> {
  final search = TextEditingController();
  final scroll = ScrollController();
  final seen = <String>{};
  final seenCursors = <String>{};
  final records = <_Finding>[];
  String? cursor;
  String? error;
  int? serverTotal;
  String selected = '';
  bool needsReview = false;
  bool loading = false;
  int generation = 0;

  String? get organization {
    final value = widget.session.organization.trim();
    return value.isEmpty || value == 'personal' || value == widget.session.userId
        ? null
        : value;
  }
  String get tenant => organization ?? widget.session.userId;

  @override
  void initState() {
    super.initState();
    search.addListener(() => setState(() {}));
    scroll.addListener(_nearEnd);
    load(reset: true);
  }

  @override
  void dispose() {
    generation++;
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _nearEnd() {
    if (scroll.hasClients &&
        scroll.position.extentAfter < 320 &&
        !loading &&
        cursor != null) {
      load();
    }
  }

  static bool _safeID(Object? value) =>
      value is String &&
      RegExp(r'^[A-Za-z0-9_.:@-]{1,200}$').hasMatch(value) &&
      value != '.' &&
      value != '..';

  static bool _needsReview(_Finding row) {
    final state = '${row['reviewState'] ?? ''}'.toLowerCase();
    final delivery = '${row['deliveryState'] ?? ''}'.toLowerCase();
    return !{'resolved', 'closed', 'false_positive', 'suppressed'}
            .contains(state) &&
        delivery != 'muted';
  }

  static String _safeText(Object? value, {int limit = 1000}) {
    if (value is! String) return '';
    final result = value
        .replaceAll(
            RegExp(r'''https://(?:canary\.)?discord(?:app)?\.com/api/webhooks/[^\s"'<>]+'''),
            '[webhook redacted]')
        .replaceAll(RegExp(r'\b[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{20,}\b'),
            '[token redacted]')
        .replaceAllMapped(
            RegExp(
                r'''\b(token|secret|webhookUrl|authorization|apiKey)["']?\s*[:=]\s*(?:"[^"]*"|'[^']*'|[^\s,}\]]+)''',
                caseSensitive: false),
            (match) => '${match[1]}: [redacted]')
        .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return result.length > limit ? result.substring(0, limit) : result;
  }

  Future<void> load({bool reset = false}) async {
    if (loading) return;
    final ticket = ++generation;
    if (reset) {
      setState(() {
        loading = true;
        error = null;
        cursor = null;
        seen.clear();
        seenCursors.clear();
        serverTotal = null;
        records.clear();
        selected = '';
      });
    } else {
      setState(() { loading = true; error = null; });
    }
    try {
      if (!_safeID(tenant) ||
          organization != null && !_safeID(organization) ||
          cursor != null && seenCursors.contains(cursor!)) {
        throw const FormatException('The findings workspace or cursor is invalid.');
      }
      final response = await widget.session.getJson('findings/alerts', query: {
        'tenantId': tenant,
        'limit': '50',
        if (organization != null) 'organizationId': organization!,
        if (cursor != null) 'cursor': cursor!,
      });
      if (!mounted || ticket != generation) return;
      if (response is! _Finding ||
          response['visibilityDecision'] is! _Finding ||
          (response['visibilityDecision'] as _Finding)['allowed'] != true ||
          response['alerts'] is! List ||
          response['total'] is! int ||
          (response['total'] as int) < 0) {
        throw const FormatException('The findings response is invalid.');
      }
      final page = response['alerts'] as List;
      if (page.length > 50) throw const FormatException();
      final orgEnvelope = response['organization'];
      if (organization != null &&
          (orgEnvelope is! _Finding || orgEnvelope['id'] != organization)) {
        throw const FormatException('The findings workspace did not match.');
      }
      final next = response['nextCursor'] ??
          (response['pagination'] is _Finding
              ? (response['pagination'] as _Finding)['nextCursor']
              : null);
      if (next != null && (next is! String || next.isEmpty || next.length > 4096)) {
        throw const FormatException();
      }
      final parsed = <_Finding>[];
      final pageIDs = <String>{};
      for (final value in page) {
        if (value is! _Finding ||
            !_safeID(value['id']) ||
            value['tenantId'] != tenant ||
            (value['organizationId'] ?? value['orgId']) != organization ||
            value['matchedTerm'] is! _Finding ||
            (value['matchedTerm'] as _Finding)['value'] is! String ||
            value['evidence'] is! List) {
          throw const FormatException('The findings response is invalid.');
        }
        final id = value['id'] as String;
        if (!pageIDs.add(id)) throw const FormatException();
        parsed.add(value);
      }
      if (cursor != null && next == cursor ||
          next is String && seenCursors.contains(next)) {
        throw const FormatException('The findings cursor repeated.');
      }
      for (final row in parsed) {
        final evidence = row['evidence'] as List;
        if (evidence.length > 2000) throw const FormatException();
        final evidenceIDs = <String>{};
        for (final item in evidence) {
          if (item is! Map<String, dynamic> ||
              !_safeID(item['id']) ||
              !evidenceIDs.add(item['id'] as String)) {
            throw const FormatException('The findings evidence is invalid.');
          }
        }
      }
      setState(() {
        if (cursor != null) seenCursors.add(cursor!);
        for (final row in parsed) {
          if (seen.add(row['id'] as String)) records.add(row);
        }
        serverTotal = response['total'] as int;
        cursor = next as String?;
      });
    } catch (_) {
      if (mounted && ticket == generation) {
        setState(() => error = 'Findings could not be loaded. Check access and retry.');
      }
    } finally {
      if (mounted && ticket == generation) {
        setState(() => loading = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && records.isNotEmpty) _nearEnd();
        });
      }
    }
  }

  List<_Finding> get filtered {
    final query = search.text.trim().toLowerCase();
    final rows = records.where((row) {
      if (needsReview && !_needsReview(row)) return false;
      if (query.isEmpty) return true;
      final term = ((row['matchedTerm'] as _Finding)['value'] as String);
      return [row['company'], row['actor'], term]
          .whereType<String>()
          .any((text) => text.toLowerCase().contains(query));
    }).toList();
    rows.sort((a, b) => '${b['lastSeenAt'] ?? b['firstSeenAt'] ?? ''}'
        .compareTo('${a['lastSeenAt'] ?? a['firstSeenAt'] ?? ''}'));
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final style = DesktopTheme.of(context);
    final rows = filtered;
    final active = rows.where(_needsReview).length;
    return CustomScrollView(
      controller: scroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          sliver: SliverToBoxAdapter(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
        Row(children: [
          Expanded(child: Text('Findings', style: Theme.of(context).textTheme.headlineSmall)),
          IconButton(
            tooltip: 'Refresh findings',
            onPressed: loading ? null : () => load(reset: true),
            icon: const DesktopIcon(Icons.refresh, size: 18),
          ),
        ]),
        Text(organization == null ? 'Personal monitoring' : 'Organization monitoring',
            style: TextStyle(color: style.textSecondary)),
        const SizedBox(height: 14),
        TextField(
          controller: search,
          maxLength: 120,
          decoration: const InputDecoration(
            prefixIcon: DesktopIcon(Icons.search, size: 17),
            hintText: 'Company, domain, or actor',
            counterText: '',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          FilterChip(label: const Text('All findings'), selected: !needsReview,
              onSelected: (_) => setState(() => needsReview = false)),
          FilterChip(label: const Text('Needs review'), selected: needsReview,
              onSelected: (_) => setState(() => needsReview = true)),
        ]),
        if (records.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('${rows.length} matches in ${records.length} loaded findings · ${serverTotal ?? 0} server records · $active need review',
                style: TextStyle(color: style.textSecondary)),
          ),
        if (error != null) ...[
          Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          TextButton.icon(
            onPressed: loading ? null : () => load(reset: records.isEmpty),
            icon: const DesktopIcon(Icons.refresh, size: 16),
            label: const Text('Retry'),
          ),
        ],
        if (loading && records.isEmpty)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
        if (!loading && records.isEmpty && error == null)
          const Padding(padding: EdgeInsets.all(20), child: Text('No recent findings')),
            ],
          )),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) => _findingCard(context, rows[index], style),
          ),
        ),
        if (loading && records.isNotEmpty ||
            !loading && (cursor == null && records.isNotEmpty || cursor != null && records.isEmpty))
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: loading
                    ? const CircularProgressIndicator()
                    : cursor == null
                        ? Text('All available findings loaded', style: TextStyle(color: style.textSecondary))
                        : TextButton.icon(
                            onPressed: () => load(),
                            icon: const DesktopIcon(Icons.expand_more, size: 17),
                            label: const Text('Continue to next page'),
                          ),
              ),
            ),
          ),
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }

  Widget _findingCard(BuildContext context, _Finding row, DesktopTheme style) {
    final id = row['id'] as String;
    final term = ((row['matchedTerm'] as _Finding)['value'] as String);
    final title = _safeText(row['company']).isEmpty ? term : _safeText(row['company']);
    final expanded = selected == id;
    final state = _safeText(row['reviewState']).replaceAll('_', ' ');
    final severity = _safeText(row['severity']);
    final summary = _summary(row, title);
    final evidence = row['evidence'] as List;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: style.surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: style.divider),
          borderRadius: BorderRadius.circular(14),
        ),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: ValueKey(id),
          initiallyExpanded: expanded,
          onExpansionChanged: (value) => setState(() => selected = value ? id : ''),
          leading: DesktopIcon(Icons.warning_amber_outlined, size: 18,
              color: _needsReview(row) ? Theme.of(context).colorScheme.error : style.textSecondary),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${severity.isEmpty ? 'Severity not recorded' : severity} · ${state.isEmpty ? 'Review state not recorded' : state}'),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Align(alignment: Alignment.centerLeft, child: Text('Matched $term', style: TextStyle(color: style.textSecondary))),
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerLeft,
                child: Text(summary, style: TextStyle(color: style.textSecondary))),
            if (_safeText(row['actor']).isNotEmpty)
              Align(alignment: Alignment.centerLeft, child: Text('Actor: ${_safeText(row['actor'])}', style: TextStyle(color: style.textSecondary))),
            Align(alignment: Alignment.centerLeft,
                child: Text('${evidence.length} retained evidence records · ${_safeText(row['lastSeenAt'] ?? row['firstSeenAt'])}', style: TextStyle(color: style.textSecondary))),
            if (_safeText(row['recommendedAction']).isNotEmpty)
              Align(alignment: Alignment.centerLeft, child: Text(_safeText(row['recommendedAction'], limit: 2000), style: TextStyle(color: style.textSecondary))),
          ],
        ),
      ),
    );
  }

  String _summary(_Finding row, String title) {
    final raw = _safeText(row['observedMatchSummary'], limit: 1200);
    final structured = raw.contains('{') ||
        raw.contains('[') ||
        RegExp(r'''["'][A-Za-z0-9_ -]+["']\s*:''').hasMatch(raw);
    final workflow = RegExp(
            r'\b(reviewed|corroborated|parser|candidate|queue|worker|governance|evidence boundary)\b')
        .hasMatch(raw);
    if (raw.isNotEmpty && !structured && !workflow) return raw;
    final family = _safeText(row['sourceFamily']).replaceAll('_', ' ');
    return '$title was mentioned in ${family.isEmpty ? 'threat' : family} intelligence. Investigate the retained evidence for its source and timing.';
  }
}
