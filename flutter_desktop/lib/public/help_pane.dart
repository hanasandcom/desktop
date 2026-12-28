import '../desktop_icon.dart';
import '../desktop_theme.dart';
import '../desktop_style.dart';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../destinations.dart';
import 'help_snapshot.dart';
import 'contact.dart';

final helpData = jsonDecode(helpSnapshot) as Map;

class HelpPane extends StatefulWidget {
  const HelpPane({super.key, this.initialRoute});
  final String? initialRoute;
  static const reviewPages = {
    'policy-privacy': '/privacy',
    'policy-terms': '/terms',
    'policy-cookies': '/cookies',
    'policy-security': '/security.txt',
  };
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
    if (widget.initialRoute != null) {
      selected = (helpData['pages'] as List)
          .cast<Map>()
          .where((p) => p['route'] == widget.initialRoute)
          .firstOrNull;
    }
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
    if (page != null && HelpPane.reviewPages.containsValue(route)) {
      return policyPage(page, pages);
    }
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

  // 440-NativePublicInfoPanel.standardContentBody and 244-FeatureWorkspace.
  Widget policyPage(Map page, List<Map> pages) {
    final theme = DesktopTheme.of(context);
    final body =
        TextStyle(fontSize: 12, color: theme.textSecondary, letterSpacing: 0);
    final sections = (page['sections'] as List).cast<Map>();
    final links = (page['links'] as List)
        .cast<Map>()
        .where((link) => pages.any((p) => p['route'] == link['route']))
        .toList();
    Widget section(Map item) => desktopGroup(
        context,
        item['title'],
        Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              for (final paragraph in item['paragraphs'])
                Text(paragraph, style: body),
              if (item['bullets'].isNotEmpty)
                Column(spacing: 7, children: [
                  for (final bullet in item['bullets'])
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: DesktopIcon(Icons.circle,
                                  size: 4, color: theme.accent)),
                          Expanded(child: Text(bullet, style: body))
                        ])
                ])
            ]));
    return SelectionArea(
        child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1336),
                child: ListView.separated(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(28, 28, 28, 32),
                    itemCount: 1 + sections.length + (links.isEmpty ? 0 : 1),
                    separatorBuilder: (_, __) => const SizedBox(height: 14),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Stack(children: [
                          desktopGroup(
                              context,
                              page['eyebrow'],
                              Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 8,
                                  children: [
                                    Text(page['title'],
                                        style: TextStyle(
                                            fontSize: 24,
                                            fontWeight: FontWeight.w600,
                                            color: theme.text,
                                            letterSpacing: 0)),
                                    Text(page['intro'],
                                        style: body.copyWith(fontSize: 14))
                                  ])),
                          Positioned(
                              top: 4,
                              right: 8,
                              child: IconButton(
                                  tooltip: tr('Back', 'Tilbake', 'Volver'),
                                  icon: const DesktopIcon(Icons.arrow_back,
                                      size: 16),
                                  onPressed: () => show(null)))
                        ]);
                      }
                      if (index <= sections.length)
                        return section(sections[index - 1]);
                      return desktopGroup(
                          context,
                          tr('Related', 'Relatert', 'Relacionado'),
                          Column(spacing: 8, children: [
                            for (final link in links)
                              Material(
                                  color: theme.cardRaised,
                                  borderRadius: BorderRadius.circular(8),
                                  child: InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () => show(pages.firstWhere(
                                          (p) => p['route'] == link['route'])),
                                      child: Container(
                                          alignment: Alignment.centerLeft,
                                          padding: const EdgeInsets.all(9),
                                          constraints: const BoxConstraints(
                                              minHeight: 60),
                                          child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              spacing: 4,
                                              children: [
                                                Text(link['title'],
                                                    style: body.copyWith(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: theme.text)),
                                                if ((link['detail'] ?? '')
                                                    .isNotEmpty)
                                                  Text(link['detail'],
                                                      style: body.copyWith(
                                                          fontSize: 10,
                                                          color: theme
                                                              .textTertiary))
                                              ]))))
                          ]));
                    }))));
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
