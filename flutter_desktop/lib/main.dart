import 'inventory/vm_console.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'documents/documents_pane.dart';
import 'gallery/gallery_pane.dart';
import 'chat/chat_pane.dart';
import 'chat/chat_vm.dart';
import 'inventory/vm_inventory.dart';
import 'inventory/vm_services.dart';
import 'mail/mail_pane.dart';
import 'releases/desktop_release_client.dart';
import 'session.dart';
import 'notes/notes_pane.dart';
import 'projects/projects_pane.dart';
import 'status.dart';

import 'destinations.dart';
export 'destinations.dart' show Destination;

part 'navigation.dart';

const version = '0.1.174';
const languages = {'en': 'English', 'es': 'Español', 'nb': 'Norsk'};
const palettes = {
  'Obsidian': [0xff0b0c0b, 0xff121311, 0xff20211f, 0xfff1f3ee, 0xff383a35],
  'Graphite': [0xff101112, 0xff17181a, 0xff232528, 0xfff3f5f8, 0xff36393f],
  'Light': [0xffe3e5e7, 0xffe9ebed, 0xfff5f5f4, 0xff24262a, 0xffd5d7da],
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DesktopApp(await SharedPreferences.getInstance()));
}

class DesktopApp extends StatefulWidget {
  const DesktopApp(this.preferences, {super.key});
  final SharedPreferences preferences;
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
    final p =
        (palettes[palette] ?? palettes.values.first).map(Color.new).toList();
    final colors = ColorScheme.fromSeed(
        seedColor: const Color(0xffe25b61),
        brightness: palette == 'Light' ? Brightness.light : Brightness.dark,
        primary: const Color(0xffe25b61),
        surface: p[0],
        onSurface: p[3],
        surfaceContainer: p[2],
        surfaceContainerLow: p[1],
        outlineVariant: p[4]);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Hanasand',
      locale: Locale(language),
      supportedLocales: languages.keys.map((code) => Locale(code)),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
          colorScheme: colors,
          visualDensity: VisualDensity.compact,
          dividerColor: p[4]),
      home: DesktopShell(palette, change),
    );
  }
}

class DesktopShell extends StatefulWidget {
  const DesktopShell(this.palette, this.change, {super.key});
  final String palette;
  final void Function(String, String) change;
  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  Destination current = Destination.settings;
  Map<String, dynamic>? mailTarget;

  void openMail(Map<String, dynamic> target) {
    if (session == null) return;
    mailTarget = Map.unmodifiable(target);
    select(Destination.mail);
  }

