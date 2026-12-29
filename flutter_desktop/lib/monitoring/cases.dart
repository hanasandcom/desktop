import '../desktop_icon.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import '../inventory/sample_time.dart';
import '../session.dart';

part 'detail.dart';

typedef _Row = Map<String, dynamic>;
const _path = 'cases/monitoring';
const _active = {'open', 'in_progress', 'escalated'};
const _severity = ['low', 'medium', 'high', 'critical'];
const _statuses = ['open', 'in_progress', 'resolved', 'closed'];
List<_Row> _rows(dynamic value) =>
    value is List ? value.whereType<_Row>().toList() : [];

class MonitoringCases extends StatefulWidget {
  const MonitoringCases({super.key, required this.session});
  final DesktopSession session;
  @override
  State<MonitoringCases> createState() => _CasesState();
}

class _CasesState extends State<MonitoringCases> with WidgetsBindingObserver {
  void change(VoidCallback update) => setState(update);
  final search = TextEditingController(), note = TextEditingController();
  final scroll = ScrollController();
  String status = 'active', severity = 'all';
  List<_Row> cases = [];
  _Row? selected;
  bool busy = false, failed = false, uncertain = false, ai = false;
  String? chosen;
  int version = 0;
  bool active = true;
  String? get org => ['', 'personal'].contains(widget.session.organization)
      ? null
      : widget.session.organization;
  Map<String, String> get scope => {if (org != null) 'organizationId': org!};
  String tr(String a, String b, String c) => context.tr(a, b, c);
  String stamp(dynamic date) {
    final t = DateTime.tryParse('$date');
    return t == null ? '' : sampleTime(context, t.toLocal());
  }

