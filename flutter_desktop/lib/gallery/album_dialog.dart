import '../desktop_icon.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../destinations.dart';
import 'album_access.dart';
import 'gallery_actions.dart';
import 'gallery_library.dart';

class AlbumDialog extends StatefulWidget {
  const AlbumDialog({super.key, required this.actions, required this.album});
  final GalleryActions actions;
  final GalleryAlbum album;
  @override
  State<AlbumDialog> createState() => _AlbumDialogState();
}

class _AlbumDialogState extends State<AlbumDialog> {
  final account = TextEditingController();
  AlbumAccess? access;
  bool busy = true, failed = false;
  String role = 'viewer';
  String? confirm;
  String tr(String en, String nb, String es) => context.tr(en, nb, es);
  String label(String value) => value == 'viewer'
      ? tr('Viewer', 'Leser', 'Lector')
      : tr('Contributor', 'Bidragsyter', 'Colaborador');
  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    account.dispose();
    super.dispose();
  }

  Future<void> reload([Future<void> Function()? mutation]) async {
    setState(() {
      busy = true;
      failed = false;
      confirm = null;
    });
    try {
      await mutation?.call();
      if (!mounted) return;
      access = await widget.actions.access(widget.album);
      if (mounted) account.clear();
    } catch (_) {
      access = null;
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget memberRole(String value, ValueChanged<String> change) =>
      PopupMenuButton<String>(
          enabled: !busy,
          onSelected: change,
          itemBuilder: (_) => [
                for (final r in roles)
                  PopupMenuItem(value: r, child: Text(label(r)))
              ],
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(label(value)),
                const DesktopIcon(Icons.expand_more, size: 16)
              ])));
  Widget confirmRow(String prompt, Future<void> Function() action) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(prompt),
        Wrap(children: [
          TextButton(
              onPressed: () => setState(() => confirm = null),
              child: Text(tr('Cancel', 'Avbryt', 'Cancelar'))),
          FilledButton(
              onPressed: () => reload(action),
              child: Text(tr('Confirm', 'Bekreft', 'Confirmar')))
        ])
      ]);

  @override
  Widget build(BuildContext context) {
    final state = access, a = widget.album;
    final link = state?.link;
    return AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
        insetPadding: const EdgeInsets.all(12),
        title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  if (busy)
                    const LinearProgressIndicator()
                  else if (failed)
                    TextButton.icon(
                        onPressed: () => reload(),
                        icon: const DesktopIcon(Icons.refresh, size: 16),
                        label: Text(tr(
                            'Could not verify access. Retry',
                            'Kunne ikke bekrefte tilgang. Prøv igjen',
                            'No se pudo verificar el acceso. Reintentar')))
                  else if (state != null) ...[
                    Text(
                        tr('Album members', 'Albummedlemmer',
                            'Miembros del álbum'),
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 10),
                    TextField(
                        controller: account,
                        onChanged: (_) => setState(() {}),
                        maxLength: 80,
                        decoration: InputDecoration(
                            counterText: '',
                            hintText:
                                tr('Account ID', 'Konto-ID', 'ID de cuenta'),
                            border: const OutlineInputBorder(),
                            isDense: true)),
                    Row(children: [
                      memberRole(role, (v) => setState(() => role = v)),
                      const Spacer(),
                      FilledButton(
                          onPressed: !RegExp(r'^[a-zA-Z0-9._-]{3,80}$')
                                      .hasMatch(account.text.trim()) ||
                                  account.text.trim() ==
                                      widget.actions.account ||
                                  state.members.containsKey(account.text.trim())
                              ? null
                              : () => reload(() => widget.actions.changeMember(
                                  a, state, account.text.trim(), role)),
                          child: Text(tr('Add', 'Legg til', 'Añadir')))
                    ]),
                    for (final entry in state.members.entries)
                      if (confirm == entry.key)
                        confirmRow(
                            tr('Remove ${entry.key}?', 'Fjerne ${entry.key}?',
                                '¿Eliminar a ${entry.key}?'),
                            () => widget.actions
                                .changeMember(a, state, entry.key, null))
                      else
                        Row(children: [
                          Expanded(
                              child: Tooltip(
                                  message: entry.key,
                                  child: Text(entry.key,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis))),
                          memberRole(
                              entry.value,
                              (v) => reload(() => widget.actions
                                  .changeMember(a, state, entry.key, v))),
                          IconButton(
                              tooltip: tr('Remove', 'Fjern', 'Eliminar'),
                              onPressed: () =>
                                  setState(() => confirm = entry.key),
                              icon: const DesktopIcon(
                                  Icons.person_remove_outlined,
                                  size: 16))
                        ]),
                    const Divider(height: 28),
                    if (confirm == '#link')
                      confirmRow(
                          link == null
                              ? tr(
                                  'Anyone with the link can view this album. Create link?',
                                  'Alle med lenken kan se albumet. Opprette lenke?',
                                  'Cualquiera con el enlace podrá ver el álbum. ¿Crear enlace?')
                              : tr(
                                  'Disable the current link?',
                                  'Deaktivere lenken?',
                                  '¿Desactivar el enlace?'),
                          () => widget.actions.toggleLink(a, state))
                    else
                      Wrap(children: [
                        if (link != null)
                          TextButton.icon(
                              icon: const DesktopIcon(Icons.copy, size: 16),
                              label: Text(tr('Copy link', 'Kopier lenke',
                                  'Copiar enlace')),
                              onPressed: () async {
                                final actual = await widget.actions
                                    .access(a)
                                    .then((v) => v.link, onError: (_) => null);
                                if (!mounted) return;
                                if (actual != link) {
                                  await reload();
                                  return;
                                }
                                await Clipboard.setData(
                                    ClipboardData(text: link.toString()));
                              }),
                        TextButton.icon(
                            icon: DesktopIcon(
                                link == null ? Icons.link : Icons.link_off,
                                size: 16),
                            label: Text(link == null
                                ? tr(
                                    'Create public link',
                                    'Opprett offentlig lenke',
                                    'Crear enlace público')
                                : tr('Disable link', 'Deaktiver lenke',
                                    'Desactivar enlace')),
                            onPressed: () => setState(() => confirm = '#link'))
                      ])
                  ]
                ]))),
        actions: [
          TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(tr('Done', 'Ferdig', 'Listo')))
        ]);
  }
}
