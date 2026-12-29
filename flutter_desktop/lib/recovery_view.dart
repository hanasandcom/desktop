part of 'main.dart';

class _RecoveryPage extends StatefulWidget {
  const _RecoveryPage({required this.identifier});
  final String identifier;

  @override
  State<_RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<_RecoveryPage> {
  late final identifier = TextEditingController(text: widget.identifier);
  final code = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  final codeFocus = FocusNode();
  String? requestedFor, resetToken, status;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    // Swift's PasswordResetCodeBoxes takes focus as soon as recovery opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) codeFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    identifier.dispose();
    code.dispose();
    password.dispose();
    confirm.dispose();
    codeFocus.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() operation) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      await operation();
    } catch (_) {
      if (mounted)
        setState(() => status = context.tr(
            'Could not complete this step. Check your details and try again.',
            'Kunne ikke fullføre. Kontroller opplysningene og prøv igjen.',
            'No se pudo completar. Revisa los datos e inténtalo de nuevo.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void sendCode() {
    final target = identifier.text.trim();
    if (target.isEmpty) return;
    run(() async {
      await DesktopSession.requestRecoveryCode(target);
      if (!mounted) return;
      code.clear();
      setState(() {
        requestedFor = target;
        status = context.tr(
            'Check your email for the six-digit code.',
            'Se etter den sekssifrede koden i e-posten.',
            'Busca el código de seis dígitos en tu correo.');
      });
      codeFocus.requestFocus();
    });
  }

  void verify(String value) {
    final target = requestedFor;
    if (target == null || target != identifier.text.trim() || value.length != 6)
      return;
    run(() async {
      final token = await DesktopSession.verifyRecoveryCode(target, value);
      if (mounted) setState(() => resetToken = token);
    });
  }

  void complete() {
    final token = resetToken, target = requestedFor;
    if (token == null || target == null) return;
    final value = password.text;
    if (value != confirm.text ||
        value.characters.length < 16 ||
        !RegExp('[A-Z]').hasMatch(value) ||
        !RegExp('[a-z]').hasMatch(value) ||
        !RegExp('[0-9]').hasMatch(value) ||
        !RegExp(r'[^a-zA-Z0-9\s]').hasMatch(value)) {
      setState(() => status = context.tr(
          'Use matching passwords with at least 16 characters, a capital letter, a lowercase letter, a number and a symbol.',
          'Bruk to like passord med minst 16 tegn, stor og liten bokstav, tall og symbol.',
          'Usa contraseñas iguales de al menos 16 caracteres, con mayúscula, minúscula, número y símbolo.'));
      return;
    }
    run(() async {
      await DesktopSession.completeRecovery(target, token, value);
      if (!mounted) return;
      Navigator.of(context).pop(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    String tr(String en, String nb, String es) => context.tr(en, nb, es);
    final choosingPassword = resetToken != null;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color));
    InputDecoration input(String label) => InputDecoration(
        hintText: label,
        hintStyle: TextStyle(
            color: theme.textSecondary,
            fontSize: 10,
            fontWeight: FontWeight.w500),
        isDense: false,
        filled: true,
        fillColor: theme.field,
        constraints: const BoxConstraints(minHeight: 48),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        enabledBorder: border(theme.divider),
        disabledBorder: border(theme.divider),
        focusedBorder: border(theme.textSecondary));
    Widget action(String label, VoidCallback? pressed) => SizedBox(
        height: 40,
        child: OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                foregroundColor: theme.text,
                backgroundColor: theme.cardRaised,
                side: BorderSide(color: theme.divider),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                textStyle:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            onPressed: busy ? null : pressed,
            child: Text(label)));
    return Scaffold(
      backgroundColor: theme.background,
      body: LayoutBuilder(
          builder: (_, limits) => SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      minHeight: (limits.maxHeight - 40)
                          .clamp(0, double.infinity)
                          .toDouble()),
                  child: Center(
                      child: Padding(
                          padding: EdgeInsets.only(
                              top: ((limits.maxHeight - 600).clamp(0, 152) *
                                      .368)
                                  .toDouble()),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 448),
                            child: DecoratedBox(
                              key: const ValueKey('recovery-card'),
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
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(children: [
                                        Expanded(
                                            child: Text(
                                                tr(
                                                    'Account recovery',
                                                    'Kontogjenoppretting',
                                                    'Recuperar cuenta'),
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
                                            onPressed: busy
                                                ? null
                                                : () =>
                                                    Navigator.of(context).pop(),
                                            icon: DesktopIcon(Icons.arrow_back,
                                                size: 16,
                                                color: theme.textSoft,
                                                semanticLabel: tr(
                                                    'Sign in',
                                                    'Logg inn',
                                                    'Iniciar sesión'))),
                                      ]),
                                      const SizedBox(height: 13),
                                      if (!choosingPassword) ...[
                                        Text(
                                            tr(
                                                'We will send a one-time code to continue.',
                                                'Vi sender en engangskode for å fortsette.',
                                                'Te enviaremos un código de un solo uso.'),
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: theme.textSoft)),
                                        const SizedBox(height: 13),
                                        Row(children: [
                                          Expanded(
                                              child: TextField(
                                            controller: identifier,
                                            enabled: !busy,
                                            autocorrect: false,
                                            style: TextStyle(
                                                color: theme.text,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w500),
                                            decoration: input(tr('Username',
                                                'Brukernavn', 'Usuario')),
                                            onChanged: (_) => setState(() {
                                              requestedFor = null;
                                              code.clear();
                                              status = null;
                                            }),
                                            onSubmitted: (_) => sendCode(),
                                          )),
                                          const SizedBox(width: 8),
                                          action(
                                              tr('Send code', 'Send kode',
                                                  'Enviar código'),
                                              sendCode),
                                        ]),
                                        const SizedBox(height: 13),
                                        _RecoveryCode(
                                            controller: code,
                                            focus: codeFocus,
                                            enabled: !busy,
                                            onChanged: verify),
                                      ] else ...[
                                        TextField(
                                            controller: password,
                                            autofocus: true,
                                            enabled: !busy,
                                            obscureText: true,
                                            style: TextStyle(
                                                color: theme.text,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w500),
                                            textInputAction:
                                                TextInputAction.next,
                                            decoration: input(tr(
                                                'New password',
                                                'Nytt passord',
                                                'Nueva contraseña'))),
                                        const SizedBox(height: 13),
                                        TextField(
                                            controller: confirm,
                                            enabled: !busy,
                                            obscureText: true,
                                            style: TextStyle(
                                                color: theme.text,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w500),
                                            decoration: input(tr(
                                                'Confirm new password',
                                                'Bekreft nytt passord',
                                                'Confirma la nueva contraseña')),
                                            onSubmitted: (_) => complete()),
                                        const SizedBox(height: 13),
                                        action(
                                            tr('Set password', 'Angi passord',
                                                'Guardar contraseña'),
                                            complete),
                                      ],
                                      if (busy || status != null) ...[
                                        const SizedBox(height: 13),
                                        Semantics(
                                            liveRegion: true,
                                            child: Text(
                                                status ??
                                                    tr(
                                                        'Please wait…',
                                                        'Vent litt…',
                                                        'Espera…'),
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    color: theme.textSoft))),
                                      ],
                                    ]),
                              ),
                            ),
                          ))),
                ),
              )),
    );
  }
}

