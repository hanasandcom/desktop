part of 'main.dart';

class _LocaleFlag extends StatelessWidget {
  const _LocaleFlag(this.language);

  final String language;

  @override
  Widget build(BuildContext context) => CustomPaint(
        key: ValueKey('locale-flag-$language'),
        size: const Size(18, 12),
        painter: _LocaleFlagPainter(language),
      );
}

class _LocaleFlagPainter extends CustomPainter {
  const _LocaleFlagPainter(this.language);

  final String language;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final outline = RRect.fromRectAndRadius(bounds, const Radius.circular(1.5));
    canvas.save();
    canvas.clipRRect(outline);
    final background = Paint()..style = PaintingStyle.fill;
    if (language == 'es') {
      background.color = const Color(0xffaa151b);
      canvas.drawRect(bounds, background);
      background.color = const Color(0xfff1bf00);
      canvas.drawRect(Rect.fromLTWH(0, 3, size.width, 6), background);
    } else if (language == 'nb') {
      background.color = const Color(0xffba0c2f);
      canvas.drawRect(bounds, background);
      final white = Paint()
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.6;
      final blue = Paint()
        ..color = const Color(0xff00205b)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.3;
      final crossX = size.width * .36;
      canvas.drawLine(Offset(crossX, 0), Offset(crossX, size.height), white);
      canvas.drawLine(Offset(0, size.height * .5),
          Offset(size.width, size.height * .5), white);
      canvas.drawLine(Offset(crossX, 0), Offset(crossX, size.height), blue);
      canvas.drawLine(Offset(0, size.height * .5),
          Offset(size.width, size.height * .5), blue);
    } else {
      background.color = const Color(0xff012169);
      canvas.drawRect(bounds, background);
      final white = Paint()
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2;
      final red = Paint()
        ..color = const Color(0xffc8102e)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9;
      canvas.drawLine(Offset.zero, Offset(size.width, size.height), white);
      canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), white);
      canvas.drawLine(Offset.zero, Offset(size.width, size.height), red);
      canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), red);
      final crossWhite = Paint()
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.8;
      final crossRed = Paint()
        ..color = const Color(0xffc8102e)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4;
      canvas.drawLine(Offset(size.width * .5, 0),
          Offset(size.width * .5, size.height), crossWhite);
      canvas.drawLine(Offset(0, size.height * .5),
          Offset(size.width, size.height * .5), crossWhite);
      canvas.drawLine(Offset(size.width * .5, 0),
          Offset(size.width * .5, size.height), crossRed);
      canvas.drawLine(Offset(0, size.height * .5),
          Offset(size.width, size.height * .5), crossRed);
    }
    canvas.restore();
    canvas.drawRRect(
        outline,
        Paint()
          ..color = const Color(0x29000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .5);
  }

  @override
  bool shouldRepaint(covariant _LocaleFlagPainter oldDelegate) =>
      oldDelegate.language != language;
}

String _authWordmarkFont(TargetPlatform platform) =>
    platform == TargetPlatform.macOS
        ? '.AppleSystemUIFontSerif'
        : 'Hanasand Serif';

