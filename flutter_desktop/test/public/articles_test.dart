import 'package:hanasand_desktop/destinations.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/public/articles.dart';
import 'package:hanasand_desktop/chat/chat_markdown.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<Article> rows;
  setUpAll(() async {
    rows = await Article.bundled();
  });
  test('published order and curated fallbacks match Swift catalog', () async {
    expect(rows.map((x) => x.id),
        ['bot', 'cache', 'event', 'lsm', 'readme', 'theme']);
    expect(rows.map((x) => x.words), [117, 111, 103, 44, 322, 113]);
    expect(rows.every((x) => !x.body.startsWith('# ')), isTrue);
    expect(Article.asset('https://invalid.example/art.png'), isNull);
    final raw = jsonDecode(
        await rootBundle.loadString('assets/articles/public-articles.json'));
    raw['publishedArticles'].removeAt(0);
    raw['publishedArticles'][0]['id'] = 'featured.md';
    expect(Article.parse(jsonEncode(raw)).map((x) => x.id),
        ['event', 'lsm', 'readme', 'theme']);
  });
  test(
      'public article routes resolve locally and respect the available destinations',
      () {
    for (final path in [
      '/articles/bot',
      '/article/bot',
      '/public-article/bot'
    ]) {
      expect(Destination.articleID(path), 'bot');
      expect(Destination.matches(Destination.values, path).first,
          Destination.articles);
      expect(Destination.matches([Destination.help], path), isEmpty);
    }
    expect(Destination.articleID('/articles/../../etc'), isNull);
    expect(Destination.articles.wireId, isNull);
    expect(Destination.articles.requiresSession, isFalse);
  });
  testWidgets('missing article can return to the index', (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ArticlesPane(articleId: 'main', load: () async => rows))));
    await t.pumpAndSettle();
    expect(find.text('Article unavailable'), findsOneWidget);
    await t.tap(find.text('Browse articles'));
    await t.pumpAndSettle();
    expect(find.text(rows.first.title), findsOneWidget);
  });
  for (final width in [320.0, 860.0, 1340.0]) {
    testWidgets('open all articles and return at $width', (t) async {
      await t.binding.setSurfaceSize(Size(width, 720));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: ArticlesPane(load: () async => rows))));
      await t.pumpAndSettle();
      for (final row in rows) {
        final title = find.text(row.title).first;
        await t.ensureVisible(title);
        await t.pumpAndSettle();
        await t.tap(title);
        await t.pumpAndSettle();
        expect(t.widget<ChatMarkdown>(find.byType(ChatMarkdown)).content,
            row.body);
        await t.tap(find.text('Articles'));
        await t.pumpAndSettle();
        expect(find.text(row.title), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    });
  }
}
