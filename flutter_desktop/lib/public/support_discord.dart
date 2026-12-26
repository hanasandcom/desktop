import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import '../desktop_icon.dart';
import '../desktop_style.dart';
import '../session.dart';

typedef DiscordCode = ({String code, DateTime expires});

DiscordCode parseDiscordCode(Object? raw, DateTime now) {
  if (raw is! Map ||
      raw['code'] is! String ||
      raw['expiresAt'] is! String ||
      !RegExp(r'^[A-F0-9]{16}$').hasMatch(raw['code']))
    throw const FormatException();
  final expiry = DateTime.parse(raw['expiresAt']);
  if (!expiry.isUtc ||
      !expiry.isAfter(now) ||
      expiry.difference(now) > const Duration(minutes: 10))
    throw const FormatException();
  return (code: raw['code'] as String, expires: expiry);
}

// Only mounted inside a visible, authenticated Support workspace.
class DiscordLink extends StatefulWidget {
  const DiscordLink({super.key, required this.session});
  final DesktopSession session;
  @override
  State<DiscordLink> createState() => _DiscordLinkState();
}

class _DiscordLinkState extends State<DiscordLink> {
  DiscordCode? value;
  Timer? expiry;
  bool busy = false, failed = false, copied = false, copyFailed = false;
  @override
  void dispose() {
    expiry?.cancel();
    super.dispose();
  }

  Future<void> create() async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = copied = copyFailed = false;
    });
    try {
      final raw =
          await widget.session.postJson('support/discord/link-code', {});
      if (!mounted) return;
      final now = DateTime.now();
      final code = parseDiscordCode(raw, now);
      value = code;
      expiry = Timer(code.expires.difference(now), clear);
    } catch (_) {
      if (mounted) failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void clear() {
    expiry?.cancel();
    setState(() {
      value = null;
      copied = copyFailed = false;
    });
  }

  Future<void> copy(DiscordCode code) async {
    if (!code.expires.isAfter(DateTime.now())) {
      clear();
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: code.code));
      if (mounted && value == code)
        setState(() {
          copied = true;
          copyFailed = false;
        });
    } catch (_) {
      if (mounted && value == code) setState(() => copyFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final code = value;
    return Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (code == null) ...[
            TextButton.icon(
                onPressed: busy ? null : create,
                icon: const DesktopIcon(Icons.forum_outlined, size: 14),
                label: Text(busy
                    ? tr('Creating code…', 'Oppretter kode…', 'Creando código…')
                    : tr('Connect Discord', 'Koble til Discord',
                        'Conectar Discord'))),
            if (failed)
              Text(tr(
                  'Could not confirm the code. Request a new one.',
                  'Kunne ikke bekrefte koden. Be om en ny.',
                  'No se pudo confirmar el código. Solicita otro.'))
          ] else ...[
            Text(
                tr(
                    'In Discord, run /tickets, choose Link account, then enter this code.',
                    'I Discord, kjør /tickets, velg Link account og skriv inn koden.',
                    'En Discord, usa /tickets, elige Link account e introduce este código.'),
                style: DesktopStyle(context).secondary),
            SelectableText(code.code,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace')),
            TextButton.icon(
                onPressed: () => copy(code),
                icon: const DesktopIcon(Icons.copy, size: 14),
                label: Text(copied
                    ? tr('Copied', 'Kopiert', 'Copiado')
                    : tr('Copy code', 'Kopier kode', 'Copiar código'))),
            Text(
                '${tr("Expires", "Utløper", "Caduca")} ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(code.expires.toLocal()))}',
                style: DesktopStyle(context).secondary),
            IconButton(
                onPressed: clear,
                tooltip: tr('Hide code', 'Skjul kode', 'Ocultar código'),
                icon: const DesktopIcon(Icons.close, size: 14)),
            if (copyFailed)
              Text(tr(
                  'Select the code and copy it manually.',
                  'Velg og kopier koden manuelt.',
                  'Selecciona y copia el código manualmente.'))
          ]
        ]);
  }
}
