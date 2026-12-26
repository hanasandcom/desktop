part of 'chat_pane.dart';

class _QueueTray extends StatelessWidget {
  const _QueueTray(this.store);
  final ChatStore store;

  Future<void> edit(BuildContext context, FollowUp item) async {
    if (!store.beginEdit(item)) return;
    String? result;
    var value = item.text;
    try {
      result = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(context.copy('Edit follow-up',
                      'Rediger oppfølging', 'Editar pregunta')),
                  scrollable: true,
                  content: SizedBox(
                      width: 420,
                      child: TextFormField(
                          autofocus: true,
                          initialValue: value,
                          minLines: 1,
                          maxLines: 5,
                          maxLength: 16384,
                          decoration: const InputDecoration(counterText: ''),
                          onChanged: (text) => value = text)),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child:
                            Text(context.copy('Cancel', 'Avbryt', 'Cancelar'))),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, value),
                        child: Text(context.copy('Save', 'Lagre', 'Guardar')))
                  ]));
    } finally {
      store.endEdit(item, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = store.queue;
    return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 108),
        child: ReorderableListView.builder(
            primary: false,
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            itemCount: items.length,
            onReorderItem: (i, j) => store.moveFollowUp(items[i], j),
            itemBuilder: (ctx, i) {
              final item = items[i];
              return SizedBox(
                  key: ObjectKey(item),
                  height: 36,
                  child: Row(children: [
                    ReorderableDragStartListener(
                        index: i,
                        child: Tooltip(
                            message: context.copy(
                                'Drag to reorder',
                                'Dra for å endre rekkefølgen',
                                'Arrastra para reordenar'),
                            child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 6),
                                child: DesktopIcon(Icons.more_horiz,
                                    style: SymbolStyle.queue, size: 18)))),
                    Expanded(
                        child: InkWell(
                            onTap: () => edit(context, item),
                            child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(item.text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis)))),
                    if (i == 0 && !store.busy)
                      IconButton(
                          tooltip: context.copy(
                              'Send now', 'Send nå', 'Enviar ahora'),
                          icon: const DesktopIcon(Icons.send_outlined,
                              style: SymbolStyle.queue, size: 18),
                          onPressed: store.ready ? store.sendNext : null),
                    if (i > 0)
                      IconButton(
                          tooltip: context.copy('Move to front', 'Flytt først',
                              'Mover al principio'),
                          icon: const DesktopIcon(
                              Icons.subdirectory_arrow_right,
                              style: SymbolStyle.queue,
                              size: 18),
                          onPressed: () => store.moveFollowUp(item, 0)),
                    IconButton(
                        tooltip: context.copy('Edit follow-up',
                            'Rediger oppfølging', 'Editar pregunta'),
                        icon: const DesktopIcon(Icons.edit_outlined,
                            style: SymbolStyle.queue, size: 18),
                        onPressed: () => edit(context, item)),
                    IconButton(
                        tooltip: context.copy('Remove follow-up',
                            'Fjern oppfølging', 'Quitar pregunta'),
                        icon: const DesktopIcon(Icons.delete_outline,
                            style: SymbolStyle.queue, size: 18),
                        onPressed: () => store.removeFollowUp(item))
                  ]));
            }));
  }
}
