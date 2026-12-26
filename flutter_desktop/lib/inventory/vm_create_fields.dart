part of 'vm_create.dart';

extension _Fields on _VmCreateState {
  Widget picker(String label, String selected, Map<String, String> options,
          ValueChanged<String> changed) =>
      DropdownButtonFormField<String>(
          key: ValueKey((label, selected)),
          initialValue: selected,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final e in options.entries)
              DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value, overflow: TextOverflow.ellipsis))
          ],
          onChanged: (v) {
            if (v != null && v != selected) edit(() => changed(v));
          });
  Widget section(String title, List<Widget> children) => ExpansionTile(
      key: ValueKey(title),
      tilePadding: EdgeInsets.zero,
      dense: true,
      title: Text(title),
      childrenPadding: const EdgeInsets.only(bottom: 8),
      children: children);
  Widget checks(Map<String, String> options, Set<String> values,
          void Function(String, bool) changed) =>
      Align(
          alignment: Alignment.centerLeft,
          child: Wrap(children: [
            for (final entry in options.entries)
              SizedBox(
                  width: 164,
                  child: CheckboxListTile(
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      value: values.contains(entry.key),
                      title: Text(entry.value),
                      onChanged: (v) =>
                          edit(() => changed(entry.key, v == true))))
          ]));
  Widget number(String title, int value, ValueChanged<int> changed) => Expanded(
      child: TextFormField(
          initialValue: '$value',
          decoration: InputDecoration(labelText: title),
          keyboardType: TextInputType.number,
          onChanged: (v) => edit(() => changed(int.tryParse(v) ?? 0))));
  Widget fields() {
    final index = allocations.indexOf(size);
    final basics = [
      TextField(
          controller: name,
          readOnly: widget.resume != null,
          autofocus: widget.resume == null,
          onChanged: (_) => edit(() {}),
          decoration: InputDecoration(
              labelText: tr('VM name', 'VM-navn', 'Nombre de VM'))),
      picker(tr('Operating system', 'Operativsystem', 'Sistema operativo'), os,
          operatingSystems, (v) {
        os = v;
        if (applied.isNotEmpty) resetPlan();
        if (!supportsApt(os)) {
          packages.clear();
          setup.packages = '';
        }
        if (os != 'ubuntu-24.04') setup.services.removeWhere(games.containsKey);
        if (!custom && (os.endsWith('desktop') || os == 'kali'))
          size = allocations.last;
      }),
      picker(tr('Resources', 'Ressurser', 'Recursos'),
          custom ? 'custom' : '$index', {
        for (int i = 0; i < allocations.length; i++)
          '$i': allocations[i].label(tr('disk', 'disk', 'disco')),
        'custom': tr('Custom', 'Tilpasset', 'Personalizados')
      }, (v) {
        custom = v == 'custom';
        if (!custom) {
          size = allocations[int.parse(v)];
        } else if (size.$3 < 20) {
          size = (size.$1, size.$2, 40);
        }
      })
    ];
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
              builder: (_, c) => c.maxWidth < 640
                  ? Column(children: basics)
                  : Row(children: [
                      for (int i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 14),
                        Expanded(
                            flex: i == 2
                                ? 18
                                : i == 1
                                    ? 11
                                    : 9,
                            child: basics[i])
                      ]
                    ])),
          if (custom) const SizedBox(height: 12),
          if (custom)
            Row(children: [
              number('vCPU', size.$1, (n) => size = (n, size.$2, size.$3)),
              const SizedBox(width: 12),
              number('RAM (GB)', size.$2, (n) => size = (size.$1, n, size.$3)),
              const SizedBox(width: 12),
              number(tr('Disk (GB)', 'Disk (GB)', 'Disco (GB)'), size.$3,
                  (n) => size = (size.$1, size.$2, n))
            ]),
          const SizedBox(height: 16),
          TextField(
              controller: prompt,
              onSubmitted: (_) => generate(),
              onChanged: (_) => edit(() {}),
              decoration: InputDecoration(
                  prefixIcon: IconButton(
                      tooltip: tr(
                          'Generate setup (Enter)',
                          'Generer oppsett (Enter)',
                          'Generar configuración (Intro)'),
                      icon: const DesktopIcon(Icons.auto_awesome_outlined),
                      onPressed: generate),
                  hintText: tr(
                      'Describe what you want to build',
                      'Beskriv hva du vil lage',
                      'Describe lo que quieres crear'),
                  suffixIcon: applied.isEmpty
                      ? null
                      : IconButton(
                          tooltip: tr('Clear setup', 'Tøm oppsett',
                              'Borrar configuración'),
                          onPressed: () => edit(resetPlan),
                          icon: const DesktopIcon(Icons.clear)))),
          if (setup.summary.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(setup.summary)),
          section(
              tr('Or select manually', 'Eller velg manuelt',
                  'O selecciona manualmente'),
              [
                section(tr('Services', 'Tjenester', 'Servicios'), [
                  checks({...catalog}..remove('minecraft-java'), setup.services,
                      (id, selected) {
                    if (selected) {
                      setup.services.add(id);
                    } else {
                      setup.services.remove(id);
                      if (id == 'website') setup.website = null;
                      if (id == 'nodejs') setup.files = {};
                    }
                  })
                ]),
                if (supportsApt(os))
                  section(tr('Packages', 'Pakker', 'Paquetes'), [
                    TextField(
                        controller: packages,
                        decoration: const InputDecoration(
                            labelText: 'APT', hintText: 'git, curl'),
                        onChanged: (s) => edit(() => setup.packages = s))
                  ]),
                section(
                    tr('Game server', 'Spillserver', 'Servidor de juegos'), [
                  picker(
                      tr('Game', 'Spill', 'Juego'),
                      setup.minecraft ? 'minecraft-java' : setup.game ?? 'none',
                      {
                        'none': tr('None', 'Ingen', 'Ninguno'),
                        'minecraft-java': 'Minecraft Java',
                        if (os == 'ubuntu-24.04')
                          for (final g in games.entries) g.key: g.value.$1
                      }, (v) {
                    setup.services.removeWhere(games.containsKey);
                    setup.services.remove('minecraft-java');
                    setup.accepted = false;
                    setup.addons.clear();
                    if (v != 'none') setup.services.add(v);
                  })
                ]),
                if (setup.minecraft)
                  section(
                      tr('Minecraft settings', 'Minecraft-innstillinger',
                          'Ajustes de Minecraft'),
                      [
                        picker(
                            tr('Server type', 'Servertype', 'Tipo de servidor'),
                            setup.loader,
                            {for (final v in loaders.keys) v: v}, (v) {
                          setup.loader = v;
                          setup.addons.clear();
                        }),
                        checks(
                            {for (final id in loaders[setup.loader]!) id: id},
                            setup.addons,
                            (id, selected) => selected
                                ? setup.addons.add(id)
                                : setup.addons.remove(id)),
                        Row(children: [
                          Expanded(
                              child: CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  value: setup.accepted,
                                  title: Text(tr(
                                      'I accept the Minecraft EULA',
                                      'Jeg godtar Minecraft-lisensen',
                                      'Acepto el EULA de Minecraft')),
                                  onChanged: (v) =>
                                      edit(() => setup.accepted = v == true))),
                          TextButton.icon(
                              icon: const DesktopIcon(Icons.open_in_new,
                                  size: 16),
                              label: Text(
                                  tr('Read EULA', 'Les lisensen', 'Leer EULA')),
                              onPressed: () async {
                                const link =
                                    'https://www.minecraft.net/en-us/eula';
                                try {
                                  if (await launchUrl(Uri.parse(link),
                                      mode: LaunchMode.externalApplication))
                                    return;
                                } catch (_) {}
                                if (current) editLinkError(link);
                              })
                        ])
                      ]),
                if (setup.services.contains('website'))
                  section(
                      tr('Website settings', 'Nettstedsinnstillinger',
                          'Configuración web'),
                      [
                        for (final e in {
                          'title': tr('Title', 'Tittel', 'Título'),
                          'tagline': tr('Tagline', 'Slagord', 'Lema'),
                          'contactEmail': tr('Email', 'E-post', 'Correo')
                        }.entries)
                          TextFormField(
                              key: ValueKey((setup, e.key)),
                              initialValue: setup.website?[e.key] ?? '',
                              decoration: InputDecoration(labelText: e.value),
                              onChanged: (v) => edit(() {
                                    setup.website ??= {
                                      'title': '',
                                      'tagline': '',
                                      'sections': []
                                    };
                                    setup.website![e.key] = v;
                                  }))
                      ])
              ])
        ]);
  }

  Widget summaryView() {
    final site = setup.website;
    return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
              '${name.text.trim()} · ${widget.organization.isEmpty || widget.organization == "personal" ? tr("Personal", "Personlig", "Personal") : widget.organization}',
              style: Theme.of(context).textTheme.titleMedium),
          Text(
              '${operatingSystems[os]} · ${size.label(tr("disk", "disk", "disco"))}'),
          if (setup.services.isNotEmpty)
            Text(setup.services.map(serviceLabel).join(', ')),
          if (setup.apt.isNotEmpty) Text('APT · ${setup.apt.join(", ")}'),
          if (setup.minecraft)
            Text([setup.loader, ...setup.addons].join(' · ')),
          if (site != null) ...[
            Text([site['title'], site['tagline'], site['contactEmail']]
                .whereType<String>()
                .where((s) => s.isNotEmpty)
                .join(' · ')),
            for (final item in site['sections'])
              Text('${item["heading"]} — ${item["body"]}'),
            for (final item in site['gallery'] ?? [])
              Text('${item["alt"]} · ${item["url"]}')
          ],
          if (setup.files.isNotEmpty)
            Text(tr(
                'These files will run on the VM.',
                'Disse filene kjøres på VM-en.',
                'Estos archivos se ejecutarán en la VM.')),
          for (final file in setup.files.entries)
            section(file.key, [
              SelectableText(file.value,
                  style: const TextStyle(fontFamily: 'monospace'))
            ])
        ]);
  }
}