  DesktopSession? session;
  bool wide = true, showHistory = true;
  final visited = {Destination.settings};
  void select(Destination next) => setState(() {
        if (next == Destination.chat) showHistory = true;
        visited.add(next);
        current = next;
      });
  void authenticate(DesktopSession? value) {
    if (session != null) ChatPane.endSession(session!);
    setState(() {
      showHistory = true;
      mailTarget = null;
      session = value;
      visited.removeAll({
        Destination.chat,
        Destination.gallery,
        Destination.notes,
        Destination.workspace,
        Destination.mail,
        Destination.infra
      });
      current = value == null ? Destination.settings : Destination.chat;
      visited.add(current);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = session;
    final labels = {
      for (final page in Destination.values)
        if (s != null || !page.requiresSession)
          page: (page.icon, page.title(context)),
    };
    final colors = Theme.of(context).colorScheme;
    final expanded = wide && MediaQuery.sizeOf(context).width >= 800;
    final scope = (s?.userId, s?.organization);
    Widget destination(Destination page) {
      final item = labels[page]!;
      final account = page == Destination.settings;
      final selected = current == page;
      return Padding(
          padding: const EdgeInsets.all(5),
          child: Tooltip(
              message: item.$2,
              child: Material(
                  color:
                      selected ? colors.surfaceContainer : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                      onTap: () => select(page),
                      child: SizedBox(
                          height: 38,
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (expanded) const SizedBox(width: 12),
                                Icon(item.$1,
                                    size: 19,
                                    color: selected && !account
                                        ? colors.primary
                                        : colors.onSurface),
                                if (expanded) ...[
                                  const SizedBox(width: 12),
                                  Expanded(
                                      child: Text(
                                          account && s != null
                                              ? s.userId
                                              : item.$2,
                                          overflow: TextOverflow.ellipsis)),
                                  if (account && s != null) const _BetaUsage(),
                                ]
                              ]))))));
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

    return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): shortcut,
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              shortcut,
        },
        child: Focus(
            autofocus: true,
            child: Scaffold(
                body: SafeArea(
                    child: Row(children: [
              Container(
                  color: colors.surfaceContainerLow,
                  width: expanded ? 210 : 54,
                  child: Column(children: [
                    SizedBox(
                        height: 56,
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (expanded)
                                const Expanded(
                                    child: Padding(
                                        padding: EdgeInsets.only(left: 16),
                                        child: Text('Hanasand',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16)))),
                              IconButton(
                                  icon: const Icon(Icons.view_sidebar_outlined),
                                  tooltip: context.tr(
                                      'Sidebar', 'Sidepanel', 'Barra lateral'),
                                  onPressed: () =>
                                      setState(() => wide = !wide)),
                            ])),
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
                            : ListView(padding: EdgeInsets.zero, children: [
                                for (final item in labels.entries)
                                  if (item.key != Destination.settings)
                                    destination(item.key)
                              ])),
                    destination(Destination.settings),
                  ])),
              const VerticalDivider(width: 1),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    if (current != Destination.chat) ...[
                      Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(labels[current]!.$2,
                              style: Theme.of(context).textTheme.titleMedium)),
                      const Divider(height: 1)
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
                                        Destination.chat => ChatPane(
                                            inlineHistory: false,
                                            destinations: labels.keys.toSet(),
                                            navigate: select,
                                            openMail: openMail,
                                            key: ValueKey(scope),
                                            session: s!,
                                            active: current == page),
                                        Destination.notes => NotesPane(
                                            key: ValueKey(scope), session: s!),
                                        Destination.gallery => GalleryPane(
                                            key: ValueKey(scope), session: s!),
                                        Destination.workspace => Workspaces(
                                            key: ValueKey(scope),
                                            session: s!,
                                            onChange: authenticate),
                                        Destination.settings => Preferences(
                                            widget.palette,
                                            widget.change,
                                            s,
                                            authenticate),
                                        Destination.status => const Services(),
                                        Destination.updates => const Updates(),
                                        Destination.projects =>
                                          const ProjectsPane(),
                                        Destination.documents =>
                                          const DocumentsPane(),
                                        Destination.mail => KeyedSubtree(
                                            key: ValueKey(scope),
                                            child: MailPane(
                                                session: s!,
                                                target: mailTarget)),
                                        Destination.infra => VmInventory(
                                            key: ValueKey(scope),
                                            changes:
                                                ChatVmActions.of(s!).revision,
                                            load: () => s.getJson('vms'),
                                            authorizeCreation:
                                                s.authorizeVmCreation,
                                            organization: s.organization,
                                            get: s.getJson,
                                            post: s.postJson,
                                            put: s.putJson,
                                            hostConsole: s.openHostConsole,
                                            updates: (host) => s.getJson(
                                                'system/updates',
                                                query: {'host': host}),
                                            console: ConsoleTransport(
                                                s.openVmConsole,
                                                s.vmConsoleTicket),
                                            services: ServiceControls(
                                                s.postJson, s.deleteJson),
                                            remove: s.deleteWithBody),
                                      })
                        ]))
                  ]))
            ])))));
  }
}

class Preferences extends StatefulWidget {
  const Preferences(this.palette, this.change, this.session, this.authenticate,
      {super.key});
  final String palette;
  final void Function(String, String) change;
  final DesktopSession? session;
  final void Function(DesktopSession?) authenticate;
  @override
  State<Preferences> createState() => _PreferencesState();
}

