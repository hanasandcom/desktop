import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../chat/chat_markdown.dart';
import '../desktop_icon.dart';
import '../desktop_theme.dart';
import '../destinations.dart';

// PublicArticleCatalog in Models/442-PublicArticle.swift. The published index
// alone controls visibility, including when an article has a richer fallback.
class Article {
  final String id, title, body, description;
  final int words, minutes;
  final DateTime? published, updated;
  final String? cover;
  static String normalize(String value) =>
      value.trim().replaceFirst(RegExp(r'\.md$'), '');
  static const covers = {'city.jpg', 'art.png', 'project.jpg', 'abstract.jpg'};
  static String? asset(String? path) {
    for (final name in covers) {
      if (path?.trim() == '/images/assets/$name')
        return 'assets/articles/$name';
    }
    return null;
  }

  Article(Map entry)
      : id = normalize(entry['id']),
        title = entry['title'],
        body = (entry['content'] as String)
            .replaceFirst(RegExp(r'^\s*# [^\r\n]*(?:\r?\n)+'), ''),
        description =
            (entry['metadata']['description'] as String? ?? '').trim(),
        words = entry['metadata']['wordCount'] ?? 0,
        minutes = entry['metadata']['estimatedMinutes'] ?? 0,
        cover = asset(entry['metadata']['image']),
        published = DateTime.tryParse(entry['created'])?.toLocal(),
        updated = DateTime.tryParse(entry['modified'])?.toLocal();

  static List<Article> parse(String json) {
    final data = jsonDecode(json);
    final alternatives = <String, Article>{};
    for (final entry in data['fallbackArticles'] as List) {
      final row = Article(entry);
      alternatives.putIfAbsent(row.id, () => row);
    }
    final result = <String, Article>{};
    for (final entry in data['publishedArticles'] as List) {
      final row = Article(entry);
      if ({'', 'featured', 'main'}.contains(row.id)) continue;
      final other = alternatives[row.id];
      final unfinished = RegExp('coming soon|TODO|placeholder',
                  caseSensitive: false)
              .hasMatch(entry['content']) ||
          (row.words > 0 && row.words <= 20 && (other?.words ?? 0) > row.words);
      result.putIfAbsent(
          row.id, () => other != null && unfinished ? other : row);
    }
    return result.values.toList();
  }

  static Future<List<Article>> bundled() async => parse(
      await rootBundle.loadString('assets/articles/public-articles.json'));
}

class ArticlesPane extends StatefulWidget {
  const ArticlesPane({super.key, this.articleId, this.load = Article.bundled});
  final String? articleId;
  final Future<List<Article>> Function() load;
  @override
  State<ArticlesPane> createState() => _ArticlesPaneState();
}

class _ArticlesPaneState extends State<ArticlesPane> {
  late Future<List<Article>> catalog = widget.load();
  late String? selected = widget.articleId;
  final bucket = PageStorageBucket();
  @override
  void didUpdateWidget(ArticlesPane old) {
    super.didUpdateWidget(old);
    if (widget.articleId != old.articleId) selected = widget.articleId;
  }

