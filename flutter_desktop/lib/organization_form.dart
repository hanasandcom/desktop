part of 'organization_settings.dart';

String _display(BuildContext c, Object? value) => switch (value) {
      'active_destinations' =>
        c.tr('Active destinations', 'Aktive mål', 'Destinos activos'),
      'manual_selection' =>
        c.tr('Manual selection', 'Manuelt valg', 'Selección manual'),
      'disabled' => c.tr('Disabled', 'Deaktivert', 'Desactivado'),
      'members' => c.tr('Members', 'Medlemmer', 'Miembros'),
      'admins' => c.tr('Admins', 'Administratorer', 'Administradores'),
      'owners' => c.tr('Owners', 'Eiere', 'Propietarios'),
      'active' => c.tr('Active', 'Aktiv', 'Activa'),
      'archived' => c.tr('Archived', 'Arkivert', 'Archivada'),
      'admin' => c.tr('Admin', 'Administrator', 'Administrador'),
      'reader' => c.tr('Reader', 'Leser', 'Lector'),
      'owner' => c.tr('Owner', 'Eier', 'Propietario'),
      'content' => c.tr('Content', 'Innhold', 'Contenido'),
      _ => value.toString()
    };

extension _Form on _OrganizationSettingsState {
  Widget _form(BuildContext c, OrganizationPolicy data) {
    final style = DesktopStyle(c);
    final labels = {
      'name': c.tr('Organization name', 'Organisasjonsnavn',
          'Nombre de la organización'),
      'slug': c.tr('Slug', 'Kortnavn', 'Identificador'),
      'defaultWebhookPolicy':
          c.tr('Webhook policy', 'Webhook-regler', 'Política de webhooks'),
      'alertVisibilityPolicy': c.tr(
          'Event visibility', 'Hendelsessynlighet', 'Visibilidad de eventos'),
      'lifecycleStatus': c.tr('Lifecycle', 'Livssyklus', 'Ciclo de vida'),
      'retentionDays':
          c.tr('Retention days', 'Lagringstid i dager', 'Días de retención')
    };
    final values = {...data.values, ...draft};
    Widget field(String key) {
      final label = labels[key]!;
      final value = values[key];
      final choices = _choices[key];
      void change(Object? next) => updateField(data, key, next);
      final input = InputDecoration(
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          enabledBorder: style.border(style.rule),
          focusedBorder: style.border(style.muted));
      final child = !data.editable.contains(key)
          ? SelectableText(
              choices == null ? value.toString() : _display(c, value),
              style: DesktopStyle.label)
          : choices != null
              ? DropdownButtonFormField<String>(
                  initialValue: value,
                  isExpanded: true,
                  decoration: input,
                  items: [
                    for (final v in choices)
                      DropdownMenuItem(
                          value: v,
                          child:
                              Text(_display(c, v), style: DesktopStyle.label))
                  ],
                  onChanged: saving ? null : change)
              : TextFormField(
                  initialValue: value?.toString() ?? '',
                  enabled: !saving,
                  style: DesktopStyle.label,
                  decoration: input,
                  onChanged: (text) => change(key == 'retentionDays'
                      ? int.tryParse(text, radix: 10)
                      : text.trim()));
      final caption = Text(label,
          style: style.secondary.copyWith(fontWeight: FontWeight.w600));
      final control = Semantics(label: label, child: child);
      final inputBox = key == 'retentionDays'
          ? Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                  SizedBox(width: 120, child: control),
                  Text(c.tr('30–2555 days', '30–2555 dager', '30–2555 días'),
                      style: style.secondary.copyWith(fontSize: 10))
                ])
          : ConstrainedBox(
              constraints:
                  BoxConstraints(maxWidth: choices == null ? 420 : 280),
              child: control);
      return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: LayoutBuilder(
              builder: (_, bounds) => bounds.maxWidth < 400
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [caption, const SizedBox(height: 5), inputBox])
                  : Row(children: [
                      SizedBox(width: 130, child: caption),
                      const SizedBox(width: 10),
                      Flexible(child: inputBox)
                    ])));
    }

    return SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: desktopGroup(
                    c,
                    data.values['name'],
                    Column(
                        key: ValueKey(revision),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_display(c, data.role), style: style.secondary),
                          for (final key in labels.keys) field(key),
                          if (data.editable.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  FilledButton.icon(
                                      onPressed: saving ||
                                              draft.isEmpty ||
                                              !_valid(values)
                                          ? null
                                          : () => submit(data, labels),
                                      icon: const DesktopIcon(Icons.check,
                                          size: 14),
                                      label: Text(saving
                                          ? c.tr('Saving…', 'Lagrer…',
                                              'Guardando…')
                                          : c.tr(
                                              'Save settings',
                                              'Lagre innstillinger',
                                              'Guardar ajustes'))),
                                  OutlinedButton.icon(
                                      onPressed: saving || draft.isEmpty
                                          ? null
                                          : resetFields,
                                      icon: const DesktopIcon(Icons.undo,
                                          size: 14),
                                      label: Text(c.tr('Reset', 'Tilbakestill',
                                          'Restablecer'))),
                                  if (saved)
                                    Semantics(
                                        liveRegion: true,
                                        child: Text(
                                            c.tr('Saved', 'Lagret', 'Guardado'),
                                            style: style.secondary)),
                                  if (!_valid(values))
                                    Text(
                                        c.tr(
                                            'Check the name, slug and retention period.',
                                            'Kontroller navn, kortnavn og lagringstid.',
                                            'Revisa el nombre, el identificador y el plazo.'),
                                        style: style.secondary)
                                ])
                          ]
                        ])))));
  }
}
