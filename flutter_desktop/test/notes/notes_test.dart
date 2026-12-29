import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/notes/notes_client.dart';
import 'package:hanasand_desktop/notes/notes_pane.dart';
import 'package:hanasand_desktop/session.dart';

class NotesFixture extends Fake implements DesktopSession {
  @override
  final String userId = 'demo';
  @override
  bool get isVisualReview => false;
  @override
  String organization = 'alpha';
  int writes = 0;
  bool denied = false;
  Map<String, dynamic> row = {
    'id': 'n1',
    'organization_id': 'alpha',
    'title': 'Release checklist',
    'content': 'Review the gallery and notes layouts.',
    'updated_at': '2026-08-10T12:00:00Z'
  };
  @override
  Future<Object?> getJson(String path,
          {Map<String, String> query = const {}}) async =>
      denied
          ? throw const SessionFailure(403)
          : path == 'notes'
              ? [row]
              : row;
  @override
  Future<Object?> putJson(String path, Map<String, dynamic> body) async {
    expect(path, 'notes/n1');
    writes++;
    return row = {...row, ...body};
  }

  @override
  Future<Object?> postJson(String path, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    expect(path, 'notes');
    writes++;
    return {...row, ...body, 'id': 'n2'};
  }

  @override
  Future<Object?> deleteJson(String path,
      {Map<String, String> query = const {}}) async {
    writes++;
    return {'id': 'n1', 'deleted': true};
  }
}

void main() {
  late NotesFixture s;
  late NotesClient api;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    s = NotesFixture();
    api = NotesClient(s, () => true);
  });
  test('note sidebar preview bounds work for long multilingual content', () {
    const short = Note('n', 'Title', '  first line\nsecond line  ', '');
    expect(short.sidebarPreview, 'first line second line');

    final long = Note('large', 'Title', 'æ🙂' * 100000, '');
    expect(long.sidebarPreview.runes.length, 256);
    expect(long.sidebarPreview, startsWith('æ🙂'));
  });
  test('rejects cross-workspace data and ignores stale note actions', () async {
    final n = (await api.list()).single;
    expect(n.matches('gallery RELEASE'), isTrue);
    await expectLater(NotesClient(s, () => false).save(n), throwsStateError);
    s.organization = 'other';
    await expectLater(api.list(), throwsFormatException);
    await expectLater(api.delete(n), throwsFormatException);
    expect(s.writes, 0);
  });
  test('draft storage uses account and workspace scope, writes in order',
      () async {
    final store = NoteDrafts(s);
    final rows = await api.list();
    await store.write(rows);
    s.organization = 'other';
    expect(await NoteDrafts(s).read(), isEmpty);
    expect((await store.read()).values.single.title, 'Release checklist');
    store.write(rows);
    await store.write([]);
    expect(await store.read(), isEmpty);
  });
  test('visual review drafts stay memory-only', () async {
    final review = DesktopSession.visualReview();
    final store = NoteDrafts(review, memoryOnly: true);
    await store.write([const Note('', 'Synthetic', 'Local only', '')]);
    expect(await store.read(), isEmpty);
    expect(await NoteDrafts(review).read(), isEmpty);
  });
  testWidgets(
      'a denied refresh and inactive tabs cannot show old workspace text',
      (t) async {
    Future<void> mount(bool active) async {
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body:
                  TickerMode(enabled: active, child: NotesPane(session: s)))));
      await t.pumpAndSettle();
    }

    await mount(true);
    expect(find.text('Release checklist'), findsWidgets);
    s.denied = true;
    await t.tap(find.byTooltip('Refresh'));
    await t.pumpAndSettle();
    expect(find.text('Release checklist'), findsNothing);
    expect(find.textContaining('Could not load'), findsOneWidget);
    s.denied = false;
    await t.tap(find.textContaining('Could not load'));
    await t.pumpAndSettle();
    expect(find.text('Release checklist'), findsWidgets);
    await mount(false);
    expect(find.text('Release checklist'), findsNothing);
    s.denied = true;
    await mount(true);
    expect(find.text('Release checklist'), findsNothing);
  });
  testWidgets('recent note opens with live word count', (t) async {
    await t
        .pumpWidget(MaterialApp(home: Scaffold(body: NotesPane(session: s))));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Recent notes'));
    await t.pumpAndSettle();
    expect(find.text('Note analytics'), findsOneWidget);
    expect(find.textContaining('Notes · '), findsOneWidget);
    await t.tap(find.text('Release checklist').last);
    await t.pumpAndSettle();
    expect(find.text('6 words'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '  single  ');
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('1 word'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, ' \n  ');
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('0 words'), findsOneWidget);
  });
  testWidgets('Compact browser dismisses without replacing the active draft',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 530));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t
        .pumpWidget(MaterialApp(home: Scaffold(body: NotesPane(session: s))));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Still editing');
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byTooltip('Browse notes'));
    await t.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    final note = t.widget<ListTile>(find.byType(ListTile));
    expect((note.title! as Column).spacing, 3);
    expect(note.minVerticalPadding, 8);
    expect((note.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(6));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    expect(find.text('Still editing'), findsOneWidget);
    expect(s.writes, 0);
    expect(t.takeException(), isNull);
  });
  for (final width in [390.0, 650.0, 1120.0]) {
    testWidgets('edit, conflict, save a copy at $width', (t) async {
      await t.binding.setSurfaceSize(Size(width, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t
          .pumpWidget(MaterialApp(home: Scaffold(body: NotesPane(session: s))));
      await t.pumpAndSettle();
      if (width < 720) {
        expect(find.byTooltip('Browse notes'), findsOneWidget);
        expect(find.byTooltip('Refresh'), findsNothing);
        await t.tap(find.byTooltip('Browse notes'));
        await t.pumpAndSettle();
        expect(find.byTooltip('Refresh'), findsOneWidget);
      }
      await t.tap(find.widgetWithText(ListTile, 'Release checklist'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'Private draft');
      await t.pump(const Duration(milliseconds: 400));
      s.row['updated_at'] = '2026-08-11T13:00:00Z';
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(s.writes, 0);
      expect(find.text('Private draft'), findsWidgets);
      await t.tap(find.text('Save as new note'));
      await t.pumpAndSettle();
      expect(s.writes, 1);
      expect(await NoteDrafts(s).read(), isEmpty);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
      'leaving immediately preserves a draft and delete requires confirmation',
      (t) async {
    Widget pane() => MaterialApp(home: Scaffold(body: NotesPane(session: s)));
    await t.pumpWidget(pane());
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Unsent text');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(pane());
    await t.pumpAndSettle();
    expect(find.text('Unsent text'), findsWidgets);
    await t.tap(find.byTooltip('Delete note'));
    await t.pumpAndSettle();
    expect(s.writes, 0);
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(s.writes, 1);
    expect(await NoteDrafts(s).read(), isEmpty);
  });
}