  Map<String, String> get words => {
        'active': tr('Active', 'Aktive', 'Activos'),
        'all': tr('All', 'Alle', 'Todos'),
        'open': tr('Open', 'Åpen', 'Abierto'),
        'in_progress': tr('In progress', 'Pågår', 'En curso'),
        'resolved': tr('Resolved', 'Løst', 'Resuelto'),
        'closed': tr('Closed', 'Lukket', 'Cerrado'),
        'escalated': tr('Escalated', 'Eskalert', 'Escalado'),
        'suppressed': tr('Suppressed', 'Dempet', 'Suprimido'),
        'false_positive':
            tr('False positive', 'Falsk positiv', 'Falso positivo'),
        'low': tr('Low', 'Lav', 'Baja'),
        'medium': tr('Medium', 'Middels', 'Media'),
        'high': tr('High', 'Høy', 'Alta'),
        'critical': tr('Critical', 'Kritisk', 'Crítica')
      };
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final was = active;
    active = TickerMode.valuesOf(context).enabled;
    if (!was && active) resume();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) resume();
  }

  void resume() {
    if (active && !busy && !uncertain && chosen == null && note.text.isEmpty) {
      if (selected == null) {
        load();
      } else {
        inspect(selected!['id']);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    note.dispose();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  _Row validate(dynamic row) {
    if (row is! _Row ||
        row['source'] != 'monitoring' ||
        row['organizationId'] != org ||
        row['id'] is! String ||
        !RegExp(r'^HA-[1-9][0-9]{0,18}$').hasMatch(row['id']) ||
        row['title'] is! String ||
        row['status'] is! String ||
        row['severity'] is! String ||
        row['canManage'] is! bool) throw const FormatException();
    return row;
  }

  Future<void> load() async {
    final ticket = ++version;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final result = await widget.session
          .getJson(_path, query: {...scope, 'view': 'summary'});
      if (!mounted || ticket != version) return;
      if (result is! _Row || result['items'] is! List)
        throw const FormatException();
      cases = (result['items'] as List).map(validate).toList();
    } catch (e) {
      if (mounted && ticket == version) {
        failed = true;
        if (e is FormatException ||
            e is SessionFailure && [401, 403].contains(e.status)) cases = [];
      }
    } finally {
      if (mounted && ticket == version) setState(() => busy = false);
    }
  }

  Future<_Row> detail(String id, {int page = 0, String? snapshot}) async {
    final response = await widget.session.getJson('$_path/$id', query: {
      ...scope,
      'eventsPage': '$page',
      if (snapshot != null) 'eventsAt': snapshot
    });
    if (response is! _Row) throw const FormatException();
    final row = validate(response['case']);
    if (row['id'] != id ||
        row['eventPage'] != page ||
        row['events'] is! List ||
        row['eventTotal'] is! int ||
        DateTime.tryParse('${row["eventSnapshot"]}') == null ||
        snapshot != null && snapshot != row['eventSnapshot'])
      throw const FormatException();
    final events = row['events'] as List;
    if (row['eventTotal'] < 0 || events.length > 50) {
      throw const FormatException();
    }
    for (final event in events) {
      if (event is! _Row) throw const FormatException();
      final eventId = event['id'];
      if (eventId is! int && (eventId is! String || eventId.trim().isEmpty)) {
        throw const FormatException();
      }
    }
    return row;
  }

  Future<void> inspect(String id, {bool more = false}) async {
    final ticket = ++version;
    final old = selected;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final item = await detail(id,
          page: more ? old!['eventPage'] + 1 : 0,
          snapshot: more ? old!['eventSnapshot'] : null);
      if (!mounted || ticket != version) return;
      if (more) {
        final seen = <String>{};
        item['events'] = [..._rows(old!['events']), ..._rows(item['events'])]
            .where((e) => seen.add(e['id'].toString()))
            .toList();
      }
      selected = item;
      final index = cases.indexWhere((r) => r['id'] == id);
      if (index >= 0) cases[index] = item;
      if (uncertain || item["canManage"] != true) resetDraft();
    } catch (e) {
      if (mounted && ticket == version) {
        failed = true;
        if (e is FormatException ||
            e is SessionFailure && [401, 403, 404].contains(e.status)) {
          selected = null;
          cases.removeWhere((r) => r['id'] == id);
          resetDraft();
        }
      }
    } finally {
      if (mounted && ticket == version) setState(() => busy = false);
    }
  }

  void resetDraft() {
    chosen = null;
    ai = false;
    note.clear();
    uncertain = false;
  }

  Future<void> submit(_Row item, _Row change) async {
    if (!active ||
        busy ||
        failed ||
        uncertain ||
        item['canManage'] != true ||
        item != selected ||
        chosen == null) return;
    setState(() => busy = true);
    bool sent = false;
    try {
      final current = await detail(item['id']);
      if (!mounted) return;
      if (!active ||
          current['canManage'] != true ||
          ['updatedAt', 'severity', 'status', 'notificationsEnabled']
              .any((k) => current[k] != item[k]) ||
          change.containsKey('confirmResolutionId') &&
              reviewId(current) != change['confirmResolutionId'])
        throw const FormatException();
      sent = true;
      final response =
          await widget.session.patchMonitoringCase(item['id'], change);
      if (!mounted) return;
      if (response is! _Row || response['ok'] != true)
        throw const FormatException();
      resetDraft();
      await inspect(item['id']);
    } catch (_) {
      if (mounted)
        setState(() {
          failed = true;
          uncertain = sent;
          if (sent) chosen = null;
          busy = false;
        });
    }
  }

  Widget filter(String label, String value, List<String> options,
          ValueChanged<String> update) =>
      Tooltip(
          message: label,
          child: DropdownButton<String>(
              value: value,
              underline: const SizedBox.shrink(),
              items: [
                for (final opt in options)
                  DropdownMenuItem(value: opt, child: Text(words[opt]!))
              ],
              onChanged: (v) => setState(() => update(v!))));
  Widget tags(_Row item, String extra) {
    final colors = Theme.of(context).colorScheme;
    Widget badge(String value) {
      final urgent = ['high', 'critical'].contains(value);
      return DecoratedBox(
          decoration: BoxDecoration(
              color: urgent
                  ? colors.errorContainer
                  : colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10)),
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              child: Text(words[value] ?? value,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: urgent
                          ? colors.onErrorContainer
                          : colors.onSurface))));
    }

    return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 4,
        children: [
          badge(item['status']),
          badge(item['severity']),
          Text(extra, maxLines: 1, overflow: TextOverflow.ellipsis)
        ]);
  }

  Widget list() {
    final query = search.text.trim().toLowerCase();
    final rows = cases
        .where((r) =>
            (status == 'all' ||
                (status == 'active'
                    ? _active.contains(r['status'])
                    : r['status'] == status)) &&
            (severity == 'all' || severity == r['severity']) &&
            [
              'id',
              'title',
              'summary',
              'assignedOwner',
              'severity',
              'status'
            ].any((k) => (r[k] ?? '').toString().toLowerCase().contains(query)))
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
                width: 206,
                child: TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                        prefixIcon: const DesktopIcon(Icons.search, size: 18),
                        hintText: tr(
                            'Search cases', 'Søk i saker', 'Buscar casos')))),
            filter(
                tr('Status', 'Status', 'Estado'),
                status,
                [
                  'active',
                  'all',
                  ..._statuses,
                  'escalated',
                  'suppressed',
                  'false_positive'
                ],
                (s) => status = s),
            filter(tr('Severity', 'Alvorlighet', 'Gravedad'), severity,
                ['all', ..._severity], (s) => severity = s),
            IconButton(
                tooltip: tr('Refresh', 'Oppdater', 'Actualizar'),
                onPressed: busy ? null : load,
                icon: const DesktopIcon(Icons.refresh, size: 18))
          ]),
      Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(busy || failed
                      ? ''
                      : tr('No matching cases', 'Ingen treff',
                          'Sin coincidencias')))
              : ListView.builder(
                  controller: scroll,
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    return ListTile(
                        title: Text(r['title'],
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: tags(r, r['summary'] ?? ''),
                        trailing: Text(stamp(r['updatedAt'])),
                        onTap: busy ? null : () => inspect(r['id']));
                  }))
    ]);
  }

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(children: [
        if (busy) const LinearProgressIndicator(),
        if (failed)
          TextButton.icon(
              onPressed: busy
                  ? null
                  : () => selected == null ? load() : inspect(selected!['id']),
              icon: const DesktopIcon(Icons.refresh),
              label: Text(uncertain
                  ? tr(
                      'Change unconfirmed. Reload case',
                      'Endring ubekreftet. Last saken på nytt',
                      'Cambio sin confirmar. Recargar caso')
                  : tr('Reload cases', 'Last saker på nytt',
                      'Volver a cargar casos'))),
        Expanded(
            child: IndexedStack(
                index: selected == null ? 0 : 1,
                children: [list(), if (selected != null) caseView(selected!)]))
      ]));
}
