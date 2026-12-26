import 'desktop_icon.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'destinations.dart';
import 'session.dart';

const _endpoint = 'user/self/ssh-keys';
const _types = {
  'ssh-ed25519',
  'ssh-rsa',
  'ecdsa-sha2-nistp256',
  'ecdsa-sha2-nistp384',
  'ecdsa-sha2-nistp521',
  'sk-ssh-ed25519@openssh.com',
  'sk-ecdsa-sha2-nistp256@openssh.com'
};

// Only the public key type and blob are sent. Local comments can contain
// workstation names and are unnecessary for identifying the profile key.
({String line, String fingerprint})? profilePublicKey(String text) {
  if (text.length > 16384 ||
      text.contains(RegExp(r'[\r\n\x00]')) ||
      text.contains('PRIVATE KEY')) return null;
  final parts = text.trim().split(RegExp(r'\s+'));
  if (parts.length < 2 ||
      !_types.contains(parts.first) ||
      !RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(parts[1])) return null;
  try {
    final blob = base64Decode(parts[1]);
    if (base64Encode(blob).replaceAll('=', '') != parts[1].replaceAll('=', ''))
      return null;
    final n = parts.first.length;
    if (blob.length < 4 + n + 5 ||
        blob.buffer.asByteData().getUint32(0) != n ||
        ascii.decode(blob.sublist(4, 4 + n)) != parts.first) return null;
    final size = blob.buffer.asByteData().getUint32(4 + n);
    if (size == 0 || size > blob.length - 8 - n) return null;
    if (parts.first == 'ssh-ed25519' &&
        (size != 32 || blob.length != 8 + n + 32)) return null;
    return (
      line: '${parts.first} ${base64Encode(blob)}',
      fingerprint:
          'SHA256:${base64Encode(sha256.convert(blob).bytes).replaceAll("=", "")}'
    );
  } on FormatException {
    return null;
  }
}

typedef _Key = ({String id, String name, String fingerprint});
_Key _parse(dynamic row) {
  if (row is! Map ||
      !RegExp(r'^[1-9][0-9]{0,9}$').hasMatch('${row["id"]}') ||
      row['name'] is! String ||
      row['fingerprint'] is! String ||
      !(row['fingerprint'] as String).startsWith('SHA256:'))
    throw const FormatException();
  return (
    id: row['id'].toString(),
    name: row['name'] as String,
    fingerprint: row['fingerprint'] as String
  );
}

class ProfileSsh extends StatefulWidget {
  const ProfileSsh({super.key, required this.session});
  final DesktopSession session;
  @override
  State<ProfileSsh> createState() => _ProfileSshState();
}

class _ProfileSshState extends State<ProfileSsh> {
  final name = TextEditingController(), keyText = TextEditingController();
  List<_Key>? keys;
  _Key? remove;
  bool busy = false, adding = false, review = false, failed = false;
  String tr(String a, String b, String c) => context.tr(a, b, c);
  DesktopSession get session => widget.session.organization == 'personal'
      ? widget.session
      : widget.session.forOrganization('personal');
  @override
  void dispose() {
    name.dispose();
    keyText.dispose();
    super.dispose();
  }

  void clear() {
    name.clear();
    keyText.clear();
    remove = null;
    review = adding = false;
  }

  Future<List<_Key>> fetch() async {
    final response = await session.getJson(_endpoint);
    if (response is! Map || response['keys'] is! List)
      throw const FormatException();
    return (response['keys'] as List).map(_parse).toList();
  }

