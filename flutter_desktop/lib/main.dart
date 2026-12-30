import 'dart:async';
import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;
import 'capture/launch_capture.dart';
import 'auth/native_oauth.dart';
import 'gallery/linked_files.dart';
import 'public/articles.dart';
import 'public/support_pane.dart';
import 'public/guest_support_pane.dart';
import 'desktop_sidebar.dart';
import 'usage_analytics.dart';
import 'dashboard_overview.dart';
import 'ai_metrics.dart';
import 'rate_limits.dart';
import 'traffic.dart';
import 'organization_team.dart';
import 'organization_settings.dart';
import 'control.dart';
import 'desktop_style.dart';
import 'desktop_theme.dart';
import 'windows_window_chrome.dart';
import 'desktop_icon.dart';
import 'logs.dart';
import 'monitoring/cases.dart';
import 'monitoring/findings.dart';
import 'profile_ssh.dart';
import 'inventory/vm_console.dart';
import 'package:material_ui/material_ui.dart';
import 'package:app_links/app_links.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:url_launcher/url_launcher.dart';
import 'documents/documents_pane.dart';
import 'gallery/gallery_pane.dart';
import 'chat/chat_pane.dart';
import 'chat/chat_vm.dart';
import 'chat/chat_store.dart';
import 'chat/chat_data.dart';
import 'inventory/vm_inventory.dart';
import 'inventory/infrastructure_pane.dart';
import 'inventory/vm_services.dart';
import 'mail/mail_pane.dart';
import 'releases/updates.dart';
import 'session.dart';
import 'notes/notes_pane.dart';
import 'projects/projects_pane.dart';
import 'projects/repositories_pane.dart';
import 'public/status_pane.dart';
import 'public/api_pane.dart';
import 'public/help_pane.dart';
import 'public/activity.dart';

import 'destinations.dart';
export 'destinations.dart' show Destination;

part 'navigation.dart';
part 'settings_view.dart';
part 'sign_in_view.dart';
part 'recovery_view.dart';
part 'explore.dart';

const version = '0.1.178';
const languages = {'en': 'English', 'es': 'Español', 'nb': 'Norsk'};
const _visualReviewBuild = bool.fromEnvironment('HANASAND_VISUAL_REVIEW');
final palettes = DesktopTheme.palettes;

String? resolveVisualReviewRoute({
  required bool enabled,
  required Map<String, String> environment,
  required List<String> executableArguments,
}) {
  if (!enabled) return null;
  final fromEnvironment = environment['HANASAND_REVIEW_ROUTE'];
  if (fromEnvironment != null && fromEnvironment.isNotEmpty) {
    return fromEnvironment;
  }
  for (final argument in executableArguments) {
    const prefix = '--hanasand-review-route=';
    if (argument.startsWith(prefix)) return argument.substring(prefix.length);
  }
  return null;
}

String? resolveVisualReviewScrollLog(List<String> executableArguments) {
  const prefix = '--hanasand-review-scroll-log=';
  for (final argument in executableArguments) {
    if (argument.startsWith(prefix)) return argument.substring(prefix.length);
  }
  return null;
}

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  await DesktopIcon.prepare();
  final visualReviewRoute = resolveVisualReviewRoute(
    enabled: _visualReviewBuild,
    environment: Platform.environment,
    executableArguments: arguments,
  );
  final visualReviewScrollLog = _visualReviewBuild
      ? (Platform.environment['HANASAND_REVIEW_SCROLL_LOG'] ??
          resolveVisualReviewScrollLog(arguments) ??
          '${Directory.systemTemp.path}/hanasand-scroll-timings-$pid.log')
      : null;
  runApp(DesktopApp(await SharedPreferences.getInstance(),
      visualReviewRoute: visualReviewRoute,
      visualReviewScrollLog: visualReviewScrollLog));
}

class DesktopApp extends StatefulWidget {
  const DesktopApp(this.preferences,
      {super.key, this.visualReviewRoute, this.visualReviewScrollLog});
  final SharedPreferences preferences;
  final String? visualReviewRoute;
  final String? visualReviewScrollLog;
  @override
  State<DesktopApp> createState() => _DesktopAppState();
}

class _DesktopAppState extends State<DesktopApp> {
  late String language = widget.preferences.getString('language') ?? 'en';
  late String palette = widget.preferences.getString('theme') ?? 'Obsidian';
  void change(String key, String value) {
    setState(() {
      if (key == 'theme') {
        palette = value;
      } else {
        language = value;
      }
    });
    widget.preferences.setString(key, value);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Hanasand',
      builder: (context, child) {
        final chrome = WindowsWindowChrome(
          child: child ?? const SizedBox.shrink(),
        );
        return _visualReviewBuild
            ? _VisualReviewScrollProbe(
                child: chrome, logPath: widget.visualReviewScrollLog)
            : chrome;
      },
      locale: Locale(language),
      supportedLocales: languages.keys.map((code) => Locale(code)),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: (palettes[palette] ?? palettes.values.first).data,
      home: DesktopShell(palette, change,
          preferences: widget.preferences,
          visualReviewRoute: widget.visualReviewRoute),
    );
  }
}

/// Reports build and raster frame costs around native wheel input in review
/// builds. This stays out of normal app builds and does not alter scrolling.
class _VisualReviewScrollProbe extends StatefulWidget {
  const _VisualReviewScrollProbe({required this.child, this.logPath});

  final Widget child;
  final String? logPath;

  @override
  State<_VisualReviewScrollProbe> createState() =>
      _VisualReviewScrollProbeState();
}

