import 'package:hanasand_desktop/desktop_icon.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:hanasand_desktop/projects/repositories.dart';
import 'package:hanasand_desktop/projects/repositories_pane.dart';

class RepoFixture extends Fake implements DesktopSession {
  @override
  String get userId => 'ada';
  @override
  String organization = 'team';
  String? scope = 'team';
  String alias = 'coast', receipt = 'coast', node = 'readme';
  int deletes = 0;
  final requests = <String>[];
  String shareOwner = 'ada';
  Completer<void>? gate;
  @override
  Future<Object?> getJson(String path,
      {Map<String, String> query = const {}}) async {
    requests.add(path);
    final root = {
      'id': 'base',
      'alias': alias,
      'owner': 'ada',
      'timestamp': '2026-12-21',
      'content': '',
      'organization_id': scope
    };
    switch (path) {
      case 'projects/user/ada':
        await gate?.future;
        return [
          {
            'owner': 'ada',
            'alias': alias,
            'last_updated': '2026-12-21',
            'file_count': 2,
            'total_size': 18
          }
        ];
      case 'share/user/ada':
        return [
          {
            'id': 'workspace-note',
            'alias': 'workspace-note.md',
            'path': 'workspace-note.md',
            'owner': shareOwner,
            'organization_id': scope,
            'timestamp': '2026-12-22',
            'content': 'Workspace file contents',
            'locked': true,
            'parent': ''
          }
        ];
      case 'project/coast':
        return {
          'share': root,
          'tree': [
            {
              'id': 'base',
              'name': 'coast',
              'type': 'folder',
              'children': [
                {
                  'name': 'README.md',
                  'id': node,
                  'parent': 'base',
                  'type': 'file'
                }
              ]
            }
          ]
        };
      case 'share/readme':
        return {
          ...root,
          'id': 'readme',
          'alias': 'README.md',
          'content': 'A coastal project',
          'parent': 'base'
        };
      default:
        throw StateError(path);
    }
  }

  @override
  Future<Object?> deleteJson(String path,
      {Map<String, String> query = const {}}) async {
    expect(path, 'project/coast');
    deletes++;
    return {'deleted': receipt};
  }
}