  Future<void> run({bool write = false}) async {
    if (busy || !TickerMode.valuesOf(context).enabled) return;
    final target = remove,
        parsed = profilePublicKey(keyText.text),
        label = name.text.trim();
    if (write &&
        (failed ||
            !review ||
            keys == null ||
            target == null &&
                (parsed == null || label.isEmpty || label.length > 100)))
      return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final current = await fetch();
      if (!mounted) return;
      if (write) {
        if (!TickerMode.valuesOf(context).enabled) return;
        if (target != null) {
          if (!current.contains(target)) throw const FormatException();
          final receipt = await session.deleteJson('$_endpoint/${target.id}');
          if (receipt is! Map || receipt['ok'] != true)
            throw const FormatException();
          current.remove(target);
        } else {
          if (current.any((k) => k.fingerprint == parsed!.fingerprint))
            throw const FormatException();
          final receipt = await session
              .postJson(_endpoint, {'name': label, 'publicKey': parsed!.line});
          if (receipt is! Map) throw const FormatException();
          final result = _parse(receipt['key']);
          if (result.fingerprint != parsed.fingerprint || result.name != label)
            throw const FormatException();
          current.add(result);
        }
      }
      if (mounted) {
        keys = current;
        clear();
      }
    } catch (_) {
      if (mounted) {
        failed = true;
        keys = null;
        clear();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsed = profilePublicKey(keyText.text);
    final duplicate = parsed != null &&
        keys?.any((k) => k.fingerprint == parsed.fingerprint) == true;
    final valid = name.text.trim().isNotEmpty &&
        name.text.trim().length <= 100 &&
        parsed != null &&
        !duplicate;
    final add = tr('Add SSH key', 'Legg til SSH-nøkkel', 'Añadir clave SSH');
    final revoke =
        tr('Remove SSH key', 'Fjern SSH-nøkkel', 'Eliminar clave SSH');
    return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(tr('SSH keys', 'SSH-nøkler', 'Claves SSH')),
        onExpansionChanged: (open) {
          if (open && keys == null) run();
          if (!open && !busy) setState(clear);
        },
        children: [
          if (busy) const LinearProgressIndicator(),
          if (failed)
            TextButton.icon(
                onPressed: busy ? null : () => run(),
                icon: const DesktopIcon(Icons.refresh),
                label: Text(tr('Reload SSH keys', 'Last inn SSH-nøkler på nytt',
                    'Volver a cargar claves SSH'))),
          if (keys != null && !review && !adding) ...[
            for (final entry in keys!)
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.name),
                  subtitle: SelectableText(entry.fingerprint),
                  trailing: IconButton(
                      tooltip: revoke,
                      icon: const DesktopIcon(Icons.delete_outline),
                      onPressed: busy
                          ? null
                          : () => setState(() {
                                remove = entry;
                                review = true;
                              }))),
            TextButton.icon(
                onPressed: busy ? null : () => setState(() => adding = true),
                icon: const DesktopIcon(Icons.add),
                label: Text(add))
          ],
          if (adding && !review) ...[
            TextField(
                controller: name,
                decoration:
                    InputDecoration(labelText: tr('Name', 'Navn', 'Nombre')),
                onChanged: (_) => setState(() {})),
            TextField(
                controller: keyText,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                    labelText: tr('OpenSSH public key',
                        'Offentlig OpenSSH-nøkkel', 'Clave pública OpenSSH'),
                    errorText: duplicate
                        ? tr('Already added', 'Allerede lagt til', 'Ya añadida')
                        : keyText.text.isNotEmpty && parsed == null
                            ? tr(
                                'Enter one public key',
                                'Skriv inn én offentlig nøkkel',
                                'Introduce una clave pública')
                            : null),
                onChanged: (_) => setState(() {}))
          ],
          if (review) ...[
            Text(remove?.name ?? name.text.trim(),
                style: Theme.of(context).textTheme.titleMedium),
            SelectableText(remove?.fingerprint ?? parsed!.fingerprint),
            const SizedBox(height: 8),
            Text(remove == null
                ? tr(
                    'Add this key to Inspur and OVH?',
                    'Legg til nøkkelen på Inspur og OVH?',
                    '¿Añadir esta clave a Inspur y OVH?')
                : tr(
                    'Remove this key from Inspur and OVH?',
                    'Fjern nøkkelen fra Inspur og OVH?',
                    '¿Eliminar esta clave de Inspur y OVH?'))
          ],
          if (adding || review)
            OverflowBar(alignment: MainAxisAlignment.end, children: [
              TextButton(
                  onPressed: busy ? null : () => setState(clear),
                  child: Text(
                      MaterialLocalizations.of(context).cancelButtonLabel)),
              if (review)
                FilledButton(
                    style: remove == null
                        ? null
                        : FilledButton.styleFrom(
                            backgroundColor:
                                Theme.of(context).colorScheme.error,
                            foregroundColor:
                                Theme.of(context).colorScheme.onError),
                    onPressed: busy ? null : () => run(write: true),
                    child: Text(remove == null ? add : revoke))
              else
                FilledButton(
                    onPressed:
                        valid ? () => setState(() => review = true) : null,
                    child: Text(tr('Review', 'Se gjennom', 'Revisar')))
            ])
        ]);
  }
}