class _VisualReviewScrollProbeState extends State<_VisualReviewScrollProbe> {
  final _buildUs = <int>[];
  final _rasterUs = <int>[];
  final _frameUs = <int>[];
  Timer? _idle;
  bool _recording = false;
  double? _viewportX;
  int? _firstFrameUs;
  var _pointerSignals = 0;
  var _scrollNotifications = 0;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    final logPath = widget.logPath;
    if (logPath != null && logPath.isNotEmpty) {
      try {
        File(logPath).writeAsStringSync('VISUAL_SCROLL_PROBE_READY\n',
            mode: FileMode.append, flush: true);
      } on FileSystemException catch (error) {
        stderr.writeln('Could not initialize review scroll timings: $error');
      }
    }
  }

  @override
  void dispose() {
    _idle?.cancel();
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification) {
      _scrollNotifications++;
      _markScrollActivity(notification.context?.findRenderObject());
    } else if (notification is ScrollEndNotification) {
      _scrollNotifications++;
      if (_recording) {
        _idle?.cancel();
        _idle = Timer(const Duration(milliseconds: 1200), _finish);
      }
    }
    return false;
  }

  void _markScrollActivity([RenderObject? renderObject]) {
    if (!_recording) {
      _recording = true;
      _viewportX = null;
      _firstFrameUs = null;
      // Release builds deliver timings in batches that can include startup.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_recording) return;
        _firstFrameUs = SchedulerBinding
            .instance.currentSystemFrameTimeStamp.inMicroseconds;
      });
      _buildUs.clear();
      _rasterUs.clear();
      _frameUs.clear();
    }
    if (_viewportX == null && renderObject is RenderBox) {
      _viewportX = renderObject.localToGlobal(Offset.zero).dx;
    }
    _idle?.cancel();
    _idle = Timer(const Duration(milliseconds: 1200), _finish);
  }

  void _onTimings(List<FrameTiming> timings) {
    final start = _firstFrameUs;
    if (!_recording || start == null) return;
    for (final timing in timings) {
      if (timing.timestampInMicroseconds(FramePhase.buildStart) < start) {
        continue;
      }
      _buildUs.add(timing.buildDuration.inMicroseconds);
      _rasterUs.add(timing.rasterDuration.inMicroseconds);
      _frameUs.add(timing.totalSpan.inMicroseconds);
    }
  }

  int _percentile(List<int> values, double percentile) {
    if (values.isEmpty) return 0;
    final sorted = List<int>.of(values)..sort();
    return sorted[((sorted.length - 1) * percentile).round()];
  }

  void _finish() {
    if (!_recording) return;
    _recording = false;
    final frameMax =
        _frameUs.isEmpty ? 0 : _frameUs.reduce((a, b) => a > b ? a : b);
    final summary = 'VISUAL_SCROLL_FRAME_TIMINGS frames=${_frameUs.length} '
        'pointer_signals=$_pointerSignals '
        'scroll_notifications=$_scrollNotifications '
        'viewport_x=${_viewportX?.toStringAsFixed(0) ?? 'unknown'} '
        'build_us_p50=${_percentile(_buildUs, .50)} '
        'build_us_p95=${_percentile(_buildUs, .95)} '
        'raster_us_p50=${_percentile(_rasterUs, .50)} '
        'raster_us_p95=${_percentile(_rasterUs, .95)} '
        'frame_us_p95=${_percentile(_frameUs, .95)} '
        'frame_us_max=$frameMax';
    _pointerSignals = 0;
    _scrollNotifications = 0;
    print(summary);
    final logPath = widget.logPath;
    if (logPath != null && logPath.isNotEmpty) {
      try {
        File(logPath).writeAsStringSync('$summary\n',
            mode: FileMode.append, flush: true);
      } on FileSystemException catch (error) {
        stderr.writeln('Could not write review scroll timings: $error');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerSignal: (_) {
          _pointerSignals++;
          _markScrollActivity();
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: widget.child,
        ),
      );
}

class DesktopShell extends StatefulWidget {
  const DesktopShell(this.palette, this.change,
      {super.key, this.preferences, this.visualReviewRoute});
  final SharedPreferences? preferences;
  final String? visualReviewRoute;
  final String palette;
  final void Function(String, String) change;
  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  LogFeed requestedFeed = LogFeed.search;
  FileIntent? pendingFile;
  void openLinkedFile(FileIntent intent) {
    final page = intent.album ? Destination.sharedAlbum : Destination.cdnFile;
    if (!available(page)) return;
    pendingFile = intent;
    select(page);
  }

  String? articleId;
  int articleRequest = 0;
  void openArticle(String id) {
    if (!available(Destination.articles)) return;
    articleId = id;
    articleRequest++;
    select(Destination.articles);
  }

  int feedRequest = 0;
  int hostRequest = 0;
  String? vmTargetID;
  int vmTargetRequest = 0;
  bool vmInventoryMode = false;
  // Swift's Sidebar starts with every secondary group collapsed, then reveals
  // the selected route's group. Keep that same initial navigation density.
  final collapsed = <String>{
    'tools',
    'files',
    'servers',
    'automation',
    'traffic',
    'monitoring',
    'logs',
    'intelligence',
    'security',
    'organization',
    'account',
    'administration',
    'shortcuts',
  };
  final selectedRow = GlobalKey();
  final shellFocus = FocusNode(debugLabel: "Desktop navigation");
  final sidebarQuery = TextEditingController();
  String get filter => sidebarQuery.text;
  late final VoidCallback stopListeningForCapture;
  bool browsingPublicPages = false;
  Destination? previousDestination;

  @override
  void initState() {
    super.initState();
    if (_visualReviewBuild &&
        const {'vm-inventory', 'vm-inventory-scrolled'}
            .contains(widget.visualReviewRoute)) {
      session = DesktopSession.visualReview();
      current = Destination.infra;
      visited.add(Destination.infra);
    }
    if (_visualReviewBuild &&
        const {'chat-vm-targets', 'chat-vm-targets-scrolled'}
            .contains(widget.visualReviewRoute)) {
      session = DesktopSession.visualReview();
      current = Destination.chat;
      visited.add(Destination.chat);
      final store = ChatStore.of(session!);
      store.selected = ChatThread('visual-review-vm-targets', 'List my VMs');
      if (widget.visualReviewRoute == 'chat-vm-targets-scrolled') {
        store.visualReviewTargetScrollOffset = 5 * 58;
      }
    }
    final reviewPage =
        Destination.visualReviewDestination(widget.visualReviewRoute);
    if (reviewPage != null) {
      // Route captures use the in-memory visual session only. It cannot read
      // or write a real account, while session-backed destinations still open
      // their normal signed-in layout.
      // The top-level matrix uses the same signed-in fixture as Swift.
      // Explicit public routes separately exercise the signed-out sidebar.
      browsingPublicPages = const {
        'shared-album',
        'file-preview',
        'help',
        'service-status',
      }.contains(widget.visualReviewRoute);
      if (browsingPublicPages) {
        session = null;
      } else {
        final reviewSession = DesktopSession.visualReview(
            history: widget.visualReviewRoute == 'history-wheel',
            subscription: const {
              'subscription-active',
              'subscription-analytics',
              'subscription-weekly',
            }.contains(widget.visualReviewRoute));
        session = switch (reviewPage) {
          Destination.logs => reviewSession.forOrganization(logsOrganization),
          Destination.team ||
          Destination.orgSettings =>
            reviewSession.forOrganization('visual-review-org'),
          _ => reviewSession,
        };
      }
      current = reviewPage;
      visited.add(reviewPage);
    }
    for (final group in _groups.entries) {
      if (group.value.contains(current)) collapsed.remove(group.key);
    }
    if (widget.visualReviewRoute == 'sidebar-search-empty')
      sidebarQuery.text = 'zzyzx';
    if (widget.visualReviewRoute == 'sidebar-search-mail')
      sidebarQuery.text = 'mail';
    if (const {'sidebar-wheel', 'sidebar-help-wheel'}
        .contains(widget.visualReviewRoute)) {
      // The native wheel check must scroll real sidebar content at every
      // viewport size. Expanding the review fixture makes the list overflow;
      // ordinary launches retain the user's normal disclosure state.
      collapsed.clear();
    }
    stopListeningForCapture = listenForGlobalCapture(context, () => session);
  }

  @override
  void dispose() {
    stopListeningForCapture();
    shellFocus.dispose();
    sidebarQuery.dispose();
    super.dispose();
  }

  void reveal(Destination next) {
    for (final group in _groups.entries) {
      if (group.value.contains(next)) collapsed.remove(group.key);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || current != next) return;
      final row = selectedRow.currentContext;
      if (row == null) return;
      final scroll = Scrollable.maybeOf(row);
      if (scroll == null) return;
      final box = row.findRenderObject() as RenderBox;
      final viewport = scroll.context.findRenderObject() as RenderBox;
      final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (y < 0 || y + box.size.height > viewport.size.height) {
        Scrollable.ensureVisible(row, alignment: y < 0 ? 0 : 1);
      }
    });
  }

  Destination current = Destination.settings;
  Map<String, dynamic>? mailTarget;

  void openMail(Map<String, dynamic> target) {
    if (session == null) return;
    mailTarget = Map.unmodifiable(target);
    select(Destination.mail);
  }

  void openVMFromChat(String id) {
    vmTargetID = id;
    vmTargetRequest++;
    select(Destination.infra, showVmInventory: true);
  }

  DesktopSession? session;
  bool wide = true, showHistory = true;
  final visited = {Destination.settings};
  bool available(Destination page) =>
      (!page.requiresSession ||
          session != null ||
          (page == Destination.explore && browsingPublicPages)) &&
      ((page != Destination.team && page != Destination.orgSettings) ||
          (session!.organization.isNotEmpty &&
              session!.organization != 'personal')) &&
      (page != Destination.logs || session?.organization == logsOrganization);
  void select(Destination next, {bool showVmInventory = false}) => setState(() {
        if (!available(next)) return;
        vmInventoryMode = next == Destination.infra && showVmInventory;
        // A public deep link can arrive while the app is still showing the
        // standalone sign-in card. Move into the shared public shell before
        // selecting it so albums, file previews, Help, and status all retain
        // the same sidebar and top navigation as ordinary public browsing.
        if (session == null &&
            !next.requiresSession &&
            next != Destination.settings) {
          browsingPublicPages = true;
        }
        if (next == Destination.chat) {
          showHistory = true;
          sidebarQuery.clear();
        }
        if (!Destination.matches([next], filter).contains(next))
          sidebarQuery.clear();
        if (next != current) previousDestination = current;
        reveal(next);
        visited.add(next);
        current = next;
      });

  void backFromExplore() {
    if (session == null) {
      setState(() {
        browsingPublicPages = false;
        current = Destination.settings;
      });
      return;
    }
    select(previousDestination ?? Destination.chat);
  }

  Future<void> signOutFromShell() async {
    final currentSession = session;
    if (currentSession == null) return;
    authenticate(null);
    try {
      await currentSession.logout().timeout(const Duration(seconds: 15));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(context.tr(
          'Signed out locally. Server logout could not be confirmed.',
          'Logget ut lokalt. Utlogging på serveren kunne ikke bekreftes.',
          'Sesión cerrada localmente. No se pudo confirmar el cierre en el servidor.',
        )),
      ));
    }
  }

  void authenticate(DesktopSession? value) {
    if (session != null) ChatPane.endSession(session!);
    setState(() {
      sidebarQuery.clear();
      showHistory = true;
      requestedFeed = LogFeed.search;
      hostRequest = 0;
      mailTarget = null;
      pendingFile = null;
      session = value;
      browsingPublicPages = false;
      visited.removeWhere(
          (page) => page.requiresSession || page == Destination.support);
      current = value == null ? Destination.settings : Destination.chat;
      visited.add(current);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = session;
    if (s == null && !browsingPublicPages) {
      final mac = Theme.of(context).platform == TargetPlatform.macOS;
      return CallbackShortcuts(
        bindings: {
          if (supportsCapture)
            SingleActivator(LogicalKeyboardKey.keyS,
                    meta: mac,
                    control: !mac,
                    shift: true,
                    includeRepeats: false):
                () => launchCapture(context, () => session),
        },
        child: Scaffold(
          body: Preferences(widget.palette, widget.change, null, authenticate,
              signInPage: true,
              reviewLanguageMenu: widget.visualReviewRoute == 'language-menu',
              visualReviewRoute: widget.visualReviewRoute, onBrowse: () {
            setState(() {
              browsingPublicPages = true;
            });
            // Like Swift, selecting a route opens its category while other
            // sidebar groups stay collapsed. Public routes remain available
            // through their group, Explore, and sidebar search.
            select(Destination.explore);
          }),
        ),
      );
    }
    final labels = {
      for (final page in Destination.values)
        if (available(page)) page: (page.icon, page.title(context)),
    };
    final colors = Theme.of(context).colorScheme;
    // The Swift sidebar stays expanded until its own toggle is used; width is
    // not an automatic collapse signal. Keep the compact mode reachable below
    // 700 logical points where the content pane would otherwise be unusable.
    final expanded = wide && MediaQuery.sizeOf(context).width >= 700;
    final style = DesktopTheme.of(context);
    final scope = (s?.userId, s?.organization);
    Widget sidebarToggle() => IconButton(
        constraints: BoxConstraints.tightFor(
            width: expanded ? 28 : 36, height: expanded ? 28 : 36),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: Size.zero,
            visualDensity: VisualDensity.standard),
        icon: DesktopIcon(Icons.view_sidebar_outlined,
            style: expanded ? SymbolStyle.standard : SymbolStyle.expand,
            size: 18,
            color: style.textSecondary),
        tooltip: context.tr('Sidebar', 'Sidepanel', 'Barra lateral'),
        onPressed: () => setState(() => wide = !wide));
    Widget destination(Destination page) {
      final item = labels[page]!;
      final account = page == Destination.settings;
      final selected = current == page;
      return Padding(
          key: selected && !account ? selectedRow : null,
          padding: EdgeInsets.symmetric(
              horizontal: expanded ? 16 : 8, vertical: 1.5),
          child: Tooltip(
              message: item.$2,
              child: SidebarAction(
                  selected: selected,
                  onTap: () => select(page),
                  child: SizedBox(
                      height: 30,
                      child: Row(
                          mainAxisAlignment: expanded
                              ? MainAxisAlignment.start
                              : MainAxisAlignment.center,
                          children: [
                            if (expanded) const SizedBox(width: 10),
                            DesktopIcon(item.$1,
                                style: selected
                                    ? SymbolStyle.selected
                                    : SymbolStyle.sidebar,
                                size: 18,
                                color: selected && !account
                                    ? colors.primary
                                    : style.textSecondary),
                            if (expanded) ...[
                              const SizedBox(width: 10),
                              Expanded(
                                  child: Text(item.$2,
                                      style: TextStyle(
                                          fontSize: 13,
                                          letterSpacing: 0,
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                          color: selected
                                              ? style.text
                                              : style.textMuted),
                                      overflow: TextOverflow.ellipsis)),
                            ]
                          ])))));
    }

    List<WidgetBuilder> navigationRows() {
      // Keep the navigation data eager but defer widget creation to the
      // ListView's visible item range. Building Destination rows here caused
      // every sidebar row (including menus and semantics wrappers) to be
      // recreated on each shell rebuild before the scrollable could lazily
      // lay them out.
      WidgetBuilder row(Destination page) => (_) => destination(page);
      final items = Destination.matches(labels.keys, expanded ? filter : '')
        ..remove(Destination.settings);
      if (session == null && browsingPublicPages && filter.trim().isEmpty) {
        // The signed-out Swift shell exposes its public destinations directly
        // in the sidebar. Keep this list flat and ordered like that shell;
        // Explore remains the page opened by the sign-in card's browse action.
        const publicSidebarOrder = [
          Destination.sharedAlbum,
          Destination.cdnFile,
          Destination.updates,
          Destination.projects,
          Destination.support,
          Destination.documents,
          Destination.articles,
          Destination.help,
          Destination.activity,
          Destination.apiReference,
          Destination.status,
        ];
        return publicSidebarOrder
            .where(items.contains)
            .map(row)
            .toList(growable: false);
      }
      // These routes are public but aren't ordinary authenticated sidebar
      // rows. Keep their public-shell entries above and leave them reachable
      // through Explore and incoming links for signed-in sessions.
      items
        ..remove(Destination.sharedAlbum)
        ..remove(Destination.cdnFile)
        ..remove(Destination.help);
      // Remaining destinations follow SidebarCatalog before and after
      // sign-in. Search results remain flat so a matching route is immediate.
      if (expanded && filter.trim().isNotEmpty) {
        if (items.isEmpty) {
          return [
            (context) => Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: Text(
                      context.tr(
                          'No matching tools',
                          'Ingen samsvarende verktøy',
                          'No hay herramientas coincidentes'),
                      style:
                          TextStyle(fontSize: 13, color: style.textSecondary)),
                )
          ];
        }
        return items.map(row).toList();
      }
      final groups = {
        for (final entry in _groups.entries)
          entry.key: (_groupName(context, entry.key), entry.value)
      };
      const primary = [
        Destination.chat,
        Destination.mail,
        Destination.gallery,
        Destination.infra,
        Destination.workspace,
        Destination.updates,
      ];
      final grouped = groups.values.expand((group) => group.$2).toSet();
      if (!expanded) {
        return [
          for (final page in primary.where(items.contains)) row(page),
          if (items.contains(current) && !primary.contains(current))
            row(current),
          if (groups.values.any((group) => group.$2.any(items.contains)))
            (_) => MenuAnchor(
                  menuChildren: [
                    for (final entry in groups.entries)
                      if (entry.value.$2.any(items.contains))
                        SubmenuButton(
                          menuChildren: [
                            for (final page
                                in entry.value.$2.where(items.contains))
                              MenuItemButton(
                                onPressed: () => select(page),
                                child: Row(children: [
                                  DesktopIcon(labels[page]!.$1,
                                      size: 16, color: style.textSecondary),
                                  const SizedBox(width: 9),
                                  Text(labels[page]!.$2),
                                ]),
                              ),
                          ],
                          child: Text(entry.value.$1),
                        ),
                  ],
                  builder: (context, controller, _) => IconButton(
                    tooltip: context.tr('More', 'Mer', 'Más'),
                    icon: DesktopIcon(Icons.more_horiz,
                        size: 18, color: style.textSecondary),
                    onPressed: () => controller.isOpen
                        ? controller.close()
                        : controller.open(),
                  ),
                ),
        ];
      }
      return [
        for (final page in primary.where(items.contains)) row(page),
        for (final page in items
            .where((p) => !primary.contains(p) && !grouped.contains(p))) ...[
          row(page)
        ],
        for (final entry in groups.entries)
          if (entry.value.$2.any(items.contains)) ...[
            (_) => Semantics(
                button: true,
                label: entry.value.$1,
                value: context.tr(
                    collapsed.contains(entry.key) ? 'Expand' : 'Collapse',
                    collapsed.contains(entry.key) ? 'Vis' : 'Skjul',
                    collapsed.contains(entry.key) ? 'Expandir' : 'Contraer'),
                child: Tooltip(
                    message: context.tr(
                        collapsed.contains(entry.key) ? 'Expand' : 'Collapse',
                        collapsed.contains(entry.key) ? 'Vis' : 'Skjul',
                        collapsed.contains(entry.key)
                            ? 'Expandir'
                            : 'Contraer'),
                    child: SidebarAction(
                        onTap: () => setState(() {
                              if (!collapsed.remove(entry.key))
                                collapsed.add(entry.key);
                            }),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1.5),
                            child: SizedBox(
                                height: 25,
                                child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 26),
                                    child: Row(
                                        key: ValueKey(
                                            'sidebar-group-${entry.key}'),
                                        children: [
                                          DesktopIcon(
                                              collapsed.contains(entry.key)
                                                  ? Icons.chevron_right
                                                  : Icons.expand_more,
                                              size: 14,
                                              style: SymbolStyle.disclosure,
                                              color: collapsed.contains(
                                                          entry.key) &&
                                                      entry.value.$2
                                                          .contains(current)
                                                  ? style.accent
                                                  : style.textSecondary),
                                          const SizedBox(width: 8),
                                          Expanded(
                                              child: Text(entry.value.$1,
                                                  style: DesktopStyle.label.copyWith(
                                                      fontSize: 12,
                                                      color: collapsed.contains(
                                                                  entry.key) &&
                                                              entry.value.$2
                                                                  .contains(
                                                                      current)
                                                          ? style.accent
                                                          : style.textSecondary,
                                                      fontWeight:
                                                          FontWeight.w500))),
                                        ]))))))),
            if (!collapsed.contains(entry.key))
              for (final page in entry.value.$2.where(items.contains)) row(page)
          ]
      ];
    }

    void shortcut() {
      if (ModalRoute.isCurrentOf(context) != true) return;
      showDialog<void>(
          context: context,
          barrierColor: colors.surface.withValues(alpha: .94),
          builder: (dialogContext) => Dialog(
              backgroundColor: colors.surfaceContainerLow,
              child: SizedBox(
                  width: 720,
                  height: 540,
                  child: CommandPalette(
                      labels: labels,
                      openFile: (intent) {
                        Navigator.pop(dialogContext);
                        if (s == session) openLinkedFile(intent);
                      },
                      openArticle: (id) {
                        Navigator.pop(dialogContext);
                        openArticle(id);
                      },
                      openHosts: () {
                        Navigator.pop(dialogContext);
                        if (s == null ||
                            s != session ||
                            !available(Destination.infra)) return;
                        hostRequest++;
                        select(Destination.infra, showVmInventory: true);
                      },
                      openVMs: () {
                        Navigator.pop(dialogContext);
                        if (s == null ||
                            s != session ||
                            !available(Destination.infra)) return;
                        select(Destination.infra, showVmInventory: true);
                      },
                      openLogs: (feed) {
                        Navigator.pop(dialogContext);
                        if (s != session || !available(Destination.logs))
                          return;
                        requestedFeed = feed;
                        feedRequest++;
                        select(Destination.logs);
                      },
                      openMail: (target) {
                        Navigator.pop(dialogContext);
                        if (s == session) openMail(target);
                      },
                      session: s,
                      select: (page) {
                        Navigator.pop(dialogContext);
                        select(page);
                      }))));
    }

    final mac = Theme.of(context).platform == TargetPlatform.macOS;
    return CallbackShortcuts(
        bindings: {
          for (final item in _navigationKeys.entries)
            if (labels.containsKey(item.key))
              SingleActivator(item.value,
                  meta: mac,
                  control: !mac,
                  alt: true,
                  includeRepeats: false): () {
                if (ModalRoute.isCurrentOf(context) != true ||
                    !available(item.key)) return;
                shellFocus.requestFocus();
                select(item.key);
              },
          if (supportsCapture)
            SingleActivator(LogicalKeyboardKey.keyS,
                meta: mac,
                shift: true,
                control: !mac): () => launchCapture(context, () => session),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): shortcut,
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              shortcut,
        },
        child: Focus(
            focusNode: shellFocus,
            autofocus: true,
            child: Scaffold(
                body: SafeArea(
                    child: Row(children: [
              DesktopSidebar(
                  expanded: expanded,
                  initialWidth: widget.preferences
                          ?.getDouble(DesktopSidebar.storageKey) ??
                      260,
                  save: (value) => widget.preferences
                      ?.setDouble(DesktopSidebar.storageKey, value),
                  child: Column(children: [
                    Padding(
                        padding: EdgeInsets.fromLTRB(
                            expanded ? 18 : 20, 16, expanded ? 18 : 20, 12),
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Image.asset('assets/hanasand-logo.png',
                                  width: 28,
                                  height: 28,
                                  excludeFromSemantics: true),
                              if (expanded) ...[
                                const SizedBox(width: 12),
                                Expanded(
                                    child: Text('Hanasand',
                                        style: TextStyle(
                                            color: style.text,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 15,
                                            letterSpacing: 0))),
                                if (supportsCapture)
                                  IconButton(
                                    tooltip: mac
                                        ? 'Capture screenshot (⇧⌘S)'
                                        : 'Capture screenshot (Ctrl+Shift+S)',
                                    icon: const DesktopIcon(
                                        Icons.screenshot_monitor,
                                        size: 16),
                                    onPressed: () =>
                                        launchCapture(context, () => session),
                                  ),
                                sidebarToggle(),
                              ]
                            ])),
                    if (!expanded)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: sidebarToggle()),
                    if (current == Destination.chat && s != null)
                      _ChatTabs(
                          expanded: expanded,
                          history: showHistory,
                          home: () => setState(() => showHistory = false),
                          chats: () {
                            if (expanded) {
                              setState(() => showHistory = true);
                              return;
                            }
                            showDialog<void>(
                                context: context,
                                builder: (ctx) => Dialog(
                                    child: SizedBox(
                                        width: 340,
                                        height: 500,
                                        child: ChatHistory(
                                            session: s,
                                            showNew: true,
                                            onOpen: () =>
                                                Navigator.pop(ctx)))));
                          }),
                    if (expanded &&
                        !(s != null &&
                            current == Destination.chat &&
                            showHistory))
                      Padding(
                          padding: const EdgeInsets.fromLTRB(16, 7, 16, 4),
                          child: SizedBox(
                              height: 32,
                              child: CallbackShortcuts(
                                  bindings: {
                                    const SingleActivator(
                                        LogicalKeyboardKey.escape): () {
                                      setState(sidebarQuery.clear);
                                      shellFocus.requestFocus();
                                    }
                                  },
                                  child: TextField(
                                      key: ValueKey(scope),
                                      onSubmitted: (query) {
                                        if (query.trim().isEmpty) return;
                                        final matches = Destination.matches(
                                            labels.keys, query)
                                          ..remove(Destination.settings);
                                        if (matches.isEmpty) return;
                                        sidebarQuery.clear();
                                        shellFocus.requestFocus();
                                        final id = Destination.articleID(query);
                                        if (matches.first ==
                                                Destination.articles &&
                                            id != null) {
                                          openArticle(id);
                                          return;
                                        }
                                        select(matches.first);
                                      },
                                      style: DesktopStyle.label
                                          .copyWith(fontSize: 12),
                                      controller: sidebarQuery,
                                      onChanged: (_) => setState(() {}),
                                      decoration: DesktopStyle(context)
                                          .search(context.tr(
                                              'Search tools and pages',
                                              'Søk i verktøy og sider',
                                              'Buscar herramientas y páginas'))
                                          .copyWith(
                                              hintStyle: DesktopStyle.label
                                                  .copyWith(
                                                      fontSize: 12,
                                                      color: style.textSoft),
                                              prefixIcon: Center(
                                                  child: DesktopIcon(Icons.search,
                                                      size: 15,
                                                      color: style.textSoft)),
                                              prefixIconConstraints:
                                                  const BoxConstraints.tightFor(
                                                      width: 26, height: 30),
                                              suffixIcon: filter.isEmpty
                                                  ? null
                                                  : IconButton(
                                                      tooltip: context.tr(
                                                          'Clear search',
                                                          'Tøm søk',
                                                          'Borrar búsqueda'),
                                                      padding: EdgeInsets.zero,
                                                      icon: DesktopIcon(
                                                          Icons.clear,
                                                          size: 14,
                                                          color: style
                                                              .textSecondary),
                                                      onPressed: () => setState(
                                                          sidebarQuery.clear),
                                                    ),
                                              suffixIconConstraints:
                                                  const BoxConstraints.tightFor(width: 30, height: 30),
                                              filled: true,
                                              fillColor: style.surface,
                                              enabledBorder: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: DesktopStyle.radius)))))),
                    Expanded(
                        child: current == Destination.chat &&
                                expanded &&
                                showHistory &&
                                s != null
                            ? Material(
                                color: Colors.transparent,
                                child: ChatHistory(
                                    key: ValueKey(scope),
                                    session: s,
                                    showNew: true))
                            : Builder(builder: (context) {
                                final rows = navigationRows();
                                return SidebarTooltips(
                                    child: ListView.builder(
                                  padding: EdgeInsets.zero,
                                  // Use Flutter's standard desktop lookahead
                                  // so fast wheel/trackpad movement has rows
                                  // ready before they enter the sidebar.
                                  scrollCacheExtent:
                                      ScrollCacheExtent.pixels(250),
                                  itemCount: rows.length,
                                  itemBuilder: (context, index) =>
                                      rows[index](context),
                                ));
                              })),
                    Divider(
                        height: 1,
                        thickness: 1,
                        indent: 16,
                        endIndent: 16,
                        color: style.divider),
                    if (s != null)
                      _SidebarAccount(
                          key: ObjectKey(s),
                          session: s,
                          expanded: expanded,
                          selected: current == Destination.settings,
                          open: () => select(Destination.settings))
                    else
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: destination(Destination.settings)),
                  ])),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    if (current != Destination.chat) ...[
                      Container(
                        key: const ValueKey('desktop-page-header'),
                        height: 48,
                        color: style.commandBar,
                        padding: EdgeInsets.only(
                          left: 16,
                          right: Theme.of(context).platform ==
                                  TargetPlatform.windows
                              ? 138
                              : 16,
                        ),
                        child: Row(
                          children: [
                            Text(
                              current == Destination.sharedAlbum
                                  ? context.tr('Album', 'Album', 'Álbum')
                                  : labels[current]!.$2,
                              style: DesktopStyle.label.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            if (current == Destination.settings && s != null)
                              IconButton(
                                tooltip: context.tr(
                                  'SSH keys',
                                  'SSH-nøkler',
                                  'Claves SSH',
                                ),
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (ctx) => Dialog(
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 560),
                                      child: SingleChildScrollView(
                                        child: ProfileSsh(
                                          key: ObjectKey(s),
                                          session: s,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                icon: const DesktopIcon(
                                  Icons.key_outlined,
                                  size: 16,
                                ),
                              ),
                            MenuAnchor(
                              menuChildren: [
                                for (final language in languages.entries)
                                  MenuItemButton(
                                    onPressed: () =>
                                        widget.change('language', language.key),
                                    leadingIcon: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _LocaleFlag(language.key),
                                        const SizedBox(width: 8),
                                        language.key ==
                                                Localizations.localeOf(context)
                                                    .languageCode
                                            ? const DesktopIcon(Icons.check,
                                                size: 14)
                                            : const SizedBox(width: 14),
                                      ],
                                    ),
                                    child: Text(language.value),
                                  ),
                              ],
                              builder: (context, controller, _) => IconButton(
                                tooltip:
                                    context.tr('Language', 'Språk', 'Idioma'),
                                onPressed: () => controller.isOpen
                                    ? controller.close()
                                    : controller.open(),
                                icon: const DesktopIcon(Icons.public, size: 17),
                              ),
                            ),
                            MenuAnchor(
                              menuChildren: [
                                MenuItemButton(
                                  onPressed: () => select(Destination.settings),
                                  child: Row(
                                    children: [
                                      DesktopIcon(Destination.settings.icon,
                                          size: 16, color: style.textSecondary),
                                      const SizedBox(width: 8),
                                      Text(Destination.settings.title(context)),
                                    ],
                                  ),
                                ),
                                if (s != null)
                                  MenuItemButton(
                                    onPressed: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            UsageAnalytics(session: s),
                                      ),
                                    ),
                                    child: Text(context.tr('Usage analytics',
                                        'Bruksanalyse', 'Análisis de uso')),
                                  ),
                                if (s != null)
                                  MenuItemButton(
                                    onPressed: signOutFromShell,
                                    leadingIcon: const DesktopIcon(Icons.logout,
                                        size: 16),
                                    child: Text(context.tr('Sign out',
                                        'Logg ut', 'Cerrar sesión')),
                                  ),
                              ],
                              builder: (context, controller, _) => IconButton(
                                style: IconButton.styleFrom(
                                  backgroundColor: style.card,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                                tooltip: context.tr(
                                  'More options',
                                  'Flere valg',
                                  'Más opciones',
                                ),
                                onPressed: () => controller.isOpen
                                    ? controller.close()
                                    : controller.open(),
                                icon: const DesktopIcon(Icons.more_horiz,
                                    size: 18),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(height: 1, color: style.divider),
                    ],
                    Expanded(
                        child: IndexedStack(
                            index: current.index,
                            sizing: StackFit.expand,
                            children: [
                          for (final page in Destination.values)
                            TickerMode(
                                enabled: current == page,
                                child: !visited.contains(page)
                                    ? const SizedBox.shrink()
                                    : switch (page) {
                                        Destination.subscription =>
                                          UsageAnalytics(
                                              key: ValueKey(scope),
                                              session: s!,
                                              subscription: const {
                                                'top-subscription',
                                                'subscription-active',
                                              }.contains(
                                                  widget.visualReviewRoute),
                                              initialView: switch (
                                                widget.visualReviewRoute) {
                                                'subscription-analytics' =>
                                                  'analytics',
                                                'subscription-weekly' =>
                                                  'weekly',
                                                _ => 'overview',
                                              }),
                                        Destination.overview =>
                                          DashboardOverviewPane(
                                              key: ValueKey(scope),
                                              session: s!,
                                              openCases: () =>
                                                  select(Destination.findings)),
                                        Destination.aiMetrics => AiMetricsPane(
                                            key: ValueKey(scope), session: s!),
                                        Destination.rateLimits => RateLimitsPane(
                                            key: ValueKey(scope), session: s!),
                                        Destination.traffic => TrafficPane(
                                            key: ValueKey(scope),
                                            session: s!,
                                            deferInitialLoad:
                                                widget.visualReviewRoute ==
                                                    'top-traffic'),
                                        Destination.orgSettings =>
                                          OrganizationSettings(
                                              key: ValueKey(scope),
                                              session: s!),
                                        Destination.team => OrganizationTeam(
                                            key: ValueKey(scope), session: s!),
                                        Destination.control => ControlPane(
                                            preferences: widget.preferences,
                                            historyKey: s == null
                                                ? null
                                                : "control.history.${Uri.encodeComponent(s.userId)}/${Uri.encodeComponent(s.organization)}",
                                            key: ValueKey(scope),
                                            allowed: labels.keys.toSet(),
                                            open: select),
                                        Destination.explore => _Explore(
                                            labels.keys.toSet(), select,
                                            back: backFromExplore),
                                        Destination.chat => ChatPane(
                                            inlineHistory: false,
                                            destinations: labels.keys.toSet(),
                                            navigate: select,
                                            openMail: openMail,
                                            openVm: openVMFromChat,
                                            key: ValueKey(scope),
                                            session: s!,
                                            active: current == page),
                                        Destination.support => s == null
                                            ? const GuestSupportPane()
                                            : SupportPane(
                                                key: ValueKey(scope),
                                                session: s,
                                                live: s.isVisualReview
                                                    ? null
                                                    : s.openSupportSocket),
                                        Destination.notes => NotesPane(
                                            key: ValueKey(scope), session: s!),
                                        Destination.sharedAlbum => LinkedFiles(
                                            key: ObjectKey(
                                                pendingFile?.album == true
                                                    ? pendingFile
                                                    : null),
                                            album: true,
                                            intent: pendingFile?.album == true
                                                ? pendingFile
                                                : null,
                                            onBack: () => select(
                                                previousDestination ??
                                                    Destination.explore)),
                                        Destination.cdnFile => LinkedFiles(
                                            key: ObjectKey(
                                                pendingFile?.album == false
                                                    ? pendingFile
                                                    : s),
                                            album: false,
                                            session: s,
                                            intent: pendingFile?.album == false
                                                ? pendingFile
                                                : null,
                                            onBack: () => select(
                                                previousDestination ??
                                                    Destination.explore)),
                                        Destination.gallery => GalleryPane(
                                            reviewRoute:
                                                widget.visualReviewRoute,
                                            preferences: widget.preferences,
                                            key: ValueKey(scope),
                                            session: s!,
                                            reviewScrollToOlder:
                                                widget.visualReviewRoute ==
                                                    'gallery-scrolled'),
                                        Destination.workspace => Workspaces(
                                            key: ValueKey(scope),
                                            session: s!,
                                            onChange: authenticate),
                                        Destination.settings => Preferences(
                                            widget.palette,
                                            widget.change,
                                            s,
                                            authenticate,
                                            onSignIn: () => setState(() =>
                                                browsingPublicPages = false)),
                                        Destination.articles => ArticlesPane(
                                            key: ValueKey(articleRequest),
                                            articleId: articleId),
                                        Destination.help => const HelpPane(),
                                        Destination.activity =>
                                          const ActivityPane(),
                                        Destination.apiReference =>
                                          const ApiPane(),
                                        Destination.status => const Services(),
                                        Destination.updates =>
                                          const Updates(version: version),
                                        Destination.repositories =>
                                          RepositoriesPane(
                                              key: ValueKey(scope),
                                              session: s!),
                                        Destination.projects =>
                                          const ProjectsPane(),
                                        Destination.documents =>
                                          const DocumentsPane(),
                                        Destination.mail => KeyedSubtree(
                                            key: ValueKey(scope),
                                            child: MailPane(
                                                session: s!,
                                                target: mailTarget)),
                                        Destination.logs => LogPane(
                                            key: ValueKey((scope, feedRequest)),
                                            initialFeed: requestedFeed,
                                            session: s!),
                                        Destination.cases => MonitoringCases(
                                            key: ValueKey(scope), session: s!),
                                        Destination.findings => FindingsPane(
                                            key: ValueKey(scope), session: s!),
                                        Destination.infra =>
                                          (_visualReviewBuild &&
                                                      const {
                                                        'vm-inventory',
                                                        'vm-inventory-scrolled'
                                                      }.contains(widget
                                                          .visualReviewRoute) ||
                                                  vmInventoryMode)
                                              ? VmInventory(
                                                  initialScrollOffset: widget
                                                              .visualReviewRoute ==
                                                          'vm-inventory-scrolled'
                                                      ? 5 * 90.0
                                                      : 0,
                                                  hostRequest: hostRequest,
                                                  targetID: vmTargetID,
                                                  targetRequest:
                                                      vmTargetRequest,
                                                  key: ValueKey(scope),
                                                  changes: ChatVmActions.of(s!)
                                                      .revision,
                                                  load: () => s.getJson('vms'),
                                                  authorizeCreation:
                                                      s.authorizeVmCreation,
                                                  userId: s.userId,
                                                  organization: s.organization,
                                                  get: s.getJson,
                                                  post: s.postJson,
                                                  put: s.putJson,
                                                  hostConsole:
                                                      s.openHostConsole,
                                                  updates: (host) => s.getJson(
                                                      'system/updates',
                                                      query: {'host': host}),
                                                  console: ConsoleTransport(
                                                      s.openVmConsole,
                                                      s.vmConsoleTicket),
                                                  services: ServiceControls(
                                                      s.postJson, s.deleteJson),
                                                  remove: s.deleteWithBody,
                                                )
                                              : InfrastructurePane(
                                                  key: ValueKey(scope),
                                                  read: s!.getJson,
                                                  post: s.postJson,
                                                  put: s.putJson,
                                                  services: ServiceControls(
                                                      s.postJson, s.deleteJson),
                                                  console: ConsoleTransport(
                                                      s.openVmConsole,
                                                      s.vmConsoleTicket),
                                                  hostConsole:
                                                      s.openHostConsole,
                                                ),
                                      })
                        ]))
                  ]))
            ])))));
  }
}

