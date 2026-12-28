import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import '../desktop_icon.dart';
import '../desktop_theme.dart';
import '../desktop_style.dart';
import 'package:url_launcher/url_launcher.dart';

typedef ContactSender = Future<String> Function(Map<String, String>, String);

Future<String> _send(Map<String, String> data, String key) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Future<String> submit() async {
    final r = await client.postUrl(
        Uri.https('api.hanasand.com', '/api/commercial/contact-requests'));
    r.followRedirects = false;
    r.headers.contentType = ContentType.json;
    r.headers.set('Idempotency-Key', key);
    r.add(utf8.encode(jsonEncode(data)));
    final response = await r.close();
    if (response.statusCode < 200 || response.statusCode >= 300)
      throw const FormatException();
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 65536) throw const FormatException();
      bytes.addAll(chunk);
    }
    final receipt = jsonDecode(utf8.decode(bytes));
    if (receipt is! Map ||
        receipt['error'] != null ||
        receipt['accepted'] != true ||
        receipt['ticketId'] is! String ||
        receipt['ticketId'].isEmpty) throw const FormatException();
    return receipt['ticketId'];
  }

  try {
    return await submit().timeout(const Duration(seconds: 20));
  } finally {
    client.close(force: true);
  }
}

class ContactPage extends StatelessWidget {
  const ContactPage(
      {super.key, required this.page, required this.onBack, this.reviewState});
  final Map page;
  final VoidCallback onBack;
  final String? reviewState;

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    final email = (page['links'] as List)
        .firstWhere((link) => link['route'].startsWith('mailto:'));
    final introduction = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Row(children: [
            Expanded(
                child: Text(page['title'],
                    style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        color: theme.text,
                        letterSpacing: 0))),
            IconButton(
                tooltip: context.tr('Back', 'Tilbake', 'Volver'),
                onPressed: onBack,
                icon: const DesktopIcon(Icons.arrow_back, size: 16))
          ]),
          Text(page['intro'],
              style: TextStyle(
                  fontSize: 14, color: theme.textSecondary, letterSpacing: 0)),
          TextButton.icon(
              style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: theme.accent,
                  textStyle: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
              icon: DesktopIcon(Icons.mail_outline,
                  size: 12, color: theme.accent),
              label: Text(email['title'].replaceFirst('Email ', '')),
              onPressed: () async {
                try {
                  if (await launchUrl(Uri.parse(email['route']),
                      mode: LaunchMode.externalApplication)) return;
                } catch (_) {}
                if (context.mounted)
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Could not open the email app.')));
              })
        ]);
    return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 28, 28, 32),
        child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: LayoutBuilder(builder: (context, box) {
                  final form = desktopGroup(
                      context,
                      page['eyebrow'],
                      ContactForm(
                          key: const ValueKey('contact-form'),
                          reviewState: reviewState));
                  final wide = box.maxWidth >= 588;
                  return Flex(
                      direction: wide ? Axis.horizontal : Axis.vertical,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: wide ? 18 : 14,
                      children: [
                        SizedBox(
                            width: wide
                                ? min(330.0, box.maxWidth - 378)
                                : box.maxWidth,
                            child: introduction),
                        SizedBox(
                            width: wide
                                ? max(360.0, box.maxWidth - 348)
                                : box.maxWidth,
                            child: form)
                      ]);
                }))));
  }
}

class ContactForm extends StatefulWidget {
  const ContactForm({super.key, this.submit = _send, this.reviewState});
  final String? reviewState;
  final ContactSender submit;
  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  @override
  void initState() {
    super.initState();
    final state = widget.reviewState;
    if (state != null && state.startsWith('contact-')) {
      values.addAll({
        'name': 'Visual Review',
        'email': 'review@example.invalid',
        'company': 'Example',
        'subject': 'Monitoring options',
        'message': 'How can I configure alerts for my team?'
      });
      busy = state == 'contact-sending';
      error = state == 'contact-error';
      if (state == 'contact-received') ticket = 'T123';
    }
  }