  void browse() => setState(() => selected = null);

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    return PageStorage(
        bucket: bucket,
        child: FutureBuilder<List<Article>>(
            future: catalog,
            builder: (context, snapshot) {
              if (snapshot.hasError)
                return Center(
                    child: TextButton(
                        onPressed: () =>
                            setState(() => catalog = widget.load()),
                        child: Text(tr('Retry', 'Prøv igjen', 'Reintentar'))));
              if (!snapshot.hasData)
                return const Center(child: CircularProgressIndicator());
              final rows = snapshot.data!;
              if (selected == null) return index(rows);
              final article = rows
                  .where((row) => row.id == Article.normalize(selected!))
                  .firstOrNull;
              if (article == null)
                return Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Article unavailable', 'Artikkelen er utilgjengelig',
                      'Artículo no disponible')),
                  TextButton(
                      onPressed: browse,
                      child: Text(tr(
                          'Browse articles', 'Se artikler', 'Ver artículos')))
                ]));
              return reader(article);
            }));
  }

  String date(DateTime value) =>
      MaterialLocalizations.of(context).formatMediumDate(value);
  String published(Article row) => row.published == null
      ? context.tr('Published date unavailable', 'Ukjent publiseringsdato',
          'Fecha desconocida')
      : '${context.tr("Published", "Publisert", "Publicado")} ${date(row.published!)}';

  Widget panel(String title, String subtitle, List<Widget> children,
      {VoidCallback? open}) {
    final theme = DesktopTheme.of(context);
    final radius = BorderRadius.circular(18);
    return DecoratedBox(
        decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  for (final alpha in [1.5, 0.45])
                    theme.divider.withValues(
                        alpha: (theme.divider.a * alpha).clamp(0, 1))
                ]),
            boxShadow: [
              BoxShadow(
                  color: Colors.black
                      .withValues(alpha: theme.isLight ? 0.05 : 0.20),
                  blurRadius: 18,
                  offset: const Offset(0, 10))
            ]),
        child: Padding(
            padding: const EdgeInsets.all(1),
            child: Material(
                color: theme.card,
                borderRadius: BorderRadius.circular(17),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                    onTap: open,
                    child: Padding(
                        padding: const EdgeInsets.all(13),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(title,
                                  style: TextStyle(
                                      color: theme.text,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900)),
                              if (subtitle.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: theme.textTertiary,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600))
                              ],
                              for (final child in children) ...[
                                const SizedBox(height: 12),
                                child
                              ]
                            ]))))));
  }

  Widget index(List<Article> rows) {
    final theme = DesktopTheme.of(context);
    final tr = context.tr;
    return SingleChildScrollView(
        key: const PageStorageKey('article-index'),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
        child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        DesktopIcon(Icons.book_outlined,
                            size: 27, color: theme.text),
                        const SizedBox(width: 8),
                        Flexible(
                            child: Text(tr('Articles', 'Artikler', 'Artículos'),
                                style: TextStyle(
                                    fontSize: 27,
                                    fontWeight: FontWeight.w600,
                                    color: theme.text)))
                      ]),
                      const SizedBox(height: 8),
                      Text(
                          tr(
                              'Insights on internet security, performance, and reliability.',
                              'Om nettsikkerhet, ytelse og pålitelighet.',
                              'Seguridad, rendimiento y fiabilidad en Internet.'),
                          style: TextStyle(
                              fontSize: 14, color: theme.textSecondary)),
                      const SizedBox(height: 18),
                      if (rows.isEmpty)
                        Text(tr(
                            'No published articles',
                            'Ingen publiserte artikler',
                            'No hay artículos publicados')),
                      LayoutBuilder(builder: (_, box) {
                        final count =
                            ((box.maxWidth + 12) / 272).floor().clamp(1, 4);
                        final width = (box.maxWidth - 12 * (count - 1)) / count;
                        return Wrap(spacing: 12, runSpacing: 12, children: [
                          for (final row in rows)
                            SizedBox(
                                width: width,
                                child: panel(
                                    row.title,
                                    published(row),
                                    [
                                      ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child: SizedBox(
                                              height: 142,
                                              child: row.cover != null
                                                  ? Image.asset(row.cover!,
                                                      fit: BoxFit.cover,
                                                      excludeFromSemantics:
                                                          true)
                                                  : ColoredBox(
                                                      color: theme.field,
                                                      child: Center(
                                                          child: DesktopIcon(
                                                              Icons
                                                                  .article_outlined,
                                                              color: theme
                                                                  .textTertiary,
                                                              size: 24))))),
                                      if (row.description.isNotEmpty)
                                        Text(row.description,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 13,
                                                color: theme.textSecondary)),
                                      Text(
                                          row.words > 100
                                              ? tr(
                                                  'Read article',
                                                  'Les artikkelen',
                                                  'Leer artículo')
                                              : tr('Brief note', 'Kort notat',
                                                  'Nota breve'),
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: theme.accent))
                                    ],
                                    open: () =>
                                        setState(() => selected = row.id)))
                        ]);
                      })
                    ]))));
  }

  Widget reader(Article row) {
    final theme = DesktopTheme.of(context);
    final tr = context.tr;
    Widget label(IconData icon, String text) =>
        Row(mainAxisSize: MainAxisSize.min, children: [
          DesktopIcon(icon, size: 13),
          const SizedBox(width: 5),
          Flexible(
              child: Text(text,
                  style: TextStyle(fontSize: 12, color: theme.textSecondary)))
        ]);
    return SingleChildScrollView(
        key: ValueKey(row.id),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
        child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      panel(
                          row.title,
                          tr('Published article', 'Publisert artikkel',
                              'Artículo publicado'),
                          [
                            Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                    onPressed: browse,
                                    icon: const DesktopIcon(Icons.arrow_back,
                                        size: 14),
                                    label: Text(tr(
                                        'Articles', 'Artikler', 'Artículos')))),
                            if (row.description.isNotEmpty)
                              SelectableText(row.description,
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: theme.textSecondary)),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              if (row.published != null)
                                label(Icons.calendar_today_outlined,
                                    published(row)),
                              if (row.updated != null)
                                label(Icons.schedule,
                                    '${tr("Updated", "Oppdatert", "Actualizado")} ${date(row.updated!)}'),
                              if (row.minutes > 0)
                                label(Icons.format_align_left,
                                    '${row.minutes} ${tr("min read", "min lesetid", "min de lectura")}')
                            ])
                          ]),
                      const SizedBox(height: 16),
                      panel(tr('Article', 'Artikkel', 'Artículo'), '',
                          [ChatMarkdown(row.body)]),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                          onPressed: browse,
                          icon: const DesktopIcon(Icons.arrow_back, size: 14),
                          label: Text(tr('Browse other articles',
                              'Se andre artikler', 'Ver otros artículos')))
                    ]))));
  }
}