Widget _signInPage(BuildContext context, _PreferencesState state) {
  if (state.showSignup) return _signUpPage(context, state);
  final theme = DesktopTheme.of(context);
  final serif = _authWordmarkFont(Theme.of(context).platform);
  final signIn = context.tr('Sign in', 'Logg inn', 'Iniciar sesión');
  Widget field(String label, TextEditingController controller,
      {bool secret = false}) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color));
    return SizedBox(
      height: 48,
      child: TextField(
        key: ValueKey(secret ? 'login-password' : 'login-identifier'),
        controller: controller,
        focusNode: secret ? state.passwordFocus : state.nameFocus,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: false,
        enabled: !state.busy,
        textInputAction: secret ? TextInputAction.done : TextInputAction.next,
        onEditingComplete: secret
            ? () {
                state.passwordFocus.requestFocus();
                state.login();
              }
            : null,
        style: TextStyle(
            color: theme.text, fontSize: 14, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: label,
          hintStyle: TextStyle(
              color: theme.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w500),
          filled: true,
          fillColor: theme.field,
          isDense: false,
          constraints: const BoxConstraints(minHeight: 48),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          enabledBorder: border(theme.divider),
          disabledBorder: border(theme.divider),
          focusedBorder: border(theme.textSecondary.withValues(alpha: .82)),
        ),
      ),
    );
  }

  Widget secondaryAuth(String title, VoidCallback action) => SizedBox(
      height: 40,
      child: OutlinedButton(
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              foregroundColor: theme.text,
              backgroundColor: theme.cardRaised,
              side: BorderSide(color: theme.divider),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              textStyle:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          onPressed: state.busy ? null : action,
          child: Text(state.busy
              ? context.tr('Waiting', 'Venter', 'Esperando')
              : title)));

  return LayoutBuilder(
      builder: (_, bounds) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  minHeight: (bounds.maxHeight - 48)
                      .clamp(0, double.infinity)
                      .toDouble()),
              child: Center(
                  child: Padding(
                      padding: EdgeInsets.only(
                          top: ((bounds.maxHeight - 600).clamp(0, 152) * .87)
                              .toDouble()),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 448),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Transform.translate(
                            offset: const Offset(0, 5),
                            child: Text(
                              'Hanasand',
                              style: TextStyle(
                                fontFamily: serif,
                                fontFamilyFallback: const [
                                  'Georgia',
                                  'Times New Roman'
                                ],
                                fontSize: 46,
                                fontWeight: FontWeight.w600,
                                letterSpacing: .5,
                                color: theme.text,
                              ),
                            ),
                          ),
                          const SizedBox(height: 9),
                          ColoredBox(
                              color: theme.text.withValues(alpha: .22),
                              child: const SizedBox(width: 44, height: 1)),
                          const SizedBox(height: 30),
                          DecoratedBox(
                            key: const ValueKey('sign-in-card'),
                            decoration: ShapeDecoration(
                                color: theme.card,
                                shape: RoundedSuperellipseBorder(
                                    borderRadius: BorderRadius.circular(20),
                                    side: BorderSide(color: theme.divider)),
                                shadows: [
                                  BoxShadow(
                                      color: Colors.black.withValues(
                                          alpha: theme.isLight ? .08 : .24),
                                      blurRadius: 22,
                                      offset: const Offset(0, 14))
                                ]),
                            child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: AutofillGroup(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                      field(
                                          context.tr(
                                              'Email or username',
                                              'E-post eller brukernavn',
                                              'Correo o usuario'),
                                          state.name),
                                      const SizedBox(height: 7),
                                      field(
                                          context.tr('Password', 'Passord',
                                              'Contraseña'),
                                          state.password,
                                          secret: true),
                                      const SizedBox(height: 16),
                                      SizedBox(
                                          height: 36,
                                          child: FilledButton(
                                            style: FilledButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 18),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              backgroundColor: theme.text,
                                              foregroundColor: theme.background,
                                              disabledBackgroundColor:
                                                  theme.text,
                                              disabledForegroundColor:
                                                  theme.background,
                                              textStyle: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold),
                                              shape: RoundedSuperellipseBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          12)),
                                            ),
                                            onPressed:
                                                state.busy ? null : state.login,
                                            child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  if (state.busy) ...[
                                                    SizedBox(
                                                        width: 12,
                                                        height: 12,
                                                        child:
                                                            CircularProgressIndicator(
                                                                strokeWidth:
                                                                    1.5,
                                                                color: theme
                                                                    .background)),
                                                    const SizedBox(width: 8),
                                                  ],
                                                  Text(state.busy
                                                      ? context.tr(
                                                          'Signing in…',
                                                          'Logger inn…',
                                                          'Iniciando sesión…')
                                                      : signIn),
                                                ]),
                                          )),
                                      const SizedBox(height: 16),
                                      secondaryAuth(
                                          context.tr(
                                              'Continue with Google',
                                              'Fortsett med Google',
                                              'Continuar con Google'),
                                          () => state.startOAuth(
                                              NativeOAuthProvider.google)),
                                      const SizedBox(height: 16),
                                      secondaryAuth(
                                          context.tr(
                                              'Continue with SSO',
                                              'Fortsett med SSO',
                                              'Continuar con SSO'),
                                          () => state.startOAuth(
                                              NativeOAuthProvider.sso)),
                                      if (state.issue case final issue?) ...[
                                        const SizedBox(height: 12),
                                        Semantics(
                                            liveRegion: true,
                                            child: Text(issue,
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    color: state.signInNotice
                                                        ? theme.textSecondary
                                                        : theme.danger))),
                                      ],
                                      const SizedBox(height: 8),
                                      Wrap(
                                          alignment: WrapAlignment.spaceBetween,
                                          children: [
                                            IconButton(
                                                tooltip: context.tr(
                                                    'Create an account',
                                                    'Opprett konto',
                                                    'Crear cuenta'),
                                                onPressed: state.busy
                                                    ? null
                                                    : () => state
                                                        .setSignupMode(true),
                                                constraints:
                                                    const BoxConstraints.tightFor(
                                                  width: 32,
                                                  height: 32,
                                                ),
                                                padding: EdgeInsets.zero,
                                                visualDensity:
                                                    VisualDensity.standard,
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                                icon: DesktopIcon(
                                                    Icons.person_outline,
                                                    size: 16,
                                                    color: theme.textSecondary,
                                                    semanticLabel: context.tr(
                                                        'Create an account',
                                                        'Opprett konto',
                                                        'Crear cuenta'))),
                                            IconButton(
                                                tooltip: context.tr(
                                                    'Forgot password?',
                                                    'Glemt passord?',
                                                    '¿Olvidaste la contraseña?'),
                                                onPressed: state.busy
                                                    ? null
                                                    : state.openRecovery,
                                                constraints:
                                                    const BoxConstraints.tightFor(
                                                  width: 32,
                                                  height: 32,
                                                ),
                                                padding: EdgeInsets.zero,
                                                visualDensity:
                                                    VisualDensity.standard,
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                                icon: DesktopIcon(
                                                    Icons.lock_outline,
                                                    size: 16,
                                                    color: theme.textSecondary,
                                                    semanticLabel: context.tr(
                                                        'Forgot password?',
                                                        'Glemt passord?',
                                                        '¿Olvidaste la contraseña?'))),
                                          ]),
                                      if (state.oauthPending) ...[
                                        const SizedBox(height: 4),
                                        Align(
                                            alignment: Alignment.centerRight,
                                            child: IconButton(
                                                tooltip: context.tr(
                                                    'Cancel sign-in',
                                                    'Avbryt innlogging',
                                                    'Cancelar inicio de sesión'),
                                                constraints:
                                                    const BoxConstraints
                                                        .tightFor(
                                                        width: 32, height: 32),
                                                padding: EdgeInsets.zero,
                                                onPressed: state.cancelOAuth,
                                                icon: DesktopIcon(Icons.close,
                                                    size: 15,
                                                    color: theme.textSecondary,
                                                    semanticLabel: context.tr(
                                                        'Cancel sign-in',
                                                        'Avbryt innlogging',
                                                        'Cancelar inicio de sesión')))),
                                      ],
                                    ]))),
                          ),
                          const SizedBox(height: 16),
                          _signedOutTools(context, state),
                        ]),
                      ))),
            ),
          ));
}

