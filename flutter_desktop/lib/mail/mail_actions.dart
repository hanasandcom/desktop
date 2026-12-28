part of 'mail_pane.dart';

extension _MailActions on _MailboxState {
  Iterable<_Json> get _chosenRows =>
      _messages.where((m) => _selected.contains(m['id']));

  Map<String, String> get _moveTargets => {
        for (final box in _folders)
          if (_field(box, 'id').isNotEmpty &&
              box['id'] != _folder &&
              _field(box, 'name').isNotEmpty)
            _field(box, 'id'): _field(box, 'name')
      };

  List<PopupMenuEntry<String>> _items(_Json? row, {bool contextMenu = false}) {
    final role = _folders.where((f) => f['id'] == _folder).firstOrNull?['role'];
    final rows = row == null ? _chosenRows : [row];
    final junk = role == 'junk' || rows.every((m) => m['isJunk'] == true);
    final options = <String, String>{
      if (contextMenu) ...{
        if (rows.any((m) => m['isRead'] != true))
          'read': tr('Mark read', 'Merk som lest', 'Marcar como leído'),
        if (rows.any((m) => m['isRead'] == true))
          'unread': tr('Mark unread', 'Merk som ulest', 'Marcar como no leído'),
        'archive': tr('Archive', 'Arkiver', 'Archivar'),
        if (role != 'trash')
          'trash':
              tr('Move to trash', 'Flytt til papirkurv', 'Mover a la papelera'),
      },
      if (rows.any((m) => m['isFlagged'] != true))
        'flag': tr('Star', 'Merk med stjerne', 'Destacar'),
      if (rows.any((m) => m['isFlagged'] == true))
        'unflag': tr('Unstar', 'Fjern stjerne', 'Quitar estrella'),
      if (role == 'trash')
        'restore': tr('Restore to inbox', 'Gjenopprett til innboks',
            'Restaurar a la bandeja de entrada')
      else if (junk)
        'ham': tr('Not junk', 'Ikke søppelpost', 'No es spam')
      else
        'junk': tr('Move to junk', 'Flytt til søppelpost', 'Mover a spam'),
    };
    final move = tr('Move to', 'Flytt til', 'Mover a');
    return [
      for (final item in options.entries)
        PopupMenuItem(value: item.key, child: Text(item.value)),
      if (_moveTargets.isNotEmpty) const PopupMenuDivider(),
      for (final box in _moveTargets.entries)
        PopupMenuItem(
            value: 'move/${box.key}',
            child: Text('$move ${box.value}',
                maxLines: 1, overflow: TextOverflow.ellipsis))
    ];
  }

  void Function(String) _choose(List<String> ids) {
    final owner = _account, box = _folder, generation = _generation;
    return (action) {
      if (!mounted ||
          !_active ||
          generation != _generation ||
          owner != _account ||
          box != _folder ||
          _setup ||
          _showReminders) return;
      if (action.startsWith('move/')) {
        _act('move', ids, to: action.substring(5));
      } else {
        _act(action, ids);
      }
    };
  }

  Widget _moreActions(List<String> ids,
          {required bool busy, _Json? row, bool selection = false}) =>
      PopupMenuButton<String>(
          enabled: !busy,
          tooltip: tr('More actions', 'Flere handlinger', 'Más acciones'),
          child: selection
              ? SizedBox(
                  height: 24,
                  child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 3,
                      children: [
                        DesktopIcon(Icons.folder_outlined,
                            style: SymbolStyle.sidebar,
                            size: _mailSymbolSide,
                            color: DesktopTheme.of(context).accent),
                        DesktopIcon(Icons.keyboard_arrow_down_rounded,
                            size: 10, color: DesktopTheme.of(context).accent)
                      ]))
              : const SizedBox.square(
                  dimension: 40,
                  child:
                      Center(child: DesktopIcon(Icons.more_horiz, size: 19))),
          position: PopupMenuPosition.under,
          itemBuilder: (_) => _items(row),
          onSelected: _choose(ids));
  Future<void> _contextActions(_Json row, Offset global) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final offset = overlay.globalToLocal(global);
    final id = row['id'] as String;
    final multiple = _selected.contains(id) && _selected.length > 1;
    final choose = _choose(multiple ? _selected.toList() : [id]);
    final result = await showMenu<String>(
        context: context,
        position: RelativeRect.fromRect(
            offset & Size.zero, Offset.zero & overlay.size),
        items: _items(multiple ? null : row, contextMenu: true));
    if (result != null) choose(result);
  }
}