class Preferences extends StatefulWidget {
  const Preferences(this.palette, this.change, this.session, this.authenticate,
      {super.key,
      this.signInPage = false,
      this.reviewLanguageMenu = false,
      this.visualReviewRoute,
      this.onBrowse,
      this.onSignIn});
  final bool signInPage;
  final bool reviewLanguageMenu;
  final String? visualReviewRoute;
  final VoidCallback? onBrowse, onSignIn;
  final String palette;
  final void Function(String, String) change;
  final DesktopSession? session;
  final void Function(DesktopSession?) authenticate;
  @override
  State<Preferences> createState() => _PreferencesState();
}

class _PreferencesState extends State<Preferences> {
  final languageMenuKey = GlobalKey<PopupMenuButtonState<String>>();
  final name = TextEditingController(), password = TextEditingController();
  final nameFocus = FocusNode(debugLabel: 'Sign-in username');
  final passwordFocus = FocusNode(debugLabel: 'Sign-in password');
  final signupName = TextEditingController();
  final signupUsername = TextEditingController();
  final signupUsernameFocus = FocusNode(debugLabel: 'Signup username');
  final signupEmail = TextEditingController();
  final signupPassword = TextEditingController();
  final signupCode = TextEditingController();
  bool showSignup = false;
  bool signupNotice = false;
  bool signInNotice = false;
  String? signupChallenge;
  bool busy = false;
  String? issue;
  StreamSubscription<Uri>? _authLinkSubscription;
  Timer? _oauthTimeout;
  NativeOAuthAttempt? _pendingOAuth;
  bool get oauthPending => _pendingOAuth != null;

