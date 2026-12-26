import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import '../desktop_icon.dart';

class SupportFilters extends StatefulWidget {
  const SupportFilters({super.key, required this.initial, required this.apply});
  final Map<String, String> initial;
  final ValueChanged<Map<String, String>> apply;
  @override
  State<SupportFilters> createState() => _SupportFiltersState();
}

class _SupportFiltersState extends State<SupportFilters> {
  late final draft = {...widget.initial};
  final form = GlobalKey<FormState>();

  String? validateDate(String key, String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return null;
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) ||
        DateTime.tryParse('${value}T00:00:00Z')
                ?.toIso8601String()
                .split('T')
                .first !=
            value) return 'YYYY-MM-DD';
    if (key == 'to' && value.compareTo(draft['from'] ?? '') < 0) {
      return context.tr(
          'Invalid range', 'Ugyldig periode', 'Intervalo no válido');
    }
    return null;
  }

  Widget field(String key, String title) => TextFormField(
        initialValue: draft[key],
        maxLength: key == 'search' ? 160 : 10,
        decoration: InputDecoration(labelText: title, counterText: ''),
        validator: key == 'search' ? null : (v) => validateDate(key, v),
        onChanged: (v) => draft[key] = v.trim(),
        onFieldSubmitted: (_) => apply(),
      );

  void apply() {
    if (form.currentState!.validate())
      widget.apply(
          Map.unmodifiable({...draft}..removeWhere((_, v) => v.isEmpty)));
  }

  Widget pick(String key, Map<String, String> labels) =>
      PopupMenuButton<String>(
        initialValue: draft[key] ?? '',
        onSelected: (v) => setState(() => draft[key] = v),
        itemBuilder: (_) => [
          for (final entry in labels.entries)
            PopupMenuItem(value: entry.key, child: Text(entry.value))
        ],
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(labels[draft[key] ?? '']!),
              const DesktopIcon(Icons.expand_more, size: 16)
            ])),
      );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            field(
                'search',
                context.tr('Search support conversations', 'Søk i samtaler',
                    'Buscar conversaciones')),
            const SizedBox(height: 8),
            LayoutBuilder(builder: (_, box) {
              final width =
                  box.maxWidth >= 460 ? (box.maxWidth - 8) / 2 : box.maxWidth;
              return Wrap(spacing: 8, runSpacing: 8, children: [
                SizedBox(
                    width: width,
                    child: field(
                        'from',
                        context.tr('Created from', 'Fra', 'Desde') +
                            ' · YYYY-MM-DD')),
                SizedBox(
                    width: width,
                    child: field(
                        'to',
                        context.tr('Created through', 'Til', 'Hasta') +
                            ' · YYYY-MM-DD')),
              ]);
            }),
            Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  pick('stars', {
                    '': context.tr('All ratings', 'Alle vurderinger',
                        'Todas las valoraciones'),
                    'rated': context.tr('Rated', 'Vurdert', 'Valoradas'),
                    'unrated':
                        context.tr('Unrated', 'Ikke vurdert', 'Sin valorar'),
                    for (int i = 1; i <= 5; i++) '$i': '$i / 5'
                  }),
                  pick('feedback', {
                    '': context.tr('All feedback', 'Alle tilbakemeldinger',
                        'Todos los comentarios'),
                    'comment': context.tr(
                        'With comment', 'Med kommentar', 'Con comentario'),
                    'none': context.tr(
                        'No comment', 'Uten kommentar', 'Sin comentario')
                  }),
                  TextButton(
                      onPressed: apply,
                      child: Text(context.tr(
                          'Apply filters', 'Bruk filtre', 'Aplicar filtros'))),
                  TextButton(
                      onPressed: () => widget.apply(const {}),
                      child: Text(context.tr('Clear filters',
                          'Nullstill filtre', 'Borrar filtros'))),
                ])
          ])));
}
