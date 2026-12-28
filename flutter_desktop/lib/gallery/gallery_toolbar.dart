part of 'gallery_pane.dart';

extension _GalleryToolbar on _LibraryViewState {
  Widget _actionsMenu(bool wide, bool full) {
    final a = _album;
    PopupMenuItem<String> item(String key, IconData icon, String title) =>
        PopupMenuItem(
            value: key,
            child: Row(children: [
              DesktopIcon(icon, size: 16),
              const SizedBox(width: 12),
              Flexible(child: Text(title))
            ]));
    return PopupMenuButton<String>(
        enabled: !_writing,
        tooltip: _tr('Photo actions', 'Bildevalg', 'Acciones de fotos'),
        icon: const DesktopIcon(Icons.more_horiz, size: 16),
        onSelected: (key) => _run(key, a),
        itemBuilder: (_) => [
              if (!full || _trash)
                item('upload', Icons.upload_outlined,
                    _tr('Upload photos', 'Last opp bilder', 'Subir fotos')),
              item(
                  'review',
                  Icons.photo_library_outlined,
                  _tr('Review local photos', 'Se lokale bilder',
                      'Revisar fotos locales')),
              if (!wide)
                item('new', Icons.create_new_folder_outlined,
                    _tr('New album', 'Nytt album', 'Nuevo álbum')),
              if (a == null &&
                  !_trash &&
                  _photos.isNotEmpty &&
                  _albums.any((v) => v.role != 'viewer'))
                item('select', Icons.add_photo_alternate_outlined,
                    _tr('Add to album', 'Legg til i album', 'Añadir al álbum')),
              if (a != null) ...[
                const PopupMenuDivider(),
                item(
                    'pin',
                    Icons.push_pin_outlined,
                    a.pinned
                        ? _tr('Unpin', 'Løsne', 'Desfijar')
                        : _tr('Pin album', 'Fest album', 'Fijar álbum')),
                if (a.role != 'owner')
                  item('leave', Icons.logout,
                      _tr('Leave album', 'Forlat album', 'Salir del álbum')),
                if (a.role == 'owner') ...[
                  item(
                      'share',
                      Icons.people_outline,
                      _tr('Manage access', 'Administrer tilgang',
                          'Gestionar acceso')),
                  item(
                      'rename',
                      Icons.edit_outlined,
                      _tr('Rename album', 'Gi album nytt navn',
                          'Renombrar álbum')),
                  item('delete', Icons.delete_outline,
                      _tr('Delete album', 'Slett album', 'Eliminar álbum')),
                ]
              ]
            ]);
  }