void main() {
  testWidgets(
      'Root toolbar searches repositories without repeating the shell heading',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: RepositoriesPane(session: RepoFixture()))));
    await t.pumpAndSettle();
    expect(find.text('Repositories'), findsNothing);
    expect(find.text('Search repositories'), findsOneWidget);
    expect(find.widgetWithText(InkWell, 'coast'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'mountain');
    await t.pumpAndSettle();
    expect(find.text('No results'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'coast');
    await t.pumpAndSettle();
    expect(find.widgetWithText(InkWell, 'coast'), findsOneWidget);
  });

  test('rejects malformed routes, switched scopes and stale trees', () async {
    final session = RepoFixture();
    bool active = true;
    final api = Repositories(session, () => active);
    final project = (await api.list()).single;
    final tree = await api.open(project);
    session.scope = 'another';
    await expectLater(api.open(project), throwsFormatException);
    session.scope = 'team';
    session.node = 'other';
    await expectLater(api.remove(project, tree), throwsFormatException);
    session.node = 'base';
    await expectLater(api.open(project), throwsFormatException);
    session.alias = '../escape';
    await expectLater(api.list(), throwsFormatException);
    active = false;
    await expectLater(api.list(), throwsStateError);
    expect(session.deletes, 0);
  });
  test('requires an exact deletion receipt', () async {
    final session = RepoFixture()..receipt = 'unrelated';
    final api = Repositories(session, () => true);
    final project = (await api.list()).single;
    await expectLater(
        api.remove(project, await api.open(project)), throwsFormatException);
    expect(session.deletes, 1);
  });
  test('file analytics matches website line endings', () {
    expect(workspaceLineCount(''), 0);
    expect(workspaceLineCount('one\r\ntwo\rthree\n'), 3);
    expect(workspaceLineCount('one\n\nthree'), 3);
  });
  testWidgets(
      'file analytics uses existing workspace data and closes on refresh',
      (t) async {
    final session = RepoFixture();
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: RepositoriesPane(session: session))));
    await t.pumpAndSettle();
    final requests = session.requests.length;
    await t.tap(find.byTooltip('File analytics'));
    await t.pumpAndSettle();
    expect(find.text('Locked  1'), findsOneWidget);
    expect(find.text('Unlocked  0'), findsOneWidget);
    expect(find.text('Lines  1'), findsOneWidget);
    expect(
        find.textContaining('Latest file  workspace-note.md'), findsOneWidget);
    expect(session.requests.length, requests);
    await t.tap(find.byTooltip('Refresh'));
    await t.pumpAndSettle();
    expect(find.text('Locked  1'), findsNothing);
  });
  testWidgets('repository workspace loads and previews scoped shared files',
      (t) async {
    final session = RepoFixture();
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: RepositoriesPane(session: session))));
    await t.pumpAndSettle();
    expect(
        session.requests, containsAll(['projects/user/ada', 'share/user/ada']));
    expect(find.text('workspace-note.md'), findsOneWidget);
    await t.tap(find.text('workspace-note.md'));
    await t.pumpAndSettle();
    expect(find.text('Workspace file contents'), findsOneWidget);
    expect(find.textContaining('22.12.26'), findsNWidgets(2));
  });
  test('workspace share listing rejects foreign owner and organization rows',
      () async {
    final session = RepoFixture();
    final api = Repositories(session, () => true);
    // The default team fixture is valid; changing the selected scope makes
    // the exact same response fail before it can be displayed.
    expect((await api.listWorkspaceFiles()).single.id, 'workspace-note');
    session.organization = 'personal';
    session.scope = null;
    session.shareOwner = 'another-user';
    await expectLater(api.listWorkspaceFiles(), throwsFormatException);
    session.shareOwner = 'ada';
    session.organization = 'team';
    session.scope = 'another-team';
    await expectLater(api.listWorkspaceFiles(), throwsFormatException);
  });
  for (final width in [320.0, 860.0, 1340.0]) {
    testWidgets('browse, cancel and confirm at $width', (t) async {
      final session = RepoFixture();
      await t.binding.setSurfaceSize(Size(width, 540));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: RepositoriesPane(session: session))));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      expect(find.textContaining('2 items'), findsOneWidget);
      DesktopIcon symbol(String name) => t
          .widgetList<DesktopIcon>(find.byType(DesktopIcon))
          .firstWhere((icon) => DesktopIcon.symbols[icon.icon] == name);
      final palette = DesktopTheme.of(t.element(find.text('coast')));
      expect(symbol('folder.fill').color, palette.accent);
      expect(t.widget<Text>(find.text('coast')).style?.fontWeight,
          FontWeight.w600);
      await tap(find.text('coast'));
      expect(symbol('doc').color, palette.textTertiary);
      expect(t.widget<Text>(find.text('README.md').first).style?.fontSize, 11);
      await tap(find.text('README.md'));
      expect(find.text('A coastal project'), findsOneWidget);
      expect(find.textContaining('21.12.26'), findsOneWidget);
      await tap(find.byTooltip('Refresh'));
      expect(find.text('A coastal project'), findsOneWidget);
      await tap(find.byTooltip('Repository actions'));
      await tap(find.text('Delete repository coast'));
      await tap(find.text('Cancel'));
      expect(session.deletes, 0);
      await tap(find.byTooltip('Repository actions'));
      await tap(find.text('Delete repository coast'));
      await tap(find.text('Delete'));
      expect(session.deletes, 1);
      expect(find.text('A coastal project'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('refresh drops a file when it disappears from the verified tree',
      (t) async {
    final session = RepoFixture();
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: RepositoriesPane(session: session))));
    await t.pumpAndSettle();
    for (final title in ['coast', 'README.md']) {
      await t.tap(find.text(title).first);
      await t.pumpAndSettle();
    }
    session.node = 'replacement';
    await t.tap(find.byTooltip('Refresh'));
    await t.pumpAndSettle();
    expect(find.text('A coastal project'), findsNothing);
    expect(find.text('README.md'), findsOneWidget);
  });
  testWidgets('late list cannot cross sign-in boundaries', (t) async {
    final first = RepoFixture()..gate = Completer<void>();
    Future<void> mount(RepoFixture session) => t.pumpWidget(
        MaterialApp(home: Scaffold(body: RepositoriesPane(session: session))));
    await mount(first);
    await mount(RepoFixture()..alias = 'another');
    first.gate!.complete();
    await t.pumpAndSettle();
    expect(find.text('another'), findsOneWidget);
    expect(find.text('coast'), findsNothing);
  });
}