class _PreferencesState extends State<Preferences> {
  final name = TextEditingController(), password = TextEditingController();
  bool busy = false;
  String? issue;
  @override
  void dispose() {
    name.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> logout() async {
    final current = widget.session;
    if (current == null || busy) return;
    setState(() {
      busy = true;
      issue = null;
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
    if (busy || name.text.trim().isEmpty || password.text.isEmpty) return;
    setState(() {
      busy = true;
      issue = null;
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

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final colors = Theme.of(context).colorScheme;
    final form = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.session == null) ...[
            Text(context.tr('Account', 'Konto', 'Cuenta'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            TextField(
                controller: name,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                enableSuggestions: false,
                enabled: !busy,
                decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText:
                        context.tr('Username', 'Brukernavn', 'Usuario'))),
            const SizedBox(height: 12),
            TextField(
                controller: password,
                enabled: !busy,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                onSubmitted: (_) => login(),
                decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText:
                        context.tr('Password', 'Passord', 'Contraseña'))),
            if (issue != null)
              Text(issue!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            SizedBox(
                height: 40,
                child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: colors.onSurface,
                        foregroundColor: colors.surface,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8))),
                    onPressed: busy ? null : login,
                    child: Text(
                        context.tr('Sign in', 'Logg inn', 'Iniciar sesión')))),
          ] else
            ListTile(
                title: Text(widget.session!.userId),
                trailing: TextButton(
                    onPressed: busy ? null : logout,
                    child: Text(
                        context.tr('Log out', 'Logg ut', 'Cerrar sesión')))),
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

class Services extends StatefulWidget {
  const Services({super.key});
  @override
  State<Services> createState() => _ServicesState();
}

class _ServicesState extends State<Services> {
  late Future<List<RowData>> data = loadStatus();
  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: data,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? [];
        return ListView(padding: const EdgeInsets.all(16), children: [
          Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                  onPressed: () => setState(() => data = loadStatus()),
                  icon: const Icon(Icons.refresh),
                  tooltip: MaterialLocalizations.of(context)
                      .refreshIndicatorSemanticLabel)),
          if (snapshot.connectionState == ConnectionState.waiting)
            const LinearProgressIndicator(),
          if (snapshot.hasError)
            Text(context.tr('Status unavailable', 'Status utilgjengelig',
                'Estado no disponible')),
          for (final row in rows)
            ListTile(
                title: Text(row['check_name']),
                subtitle: Text(row['service']),
                trailing: Text(row['status'])),
        ]);
      });
}

class Updates extends StatefulWidget {
  const Updates({super.key});
  @override
  State<Updates> createState() => _UpdatesState();
}

class _UpdatesState extends State<Updates> {
  late Future<DesktopRelease?> data = DesktopReleaseClient().check(version);
  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: data,
      builder: (context, snapshot) {
        final release = snapshot.data;
        return ListView(padding: const EdgeInsets.all(16), children: [
          ListTile(
              title: const Text('Hanasand $version'),
              trailing: snapshot.connectionState == ConnectionState.waiting
                  ? const CircularProgressIndicator()
                  : IconButton(
                      onPressed: () => setState(
                          () => data = DesktopReleaseClient().check(version)),
                      icon: const Icon(Icons.refresh),
                      tooltip: MaterialLocalizations.of(context)
                          .refreshIndicatorSemanticLabel)),
          if (snapshot.hasError)
            Text(context.tr(
                'Update check failed',
                'Oppdateringssjekk mislyktes',
                'Error al buscar actualizaciones')),
          if (release != null) ...[
            Text(release.version),
            Text(release.notes),
            SelectableText(release.download.toString()),
            SelectableText(release.sha256)
          ],
        ]);
      });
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
                    icon: const Icon(Icons.refresh),
                    tooltip: MaterialLocalizations.of(context)
                        .refreshIndicatorSemanticLabel)),
          for (final entry in entries.entries)
            ListTile(
                title: Text(entry.value),
                selected: widget.session.organization == entry.key,
                leading: Icon(entry.key == 'personal'
                    ? Icons.person_outline
                    : Icons.business),
                trailing: widget.session.organization == entry.key
                    ? const Icon(Icons.check)
                    : null,
                onTap: widget.session.organization == entry.key
                    ? null
                    : () => widget
                        .onChange(widget.session.forOrganization(entry.key)))
        ]);
      });
}