  bool get valid =>
      (values['name'] ?? '').trim().isNotEmpty &&
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
          .hasMatch((values['email'] ?? '').trim()) &&
      (values['subject'] ?? '').trim().characters.length >= 5 &&
      (values['message'] ?? '').trim().characters.length >= 20;
  final values = <String, String>{};
  String? prior, key, ticket;
  bool busy = false, error = false;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  Future<void> send() async {
    if (busy || !valid || widget.reviewState != null) return;
    final body = {
      'company': '',
      for (final entry in values.entries) entry.key: entry.value.trim(),
      'source': '/contact'
    };
    final encoded = jsonEncode(body);
    if (prior != encoded) {
      prior = encoded;
      final random = Random.secure();
      key = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    }
    setState(() {
      ticket = null;
      error = false;
      busy = true;
    });
    try {
      ticket = await widget.submit(body, key!);
    } catch (_) {
      error = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = DesktopTheme.of(context);
    final caption = TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: theme.textSecondary,
        letterSpacing: 0);
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          for (final item in [
            ('name', tr('Name', 'Navn', 'Nombre'), 200),
            ('email', tr('Email', 'E-post', 'Correo'), 320),
            (
              'company',
              tr('Company or team (optional)', 'Bedrift eller team (valgfritt)',
                  'Empresa o equipo (opcional)'),
              300
            ),
            ('subject', tr('Subject', 'Emne', 'Asunto'), 300),
            ('message', tr('Message', 'Melding', 'Mensaje'), 8000)
          ])
            Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(item.$2, style: caption),
                  Semantics(
                      label: item.$2,
                      child: SizedBox(
                          height: item.$1 == 'message' ? 140 : 34,
                          child: TextFormField(
                              initialValue: values[item.$1],
                              enabled: !busy,
                              maxLength: item.$3,
                              onChanged: (value) => setState(() {
                                    values[item.$1] = value;
                                    error = false;
                                    ticket = null;
                                  }),
                              keyboardType: item.$1 == 'email'
                                  ? TextInputType.emailAddress
                                  : null,
                              maxLines: item.$1 == 'message' ? null : 1,
                              expands: item.$1 == 'message',
                              textAlignVertical: item.$1 == 'message'
                                  ? TextAlignVertical.top
                                  : TextAlignVertical.center,
                              style: const TextStyle(
                                  fontSize: 13, letterSpacing: 0),
                              decoration: InputDecoration(
                                  hintText:
                                      item.$1 == 'message' ? null : item.$2,
                                  counterText: '',
                                  filled: true,
                                  fillColor: theme.cardRaised,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 5),
                                  enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide:
                                          BorderSide(color: theme.divider)),
                                  focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(
                                          color: theme.textSecondary))))))
                ]),
          if (error)
            notice(
                theme,
                tr(
                    'Unable to send the request right now.',
                    'Kunne ikke sende akkurat nå.',
                    'No se pudo enviar la solicitud.'),
                false),
          if (ticket != null)
            notice(
                theme,
                tr(
                    'We received your request and will reply by email. Ticket $ticket.',
                    'Forespørsel mottatt · $ticket',
                    'Solicitud recibida · $ticket'),
                true),
          OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                  backgroundColor: theme.cardRaised,
                  foregroundColor: theme.text,
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                  side: BorderSide(color: theme.divider.withValues(alpha: .8)),
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w400)),
              onPressed: busy || !valid ? null : send,
              icon: DesktopIcon(
                  busy ? Icons.hourglass_empty : Icons.send_outlined,
                  size: 13),
              label: Text(busy
                  ? tr('Sending…', 'Sender…', 'Enviando…')
                  : tr('Send request', 'Send forespørsel', 'Enviar solicitud')))
        ]);
  }

  Widget notice(DesktopTheme theme, String message, bool success) {
    final accent = success ? theme.success : theme.danger;
    return Semantics(
        liveRegion: true,
        child: Stack(children: [
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                  color: theme.cardRaised
                      .withValues(alpha: theme.isLight ? .78 : .72),
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: theme.divider.withValues(alpha: .7))),
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    SizedBox(
                        width: 18,
                        child: DesktopIcon(
                            success
                                ? Icons.check_circle_outline
                                : Icons.error_outline,
                            size: 14,
                            color: accent)),
                    Expanded(
                        child: SelectableText(message,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: theme.textSecondary)))
                  ])),
          Positioned(
              left: 0,
              top: 8,
              bottom: 8,
              width: 2,
              child: ColoredBox(color: accent))
        ]));
  }
}
