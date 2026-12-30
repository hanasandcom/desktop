import '../desktop_icon.dart';
import '../desktop_style.dart';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../destinations.dart';
import 'help_snapshot.dart';
import 'contact.dart';

final helpData = jsonDecode(helpSnapshot) as Map;

class HelpPane extends StatefulWidget {
  const HelpPane({super.key});
  @override
  State<HelpPane> createState() => _HelpPaneState();
}

class _HelpPaneState extends State<HelpPane> {
  final search = TextEditingController();
  SharedPreferences? preferences;
  final pages = (helpData['pages'] as List).cast<Map>();
  late Map? selected = pages.firstWhere((page) => page['route'] == '/faq');
  final questions = (helpData['questions'] as List).cast<Map>();
  late String? expanded = questions.first['question'];
  String category = 'All';
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => preferences = p);
    });
  }

  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  bool fromFaq = false;
  void show(Map? page) {
    fromFaq = selected?['route'] == '/faq' && page != null;
    setState(() {
      selected = page;
      search.clear();
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  Future<void> preference(String key, bool value) async {
    try {
      if (await preferences?.setBool(key, value) != true)
        throw StateError('Storage');
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('Could not save preference', 'Kunne ikke lagre',
                'No se pudo guardar'))));
    }
  }

  bool matches(Object? value, String q) {
    if (value is String) return value.toLowerCase().contains(q);
    if (value is Map) return matches(value.values, q);
    if (value is Iterable) return value.any((v) => matches(v, q));
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final page = selected;
    final route = page?['route'];
    final q = search.text.trim().toLowerCase();
    if (page != null && route == '/faq') return faqPage(page);
    final style = Theme.of(context).textTheme;
    return Column(children: [
      if (page != null)
        Row(children: [
          IconButton(
              tooltip: tr('Back', 'Tilbake', 'Volver'),
              icon: const DesktopIcon(Icons.arrow_back, size: 16),
              onPressed: () => show(fromFaq
                  ? pages.firstWhere((p) => p['route'] == '/faq')
                  : null)),
          Expanded(child: Text(page['title'], style: style.titleMedium))
        ]),
      if (page == null || route == '/reserved-usernames')
        Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                style: DesktopStyle.label,
                decoration: DesktopStyle(context)
                    .search(tr('Search help', 'Søk i hjelp', 'Buscar ayuda')))),
      Expanded(
          child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1040),
                  child: ListView(
                      controller: scroll,
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                      children: [
                        if (page == null) ...[
                          for (final item in pages)
                            if (matches(item, q) ||
                                matches(
                                    switch (item['route']) {
                                      '/faq' => helpData['questions'],
                                      '/pricing' => helpData['plans'],
                                      '/reserved-usernames' =>
                                        helpData['reserved'],
                                      _ => null
                                    },
                                    q))
                              ListTile(
                                  title: Text(item['title'],
                                      style: DesktopStyle.label.copyWith(
                                          fontWeight: FontWeight.w600)),
                                  subtitle: Text(item['intro'],
                                      style: DesktopStyle(context).secondary,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  trailing: const DesktopIcon(
                                      Icons.chevron_right,
                                      size: 16),
                                  onTap: () => show(item))
                        ] else ...[
                          SelectableText(page['intro'], style: style.bodyLarge),
                          for (final section in page['sections']) ...[
                            const SizedBox(height: 18),
                            Text(section['title'], style: style.titleSmall),
                            const SizedBox(height: 6),
                            SelectableText([
                              ...section['paragraphs'],
                              for (final b in section['bullets']) '•  $b'
                            ].join('\n\n'))
                          ],
                          if (route == '/contact') const ContactForm(),
                          if (route == '/cookie-settings')
                            SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(tr('Optional measurement',
                                    'Valgfri måling', 'Medición opcional')),
                                value: preferences
                                        ?.getBool('desktop.measurement') ??
                                    false,
                                onChanged: preferences == null
                                    ? null
                                    : (v) =>
                                        preference('desktop.measurement', v)),
                          if (route == '/reserved-usernames')
                            SelectableText((helpData['reserved'] as List)
                                .where((v) =>
                                    v.toString().toLowerCase().contains(q))
                                .join('  ·  ')),
                          if (route == '/pricing')
                            for (final plan in helpData['plans'])
                              ExpansionTile(
                                  title: Text(plan['name']),
                                  subtitle: Text(
                                      '${plan["priceNok"]} NOK · ${plan["quota"]}'),
                                  children: [
                                    SelectableText([
                                      plan['summary'],
                                      ...plan['features']
                                    ].join('\n'))
                                  ]),
                          for (final link in page['links'])
                            if (pages.any((p) => p['route'] == link['route']))
                              ListTile(
                                  title: Text(link['title']),
                                  trailing: const DesktopIcon(
                                      Icons.chevron_right,
                                      size: 16),
                                  onTap: () => show(pages.firstWhere(
                                      (p) => p['route'] == link['route'])))
                        ]
                      ]))))
    ]);
  }

  // NativePublicInfoPanel.faqControls and faqCategorySelection.
  List<Map> get filtered {
    final q = search.text.trim().toLowerCase();
    return questions
        .where((item) =>
            (category == 'All' || item['category'] == category) &&
            '${item['question']} ${item['answer']}'.toLowerCase().contains(q))
        .toList();
  }

  void filter({String? group}) {
    setState(() {
      if (group != null) category = group;
      final items = filtered;
      if (group != null || !items.any((item) => item['question'] == expanded)) {
        expanded = items.isEmpty ? null : items.first['question'];
      }
    });
  }

  Widget faqPage(Map page) {
    final theme = DesktopStyle(context).theme;
    final items = filtered;
    final categories = {
      for (final item in questions) item['category'] as String
    };
    final groups = <String, List<Map>>{};
    for (final item in items) {
      (groups[item['category']] ??= []).add(item);
    }
    TextStyle label(double size) => TextStyle(
        color: theme.text,
        fontSize: size,
        fontWeight: FontWeight.w600,
        letterSpacing: 0);
    Widget panel(List<Widget> children) => Container(
        decoration: BoxDecoration(
            color: theme.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.divider)),
        padding: const EdgeInsets.all(13),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: children));
    Widget action(String title, IconData icon, VoidCallback onTap,
            {bool pill = false}) =>
        TextButton.icon(
            onPressed: onTap,
            style: TextButton.styleFrom(
                visualDensity: VisualDensity.standard,
                foregroundColor: theme.text,
                backgroundColor: pill ? theme.cardRaised : theme.card,
                minimumSize: Size(0, pill ? 34 : 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.symmetric(horizontal: pill ? 14 : 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(pill ? 18 : 8))),
            icon: DesktopIcon(icon, size: 13),
            label: Text(title, style: label(12)));
    final answers =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final group in groups.entries) ...[
        Text(group.key, style: label(22)),
        const SizedBox(height: 12),
        for (final item in group.value) ...[
          // The FAQ answer column is part of one large Help card. Isolate each
          // row so scrolling reuses its painted text instead of rerasterizing
          // the full answer column on every wheel frame.
          RepaintBoundary(child: question(item)),
          if (item != group.value.last)
            Divider(height: 17, thickness: 1, color: theme.divider),
        ],
        const SizedBox(height: 24),
      ]
    ]);
    final options = ['All', ...categories];
    return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1096),
            child: ListView(
                controller: scroll,
                padding: const EdgeInsets.all(28),
                children: [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    action(tr('Back', 'Tilbake', 'Volver'), Icons.chevron_left,
                        () => show(null)),
                    action(
                        tr('Refresh', 'Oppdater', 'Actualizar'), Icons.refresh,
                        () {
                      search.clear();
                      filter(group: 'All');
                      preferences?.reload().then((_) {
                        if (mounted) setState(() {});
                      });
                    }),
                  ]),
                  const SizedBox(height: 14),
                  panel([
                    Text(page['eyebrow'],
                        style: label(11).copyWith(color: theme.accent)),
                    const SizedBox(height: 12),
                    SelectableText(page['title'], style: label(24)),
                    const SizedBox(height: 12),
                    SelectableText(page['intro'],
                        style: TextStyle(
                            fontSize: 14, color: theme.textSecondary)),
                    const SizedBox(height: 12),
                    action(
                        tr('Ask a different question',
                            'Still et annet spørsmål', 'Haz otra pregunta'),
                        Icons.arrow_forward,
                        () => show(
                            pages.firstWhere((p) => p['route'] == '/contact')),
                        pill: true),
                    const SizedBox(height: 12),
                    TextField(
                        controller: search,
                        onChanged: (_) => filter(),
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor: theme.field,
                            border: OutlineInputBorder(
                                borderSide: BorderSide.none,
                                borderRadius: BorderRadius.circular(6)),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            hintText: tr('Search questions', 'Søk i spørsmål',
                                'Buscar preguntas'))),
                  ]),
                  const SizedBox(height: 14),
                  panel([
                    Text(
                        tr('Frequently asked questions', 'Ofte stilte spørsmål',
                            'Preguntas frecuentes'),
                        style: label(16)),
                    const SizedBox(height: 4),
                    Text(
                        '${items.length} ${tr("answers", "svar", "respuestas")}',
                        style: label(12).copyWith(color: theme.textSecondary)),
                    const SizedBox(height: 12),
                    if (items.isEmpty) ...[
                      Text(
                          tr('No matching answers', 'Ingen treff',
                              'Sin resultados'),
                          style: label(14)),
                      Text(tr(
                          'Try a different search or category.',
                          'Prøv et annet søk eller en annen kategori.',
                          'Prueba otra búsqueda o categoría.')),
                    ] else
                      LayoutBuilder(builder: (context, box) {
                        if (box.maxWidth < 588) {
                          return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                DropdownButton<String>(
                                    value: category,
                                    items: [
                                      for (final option in options)
                                        DropdownMenuItem(
                                            value: option, child: Text(option))
                                    ],
                                    onChanged: (value) => filter(group: value)),
                                const SizedBox(height: 16),
                                answers
                              ]);
                        }
                        return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                  width: (box.maxWidth * .22)
                                      .clamp(184.0, box.maxWidth - 404),
                                  child: Column(children: [
                                    for (final option in options)
                                      Semantics(
                                          selected: category == option,
                                          child: Padding(
                                              padding: const EdgeInsets.only(
                                                  bottom: 2),
                                              child: TextButton(
                                                  onPressed: () =>
                                                      filter(group: option),
                                                  style: TextButton.styleFrom(
                                                      visualDensity: VisualDensity
                                                          .standard,
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      minimumSize:
                                                          const Size.fromHeight(
                                                              34),
                                                      tapTargetSize:
                                                          MaterialTapTargetSize
                                                              .shrinkWrap,
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                              horizontal: 10),
                                                      shape: RoundedRectangleBorder(
                                                          borderRadius:
                                                              BorderRadius.circular(7)),
                                                      backgroundColor: category == option ? theme.cardRaised : Colors.transparent),
                                                  child: Text(option, style: category == option ? label(13) : label(13).copyWith(color: theme.textSecondary, fontWeight: FontWeight.w500))))),
                                  ])),
                              const SizedBox(width: 24),
                              Expanded(child: answers)
                            ]);
                      })
                  ])
                ])));
  }

  Widget question(Map faq) {
    final theme = DesktopStyle(context).theme;
    final title = faq['question'] as String;
    final key = 'faq.$title';
    final open = expanded == title;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
          expanded: open,
          button: true,
          child: InkWell(
              onTap: () => setState(() => expanded = open ? null : title),
              child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    DesktopIcon(open ? Icons.expand_more : Icons.chevron_right,
                        size: 10, color: theme.text),
                    const SizedBox(width: 4),
                    Expanded(
                        child: Text(title,
                            style: TextStyle(
                                color: theme.text,
                                fontSize: 13,
                                fontWeight: FontWeight.w600))),
                  ])))),
      if (open)
        Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 5),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SelectableText(faq['answer'],
                  style: TextStyle(fontSize: 12, color: theme.textSecondary)),
              const SizedBox(height: 10),
              Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                      color: theme.cardRaised,
                      borderRadius: BorderRadius.circular(22)),
                  child: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                            tr('Was this useful?', 'Var dette nyttig?',
                                '¿Te resultó útil?'),
                            style: TextStyle(
                                color: theme.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600)),
                        for (final answer in [true, false])
                          IconButton(
                              tooltip: answer
                                  ? tr('Yes', 'Ja', 'Sí')
                                  : tr('No', 'Nei', 'No'),
                              isSelected: preferences?.getBool(key) == answer,
                              constraints: const BoxConstraints.tightFor(
                                  width: 28, height: 24),
                              padding: EdgeInsets.zero,
                              onPressed: preferences == null
                                  ? null
                                  : () => preference(key, answer),
                              icon: DesktopIcon(
                                  preferences?.getBool(key) == answer
                                      ? Icons.check
                                      : answer
                                          ? Icons.thumb_up_outlined
                                          : Icons.thumb_down_outlined,
                                  size: 13)),
                      ]))
            ]))
    ]);
  }
}