  @override
  void initState() {
    super.initState();
    if (!widget.signInPage) return;
    if (widget.visualReviewRoute == 'sign-up') showSignup = true;
    if (widget.visualReviewRoute == 'recovery-code') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(openRecovery());
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.reviewLanguageMenu) {
        languageMenuKey.currentState?.showButtonMenu();
      } else if (!showSignup) {
        nameFocus.requestFocus();
      }
    });
    final links = AppLinks();
    _authLinkSubscription = links.uriLinkStream.listen(
      _handleOAuthLink,
      onError: (_) => _finishOAuthFailure(),
    );
    unawaited(links.getInitialLink().then<void>((uri) {
      if (uri != null) _handleOAuthLink(uri);
    }).catchError((Object _) {}));
  }

  @override
  void didUpdateWidget(covariant Preferences oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.signInPage != widget.signInPage) {
      if (widget.signInPage) {
        final links = AppLinks();
        _authLinkSubscription = links.uriLinkStream.listen(
          _handleOAuthLink,
          onError: (_) => _finishOAuthFailure(),
        );
      } else {
        _oauthTimeout?.cancel();
        _oauthTimeout = null;
        _pendingOAuth = null;
        unawaited(_authLinkSubscription?.cancel());
        _authLinkSubscription = null;
      }
    }
  }

  @override
  void dispose() {
    _oauthTimeout?.cancel();
    _pendingOAuth = null;
    unawaited(_authLinkSubscription?.cancel());
    name.dispose();
    nameFocus.dispose();
    password.dispose();
    passwordFocus.dispose();
    signupName.dispose();
    signupUsername.dispose();
    signupUsernameFocus.dispose();
    signupEmail.dispose();
    signupPassword.dispose();
    signupCode.dispose();
    super.dispose();
  }

  Future<void> startOAuth(NativeOAuthProvider provider) async {
    if (busy || !widget.signInPage) return;
    final attempt = NativeOAuthAttempt.create(provider, DateTime.now().toUtc());
    _oauthTimeout?.cancel();
    _oauthTimeout = Timer(const Duration(minutes: 10), _finishOAuthFailure);
    setState(() {
      busy = true;
      issue = context.tr('Opening secure sign-in…', 'Åpner sikker innlogging…',
          'Abriendo el inicio de sesión seguro…');
      signInNotice = true;
      _pendingOAuth = attempt;
    });
    try {
      if (provider == NativeOAuthProvider.google &&
          !await DesktopSession.googleSignInConfigured()) {
        throw const SessionFailure(503);
      }
      final opened = await launchUrl(attempt.authorizationUri,
          mode: LaunchMode.externalApplication);
      if (!opened) throw const FormatException('Browser unavailable');
    } catch (error) {
      if (!mounted || !identical(_pendingOAuth, attempt)) return;
      _oauthTimeout?.cancel();
      _oauthTimeout = null;
      setState(() {
        busy = false;
        _pendingOAuth = null;
        signInNotice = false;
        issue = error is SessionFailure
            ? context.tr(
                'This sign-in option is unavailable right now.',
                'Dette innloggingsvalget er ikke tilgjengelig nå.',
                'Esta opción de inicio de sesión no está disponible ahora.')
            : context.tr(
                'Could not open secure sign-in.',
                'Kunne ikke åpne sikker innlogging.',
                'No se pudo abrir el inicio de sesión seguro.');
      });
    }
  }

  void cancelOAuth() {
    if (_pendingOAuth == null) return;
    _oauthTimeout?.cancel();
    _oauthTimeout = null;
    setState(() {
      _pendingOAuth = null;
      busy = false;
      signInNotice = false;
      issue = null;
    });
  }

  void _handleOAuthLink(Uri uri) {
    final attempt = _pendingOAuth;
    if (attempt == null || !mounted) return;
    final now = DateTime.now().toUtc();
    if (attempt.isExpired(now)) {
      _finishOAuthFailure();
      return;
    }
    final callback = attempt.callbackFrom(uri, now);
    if (callback == null) return;
    if (callback.failed || callback.value == null) {
      _finishOAuthFailure();
      return;
    }
    _oauthTimeout?.cancel();
    _oauthTimeout = null;
    _pendingOAuth = null;
    setState(() {
      issue = context.tr('Completing sign-in…', 'Fullfører innlogging…',
          'Completando el inicio de sesión…');
      signInNotice = true;
    });
    unawaited(_completeOAuth(callback.value!, attempt.verifier));
  }

  Future<void> _completeOAuth(String code, String verifier) async {
    try {
      final authenticated =
          await DesktopSession.exchangeMobileSsoCode(code, verifier);
      if (mounted) widget.authenticate(authenticated);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        busy = false;
        signInNotice = false;
        issue = error is DeviceKeyUnavailable
            ? context.tr(
                'Check that your system keyring is available and unlocked.',
                'Kontroller at nøkkelringen er tilgjengelig og låst opp.',
                'Comprueba que el llavero esté disponible y desbloqueado.')
            : context.tr(
                'Secure sign-in could not be completed. Try again.',
                'Sikker innlogging kunne ikke fullføres. Prøv igjen.',
                'No se pudo completar el inicio de sesión seguro. Inténtalo de nuevo.');
      });
    } finally {
      if (mounted && _pendingOAuth == null && busy) {
        setState(() => busy = false);
      }
    }
  }

  void _finishOAuthFailure() {
    if (!mounted || _pendingOAuth == null) return;
    _oauthTimeout?.cancel();
    _oauthTimeout = null;
    setState(() {
      _pendingOAuth = null;
      busy = false;
      signInNotice = false;
      issue = context.tr(
          'Secure sign-in was canceled or could not be completed.',
          'Sikker innlogging ble avbrutt eller kunne ikke fullføres.',
          'Se canceló el inicio de sesión seguro o no se pudo completar.');
    });
  }

  Future<void> logout() async {
    final current = widget.session;
    if (current == null || busy) return;
    setState(() {
      busy = true;
      issue = null;
      signInNotice = false;
      name.clear();
      password.clear();
    });
    widget.authenticate(null);
    try {
      await current.logout().timeout(const Duration(seconds: 15));
    } catch (_) {
      if (mounted && widget.session == null) {
        issue = context.tr(
            'Signed out locally. Server logout could not be confirmed.',
            'Logget ut lokalt. Utlogging på serveren kunne ikke bekreftes.',
            'Sesión cerrada localmente. No se pudo confirmar el cierre en el servidor.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> login() async {
    if (busy) return;
    if (name.text.trim().isEmpty || password.text.isEmpty) {
      setState(() {
        signInNotice = false;
        issue = context.tr(
            'Enter username and password.',
            'Skriv inn brukernavn og passord.',
            'Introduce el usuario y la contraseña.');
      });
      return;
    }
    setState(() {
      busy = true;
      issue = null;
      signInNotice = false;
    });
    try {
      final s = await DesktopSession.login(name.text, password.text);
      if (mounted) widget.authenticate(s);
    } catch (error) {
      if (mounted)
        issue = error is DeviceKeyUnavailable
            ? context.tr(
                'Check that your system keyring is available and unlocked.',
                'Kontroller at nøkkelringen er tilgjengelig og låst opp.',
                'Comprueba que el llavero esté disponible y desbloqueado.')
            : error is SessionFailure
                ? context.tr('Sign-in failed', 'Innlogging mislyktes',
                    'Error al iniciar sesión')
                : context.tr(
                    'Check your network connection.',
                    'Kontroller nettverkstilkoblingen.',
                    'Comprueba la conexión de red.');
    } finally {
      if (mounted) {
        password.clear();
        setState(() => busy = false);
      }
    }
  }

  Future<void> openRecovery() async {
    final recoveredUsername = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => _RecoveryPage(identifier: name.text.trim()),
      ),
    );
    if (!mounted) return;
    if (recoveredUsername == null || recoveredUsername.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !showSignup) nameFocus.requestFocus();
      });
      return;
    }
    setState(() {
      name.text = recoveredUsername;
      password.clear();
      issue = context.tr(
        'Password reset. Sign in with the new one.',
        'Passordet er tilbakestilt. Logg inn med det nye.',
        'Contraseña restablecida. Inicia sesión con la nueva.',
      );
      signInNotice = true;
    });
    passwordFocus.requestFocus();
  }

  Future<void> createAccount({bool resendVerification = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      issue = null;
      signInNotice = false;
      signupNotice = false;
    });
    try {
      final result = await DesktopSession.createAccount(
        name: signupName.text,
        username: signupUsername.text,
        email: signupEmail.text,
        password: signupPassword.text,
        challengeId: resendVerification ? null : signupChallenge,
        code: resendVerification || signupChallenge == null
            ? null
            : signupCode.text.trim(),
      );
      if (!mounted) return;
      if (result.session case final session?) {
        widget.authenticate(session);
        return;
      }
      setState(() {
        signupChallenge = result.challengeId;
        signupCode.clear();
        issue = context.tr(
            'Verification code sent. Check your email and enter the six-digit code.',
            'Bekreftelseskode sendt. Sjekk e-posten og skriv inn den sekssifrede koden.',
            'Código de verificación enviado. Revisa tu correo e introduce los seis dígitos.');
        signupNotice = true;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is AccountSignupFailure
          ? error.message
          : error is DeviceKeyUnavailable
              ? context.tr(
                  'Check that your system keyring is available and unlocked.',
                  'Kontroller at nøkkelringen er tilgjengelig og låst opp.',
                  'Comprueba que el llavero esté disponible y desbloqueado.')
              : context.tr(
                  'Could not create the account. Try again.',
                  'Kunne ikke opprette kontoen. Prøv igjen.',
                  'No se pudo crear la cuenta. Inténtalo de nuevo.');
      setState(() => issue = message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void setSignupMode(bool enabled) {
    setState(() {
      showSignup = enabled;
      issue = null;
      signupNotice = false;
      signupChallenge = null;
      signupCode.clear();
      if (!enabled) {
        signupName.clear();
        signupUsername.clear();
        signupEmail.clear();
        signupPassword.clear();
      }
    });
    if (!enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) nameFocus.requestFocus();
      });
    }
  }

  void editSignupDetails() {
    setState(() {
      signupChallenge = null;
      signupCode.clear();
      issue = null;
      signupNotice = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) signupUsernameFocus.requestFocus();
    });
  }

  void signupFieldChanged() {
    setState(() {
      issue = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.session != null)
      return _SignedInSettings(
          widget.session!, widget.palette, widget.change, busy ? null : logout);
    if (widget.signInPage) return _signInPage(context, this);
    final lang = Localizations.localeOf(context).languageCode;
    final colors = Theme.of(context).colorScheme;
    final form = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (issue != null) Text(issue!),
          if (widget.onSignIn != null)
            Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                    onPressed: widget.onSignIn,
                    child: Text(
                        context.tr('Sign in', 'Logg inn', 'Iniciar sesión')))),
          const Divider(height: 32),
          Text(context.tr('Language', 'Språk', 'Idioma')),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final l in languages.entries)
              ChoiceChip(
                  selectedColor: colors.surfaceContainer,
                  checkmarkColor: colors.onSurface,
                  labelStyle: TextStyle(color: colors.onSurface),
                  label: Text(l.value),
                  selected: lang == l.key,
                  onSelected: (_) => widget.change('language', l.key))
          ]),
          const Divider(height: 32),
          Text(context.tr('Theme', 'Tema', 'Tema')),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final p in palettes.keys)
              ChoiceChip(
                  selectedColor: colors.surfaceContainer,
                  checkmarkColor: colors.onSurface,
                  labelStyle: TextStyle(color: colors.onSurface),
                  label: Text(
                      p == 'Light' ? context.tr('Light', 'Lys', 'Claro') : p),
                  selected: widget.palette == p,
                  onSelected: (_) => widget.change('theme', p))
          ])
        ]);
    return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Theme(
                    data: Theme.of(context).copyWith(
                        colorScheme:
                            colors.copyWith(primary: colors.onSurface)),
                    child: form))));
  }
}

