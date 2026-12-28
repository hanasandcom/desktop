import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hanasand_desktop/public/activity.dart';
import 'package:hanasand_desktop/public/help_pane.dart';
import 'package:hanasand_desktop/public/contact.dart';
import 'package:hanasand_desktop/destinations.dart';

Widget mount(Widget pane) => MaterialApp(home: Scaffold(body: pane));
void main() {
  test('Public routes cannot be invoked through server instructions', () {
    for (final route in [Destination.help, Destination.activity]) {
      expect(route.requiresSession, isFalse);
      expect(Destination.fromWire(route.name), isNull);
    }
  });
  testWidgets('Queries replace stale responses and preserve paging filters',
      (t) async {
    final old = Completer<Map<String, dynamic>>();
    final requests = <Map<String, String>>[];
    const entry = {
      'id': 'one',
      'company': 'Sample%20Bakery',
      'actor': 'Example'
    };
    await t.pumpWidget(mount(ActivityPane(load: (q) async {
      requests.add(q);
      if (requests.length == 1) return old.future;
      return {
        'items': [
          entry,
          {},
          if (q['offset'] == '1') {...entry, 'id': 'two', 'company': 'Second'}
        ],
        'page': {'offset': int.parse(q['offset']!), 'nextOffset': 1}
      };
    })));
    await t.enterText(find.byType(TextField), 'bakery');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    old.complete({'items': []});
    await t.pumpAndSettle();
    expect(find.text('Sample Bakery'), findsOneWidget);
    await t.tap(find.text('Load more'));
    await t.pumpAndSettle();
    expect(requests.last, {'q': 'bakery', 'limit': '50', 'offset': '1'});
    expect(find.text('Sample Bakery'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });
  testWidgets('Malformed page retries without displaying stale reports',
      (t) async {
    var n = 0;
    await t.pumpWidget(mount(
        ActivityPane(load: (_) async => {'items': n++ == 0 ? null : []})));
    await t.pumpAndSettle();
    await t.tap(find.text('Unavailable. Retry'));
    await t.pumpAndSettle();
    expect(find.text('No activity found'), findsOneWidget);
  });
  testWidgets('Contact preserves the draft across the Swift column breakpoint',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.binding.setSurfaceSize(const Size(1080, 752));
    await t.pumpWidget(mount(const HelpPane(initialRoute: '/faq')));
    await t.pumpAndSettle();
    await t.tap(find.text('Ask a different question'));
    await t.pumpAndSettle();
    final title = find.text('Contact us');
    final fields = find.byType(TextFormField);
    expect(t.getTopLeft(fields.first).dx,
        greaterThan(t.getTopLeft(title).dx + 210));
    await t.enterText(fields.first, 'Example');
    for (final width in [320.0, 644.0, 1512.0]) {
      await t.binding.setSurfaceSize(Size(width, 752));
      await t.pumpAndSettle();
      expect(find.text('Example'), findsOneWidget);
      if (width == 320) {
        expect(t.getTopLeft(fields.first).dy,
            greaterThan(t.getBottomLeft(title).dy));
      }
      expect(t.takeException(), isNull);
    }
  });
  testWidgets('Contact validates and retries identical text once per key',
      (t) async {
    final keys = <String>[];
    await t.pumpWidget(mount(ContactForm(submit: (body, key) async {
      keys.add(key);
      if (keys.length < 3) throw Exception();
      return 'T123';
    })));
    Future<void> send() async {
      await t.pumpAndSettle();
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
    }

    await send();
    expect(keys, isEmpty);
    final fields = find.byType(TextFormField);
    await t.enterText(fields.at(0), 'Sample');
    await t.enterText(fields.at(1), 'qa@example.org');
    await t.enterText(fields.at(3), 'Four');
    await t.enterText(fields.at(4), 'A test message for support.');
    await send();
    expect(keys, isEmpty);
    await t.enterText(fields.at(3), 'Question');
    await send();
    expect(find.text('Unable to send the request right now.'), findsOneWidget);
    await send();
    expect(keys.length, 2);
    expect(keys.first, keys.last);
    await t.enterText(fields.at(3), 'Edited');
    await send();
    expect(keys.last, isNot(keys.first));
    expect(find.textContaining('T123'), findsOneWidget);
  });
  testWidgets(
      'Policy sections scroll to the final heading and Back restores Help',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    for (final width in [320.0, 1080.0, 1512.0]) {
      await t.binding.setSurfaceSize(Size(width, 752));
      addTearDown(() => t.binding.setSurfaceSize(null));
      for (final route in HelpPane.reviewPages.values) {
        final page = (helpData['pages'] as List)
            .cast<Map>()
            .firstWhere((item) => item['route'] == route);
        await t.pumpWidget(mount(
            HelpPane(key: ValueKey((width, route)), initialRoute: route)));
        await t.pumpAndSettle();
        expect(t.widget<Text>(find.text(page['title'])).style?.fontSize, 24);
        final last = find.text(page['sections'].last['title']);
        await t.scrollUntilVisible(last, 480,
            scrollable: find.byType(Scrollable).first, maxScrolls: 100);
        await t.pumpAndSettle();
        expect(last, findsOneWidget);
        final position =
            t.state<ScrollableState>(find.byType(Scrollable).first).position;
        position.jumpTo(0);
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Back'));
        await t.pumpAndSettle();
        expect(find.text('Search help'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    }
  });
  testWidgets('FAQ switches categories, filters answers and restores expansion',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    for (final width in [320.0, 1080.0]) {
      await t.binding.setSurfaceSize(Size(width, 752));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
          mount(HelpPane(key: ValueKey(width), initialRoute: '/faq')));
      await t.pumpAndSettle();
      if (width == 320) {
        await t.ensureVisible(find.byTooltip('Category'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Category'));
        await t.pumpAndSettle();
      }
      final alerts =
          width == 320 ? find.text('Alerts').last : find.text('Alerts').first;
      await t.ensureVisible(alerts);
      await t.pumpAndSettle();
      await t.tap(alerts);
      await t.pumpAndSettle();
      expect(find.text('5 answers'), findsOneWidget);
      expect(find.text('What is a threat actor?'), findsNothing);
      expect(find.text('Was this useful?'), findsOneWidget);
      await t.scrollUntilVisible(find.byType(TextField), -280,
          scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'no-match-8842');
      await t.pumpAndSettle();
      expect(find.text('No matching answers'), findsOneWidget);
      await t.enterText(find.byType(TextField), '');
      await t.pumpAndSettle();
      expect(find.text('5 answers'), findsOneWidget);
      expect(find.text('Was this useful?'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
  });
  testWidgets('Search the bundled FAQ and save feedback locally', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(mount(const HelpPane()));
    await t.pumpAndSettle();
    const question = 'What is a threat actor?';
    await t.enterText(find.byType(TextField), question);
    await t.pumpAndSettle();
    await t.tap(find.text('Answers for security teams evaluating Hanasand.'));
    await t.pumpAndSettle();
    expect(find.text('Was this useful?'), findsOneWidget);
    await t.ensureVisible(find.text(question));
    await t.tap(find.text(question));
    await t.pumpAndSettle();
    expect(find.text('Was this useful?'), findsNothing);
    await t.tap(find.text(question));
    await t.pumpAndSettle();
    expect(find.text('Was this useful?'), findsOneWidget);
    await t.ensureVisible(find.byTooltip('Yes'));
    await t.tap(find.byTooltip('Yes'));
    await t.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getBool('faq.$question'),
        isTrue);
  });
}
