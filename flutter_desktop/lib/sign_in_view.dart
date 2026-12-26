part of 'main.dart';

Widget _signInPage(BuildContext context, _PreferencesState state) {
  final theme = DesktopTheme.of(context);
  final serif = switch (Theme.of(context).platform) {
    TargetPlatform.macOS => '.AppleSystemUIFontSerif',
    TargetPlatform.windows => 'Georgia',
    _ => 'Liberation Serif',
  };
  final signIn = context.tr('Sign in', 'Logg inn', 'Iniciar sesión');
  Future<void> openIdentity(String path, [Map<String, String>? query]) async {
    var opened = false;
    try {
      opened = await launchUrl(Uri.https('identity.hanasand.com', path, query),
          mode: LaunchMode.externalApplication);
    } catch (_) {
      // The desktop may have no browser registered.
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(context.tr(
              'Could not open Hanasand Identity.',
              'Kunne ikke åpne Hanasand Identity.',
              'No se pudo abrir Hanasand Identity.'))));
    }
  }

  Widget field(String label, TextEditingController controller,
      {bool secret = false}) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color));
    return SizedBox(
      height: 40,
      child: TextField(
        key: ValueKey(secret ? 'login-password' : 'login-identifier'),
        controller: controller,
        autofocus: !secret,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: false,
        enabled: !state.busy,
        textInputAction: secret ? TextInputAction.done : TextInputAction.next,
        onSubmitted: secret ? (_) => state.login() : null,
        style: TextStyle(
            color: theme.text, fontSize: 14, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: label,
          hintStyle: TextStyle(color: theme.textSecondary),
          filled: true,
          fillColor: theme.field,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          enabledBorder: border(theme.divider),
          disabledBorder: border(theme.divider),
          focusedBorder: border(theme.textSecondary.withValues(alpha: .82)),
        ),
      ),
    );
  }

  return LayoutBuilder(
      builder: (_, bounds) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  minHeight: (bounds.maxHeight - 48)
                      .clamp(0, double.infinity)
                      .toDouble()),
              child: Center(
                  child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 448),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('Hanasand',
                      style: TextStyle(
                          fontFamily: serif,
                          fontFamilyFallback: const [
                            'Georgia',
                            'Times New Roman'
                          ],
                          fontSize: 46,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .5,
                          color: theme.text)),
                  const SizedBox(height: 9),
                  ColoredBox(
                      color: theme.text.withValues(alpha: .22),
                      child: const SizedBox(width: 44, height: 1)),
                  const SizedBox(height: 30),
                  DecoratedBox(
                    decoration: ShapeDecoration(
                        color: theme.card,
                        shape: RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(color: theme.divider)),
                        shadows: [
                          BoxShadow(
                              color: Colors.black
                                  .withValues(alpha: theme.isLight ? .08 : .24),
                              blurRadius: 22,
                              offset: const Offset(0, 14))
                        ]),
                    child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: AutofillGroup(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                              field(
                                  context.tr(
                                      'Email or username',
                                      'E-post eller brukernavn',
                                      'Correo o usuario'),
                                  state.name),
                              const SizedBox(height: 7),
                              field(
                                  context.tr(
                                      'Password', 'Passord', 'Contraseña'),
                                  state.password,
                                  secret: true),
                              const SizedBox(height: 16),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 40),
                                    backgroundColor: theme.text,
                                    foregroundColor: theme.background,
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12))),
                                onPressed: state.busy ? null : state.login,
                                child: Text(state.busy
                                    ? context.tr('Signing in…', 'Logger inn…',
                                        'Iniciando sesión…')
                                    : signIn),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  children: [
                                    TextButton(
                                        onPressed: state.busy
                                            ? null
                                            : () => openIdentity('/signup'),
                                        child: Text(context.tr(
                                            'Create an account',
                                            'Opprett konto',
                                            'Crear cuenta'))),
                                    TextButton(
                                        onPressed: state.busy
                                            ? null
                                            : () => openIdentity(
                                                '/login', {'reset': '1'}),
                                        child: Text(context.tr(
                                            'Forgot password?',
                                            'Glemt passord?',
                                            '¿Olvidaste la contraseña?'))),
                                  ]),
                              if (state.issue case final issue?) ...[
                                const SizedBox(height: 12),
                                Semantics(
                                    liveRegion: true,
                                    child: Text(issue,
                                        style: TextStyle(color: theme.danger))),
                              ],
                            ]))),
                  ),
                  const SizedBox(height: 16),
                  Wrap(alignment: WrapAlignment.center, spacing: 12, children: [
                    if (state.widget.onBrowse case final browse?)
                      TextButton(
                          onPressed: browse,
                          child: Text(context.tr(
                              'Browse public tools',
                              'Se offentlige verktøy',
                              'Ver herramientas públicas'))),
                    PopupMenuButton<(String, String)>(
                      tooltip: context.tr('Appearance and language',
                          'Utseende og språk', 'Apariencia e idioma'),
                      onSelected: (choice) =>
                          state.widget.change(choice.$1, choice.$2),
                      itemBuilder: (_) => [
                        for (final entry in languages.entries)
                          PopupMenuItem(
                              value: ('language', entry.key),
                              child: Text(entry.value)),
                        const PopupMenuDivider(),
                        for (final name in palettes.keys)
                          PopupMenuItem(
                              value: ('theme', name),
                              child: Text(name == 'Light'
                                  ? context.tr('Light', 'Lys', 'Claro')
                                  : name)),
                      ],
                      child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Text(
                              context.tr('Appearance and language',
                                  'Utseende og språk', 'Apariencia e idioma'),
                              style: TextStyle(
                                  fontSize: 12, color: theme.textSecondary))),
                    ),
                  ]),
                ]),
              )),
            ),
          ));
}