class _RecoveryCode extends StatelessWidget {
  const _RecoveryCode(
      {required this.controller,
      required this.focus,
      required this.enabled,
      required this.onChanged});
  final TextEditingController controller;
  final FocusNode focus;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 292),
      child: SizedBox(
          height: 46,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ListenableBuilder(
                  listenable: Listenable.merge([controller, focus]),
                  builder: (_, __) => Row(children: [
                        for (var i = 0; i < 6; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                              child: Container(
                            height: 46,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                                color: theme.field,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: focus.hasFocus &&
                                            i == controller.text.length
                                        ? theme.accent
                                        : theme.divider,
                                    width: focus.hasFocus &&
                                            i == controller.text.length
                                        ? 1.4
                                        : 1),
                                boxShadow: const [
                                  BoxShadow(
                                      color: Color(0x24000000),
                                      blurRadius: 8,
                                      offset: Offset(0, 5))
                                ]),
                            child: Text(
                                i < controller.text.length
                                    ? controller.text[i]
                                    : '',
                                style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ],
                                    color: theme.text)),
                          )),
                        ],
                      ])),
              Positioned.fill(
                  child: TextField(
                key: const ValueKey('recovery-code'),
                controller: controller,
                focusNode: focus,
                enabled: enabled,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                autofillHints: const [AutofillHints.oneTimeCode],
                style: const TextStyle(color: Colors.transparent),
                showCursor: false,
                decoration: const InputDecoration(
                    border: InputBorder.none, filled: false),
                onChanged: onChanged,
              )),
            ],
          )),
    );
  }
}
