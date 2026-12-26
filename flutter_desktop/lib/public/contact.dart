import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';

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

class ContactForm extends StatefulWidget {
  const ContactForm({super.key, this.submit = _send});
  final ContactSender submit;
  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  final form = GlobalKey<FormState>();
  final values = <String, String>{};
  String? prior, key, ticket;
  bool busy = false, error = false;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  Future<void> send() async {
    if (busy || !form.currentState!.validate()) return;
    form.currentState!.save();
    final body = {...values, 'source': '/contact'};
    final encoded = jsonEncode(body);
    if (prior != encoded) {
      prior = encoded;
      final random = Random.secure();
      key = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    }
    setState(() {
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
    if (ticket != null)
      return SelectableText(tr('Request received · $ticket',
          'Forespørsel mottatt · $ticket', 'Solicitud recibida · $ticket'));
    return Form(
        key: form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final item in [
            ('name', tr('Name', 'Navn', 'Nombre'), 200),
            ('email', tr('Email', 'E-post', 'Correo'), 320),
            (
              'company',
              tr('Company (optional)', 'Bedrift (valgfritt)',
                  'Empresa (opcional)'),
              300
            ),
            ('subject', tr('Subject', 'Emne', 'Asunto'), 300),
            ('message', tr('Message', 'Melding', 'Mensaje'), 8000)
          ])
            Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextFormField(
                    enabled: !busy,
                    maxLength: item.$3,
                    maxLines: item.$1 == 'message' ? 5 : 1,
                    decoration:
                        InputDecoration(labelText: item.$2, counterText: ''),
                    onSaved: (value) => values[item.$1] = value!.trim(),
                    validator: (value) {
                      final v = value?.trim() ?? '';
                      if (v.isEmpty && item.$1 != 'company')
                        return tr('Required', 'Påkrevd', 'Obligatorio');
                      if (item.$1 == 'email' &&
                          !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v))
                        return tr('Check email', 'Kontroller e-post',
                            'Revisa el correo');
                      if (item.$1 == 'message' && v.length < 20)
                        return tr('Minimum 20 characters', 'Minst 20 tegn',
                            'Mínimo 20 caracteres');
                      return null;
                    })),
          const SizedBox(height: 12),
          if (error)
            Text(tr(
                'Delivery unconfirmed. Retry.',
                'Levering ubekreftet. Prøv igjen.',
                'Entrega sin confirmar. Reintenta.')),
          FilledButton(
              onPressed: busy ? null : send,
              child: Text(
                  tr('Send request', 'Send forespørsel', 'Enviar solicitud')))
        ]));
  }
}
