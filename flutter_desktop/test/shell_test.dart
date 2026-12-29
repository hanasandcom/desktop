import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:hanasand_desktop/documents/documents_pane.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/desktop_sidebar.dart';
import 'package:hanasand_desktop/desktop_theme.dart';
import 'package:hanasand_desktop/desktop_icon.dart';
import 'package:hanasand_desktop/windows_window_chrome.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:hanasand_desktop/public/help_pane.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hanasand_desktop/main.dart';

class LogoutFixture extends Fake implements DesktopSession {
  @override
  String get userId => 'demo';
  final pending = Completer<void>();
  int calls = 0;
  @override
  Future<void> logout() {
    calls++;
    return pending.future;
  }
}

void main() {
  test('visual review route prefers the process environment and is gated', () {
    expect(
      resolveVisualReviewRoute(
        enabled: true,
        environment: const {'HANASAND_REVIEW_ROUTE': 'vm-inventory'},
        executableArguments: const ['--hanasand-review-route=help'],
      ),
      'vm-inventory',
    );
    expect(
      resolveVisualReviewRoute(
        enabled: true,
        environment: const {},
        executableArguments: const ['--hanasand-review-route=help'],
      ),
      'help',
    );
    expect(
      resolveVisualReviewRoute(
        enabled: false,
        environment: const {'HANASAND_REVIEW_ROUTE': 'vm-inventory'},
        executableArguments: const [],
      ),
      isNull,
    );
  });

  test('native review routes include every desktop destination', () {
    expect(
      Destination.visualReviewRoutes.values.toSet(),
      containsAll(Destination.values),
      reason: 'the native capture route map must cover every destination',
    );
    expect(Destination.visualReviewDestination('shared-album'),
        Destination.sharedAlbum);
    expect(Destination.visualReviewDestination('file-preview'),
        Destination.cdnFile);
    expect(Destination.visualReviewDestination('help'), Destination.help);
    expect(Destination.visualReviewDestination('service-status'),
        Destination.status);
    expect(Destination.visualReviewDestination('gallery-wheel'),
        Destination.gallery);
  });

  testWidgets(
      'Gallery fixture routes open real collections and distinct empty states',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 752));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    for (final entry in const {
      'gallery-favorites': 'No favorites yet',
      'gallery-videos': 'No videos yet',
      'gallery-trash': 'Trash is empty',
      'gallery-no-matches': 'No matching photos',
      'gallery-loading': 'Loading files',
      'gallery-recent': 'Recent',
      'gallery-images': 'Images',
    }.entries) {
      await tester.pumpWidget(DesktopApp(preferences,
          key: ValueKey(entry.key), visualReviewRoute: entry.key));
      await tester.pumpAndSettle();
      final matches = find.text(entry.value);
      if (entry.key == 'gallery-recent' || entry.key == 'gallery-images') {
        expect(matches.evaluate().length, greaterThanOrEqualTo(2));
        expect(find.text('No photos yet'), findsNothing);
      } else {
        expect(matches, findsOneWidget, reason: entry.key);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'long chat history review scrolls independently and builds visible rows only',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 752));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
        DesktopApp(preferences, visualReviewRoute: 'history-wheel'));
    await tester.pumpAndSettle();
    expect(find.text('Conversation 1'), findsOneWidget);
    expect(find.text('Preview for conversation 1'), findsOneWidget);
    expect(find.text('Conversation 120'), findsNothing);
    await tester.drag(find.text('Conversation 6'), const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(find.text('Conversation 1'), findsNothing);
    expect(find.text('New chat'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'plain sidebar rows keep keyboard activation without hover animation',
      (tester) async {
    int taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SidebarAction(
      onTap: () => taps++,
      selected: true,
      child: const SizedBox(width: 180, height: 30, child: Text('Images')),
    ))));
    final row = find.text('Images');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    addTearDown(mouse.removePointer);
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(row));
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(taps, 2);
    await tester.tap(row);
    expect(taps, 3);
  });

  testWidgets(
      'a stationary cursor does not carry stale tooltips across sidebar rows',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SidebarTooltips(
                child: ListView.builder(
                    itemExtent: 32,
                    itemCount: 60,
                    itemBuilder: (_, i) =>
                        Tooltip(message: 'Help $i', child: Text('Row $i')))))));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 80));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(10, 16));
    await tester.pumpAndSettle();
    expect(find.text('Help 0'), findsOneWidget);
    await tester.sendEventToBinding(const PointerScrollEvent(
        position: Offset(10, 16), scrollDelta: Offset(0, 128)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Help '), findsNothing);
    await mouse.moveTo(const Offset(14, 18));
    await tester.pumpAndSettle();
    expect(find.text('Help 4'), findsOneWidget);
  });

  testWidgets('empty sidebar search clears back to the expanded navigation',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 752));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
        DesktopApp(preferences, visualReviewRoute: 'sidebar-wheel'));
    await tester.pumpAndSettle();
    final field = find
        .descendant(
            of: find.byType(DesktopSidebar), matching: find.byType(TextField))
        .first;
    await tester.enterText(field, 'zzzz_no_such_tool_42');
    await tester.pumpAndSettle();
    expect(find.text('No matching tools'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search').first);
    await tester.pumpAndSettle();
    expect(find.text('No matching tools'), findsNothing);
    expect(find.byKey(const ValueKey('sidebar-group-tools')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'sidebar review states filter destinations and keep the Help control scrollable',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1512, 948));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    for (final name in [
      'sidebar-search-empty',
      'sidebar-search-mail',
      'sidebar-help-wheel'
    ]) {
      await tester.pumpWidget(DesktopApp(preferences,
          key: ValueKey(name), visualReviewRoute: name));
      await tester.pumpAndSettle();
      final sidebar = find.byType(DesktopSidebar).first;
      Finder inside(Finder child) =>
          find.descendant(of: sidebar, matching: child);
      if (name == 'sidebar-help-wheel') {
        expect(find.byType(HelpPane), findsOneWidget);
        final scroll = tester.state<ScrollableState>(inside(
                find.byWidgetPredicate((w) =>
                    w is Scrollable && w.axisDirection == AxisDirection.down))
            .first);
        expect(scroll.position.maxScrollExtent, greaterThan(0));
      } else {
        expect(inside(find.byTooltip('Clear search')), findsOneWidget);
        expect(
            inside(find.text(
                name == 'sidebar-search-mail' ? 'Mail' : 'No matching tools')),
            findsOneWidget);
        expect(inside(find.text('Images')), findsNothing);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('every top-level review route renders in the shared shell',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 752);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final routes = Destination.visualReviewRoutes.entries
        .where((entry) => entry.key.startsWith('top-'))
        .toList();
    expect(routes.length, Destination.values.length);

    for (final entry in routes) {
      await tester.pumpWidget(DesktopApp(preferences,
          key: ValueKey(entry.key), visualReviewRoute: entry.key));
      // Notes focuses its editor in the healthy empty state, which has a
      // native caret blink and intentionally never settles completely.
      await tester.pump(const Duration(milliseconds: 100));
      final sidebars =
          tester.widgetList<DesktopSidebar>(find.byType(DesktopSidebar));
      expect(sidebars.where((bar) => !bar.images), hasLength(1),
          reason: '${entry.key} must open inside the desktop shell');
      expect(sidebars.where((bar) => bar.images),
          hasLength(entry.key == 'top-gallery' ? 1 : 0));
      final fixtureLabel = switch (entry.key) {
        'top-subscription' => 'No subscription was reported for this account.',
        'top-mail' => 'Welcome to Hanasand',
        'top-help' => 'Frequently asked questions',
        'top-workspace' => 'Personal',
        'top-support' => 'No support conversations',
        'top-logs' => 'No events',
        _ => null,
      };
      if (fixtureLabel != null) {
        expect(find.text(fixtureLabel), findsOneWidget,
            reason: '${entry.key} must render its local review fixture');
      }
    }
  });

  testWidgets(
      'Navigate opens only available sections and leaves modal focus intact',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Browse public tools'));
    await tester.pumpAndSettle();
    final mac = Theme.of(tester.element(find.byType(DesktopShell))).platform ==
        TargetPlatform.macOS;
    final modifier =
        mac ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
    Future<void> navigate(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    await navigate(LogicalKeyboardKey.comma);
    expect(find.byType(Preferences), findsOneWidget);
    await navigate(LogicalKeyboardKey.digit8);
    expect(find.byType(DocumentsPane), findsOneWidget);
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    await navigate(LogicalKeyboardKey.comma);
    expect(find.byType(CommandPalette), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(DocumentsPane), findsOneWidget);
    await navigate(LogicalKeyboardKey.comma);
    expect(find.byType(Preferences), findsOneWidget);
  });

  for (final width in [860.0, 1340.0]) {
    testWidgets('signed out form stays aligned at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      await tester
          .pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
      await tester.pumpAndSettle();
      final user = tester.getRect(find.byType(TextField).first);
      final password = tester.getRect(find.byType(TextField).last);
      final userDecoration = find.descendant(
          of: find.byType(TextField).first,
          matching: find.byType(InputDecorator));
      final submit = tester.getRect(find.byType(FilledButton));
      expect(user.width, 408);
      expect(user.height, 48);
      final editable = tester.element(find.descendant(
          of: find.byType(TextField).first,
          matching: find.byType(EditableText)));
      expect(InputDecorator.containerOf(editable)!.size.height, 48);
      expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('login-identifier')))
              .style
              ?.fontSize,
          10);
      expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('login-password')))
              .style
              ?.fontSize,
          10);
      expect(tester.getSize(userDecoration).height, 48);
      expect(password.left, user.left);
      expect(submit.left, user.left);
      expect(submit.right, user.right);
      expect(find.text('Settings'), findsNothing);
      expect(find.text('Hanasand'), findsOneWidget);
      expect(submit.bottom, lessThan(720));
      expect(find.bySemanticsLabel('Browse public tools'), findsOneWidget);
      expect(find.bySemanticsLabel('Language'), findsOneWidget);
      expect(find.bySemanticsLabel('Theme: Obsidian'), findsOneWidget);
    });
  }

  testWidgets('public destinations use the shared grouped signed-out sidebar',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 752);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Browse public tools'));
    await tester.pumpAndSettle();
    expect(find.text('Find a tool'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(
        tester
            .getSize(find.byKey(const ValueKey('desktop-page-header')))
            .height,
        48);
    expect(find.text('Sign in'), findsNothing,
        reason:
            'Public browsing opens Explore, not a login form under Settings');

    final sidebar = find.byType(DesktopSidebar);
    Finder sidebarText(String label) =>
        find.descendant(of: sidebar, matching: find.text(label));
    expect(sidebarText('Updates'), findsOneWidget,
        reason: 'Swift keeps primary destinations outside category groups');
    final toolsGroup = find.byKey(const ValueKey('sidebar-group-tools'));
    expect(toolsGroup, findsOneWidget);
    expect(
      tester.getTopLeft(sidebarText('IDE')).dy,
      greaterThan(tester.getTopLeft(toolsGroup).dy),
      reason: 'Swift places IDE inside the Tools disclosure group',
    );
    for (final group in ['Tools', 'Files', 'Servers', 'Shortcuts']) {
      expect(sidebarText(group), findsOneWidget,
          reason: '$group should remain in the shared Swift sidebar');
    }
    expect(
      tester.getSize(find.byKey(const ValueKey('sidebar-group-files'))).height,
      25,
      reason: 'Swift disclosure rows use a compact 25pt height',
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('sidebar-group-files'))).dx,
      26,
      reason: 'Swift navigation has 16pt scroll inset plus 10pt row inset',
    );
    final fileGroup = find.byKey(const ValueKey('sidebar-group-files'));
    expect(
      tester
          .getTopLeft(find.descendant(
              of: fileGroup, matching: find.byType(DesktopIcon)))
          .dx,
      26,
      reason: 'Swift disclosure chevrons lead the group label',
    );
    expect(
      tester
          .getTopLeft(
              find.descendant(of: fileGroup, matching: find.text('Files')))
          .dx,
      48,
      reason: 'Swift group labels follow the 14pt chevron and 8pt gap',
    );
    for (final page in [
      'Shared album',
      'File preview',
      'Help',
      'Service status',
    ]) {
      expect(sidebarText(page), findsNothing,
          reason: '$page should stay inside its collapsed Swift group');
    }
    expect(find.text('Search tools and pages'), findsOneWidget);

    // A selected route opens its category, and public navigation keeps the
    // shared sidebar and page header mounted while switching destinations.
    Future<void> openGroup(String group) async {
      final label = find.descendant(of: sidebar, matching: find.text(group));
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
    }

    await openGroup('Files');
    for (final page in ['Shared album', 'File preview']) {
      await tester.tap(find.byTooltip(page));
      await tester.pumpAndSettle();
      if (page == 'Shared album') {
        expect(find.text('Album'), findsOneWidget,
            reason: 'the shell owns the single page heading');
        expect(find.byTooltip('Back'), findsOneWidget);
      }
      expect(find.text('Search tools and pages'), findsOneWidget,
          reason: '$page should retain the shared sidebar');
      expect(
          tester
              .getSize(find.byKey(const ValueKey('desktop-page-header')))
              .height,
          48,
          reason: '$page should retain the shared native top bar');
      expect(find.byTooltip(page), findsOneWidget,
          reason: '$page should remain reachable in the shared sidebar');
      expect(sidebarText(page), findsOneWidget);
      final icon = find.descendant(
          of: find.byTooltip(page), matching: find.byType(DesktopIcon));
      expect(tester.getTopLeft(icon).dx, 26,
          reason: 'expanded Swift sidebar rows align to the shared 26pt inset');
    }
    await openGroup('Shortcuts');
    await tester.tap(find.byTooltip('Help'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Help'), findsOneWidget);
    expect(sidebarText('Help'), findsOneWidget);
    await openGroup('Servers');
    await tester.tap(find.byTooltip('Service status'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Service status'), findsOneWidget);
    expect(sidebarText('Service status'), findsOneWidget);
  });

  testWidgets('Windows header actions stay clear of native caption buttons',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 752);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});

    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(MaterialApp(
      theme: DesktopTheme.palettes['Obsidian']!.data
          .copyWith(platform: TargetPlatform.windows),
      home: WindowsWindowChrome(
        child: DesktopShell(
          'Obsidian',
          (key, value) {},
          preferences: preferences,
          visualReviewRoute: 'top-infra',
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final minimize =
        tester.getRect(find.byKey(const ValueKey('windows.window.minimize')));
    final header =
        tester.getRect(find.byKey(const ValueKey('desktop-page-header')));
    final more = tester.getRect(find.byTooltip('More options'));
    expect(header.right, 1080);
    expect(minimize.left, 1080 - 138);
    expect(more.right, lessThanOrEqualTo(minimize.left));
  });

  testWidgets('public deep-link review routes share the same sidebar shell',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 752);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    for (final route in ['shared-album', 'file-preview', 'help']) {
      await tester.pumpWidget(DesktopApp(preferences,
          key: ValueKey(route), visualReviewRoute: route));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopSidebar), findsOneWidget,
          reason: '$route must enter the common public navigation shell');
      expect(find.text('Sign in'), findsNothing);
      final sidebar = find.byType(DesktopSidebar);
      expect(find.descendant(of: sidebar, matching: find.text('Files')),
          findsOneWidget,
          reason: 'public routes must retain the Swift category headings');
      final visiblePages = switch (route) {
        'shared-album' || 'file-preview' => ['Shared album', 'File preview'],
        _ => ['Help'],
      };
      for (final label in visiblePages) {
        expect(find.descendant(of: sidebar, matching: find.text(label)),
            findsOneWidget,
            reason: '$label must stay available from $route');
      }
      for (final label in ['Help', 'Service status']) {
        if (visiblePages.contains(label)) continue;
        expect(find.descendant(of: sidebar, matching: find.text(label)),
            findsNothing,
            reason: '$label belongs to a collapsed category from $route');
      }
      if (route == 'help') expect(find.byType(HelpPane), findsOneWidget);
    }
  });

  testWidgets('public Explore Back returns to the standalone sign-in page',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Browse public tools'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSidebar), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSidebar), findsNothing);
    expect(find.byKey(const ValueKey('login-identifier')), findsOneWidget);
  });

  testWidgets('public page header uses the globe for language choices',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Browse public tools'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Language'), findsOneWidget);
    await tester.tap(find.byTooltip('Language'));
    await tester.pumpAndSettle();
    for (final locale in ['en', 'es', 'nb']) {
      expect(find.byKey(ValueKey('locale-flag-$locale')), findsOneWidget);
    }
    await tester.tap(find.text('Norsk'));
    await tester.pumpAndSettle();
    expect(find.text('Filer'), findsOneWidget);
    expect(find.text('Delt album'), findsNothing,
        reason: 'public routes stay in the collapsed Files category');
    await tester.tap(find.text('Filer'));
    await tester.pumpAndSettle();
    expect(find.text('Delt album'), findsOneWidget);
    expect(find.byType(DesktopSidebar), findsOneWidget,
        reason: 'changing language must keep the shared public sidebar');
  });

  testWidgets('Explore tiles use the raised native card surface',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Browse public tools'));
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate((widget) =>
          widget is Material &&
          widget.color == DesktopTheme.palettes['Obsidian']!.cardRaised),
      findsWidgets,
    );
  });

  testWidgets('narrow signed-out sidebar keeps public routes in More',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(680, 752);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Browse public tools'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Updates'), findsOneWidget);
    expect(find.byTooltip('More'), findsOneWidget);
    expect(find.byTooltip('Shared album'), findsNothing);
    expect(find.byTooltip('File preview'), findsNothing);
    expect(find.byTooltip('Help'), findsNothing);
    expect(find.byTooltip('Service status'), findsNothing);
    expect(find.byType(DesktopSidebar), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Files'), findsOneWidget);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('Shared album'), findsWidgets);
    expect(find.text('File preview'), findsWidgets);
  });

  testWidgets('Sign-in card stays in the visible signed-out layout',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 752);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byKey(const ValueKey('sign-in-card')));
    expect(card.width, 448);
    expect(card.top, greaterThan(0));
    expect(card.bottom, lessThan(752));
    final identifier = tester
        .widget<TextField>(find.byKey(const ValueKey('login-identifier')));
    expect(identifier.style?.fontSize, 10);
    expect(identifier.decoration?.hintStyle?.fontSize, 10);
    for (final tooltip in ['Create an account', 'Forgot password?']) {
      expect(tester.getSize(find.byTooltip(tooltip)), const Size(32, 32));
    }
  });

  testWidgets('Sign-up card stays in the visible signed-out layout',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 752);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Create an account'));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byKey(const ValueKey('signup-card')));
    expect(card.width, 448);
    expect(
        tester.widget<TextField>(find.byType(TextField).first).style?.fontSize,
        10);
    // Widget tests use different font metrics from the packaged native app;
    // exact card alignment is verified from the persisted platform captures.
    expect(card.top, greaterThan(0));
    expect(card.bottom, lessThan(752));
  });

  testWidgets('Recovery card stays in the visible signed-out layout',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 752);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Forgot password?'));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byKey(const ValueKey('recovery-card')));
    expect(card.width, 448);
    // Widget tests use different font metrics from the packaged native app;
    // exact card alignment is verified from the persisted platform captures.
    expect(card.top, greaterThan(0));
    expect(card.bottom, lessThan(752));
  });

  testWidgets('Signed-out Return advances and validates missing credentials',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    final identifier = find.byKey(const ValueKey('login-identifier'));
    final password = find.byKey(const ValueKey('login-password'));
    FocusNode inputFocus(Finder field) => tester
        .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)))
        .focusNode;
    expect(inputFocus(identifier).hasFocus, isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(inputFocus(password).hasFocus, isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final validation = find.text('Enter username and password.');
    expect(validation, findsOneWidget);
    expect(tester.getBottomLeft(validation).dy,
        lessThan(tester.getTopLeft(find.byTooltip('Create an account')).dy));
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with SSO'), findsOneWidget);
    expect(inputFocus(password).hasFocus, isTrue);
  });

  testWidgets('Recovery opens a standalone card and returns to sign-in',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('login-identifier')), 'demo');
    await tester.tap(find.byTooltip('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.text('Account recovery'), findsOneWidget);
    expect(find.text('Send code'), findsOneWidget);
    final sendCode = find.widgetWithText(OutlinedButton, 'Send code');
    expect(tester.getSize(sendCode).height, 40);
    expect(tester.getSize(sendCode).width, lessThan(150));
    expect(find.text('Hanasand'), findsNothing);
    expect(find.byKey(const ValueKey('login-password')), findsNothing);
    expect(find.widgetWithText(TextField, 'demo'), findsOneWidget);
    expect(
        tester.widget<TextField>(find.byType(TextField).first).style?.fontSize,
        10);
    final codeInput = find.byKey(const ValueKey('recovery-code'));
    expect(codeInput, findsOneWidget);
    expect(tester.widget<TextField>(codeInput).enabled, isTrue);
    final codeFocus = tester
        .widget<EditableText>(
            find.descendant(of: codeInput, matching: find.byType(EditableText)))
        .focusNode;
    expect(codeFocus.hasFocus, isTrue);
    await tester.tap(find.byTooltip('Sign in'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('login-password')), findsOneWidget);
    expect(find.widgetWithText(TextField, 'demo'), findsOneWidget);
    final username = find.byKey(const ValueKey('login-identifier'));
    final usernameEditor =
        find.descendant(of: username, matching: find.byType(EditableText));
    expect(
        tester.widget<EditableText>(usernameEditor).focusNode.hasFocus, isTrue);
  });

  testWidgets('Recovery completion returns the account to sign-in',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Forgot password?'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Account recovery')))
        .pop('restored-user');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'restored-user'), findsOneWidget);
    expect(
        find.text('Password reset. Sign in with the new one.'), findsOneWidget);
  });

  testWidgets('Create account opens the native compact signup card',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Create an account'), findsOneWidget);
    expect(find.byTooltip('Language'), findsNothing);
    expect(find.byTooltip('Browse public tools'), findsNothing);
    expect(find.text('Full name'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(
        find.text(
            'Use at least 16 characters with an uppercase letter, lowercase letter, number, and symbol.'),
        findsOneWidget);
    final signupFields = tester.widgetList<TextField>(find.byType(TextField));
    expect(signupFields, hasLength(4));
    final focusedSignup = signupFields.first.decoration!.focusedBorder!;
    expect(focusedSignup.borderSide.color, const Color(0xFF23769D));
    expect(focusedSignup.borderSide.width, 4);
    expect(signupFields.first.focusNode!.hasFocus, isTrue);
    for (final field in signupFields) {
      expect(tester.getSize(find.byWidget(field)).height, 48);
      expect(field.style?.fontSize, 10);
      expect(
          tester
              .getSize(find.descendant(
                  of: find.byWidget(field),
                  matching: find.byType(InputDecorator)))
              .height,
          48);
    }
    expect(find.byKey(const ValueKey('login-password')), findsNothing);
    final create = find.widgetWithText(OutlinedButton, 'Create account');
    expect(tester.getSize(create).height, 32);
    expect(tester.getSize(create).width, lessThan(448));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'new-user');
    await tester.enterText(fields.at(1), 'New User');
    await tester.enterText(fields.at(2), 'new-user@example.test');
    await tester.enterText(fields.at(3), 'StrongPassword42!');
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(create).onPressed, isNotNull);
    await tester.enterText(fields.at(0), 'admin');
    await tester.pumpAndSettle();
    expect(find.text('Reserved username.'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(create).onPressed, isNull);
    await tester.tap(find.byTooltip('Sign in'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('login-password')), findsOneWidget);
    final username = find.byKey(const ValueKey('login-identifier'));
    final usernameEditor =
        find.descendant(of: username, matching: find.byType(EditableText));
    expect(
        tester.widget<EditableText>(usernameEditor).focusNode.hasFocus, isTrue);
  });

  testWidgets('Sign out clears local state before remote confirmation',
      (tester) async {
    final fixture = LogoutFixture();
    DesktopSession? current = fixture;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (_, update) => Preferences('Light', (_, __) {},
                    current, (value) => update(() => current = value))))));
    await tester.tap(find.text('Log out'));
    await tester.pump();
    expect(current, isNull);
    expect(fixture.calls, 1);
    expect(find.text('demo'), findsNothing);
    fixture.pending.completeError(const SessionFailure(503));
    await tester.pumpAndSettle();
    expect(find.textContaining('Signed out locally'), findsOneWidget);
  });

  testWidgets('Language and theme update the shell without signing in',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(DesktopApp(prefs));
    await tester.pumpAndSettle();
    expect(find.text('Documents'), findsNothing);
    expect(find.text('Mail'), findsNothing);
    await tester.tap(find.byTooltip('Language'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('locale-flag-en')), findsOneWidget);
    expect(find.byKey(const ValueKey('locale-flag-es')), findsOneWidget);
    expect(find.byKey(const ValueKey('locale-flag-nb')), findsOneWidget);
    await tester.tap(find.text('Norsk'));
    await tester.pumpAndSettle();
    expect(find.text('Dokumenter'), findsNothing);
    await tester.tap(find.byTooltip('Tema: Obsidian'));
    await tester.pumpAndSettle();
    expect(prefs.getString('theme'), 'Graphite');
    await tester.tap(find.byTooltip('Tema: Graphite'));
    await tester.pumpAndSettle();
    expect(prefs.getString('theme'), 'Light');
    await tester.tap(find.byTooltip('Språk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ver herramientas públicas'));
    await tester.pumpAndSettle();
    expect(find.text('Archivos'), findsOneWidget);
    expect(find.text('Servidores'), findsOneWidget);
    await tester.tap(find.text('Archivos'));
    await tester.pumpAndSettle();
    expect(find.text('Álbum compartido'), findsOneWidget,
        reason: 'localized public routes remain inside their Swift category');
    expect(find.text('Buscar herramienta'), findsOneWidget);
    expect(prefs.getString('language'), 'es');
  });

  testWidgets('language menu review state opens the real signed-out popup',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester
        .pumpWidget(DesktopApp(prefs, visualReviewRoute: 'language-menu'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('locale-flag-en')), findsOneWidget);
    expect(find.byKey(const ValueKey('locale-flag-es')), findsOneWidget);
    expect(find.byKey(const ValueKey('locale-flag-nb')), findsOneWidget);
    await tester.tap(find.text('Norsk'));
    await tester.pumpAndSettle();
    expect(prefs.getString('language'), 'nb');
  });
}
