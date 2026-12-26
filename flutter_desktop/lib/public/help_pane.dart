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
  Map? selected;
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

  void show(Map? page) {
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
    final pages = (helpData['pages'] as List).cast<Map>();
    final page = selected;
    final route = page?['route'];
    final q = search.text.trim().toLowerCase();
    final style = Theme.of(context).textTheme;
    return Column(children: [
      if (page != null)
        Row(children: [
          IconButton(
              tooltip: tr('Back', 'Tilbake', 'Volver'),
              icon: const DesktopIcon(Icons.arrow_back, size: 16),
              onPressed: () => show(null)),
          Expanded(child: Text(page['title'], style: style.titleMedium))
        ]),
      if (page == null || route == '/faq' || route == '/reserved-usernames')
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
                          if (route == '/faq')
                            for (final faq in helpData['questions'])
                              if (matches(faq, q)) question(faq),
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

  Widget question(Map faq) {
    final key = 'faq.${faq["question"]}';
    return ExpansionTile(
        key: ValueKey(key),
        title: Text(faq['question']),
        tilePadding: EdgeInsets.zero,
        children: [
          Align(
              alignment: Alignment.centerLeft,
              child: SelectableText(faq['answer'])),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(tr('Helpful?', 'Nyttig?', '¿Útil?')),
            for (final answer in [true, false])
              IconButton(
                  tooltip:
                      answer ? tr('Yes', 'Ja', 'Sí') : tr('No', 'Nei', 'No'),
                  isSelected: preferences?.getBool(key) == answer,
                  onPressed: preferences == null
                      ? null
                      : () => preference(key, answer),
                  icon: DesktopIcon(
                      answer
                          ? Icons.thumb_up_outlined
                          : Icons.thumb_down_outlined,
                      size: 16))
          ])
        ]);
  }
}
