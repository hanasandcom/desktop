part of 'main.dart';

class _SignedInSettings extends StatelessWidget {
  const _SignedInSettings(this.session, this.palette, this.change, this.logout);
  final DesktopSession session;
  final String palette;
  final void Function(String, String) change;
  final VoidCallback? logout;

  @override
  Widget build(BuildContext context) {
    final t = DesktopTheme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    TextStyle font(double size, FontWeight weight, [Color? color]) => TextStyle(
        fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
        fontSize: size,
        fontWeight: weight,
        color: color ?? t.text,
        letterSpacing: 0,
        height: 1.22);
    Widget panel(String title, Widget body) => Container(
        width: double.infinity,
        decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(18)),
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [t.divider, t.divider.withValues(alpha: .45)])),
        padding: const EdgeInsets.all(1),
        child: Container(
            padding: const EdgeInsets.all(13),
            decoration: ShapeDecoration(
                color: t.card,
                shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(17))),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: font(16, FontWeight.w900)),
                  const SizedBox(height: 12),
                  body
                ])));
    Widget choice(String label, Widget leading, bool selected, VoidCallback tap,
        {bool language = false}) {
      final radius = BorderRadius.circular(language ? 7 : 20);
      return Semantics(
          selected: selected,
          button: true,
          child: Material(
              color: selected
                  ? (language ? t.accentSoft : t.cardRaised)
                  : language
                      ? t.field
                      : Colors.transparent,
              shape: RoundedRectangleBorder(
                  borderRadius: radius,
                  side: language
                      ? BorderSide(
                          color: selected
                              ? t.accent.withValues(alpha: .7)
                              : t.divider)
                      : BorderSide.none),
              child: InkWell(
                  onTap: tap,
                  borderRadius: radius,
                  child: Container(
                      height: 32,
                      padding:
                          EdgeInsets.symmetric(horizontal: language ? 12 : 11),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        leading,
                        SizedBox(width: language ? 8 : 7),
                        Text(label,
                            style: language
                                ? font(12, FontWeight.w600)
                                : font(13, FontWeight.bold,
                                    selected ? t.text : t.textMuted))
                      ])))));
    }

    return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 26, 18, 24),
        child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr('Settings', 'Innstillinger', 'Ajustes'),
                          style: font(24, FontWeight.w700)),
                      const SizedBox(height: 14),
                      panel(
                          context.tr('Account', 'Konto', 'Cuenta'),
                          Column(children: [
                            Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                    color: t.field,
                                    borderRadius: BorderRadius.circular(12)),
                                child: Row(children: [
                                  DesktopIcon(Icons.verified,
                                      color: t.success, size: 17),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text(
                                            context.tr('Session active',
                                                'Aktiv økt', 'Sesión activa'),
                                            style: font(13, FontWeight.bold)),
                                        const SizedBox(height: 3),
                                        Text(session.userId,
                                            style: font(12, FontWeight.w600,
                                                t.textSecondary))
                                      ]))
                                ])),
                            const SizedBox(height: 10),
                            Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                    onPressed: logout,
                                    style: TextButton.styleFrom(
                                        backgroundColor:
                                            t.danger.withValues(alpha: .12),
                                        foregroundColor: t.danger,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 13),
                                        minimumSize: const Size(0, 34),
                                        visualDensity: VisualDensity.standard,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        textStyle:
                                            font(13, FontWeight.w600, t.danger),
                                        side: BorderSide(
                                            color: t.danger
                                                .withValues(alpha: .25))),
                                    icon: DesktopIcon(Icons.logout,
                                        color: t.danger, size: 16),
                                    label: Text(
                                        context.tr('Log out', 'Logg ut',
                                            'Cerrar sesión'),
                                        style:
                                            font(13, FontWeight.w600, t.danger))))
                          ])),
                      const SizedBox(height: 14),
                      panel(
                          context.tr('Language', 'Språk', 'Idioma'),
                          Wrap(spacing: 8, runSpacing: 6, children: [
                            for (final l in languages.entries)
                              choice(
                                  l.value,
                                  Text(
                                      const {
                                        'en': '🇬🇧',
                                        'es': '🇪🇸',
                                        'nb': '🇳🇴'
                                      }[l.key]!,
                                      style: font(15, FontWeight.normal)
                                          .copyWith(fontFamilyFallback: const [
                                        "Apple Color Emoji",
                                        "Segoe UI Emoji",
                                        "Noto Color Emoji"
                                      ])),
                                  lang == l.key,
                                  () => change('language', l.key),
                                  language: true)
                          ])),
                      const SizedBox(height: 14),
                      panel(
                          context.tr('Theme', 'Tema', 'Tema'),
                          Wrap(spacing: 8, runSpacing: 6, children: [
                            for (final p in palettes.keys)
                              choice(
                                  p == 'Light'
                                      ? context.tr('Light', 'Lys', 'Claro')
                                      : p,
                                  DesktopIcon(
                                      switch (p) {
                                        'Obsidian' => Icons.dark_mode,
                                        'Graphite' => Icons.contrast,
                                        _ => Icons.light_mode_outlined
                                      },
                                      size: 18,
                                      color:
                                          palette == p ? t.text : t.textMuted),
                                  palette == p,
                                  () => change('theme', p))
                          ]))
                    ]))));
  }
}