class Workspaces extends StatefulWidget {
  const Workspaces({super.key, required this.session, required this.onChange});
  final DesktopSession session;
  final ValueChanged<DesktopSession> onChange;
  @override
  State<Workspaces> createState() => _WorkspacesState();
}

class _WorkspacesState extends State<Workspaces> {
  late Future<Map<String, String>> data = widget.session.memberships();
  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: data,
      builder: (context, snapshot) {
        final entries = {
          'personal': context.tr('Personal', 'Personlig', 'Personal'),
          ...?snapshot.data
        };
        return ListView(children: [
          if (snapshot.connectionState == ConnectionState.waiting)
            const LinearProgressIndicator(),
          if (snapshot.hasError)
            ListTile(
                title: Text(context.tr(
                    'Unable to load organizations',
                    'Kunne ikke laste organisasjoner',
                    'No se pudieron cargar las organizaciones')),
                trailing: IconButton(
                    onPressed: () =>
                        setState(() => data = widget.session.memberships()),
                    icon: const DesktopIcon(Icons.refresh),
                    tooltip: MaterialLocalizations.of(context)
                        .refreshIndicatorSemanticLabel)),
          for (final entry in entries.entries)
            ListTile(
                title: Text(entry.value),
                selected: widget.session.organization == entry.key,
                leading: DesktopIcon(entry.key == 'personal'
                    ? Icons.person_outline
                    : Icons.business),
                trailing: widget.session.organization == entry.key
                    ? const DesktopIcon(Icons.check)
                    : null,
                onTap: widget.session.organization == entry.key
                    ? null
                    : () => widget
                        .onChange(widget.session.forOrganization(entry.key)))
        ]);
      });
}