  Widget _selectionBar() => Row(children: [
        IconButton(
            tooltip: _tr('Cancel', 'Avbryt', 'Cancelar'),
            icon: const DesktopIcon(Icons.close, size: 14),
            onPressed: _writing
                ? null
                : () => _updateToolbar(() {
                      _picked.clear();
                      _selecting = false;
                    })),
        Expanded(child: Text('${_picked.length} / 500')),
        PopupMenuButton<GalleryAlbum>(
            enabled: _picked.isNotEmpty && !_writing,
            onSelected: (a) => _run('add', a),
            itemBuilder: (_) => [
                  for (final a in _albums)
                    if (a.role != 'viewer')
                      PopupMenuItem(value: a, child: Text(a.name))
                ],
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_tr(
                    'Add to album', 'Legg til i album', 'Añadir al álbum'))))
      ]);

  Future<String?> _ask(String title, String initial,
      {String? warning, bool creating = false}) {
    var name = initial;
    return showDialog<String>(
        barrierDismissible: false,
        context: context,
        builder: (ctx) => CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      Navigator.pop(ctx),
                },
                child: StatefulBuilder(
                    builder: (ctx, update) => AlertDialog(
                            backgroundColor:
                                Theme.of(ctx).colorScheme.surfaceContainerLow,
                            title: Text(title),
                            content: warning != null
                                ? Text(warning)
                                : TextFormField(
                                    autofocus: true,
                                    initialValue: initial,
                                    maxLength: 120,
                                    decoration: InputDecoration(
                                        counterText: '',
                                        hintText: _tr('Album name', 'Albumnavn',
                                            'Nombre del álbum')),
                                    onChanged: (v) => update(() => name = v),
                                    onFieldSubmitted: (v) {
                                      if (v.trim().isNotEmpty)
                                        Navigator.pop(ctx, v.trim());
                                    }),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: Text(
                                      _tr('Cancel', 'Avbryt', 'Cancelar'))),
                              FilledButton(
                                  onPressed: name.trim().isEmpty
                                      ? null
                                      : () {
                                          Navigator.pop(ctx, name.trim());
                                        },
                                  child: Text(warning == null
                                      ? creating
                                          ? _tr('Create', 'Opprett', 'Crear')
                                          : _tr('Save', 'Lagre', 'Guardar')
                                      : title))
                            ]))));
  }

  Future<void> _run(String key, GalleryAlbum? album,
      {GalleryPhoto? photo}) async {
    if (_writing || !mounted || !_active) return;
    final version = _scope;
    bool current() => mounted && _active && version == _scope;
    final actions = GalleryActions(widget.session, current);
    _updateToolbar(() => _writing = true);
    void notify(String text) {
      if (current())
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(text)));
    }

    try {
      switch (key) {
        case 'share':
          await showDialog<void>(
              context: context,
              builder: (ctx) => AlbumDialog(
                  album: album!,
                  actions: GalleryActions(
                      widget.session, () => current() && ctx.mounted)));
          break;
        case 'leave':
          if (await _ask(_tr('Leave album', 'Forlat album', 'Salir del álbum'),
                      album!.name,
                      warning: _tr(
                          'Leave ${album.name}?',
                          'Forlate ${album.name}?',
                          '¿Salir de ${album.name}?')) ==
                  null ||
              !current()) return;
          await actions.changeMember(album, null, widget.session.userId, null);
          if (current()) _open();
          break;
        case 'select':
          _updateToolbar(() => _selecting = true);
          return;
        case 'review':
          final picked = await openFiles(acceptedTypeGroups: [
            XTypeGroup(label: 'Images', extensions: photoTypes.keys.toList())
          ]);
          if (!current() || picked.isEmpty) return;
          final unique = {for (final f in picked) f.path: f};
          if (!context.mounted) return;
          await showDialog<void>(
              context: context,
              builder: (_) =>
                  LocalReview(files: unique.values.toList(), active: current));
          return;
        case 'upload':
          final files = await openFiles(acceptedTypeGroups: [
            XTypeGroup(label: 'Images', extensions: photoTypes.keys.toList())
          ]);
          if (files.isEmpty || !current()) return;
          var done = 0;
          for (final file in files) {
            if (!current()) return;
            _updateToolbar(() => _progress = '${done + 1} / ${files.length}');
            try {
              await actions.upload(file);
              done++;
            } catch (_) {
              break;
            }
          }
          notify(_tr(
              'Uploaded $done of ${files.length}',
              'Lastet opp $done av ${files.length}',
              'Se subieron $done de ${files.length}'));
          if (current() && done > 0) _open();
          return;
        case 'new':
        case 'rename':
          final editing = key == 'rename';
          final value = await _ask(
              editing
                  ? _tr('Rename album', 'Gi album nytt navn', 'Renombrar álbum')
                  : _tr('Create album', 'Opprett album', 'Crear álbum'),
              editing ? album!.name : '',
              creating: !editing);
          if (!current() || value == null) return;
          final id = await actions.saveName(value, editing ? album : null);
          if (!current()) return;
          await _loadAlbums();
          if (current()) {
            final a = _albums.where((v) => v.id == id).firstOrNull;
            if (a != null) _open(album: a);
          }
          return;
        case 'delete':
          final name = album!.name;
          if (await _ask(_tr('Delete album', 'Slett album', 'Eliminar álbum'),
                      name,
                      warning: _tr(
                          'Delete “$name”? Photos stay in the library.',
                          'Slette «$name»? Bildene blir i biblioteket.',
                          '¿Eliminar «$name»? Las fotos seguirán en la biblioteca.')) ==
                  null ||
              !current()) return;
          await actions.delete(album);
          if (current()) _open();
          break;
        case 'pin':
          await actions.pin(album!);
          break;
        case 'add':
          final n = await actions.add(album!, _picked);
          notify(_tr('Added $n to ${album.name}', 'La til $n i ${album.name}',
              'Se añadieron $n a ${album.name}'));
          if (current()) _open(album: album);
          break;
        case 'remove':
          if (await _ask(_tr('Remove photo', 'Fjern bilde', 'Quitar foto'),
                      album!.name,
                      warning: _tr(
                          'Remove from ${album.name}?',
                          'Fjerne fra ${album.name}?',
                          '¿Quitar de ${album.name}?')) ==
                  null ||
              !current()) return;
          await actions.remove(album, photo!);
          if (current()) _open(album: album);
          break;
      }
      if (mounted && _active) await _loadAlbums();
    } catch (_) {
      notify(_tr(
          'Could not confirm changes. Refresh and try again.',
          'Kunne ikke bekrefte endringene. Oppdater og prøv igjen.',
          'No se pudieron confirmar los cambios. Actualiza e inténtalo de nuevo.'));
    } finally {
      if (mounted)
        _updateToolbar(() {
          _writing = false;
          _progress = null;
        });
    }
  }
}
