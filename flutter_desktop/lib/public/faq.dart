part of 'help_pane.dart';

// 440-NativePublicInfoPanel.swift, faqControls through faqFeedbackButton.
class _Faq extends StatefulWidget {
  const _Faq(
      {required this.page,
      required this.reviewState,
      required this.preferences,
      required this.onBack,
      required this.onContact,
      required this.onVote});
  final Map page;
  final String? reviewState;
  final SharedPreferences? preferences;
  final VoidCallback onBack, onContact;
  final Future<void> Function(String, bool) onVote;

  @override
  State<_Faq> createState() => _FaqState();
}

class _FaqState extends State<_Faq> {
  final questions = (helpData['questions'] as List).cast<Map>();
  late final categories = <String>{
    'All',
    for (final item in questions) item['category']
  };
  late final TextEditingController search;
  late String category;
  String? expanded;

  @override
  void initState() {
    super.initState();
    category = widget.reviewState == 'faq-alerts' ? 'Alerts' : 'All';
    search = TextEditingController(
        text: widget.reviewState == 'faq-empty' ? 'no-match-8842' : '');
    expanded = filtered.firstOrNull?['question'];
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Iterable<Map> get filtered {
    final query = search.text.toLowerCase();
    return questions.where((item) =>
        (category == 'All' || item['category'] == category) &&
        "${item['question']} ${item['answer']}".toLowerCase().contains(query));
  }

  void select(String value) => setState(() {
        category = value;
        expanded = filtered.firstOrNull?['question'];
      });

  DesktopTheme get theme => DesktopTheme.of(context);
  TextStyle label(double size,
          {FontWeight weight = FontWeight.w600, Color? color}) =>
      TextStyle(
          fontSize: size,
          fontWeight: weight,
          letterSpacing: 0,
          color: color ?? theme.text);

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Map>>{};
    for (final item in filtered) {
      (groups[item['category']] ??= []).add(item);
    }
    return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1336),
            child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 28, 28, 32),
                children: [
                  desktopGroup(
                      context,
                      widget.page['eyebrow'],
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 12,
                          children: [
                            SelectableText(widget.page['title'],
                                style: label(24)),
                            SelectableText(widget.page['intro'],
                                style: label(14,
                                    weight: FontWeight.w400,
                                    color: theme.textSecondary)),
                            Wrap(spacing: 8, children: [
                              OutlinedButton.icon(
                                  onPressed: widget.onContact,
                                  icon: const DesktopIcon(Icons.arrow_forward,
                                      size: 13),
                                  label: Text(
                                      widget.page['links'].first['title'])),
                              IconButton(
                                  tooltip:
                                      context.tr('Back', 'Tilbake', 'Volver'),
                                  onPressed: widget.onBack,
                                  icon: const DesktopIcon(Icons.arrow_back,
                                      size: 16))
                            ]),
                            TextField(
                                controller: search,
                                style: DesktopStyle.label,
                                decoration: DesktopStyle(context)
                                    .search('Search questions'),
                                onChanged: (_) => setState(() {
                                      if (!filtered.any((item) =>
                                          item['question'] == expanded))
                                        expanded =
                                            filtered.firstOrNull?['question'];
                                    }))
                          ]),
                      titleStyle: label(11, color: theme.accent)),
                  const SizedBox(height: 14),
                  desktopGroup(
                      context,
                      'Frequently asked questions',
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 12,
                          children: [
                            if (groups.isEmpty) ...[
                              Text('No matching answers', style: label(13)),
                              Text('Try a different search or category.',
                                  style: label(12, color: theme.textSecondary))
                            ] else
                              LayoutBuilder(builder: (context, box) {
                                final content = Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 24,
                                    children: [
                                      for (final group in groups.entries)
                                        Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            spacing: 8,
                                            children: [
                                              Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          bottom: 4),
                                                  child: Text(group.key,
                                                      style: label(22))),
                                              for (final item
                                                  in group.value) ...[
                                                question(item),
                                                if (item != group.value.last)
                                                  Divider(
                                                      height: 1,
                                                      thickness: 1,
                                                      color: theme.divider)
                                              ]
                                            ])
                                    ]);
                                if (box.maxWidth < 588) {
                                  return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 16,
                                      children: [
                                        PopupMenuButton<String>(
                                            tooltip: 'Category',
                                            initialValue: category,
                                            onSelected: select,
                                            itemBuilder: (_) => [
                                                  for (final value
                                                      in categories)
                                                    PopupMenuItem(
                                                        value: value,
                                                        child: Text(value))
                                                ],
                                            child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(category,
                                                      style: label(13)),
                                                  const DesktopIcon(
                                                      Icons.expand_more,
                                                      size: 16)
                                                ])),
                                        content
                                      ]);
                                }
                                return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 24,
                                    children: [
                                      SizedBox(
                                          width: ((box.maxWidth - 24) * .22)
                                              .clamp(184, box.maxWidth - 404),
                                          child: Column(spacing: 2, children: [
                                            for (final name in categories)
                                              Semantics(
                                                  selected: name == category,
                                                  button: true,
                                                  child: Material(
                                                      color: name == category
                                                          ? theme.cardRaised
                                                          : Colors.transparent,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              7),
                                                      child: InkWell(
                                                          onTap: () =>
                                                              select(name),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                  7),
                                                          child: Container(
                                                              alignment: Alignment
                                                                  .centerLeft,
                                                              padding: const EdgeInsets.symmetric(
                                                                  horizontal:
                                                                      10),
                                                              constraints:
                                                                  const BoxConstraints(
                                                                      minHeight:
                                                                          34),
                                                              child: Text(name, style: label(13, weight: name == category ? FontWeight.w600 : FontWeight.w500, color: name == category ? theme.text : theme.textSecondary))))))
                                          ])),
                                      Expanded(child: content)
                                    ]);
                              })
                          ]),
                      subtitle: '${filtered.length} answers')
                ])));
  }

  Widget question(Map item) {
    final String title = item['question'];
    final open = expanded == title;
    final key = 'faq.$title';
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Semantics(
                  button: true,
                  expanded: open,
                  child: InkWell(
                      onTap: () =>
                          setState(() => expanded = open ? null : title),
                      child: Row(spacing: 6, children: [
                        DesktopIcon(
                            open ? Icons.expand_more : Icons.chevron_right,
                            size: 12),
                        Expanded(child: Text(title, style: label(13)))
                      ]))),
              if (open) ...[
                SelectableText(item['answer'],
                    style: label(12,
                        weight: FontWeight.w400, color: theme.textSecondary)),
                Container(
                    decoration: BoxDecoration(
                        color: theme.cardRaised,
                        borderRadius: BorderRadius.circular(22)),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                              context.tr('Was this useful?',
                                  'Var dette nyttig?', '¿Fue útil?'),
                              style: label(11, color: theme.textSecondary)),
                          for (final yes in [true, false]) vote(key, yes)
                        ]))
              ]
            ]));
  }

  Widget vote(String key, bool yes) {
    final selected = widget.preferences?.getBool(key) == yes;
    final title =
        yes ? context.tr('Yes', 'Ja', 'Sí') : context.tr('No', 'Nei', 'No');
    return Semantics(
        selected: selected,
        child: IconButton(
            tooltip: title,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            padding: EdgeInsets.zero,
            onPressed: widget.preferences == null
                ? null
                : () => widget.onVote(key, yes),
            icon: DesktopIcon(
                selected
                    ? Icons.check
                    : yes
                        ? Icons.thumb_up_outlined
                        : Icons.thumb_down_outlined,
                color: selected ? theme.accent : theme.textSecondary,
                size: 13)));
  }
}