Widget _signedOutTools(BuildContext context, _PreferencesState state) {
  final theme = DesktopTheme.of(context);
  final language = Localizations.localeOf(context).languageCode;
  final browseLabel = context.tr('Browse public tools', 'Se offentlige verktøy',
      'Ver herramientas públicas');
  final languageLabel = context.tr('Language', 'Språk', 'Idioma');
  final themeIcon = switch (state.widget.palette) {
    'Light' => Icons.light_mode_outlined,
    'Graphite' => Icons.contrast,
    _ => Icons.dark_mode,
  };
  final themeTooltip = context.tr('Theme: ${state.widget.palette}',
      'Tema: ${state.widget.palette}', 'Tema: ${state.widget.palette}');
  return Row(mainAxisSize: MainAxisSize.min, children: [
    if (state.widget.onBrowse case final browse?)
      IconButton(
          tooltip: browseLabel,
          onPressed: browse,
          icon: DesktopIcon(Icons.explore_outlined,
              size: 18, semanticLabel: browseLabel),
          color: theme.textSecondary),
    PopupMenuButton<String>(
      key: state.languageMenuKey,
      tooltip: languageLabel,
      onSelected: (value) => state.widget.change('language', value),
      itemBuilder: (_) => [
        for (final entry in languages.entries)
          PopupMenuItem(
              value: entry.key,
              height: 36,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 22, child: _LocaleFlag(entry.key)),
                const SizedBox(width: 8),
                Text(entry.value,
                    style: TextStyle(
                        color: theme.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
                const SizedBox(width: 20),
                SizedBox(
                    width: 14,
                    child: entry.key == language
                        ? DesktopIcon(Icons.check,
                            size: 13, color: theme.textSecondary)
                        : null),
              ])),
      ],
      icon: DesktopIcon(Icons.public, size: 18, semanticLabel: languageLabel),
      color: theme.card,
    ),
    IconButton(
        tooltip: themeTooltip,
        onPressed: () {
          final names = palettes.keys.toList();
          if (names.isEmpty) return;
          final current = names.indexOf(state.widget.palette);
          state.widget.change('theme', names[(current + 1) % names.length]);
        },
        icon: DesktopIcon(themeIcon,
            size: 18, color: theme.textSecondary, semanticLabel: themeTooltip)),
  ]);
}

