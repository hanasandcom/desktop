import '../desktop_icon.dart';
import '../desktop_style.dart';
import '../desktop_theme.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'feed.dart';

typedef ActivityLoad = Future<Map<String, dynamic>> Function(
    Map<String, String>);
Future<Map<String, dynamic>> _get(Map<String, String> query) =>
    fetchPublic(PublicFeed.activity, query: query);
String _decode(String raw) =>
    raw.replaceAllMapped(RegExp(r'(?:%[a-fA-F0-9]{2})+'), (m) {
      try {
        return Uri.decodeComponent(m[0]!);
      } catch (_) {
        return m[0]!;
      }
    });

class ActivityPane extends StatefulWidget {
  const ActivityPane({super.key, this.load = _get});
  final ActivityLoad load;
  @override
  State<ActivityPane> createState() => _ActivityPaneState();
}

class _ActivityPaneState extends State<ActivityPane> {
  final search = TextEditingController();
  final scroll = ScrollController();
  final rows = <String, Map>{};
  Map<String, String> filters = {}, applied = {};
  String state = '';
  Map counts = {};
  bool open = false;
  int? next;
  int serial = 0;
  bool busy = false, error = false;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> refresh({bool more = false}) async {
    if (more && (busy || next == null)) return;
    final offset = more ? next! : 0;
    final request = ++serial;
    setState(() {
      if (!more) {
        rows.clear();
        counts = {};
        state = '';
        next = null;
        applied = {
          ...filters,
          if (search.text.trim().isNotEmpty) 'q': search.text.trim()
        };
        if (scroll.hasClients) scroll.jumpTo(0);
      }
      busy = true;
      error = false;
    });
    try {
      final result =
          await widget.load({...applied, 'limit': '50', 'offset': '$offset'});
      if (!mounted || request != serial) return;
      final list = result['items'], page = result['page'];
      if (list is! List ||
          list.length > 100 ||
          (page != null &&
              (page is! Map ||
                  page['offset'] != null && page['offset'] != offset)))
        throw const FormatException();
      final candidate = page?['nextOffset'] ??
          (page?['hasMore'] == false
              ? null
              : page?['total'] is int && offset + list.length < page['total'] ||
                      page?['total'] == null && list.length == 50
                  ? offset + list.length
                  : null);
      next = candidate is int && candidate > offset && list.isNotEmpty
          ? candidate
          : null;
      for (final row in list.whereType<Map>()) {
        if (![
          'id',
          'actor',
          'company'
        ].every((k) => row[k] is String && row[k].trim().isNotEmpty)) continue;
        rows.putIfAbsent(
            row['id'], () => {...row, 'company': _decode(row['company'])});
      }
      if (result['counts'] is Map) counts = result['counts'];
      state = result['status'] is String ? result['status'] : '';
    } catch (_) {
      if (mounted && request == serial) error = true;
    } finally {
      if (mounted && request == serial) setState(() => busy = false);
    }
  }

