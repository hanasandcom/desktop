import 'package:flutter/services.dart';
import 'package:hanasand_desktop/documents/documents_pane.dart';
import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:hanasand_desktop/desktop_sidebar.dart';
import 'package:hanasand_desktop/mail/mail_pane.dart';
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
    routes.addAll(Destination.visualReviewRoutes.entries.where((entry) =>
        entry.key.startsWith('gallery-') ||
        entry.key.startsWith('mail-') ||
        entry.key.startsWith('contact') ||
        entry.key.startsWith('faq-') ||
        entry.key.startsWith('policy-')));

    for (final entry in routes) {
      await tester.pumpWidget(DesktopApp(preferences,
          key: ValueKey(entry.key), visualReviewRoute: entry.key));
      // Notes focuses its editor in the healthy empty state, which has a
      // native caret blink and intentionally never settles completely.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(DesktopSidebar), findsOneWidget,
          reason: '${entry.key} must open inside the desktop shell');
      if (entry.key == 'gallery-populated' || entry.key == 'gallery-oldest') {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final grid =
            tester.widget<CustomScrollView>(find.byType(CustomScrollView));
        final position = grid.controller!.position;
        expect(position.maxScrollExtent, greaterThan(1000));
        if (entry.key == 'gallery-oldest') {
          expect(position.extentAfter, lessThan(.5));
        } else {
          expect(position.pixels, 0);
        }
      }
      if (entry.key == 'mail-multiselect') {
        expect(find.byTooltip('Deselect message'), findsNWidgets(2));
        expect(find.byTooltip('Select message'), findsNothing);
        expect(find.byTooltip('Clear selection'), findsOneWidget);
      }
      if (entry.key == 'mail-search') {
        expect(find.byTooltip('Close search'), findsOneWidget);
        expect(find.text('Search mail'), findsOneWidget);
        expect(find.text('Welcome to Hanasand'), findsOneWidget);
      }
      if (entry.key == 'mail-selected') {
        expect(find.byTooltip('Deselect message'), findsOneWidget);
        expect(find.byTooltip('Select message'), findsOneWidget);
        expect(find.byTooltip('Clear selection'), findsOneWidget);
        expect(find.text('Inbox'), findsOneWidget);
      }
      final fixtureLabel = switch (entry.key) {
        'contact' ||
        'contact-ready' ||
        'contact-sending' ||
        'contact-error' ||
        'contact-received' =>
          'Contact us',
        'top-help' => 'What is a threat actor?',
        'faq-alerts' => 'What counts as a company exposure alert?',
        'faq-empty' => 'No matching answers',
        'policy-privacy' => 'Privacy policy',
        'policy-terms' => 'Terms of use',
        'policy-cookies' => 'Cookie policy',
        'policy-security' => 'Report a security issue',
        'top-mail' => 'Welcome to Hanasand',
        'mail-sent' => 'No messages',
        'mail-unread' => 'Welcome to Hanasand',
        'mail-starred' => 'No matching mail',
        'top-gallery' || 'gallery-recent' => 'No photos yet',
        'gallery-favorites' => 'No favorites yet',
        'gallery-images' => 'No images yet',
        'gallery-videos' => 'No videos yet',
        'gallery-trash' => 'Trash is empty',
        'gallery-search-empty' => 'No matching photos',
        'top-workspace' => 'Personal',
        'top-support' => 'No support conversations',
        'top-logs' => 'No events',
        _ => null,
      };
      if (fixtureLabel != null) {
        expect(
            entry.key == 'top-workspace'
                ? find.descendant(
                    of: find.byType(Workspaces),
                    matching: find.text(fixtureLabel))
                : find.text(fixtureLabel),
            findsOneWidget,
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
      expect(user.height, 54);
      expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('login-identifier')))
              .style
              ?.fontSize,
          9);
      expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('login-password')))
              .style
              ?.fontSize,
          9);
      expect(tester.getSize(userDecoration).height, 54);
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

  testWidgets(
      'Swift header divider stays inside 48pt when window controls change',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 752));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final inset in [28.0, 0.0, 28.0]) {
      await tester.pumpWidget(MaterialApp(
          home: DesktopShell('Obsidian', (_, __) {},
              visualReviewRoute: 'mail-selected', windowInset: inset)));
      await tester.pump(const Duration(milliseconds: 100));
      final header =
          tester.getRect(find.byKey(const ValueKey('desktop-page-header')));
      expect(header.top, inset);
      expect(header.height, 48);
      expect(tester.getTopLeft(find.byType(MailPane)).dy, header.bottom);
      expect(tester.getTopLeft(find.byType(DesktopSidebar)).dy, 0);
      final search = tester.getRect(find.descendant(
          of: find.byType(DesktopSidebar), matching: find.byType(TextField)));
      expect(search.top, inset + 56);
      expect(search.height, 32);
      expect(find.byTooltip('Deselect message'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('public destinations use the shared grouped signed-out sidebar',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 1200);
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
    for (final label in [
      'Chat',
      'Mail',
      'Images',
      'Infrastructure',
      'Workspace',
      'Updates',
    ]) {
      expect(sidebarText(label), findsOneWidget,
          reason: 'Swift keeps $label in the primary sidebar while signed out');
    }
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
    await tester.tap(find.byTooltip('Chat'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSidebar), findsNothing,
        reason: 'a protected destination returns to standalone sign in');
    expect(find.text('Sign in'), findsOneWidget);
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

  testWidgets(
      'history review scroll aligns the seventh conversation with the first row',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 752);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    double? firstTop;
    for (final route in ['top-chat', 'chat-history-scrolled']) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(DesktopApp(preferences,
          key: ValueKey(route), visualReviewRoute: route));
      await tester.pumpAndSettle();
      final first = find.text('List my VMs').hitTestable();
      if (route == 'top-chat') {
        firstTop = tester.getTopLeft(first).dy;
      } else {
        expect(first, findsNothing);
        expect(
            tester.getTopLeft(find.text('Check disk usage').hitTestable()).dy,
            closeTo(firstTop!, 1));
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Chat tools resize without changing the selected conversation',
      (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1080, 752);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(DesktopApp(await SharedPreferences.getInstance(),
        visualReviewRoute: 'chat-tools-expanded'));
    await t.pumpAndSettle();
    final panel = find.byKey(const ValueKey('chat-tools-panel'));
    expect(t.getSize(panel).width, 292);
    expect(find.text('Refresh runtime'), findsOneWidget);
    expect(find.text('0 models'), findsOneWidget);
    expect(find.text('No run yet'), findsOneWidget);
    await t.tap(find.byTooltip('Collapse to icons'));
    await t.pumpAndSettle();
    expect(t.getSize(panel).width, 62);
    expect(find.text('Refresh runtime'), findsNothing);
    expect(find.byTooltip('Browser'), findsOneWidget);
    await t.tap(find.byTooltip('Expand tools'));
    await t.pumpAndSettle();
    expect(t.getSize(panel).width, 292);
    expect(find.text('List my VMs'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Chat restores the native title and workspace shortcut',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance(),
        visualReviewRoute: 'top-chat'));
    await tester.pumpAndSettle();
    expect(find.text('Hanasand Desktop'), findsOneWidget);
    final button = find.byKey(const ValueKey('header-workspace'));
    expect(find.descendant(of: button, matching: find.text('Personal')),
        findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(Workspaces), findsNothing);
    final personal = find.byType(CheckedPopupMenuItem<String>);
    expect(
        tester.widget<CheckedPopupMenuItem<String>>(personal).checked, isTrue);
    expect(
        tester.widget<CheckedPopupMenuItem<String>>(personal).enabled, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(personal, findsNothing);
    expect(find.text('Hanasand Desktop'), findsOneWidget);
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
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Browse public tools'));
    await tester.pumpAndSettle();
    final sidebar = find.byType(DesktopSidebar);
    Finder sidebarText(String label) =>
        find.descendant(of: sidebar, matching: find.text(label));

    expect(find.byTooltip('Language'), findsOneWidget);
    await tester.tap(find.byTooltip('Language'));
    await tester.pumpAndSettle();
    for (final locale in ['en', 'es', 'nb']) {
      expect(find.byKey(ValueKey('locale-flag-$locale')), findsOneWidget);
    }
    await tester.tap(find.text('Norsk'));
    await tester.pumpAndSettle();
    expect(sidebarText('Filer'), findsOneWidget);
    expect(sidebarText('Delt album'), findsNothing,
        reason: 'public routes stay in the collapsed Files category');
    await tester.tap(sidebarText('Filer'));
    await tester.pumpAndSettle();
    expect(sidebarText('Delt album'), findsOneWidget);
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
    expect(find.text('Enter username and password.'), findsOneWidget);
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
      expect(tester.getSize(find.byWidget(field)).height, 54);
      expect(
          tester
              .getSize(find.descendant(
                  of: find.byWidget(field),
                  matching: find.byType(InputDecorator)))
              .height,
          54);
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

  testWidgets('Settings uses flag artwork on Windows and native flags on macOS',
      (tester) async {
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux
    ]) {
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData(platform: platform),
          home: Scaffold(
              body:
                  Preferences('Light', (_, __) {}, LogoutFixture(), (_) {}))));
      await tester.pumpAndSettle();
      for (final entry
          in const {'en': '🇬🇧', 'es': '🇪🇸', 'nb': '🇳🇴'}.entries) {
        final flag = find.byKey(ValueKey('locale-flag-${entry.key}'));
        expect(flag, findsOneWidget);
        if (platform == TargetPlatform.windows) {
          expect(find.descendant(of: flag, matching: find.byType(CustomPaint)),
              findsOneWidget);
          expect(tester.getSize(flag), const Size(18, 12));
        } else {
          expect(
              tester
                  .widget<Text>(find.descendant(
                      of: flag, matching: find.text(entry.value)))
                  .style
                  ?.fontSize,
              15);
        }
      }
    }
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
    expect(
        (tester.getCenter(find.text('Log out')).dy -
                tester.getCenter(find.text('Session active')).dy)
            .abs(),
        lessThan(14));
    await tester.tap(find.text('Log out'));
    await tester.pump();
    expect(current, isNull);
    expect(fixture.calls, 1);
    expect(find.text('demo'), findsNothing);
    fixture.pending.completeError(const SessionFailure(503));
    await tester.pumpAndSettle();
    expect(find.textContaining('Signed out locally'), findsOneWidget);
  });

  if (Platform.isMacOS) {
    testWidgets('Mac title bar receives the initial and switched palette',
        (tester) async {
      const channel = MethodChannel('com.hanasand.desktop/appearance');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      SharedPreferences.setMockInitialValues({'theme': 'Graphite'});
      await tester
          .pumpWidget(DesktopApp(await SharedPreferences.getInstance()));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'setWindowTheme');
      expect(calls.single.arguments, {'background': 0x101112, 'light': false});
      final toggle = find.byTooltip('Theme: Graphite');
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(calls.last.arguments, {'background': 0xe3e5e7, 'light': true});
    });
  }

  testWidgets('Language and theme update the shell without signing in',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
    final sidebar = find.byType(DesktopSidebar);
    Finder sidebarText(String label) =>
        find.descendant(of: sidebar, matching: find.text(label));
    expect(sidebarText('Archivos'), findsOneWidget);
    expect(sidebarText('Servidores'), findsOneWidget);
    await tester.tap(sidebarText('Archivos'));
    await tester.pumpAndSettle();
    expect(sidebarText('Álbum compartido'), findsOneWidget,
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
