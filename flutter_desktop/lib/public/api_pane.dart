import '../desktop_icon.dart';
import '../desktop_style.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'feed.dart';
import 'reference_snapshot.dart';

const _json = JsonEncoder.withIndent('  ');
final _snapshot = jsonDecode(referenceSnapshot) as Map;
typedef ReferenceEntry = ({String name, String summary, Object? details});

class ApiReference {
  ApiReference(this.operations, this.schemas, this.raw);
  final List<ReferenceEntry> operations, schemas;
  final String raw;
  static final List<ReferenceEntry> application = [
    for (final item in _snapshot['applicationEndpoints'])
      operation(item['method'], item['path'], item)
  ];
  static ReferenceEntry operation(String method, String path, Map item) {
    final key = '${method.toUpperCase()} $path';
    final example = _snapshot['responseExamples'][key];
    return (
      name: key,
      summary: item['summary']?.toString() ?? '',
      details: {...item, if (example != null) 'exampleResponse': example}
    );
  }

  factory ApiReference.parse(Map data) {
    if (data['openapi'] is! String ||
        !data['openapi'].startsWith('3.') ||
        data['paths'] is! Map) throw const FormatException();
    final entries = <ReferenceEntry>[];
    for (final entry in (data['paths'] as Map).entries) {
      final path = entry.key;
      if (path is! String || !path.startsWith('/') || entry.value is! Map)
        throw const FormatException();
      for (final op in (entry.value as Map).entries) {
        if (!const [
          'get',
          'post',
          'patch',
          'put',
          'delete',
          'head',
          'options',
          'trace'
        ].contains(op.key)) continue;
        if (op.value is! Map || op.value['responses'] is! Map)
          throw const FormatException();
        final spec = <String, dynamic>{
          if (data['security'] != null) 'security': data['security'],
          ...op.value
        };
        if (entry.value['parameters'] is List)
          spec['pathParameters'] = entry.value['parameters'];
        entries.add(operation(op.key, path, spec));
      }
    }
    if (entries.isEmpty) throw const FormatException();
    final schemas = data['components']?['schemas'] ?? {};
    if (schemas is! Map) throw const FormatException();
    return ApiReference(
        entries,
        [
          for (final name in (schemas.keys.cast<String>().toList()..sort()))
            (name: name, summary: '', details: schemas[name])
        ],
        _json.convert(data));
  }
}

Future<ApiReference> _fetch() async =>
    ApiReference.parse(await fetchPublic(PublicFeed.api));

class ApiPane extends StatefulWidget {
  const ApiPane({super.key, this.load = _fetch});
  final Future<ApiReference> Function() load;
  @override
  State<ApiPane> createState() => _ApiPaneState();
}

class _ApiPaneState extends State<ApiPane> {
  late Future<ApiReference> pending = widget.load();
  final query = TextEditingController();
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Widget json(String source) {
    final lines = const LineSplitter().convert(source);
    return Column(children: [
      Align(
          alignment: Alignment.centerRight,
          child: IconButton(
              tooltip: tr('Copy JSON', 'Kopier JSON', 'Copiar JSON'),
              onPressed: () async {
                try {
                  await Clipboard.setData(ClipboardData(text: source));
                  if (mounted)
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(tr('Copied', 'Kopiert', 'Copiado'))));
                } catch (_) {
                  if (mounted)
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(tr('Copy failed', 'Kopiering mislyktes',
                            'Error al copiar'))));
                }
              },
              icon: const DesktopIcon(Icons.copy, size: 16))),
      Expanded(
          child: SelectionArea(
              child: ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  itemCount: lines.length,
                  itemBuilder: (_, i) => Text(lines[i],
                      style: const TextStyle(fontSize: 13, height: 1.45)))))
    ]);
  }

  void inspect(ReferenceEntry item) {
    showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
            insetPadding: const EdgeInsets.all(14),
            child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 850, maxHeight: 650),
                child: Column(children: [
                  ListTile(
                      title: SelectableText(item.name),
                      trailing: IconButton(
                          tooltip: tr('Close', 'Lukk', 'Cerrar'),
                          icon: const DesktopIcon(Icons.close, size: 14),
                          onPressed: () => Navigator.pop(ctx))),
                  const Divider(height: 1),
                  Expanded(child: json(_json.convert(item.details)))
                ]))));
  }

  Widget entries(List<ReferenceEntry> items) {
    final q = query.text.trim().toLowerCase();
    final matches = items
        .where((entry) =>
            '${entry.name} ${entry.summary}'.toLowerCase().contains(q))
        .toList();
    if (matches.isEmpty)
      return Center(
          child: Text(tr('No results', 'Ingen treff', 'Sin resultados')));
    return ListView.builder(
        itemCount: matches.length,
        itemBuilder: (_, i) {
          final item = matches[i];
          return ListTile(
              title: Text(item.name, style: DesktopStyle.label),
              subtitle: item.summary.isEmpty
                  ? null
                  : Text(item.summary, style: DesktopStyle(context).secondary),
              trailing: const DesktopIcon(Icons.chevron_right, size: 16),
              onTap: () => inspect(item));
        });
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
      length: 4,
      child: FutureBuilder<ApiReference>(
          future: pending,
          builder: (ctx, snap) {
            final data = snap.data;
            final busy = snap.connectionState != ConnectionState.done;
            final missing = Center(
                child: busy
                    ? const CircularProgressIndicator()
                    : Text(tr(
                        'Reference unavailable',
                        'Referanse utilgjengelig',
                        'Referencia no disponible')));
            return Column(children: [
              Row(children: [
                Expanded(
                    child: TabBar(
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        tabs: [
                      Tab(
                          text:
                              tr('Public API', 'Offentlig API', 'API pública')),
                      Tab(
                          text: tr('Application API', 'App-API',
                              'API de aplicación')),
                      Tab(text: tr('Schemas', 'Skjemaer', 'Esquemas')),
                      const Tab(text: 'OpenAPI JSON')
                    ])),
                IconButton(
                    tooltip: tr('Refresh', 'Oppdater', 'Actualizar'),
                    onPressed: busy
                        ? null
                        : () => setState(() => pending = widget.load()),
                    icon: const DesktopIcon(Icons.refresh, size: 16))
              ]),
              if (busy) const LinearProgressIndicator(),
              ListenableBuilder(
                  listenable: DefaultTabController.of(ctx),
                  builder: (ctx, child) =>
                      DefaultTabController.of(ctx).index == 3
                          ? const SizedBox.shrink()
                          : child!,
                  child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: TextField(
                          controller: query,
                          onChanged: (_) => setState(() {}),
                          style: DesktopStyle.label,
                          decoration: DesktopStyle(context).search(tr(
                              'Filter reference',
                              'Filtrer referanse',
                              'Filtrar referencia'))))),
              Expanded(
                  child: TabBarView(children: [
                data == null ? missing : entries(data.operations),
                entries(ApiReference.application),
                data == null ? missing : entries(data.schemas),
                data == null ? missing : json(data.raw)
              ]))
            ]);
          }));
}