  Widget refine() {
    final fields = {
      'company': tr('Company', 'Bedrift', 'Empresa'),
      'actor': tr('Actor', 'Aktør', 'Actor'),
      'country': tr('Country', 'Land', 'País'),
      'category': tr('Category', 'Kategori', 'Categoría'),
      'size': tr('Data size', 'Datamengde', 'Tamaño'),
      'from': tr('From', 'Fra', 'Desde'),
      'to': tr('To', 'Til', 'Hasta')
    };
    return Column(children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final f in fields.entries)
          SizedBox(
              width: 168,
              child: TextFormField(
                  initialValue: filters[f.key],
                  decoration: InputDecoration(hintText: f.value, isDense: true),
                  onChanged: (v) {
                    if (v.trim().isEmpty) {
                      filters.remove(f.key);
                    } else {
                      filters[f.key] = v.trim();
                    }
                  }))
      ]),
      Row(children: [
        TextButton(
            onPressed: () => refresh(),
            child: Text(tr('Apply filters', 'Bruk filtre', 'Aplicar filtros'))),
        TextButton(
            onPressed: () {
              filters.clear();
              search.clear();
              open = false;
              refresh();
            },
            child: Text(tr('Clear', 'Tøm', 'Borrar')))
      ])
    ]);
  }

  String date(String raw) {
    final d = DateTime.tryParse(raw)?.toLocal();
    if (d == null) return '';
    final diff = DateTime.now().difference(d);
    if (!diff.isNegative && diff.inMinutes < 60)
      return tr('${diff.inMinutes} min ago', '${diff.inMinutes} min siden',
          'Hace ${diff.inMinutes} min');
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}${d.year == DateTime.now().year ? "" : ".${two(d.year % 100)}"}';
  }

  @override
  Widget build(BuildContext context) {
    final t = DesktopTheme.of(context);
    final items = rows.values.toList();
    final caption = TextStyle(
        fontSize: 10, color: t.textTertiary, fontWeight: FontWeight.w500);
    final body = TextStyle(fontSize: 11, color: t.textSecondary);
    Widget panel(String title, String subtitle, List<Widget> children) =>
        Container(
            decoration: BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: t.divider)),
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title,
                      style: TextStyle(
                          color: t.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w900)),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(subtitle,
                        style: caption.copyWith(
                            fontSize: 11, fontWeight: FontWeight.w600))
                  ],
                  const SizedBox(height: 12),
                  ...children
                ]));
    Widget report(Map row) {
      final confidence = row['confidence'];
      final meta = [
        row['country'],
        row['status'],
        if (confidence is num && confidence >= 0 && confidence <= 1)
          '${(100 * confidence).round()}% ${tr("confidence", "sikkerhet", "confianza")}',
        row['sourceName']
      ].whereType<String>().where((e) => e.isNotEmpty).join('   ·   ');
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(row['company'],
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: t.text))),
          Text(date('${row["claimTime"] ?? row["collectedAt"]}'),
              style: caption)
        ]),
        const SizedBox(height: 7),
        Text('${tr("Actor", "Aktør", "Actor")}: ${row["actor"]}',
            style: body.copyWith(fontWeight: FontWeight.w500)),
        const SizedBox(height: 7),
        SelectableText(
            '${tr("Claimed data", "Oppgitte data", "Datos declarados")}: ${row["claimedData"] ?? "—"} · ${tr("Size", "Størrelse", "Tamaño")}: ${row["claimedDataSize"] ?? "—"}',
            style: body),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 7),
          Text(meta, style: caption)
        ]
      ]);
    }

    return ListView(
        controller: scroll,
        padding: const EdgeInsets.all(16),
        children: [
          panel(
              tr('Latest company mentions', 'Siste bedriftsomtaler',
                  'Últimas menciones'),
              state,
              [
                Row(children: [
                  Expanded(
                      child: TextField(
                          controller: search,
                          onSubmitted: (_) => refresh(),
                          style: DesktopStyle.label,
                          decoration: DesktopStyle(context).search(tr(
                              'Search activity',
                              'Søk i aktivitet',
                              'Buscar actividad')))),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                      style: DesktopStyle(context).button,
                      onPressed: busy ? null : () => refresh(),
                      icon: const DesktopIcon(Icons.refresh, size: 14),
                      label: Text(tr('Refresh', 'Oppdater', 'Actualizar'))),
                  const SizedBox(width: 8),
                  OutlinedButton(
                      style: DesktopStyle(context).button,
                      onPressed: () => setState(() => open = !open),
                      child: Text(open
                          ? tr(
                              'Hide filters', 'Skjul filtre', 'Ocultar filtros')
                          : tr('Filters', 'Filtre', 'Filtros')))
                ]),
                if (open) ...[const SizedBox(height: 8), refine()]
              ]),
          if (busy) const LinearProgressIndicator(),
          if (!busy && !error && items.isEmpty)
            Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                    tr('No activity found', 'Ingen treff', 'Sin resultados'))),
          if (items.isNotEmpty) ...[
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                    '${counts["needsReview"] ?? 0} ${tr("need review", "må vurderes", "por revisar")}    ${counts["metadataOnly"] ?? 0} ${tr("metadata only", "kun metadata", "solo metadatos")}',
                    style: caption)),
            panel(
                tr('Exposure reports', 'Eksponeringsrapporter',
                    'Informes de exposición'),
                '${counts["total"] ?? items.length} ${tr("total reported", "rapportert", "en total")} · ${items.length} ${tr("loaded", "lastet", "cargados")}',
                [
                  for (final row in items) ...[
                    if (row != items.first) const Divider(height: 26),
                    report(row)
                  ],
                  if (next != null && !error)
                    TextButton(
                        onPressed: busy ? null : () => refresh(more: true),
                        child:
                            Text(tr('Load more', 'Vis flere', 'Mostrar más')))
                ])
          ],
          if (error)
            TextButton(
                onPressed: () => refresh(more: next != null),
                child: Text(tr('Unavailable. Retry',
                    'Utilgjengelig. Prøv igjen', 'Reintentar')))
        ]);
  }
}