Widget _signUpPage(BuildContext context, _PreferencesState state) {
  final theme = DesktopTheme.of(context);
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  final waiting = state.signupChallenge != null;
  final password = state.signupPassword.text;
  final reservedUsername = reservedSignupUsernames
      .contains(state.signupUsername.text.trim().toLowerCase());
  final canRequestVerification = state.signupName.text.trim().isNotEmpty &&
      RegExp(r'^[a-z0-9][a-z0-9._-]{2,39}$')
          .hasMatch(state.signupUsername.text.trim().toLowerCase()) &&
      !reservedUsername &&
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
          .hasMatch(state.signupEmail.text.trim()) &&
      password.length >= 16 &&
      RegExp('[A-Z]').hasMatch(password) &&
      RegExp('[a-z]').hasMatch(password) &&
      RegExp('[0-9]').hasMatch(password) &&
      RegExp(r'[^a-zA-Z0-9\s]').hasMatch(password);
  final canSubmit = waiting
      ? canRequestVerification &&
          RegExp(r'^\d{6}$').hasMatch(state.signupCode.text.trim())
      : canRequestVerification;

  Widget field(String label, TextEditingController controller,
      {bool secret = false,
      bool email = false,
      bool numeric = false,
      bool autofocus = false,
      bool enabled = true,
      FocusNode? focusNode}) {
    OutlineInputBorder border(Color color, {double width = 1}) =>
        OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: color, width: width));
    return SizedBox(
      height: 48,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        enabled: enabled && !state.busy,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: numeric
            ? TextInputType.number
            : email
                ? TextInputType.emailAddress
                : TextInputType.text,
        inputFormatters: numeric
            ? [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6)
              ]
            : null,
        textInputAction:
            secret || numeric ? TextInputAction.done : TextInputAction.next,
        onSubmitted: secret || numeric ? (_) => state.createAccount() : null,
        onChanged: (_) => state.signupFieldChanged(),
        style: TextStyle(
            color: theme.text, fontSize: 10, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: label,
          hintStyle: TextStyle(
              color: theme.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w500),
          filled: true,
          fillColor: theme.field,
          isDense: false,
          constraints: const BoxConstraints(minHeight: 48),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          enabledBorder: border(theme.divider),
          disabledBorder: border(theme.divider),
          focusedBorder: border(const Color(0xFF23769D), width: 4),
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
                  child: Padding(
                      padding: EdgeInsets.only(
                          top: (bounds.maxHeight - 600)
                              .clamp(0, 152)
                              .toDouble()),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 448),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Transform.translate(
                            offset: const Offset(0, 7),
                            child: Text(
                              'Hanasand',
                              style: TextStyle(
                                fontFamily: _authWordmarkFont(
                                    Theme.of(context).platform),
                                fontFamilyFallback: const [
                                  'Georgia',
                                  'Times New Roman'
                                ],
                                fontSize: 46,
                                fontWeight: FontWeight.w600,
                                letterSpacing: .5,
                                color: theme.text,
                              ),
                            ),
                          ),
                          const SizedBox(height: 9),
                          ColoredBox(
                              color: theme.text.withValues(alpha: .22),
                              child: const SizedBox(width: 44, height: 1)),
                          const SizedBox(height: 30),
                          DecoratedBox(
                            key: const ValueKey('signup-card'),
                            decoration: ShapeDecoration(
                                color: theme.card,
                                shape: RoundedSuperellipseBorder(
                                    borderRadius: BorderRadius.circular(20),
                                    side: BorderSide(color: theme.divider)),
                                shadows: [
                                  BoxShadow(
                                      color: Colors.black.withValues(
                                          alpha: theme.isLight ? .08 : .24),
                                      blurRadius: 22,
                                      offset: const Offset(0, 14))
                                ]),
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(children: [
                                      Expanded(
                                          child: Text(
                                              tr(
                                                  'Create an account',
                                                  'Opprett konto',
                                                  'Crear cuenta'),
                                              style: TextStyle(
                                                  fontSize: 17,
                                                  fontWeight: FontWeight.w600,
                                                  color: theme.text))),
                                      IconButton(
                                          tooltip: tr('Sign in', 'Logg inn',
                                              'Iniciar sesión'),
                                          constraints:
                                              const BoxConstraints.tightFor(
                                                  width: 32, height: 32),
                                          padding: EdgeInsets.zero,
                                          onPressed: state.busy
                                              ? null
                                              : () =>
                                                  state.setSignupMode(false),
                                          icon: DesktopIcon(Icons.arrow_back,
                                              size: 16,
                                              color: theme.textSoft,
                                              semanticLabel: tr(
                                                  'Sign in',
                                                  'Logg inn',
                                                  'Iniciar sesión'))),
                                    ]),
                                    const SizedBox(height: 16),
                                    field(
                                        tr('Username', 'Brukernavn', 'Usuario'),
                                        state.signupUsername,
                                        autofocus: true,
                                        focusNode: state.signupUsernameFocus,
                                        enabled: !waiting),
                                    if (reservedUsername) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                          tr(
                                              'Reserved username.',
                                              'Reservert brukernavn.',
                                              'Usuario reservado.'),
                                          style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color: theme.danger)),
                                    ],
                                    const SizedBox(height: 12),
                                    field(
                                        tr('Full name', 'Fullt navn',
                                            'Nombre completo'),
                                        state.signupName,
                                        enabled: !waiting),
                                    const SizedBox(height: 12),
                                    field(
                                        tr('Email address', 'E-postadresse',
                                            'Correo electrónico'),
                                        state.signupEmail,
                                        email: true,
                                        enabled: !waiting),
                                    const SizedBox(height: 12),
                                    field(
                                        tr('Password', 'Passord', 'Contraseña'),
                                        state.signupPassword,
                                        secret: true,
                                        enabled: !waiting),
                                    const SizedBox(height: 8),
                                    Text(
                                        tr(
                                            'Use at least 16 characters with an uppercase letter, lowercase letter, number, and symbol.',
                                            'Bruk minst 16 tegn med stor og liten bokstav, tall og symbol.',
                                            'Usa al menos 16 caracteres con mayúscula, minúscula, número y símbolo.'),
                                        style: TextStyle(
                                            fontSize: 10,
                                            color: theme.textSoft)),
                                    if (waiting) ...[
                                      const SizedBox(height: 12),
                                      field(
                                          tr(
                                              'Six-digit email code',
                                              'Sekssifret e-postkode',
                                              'Código de seis dígitos'),
                                          state.signupCode,
                                          numeric: true,
                                          autofocus: true),
                                      const SizedBox(height: 8),
                                      Text(
                                          tr(
                                              'The code expires after 10 minutes. Your signup details must stay the same while you verify.',
                                              'Koden utløper etter 10 minutter. Ikke endre opplysningene mens du bekrefter.',
                                              'El código vence en 10 minutos. No cambies los datos mientras verificas.'),
                                          style: TextStyle(
                                              fontSize: 10,
                                              color: theme.textSoft)),
                                    ],
                                    const SizedBox(height: 14),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: SizedBox(
                                        height: 32,
                                        child: OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                              minimumSize: const Size(0, 32),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12),
                                              foregroundColor: canSubmit
                                                  ? theme.text
                                                  : theme.textSoft,
                                              backgroundColor: theme.field,
                                              side: BorderSide(
                                                  color: theme.divider),
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(9)),
                                              textStyle: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600)),
                                          onPressed: state.busy || !canSubmit
                                              ? null
                                              : state.createAccount,
                                          child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (state.busy) ...[
                                                  SizedBox(
                                                      width: 12,
                                                      height: 12,
                                                      child: CircularProgressIndicator(
                                                          strokeWidth: 1.5,
                                                          color: theme
                                                              .textSecondary)),
                                                  const SizedBox(width: 7),
                                                ],
                                                Text(state.busy
                                                    ? tr(
                                                        'Creating…',
                                                        'Oppretter…',
                                                        'Creando…')
                                                    : waiting
                                                        ? tr(
                                                            'Verify email and create account',
                                                            'Bekreft e-post og opprett konto',
                                                            'Verificar correo y crear cuenta')
                                                        : tr(
                                                            'Create account',
                                                            'Opprett konto',
                                                            'Crear cuenta')),
                                              ]),
                                        ),
                                      ),
                                    ),
                                    if (waiting) ...[
                                      const SizedBox(height: 8),
                                      Wrap(
                                          spacing: 12,
                                          runSpacing: 4,
                                          children: [
                                            TextButton(
                                              style: TextButton.styleFrom(
                                                  minimumSize: Size.zero,
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      vertical: 4,
                                                      horizontal: 0),
                                                  tapTargetSize:
                                                      MaterialTapTargetSize
                                                          .shrinkWrap,
                                                  foregroundColor:
                                                      theme.textSoft,
                                                  textStyle: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600)),
                                              onPressed: state.busy ||
                                                      !canRequestVerification
                                                  ? null
                                                  : () => state.createAccount(
                                                      resendVerification: true),
                                              child: Text(tr(
                                                  'Resend code',
                                                  'Send kode på nytt',
                                                  'Reenviar código')),
                                            ),
                                            TextButton(
                                              style: TextButton.styleFrom(
                                                  minimumSize: Size.zero,
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      vertical: 4,
                                                      horizontal: 0),
                                                  tapTargetSize:
                                                      MaterialTapTargetSize
                                                          .shrinkWrap,
                                                  foregroundColor:
                                                      theme.textSoft,
                                                  textStyle: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600)),
                                              onPressed: state.busy
                                                  ? null
                                                  : state.editSignupDetails,
                                              child: Text(tr(
                                                  'Edit signup details',
                                                  'Endre opplysninger',
                                                  'Editar datos de registro')),
                                            ),
                                          ]),
                                    ],
                                    if (state.issue case final issue?) ...[
                                      const SizedBox(height: 12),
                                      Semantics(
                                          liveRegion: true,
                                          child: Text(issue,
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: state.signupNotice
                                                      ? theme.textSecondary
                                                      : theme.danger))),
                                    ],
                                  ]),
                            ),
                          ),
                        ]),
                      ))),
            ),
          ));
}
