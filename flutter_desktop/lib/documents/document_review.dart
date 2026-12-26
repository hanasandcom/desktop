part of 'documents_pane.dart';

class _Review extends StatefulWidget {
  const _Review({required this.pages, required this.index});
  final List<DocumentPage> pages;
  final int index;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  late int index = widget.index;
  final transform = TransformationController();
  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  void reset() => transform.value = Matrix4.identity();
  void step(int delta) {
    final next = index + delta;
    if (next < 0 || next >= widget.pages.length) return;
    reset();
    setState(() => index = next);
  }

  void zoom(double factor) {
    final old = transform.value.getMaxScaleOnAxis();
    final target = (old * factor).clamp(1.0, 6.0);
    if (target == 1) {
      reset();
      return;
    }
    final box = surface.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final center = box.size.center(Offset.zero);
    final anchor = transform.toScene(center);
    transform.value = Matrix4.identity()
      ..setEntry(0, 0, target)
      ..setEntry(1, 1, target)
      ..setEntry(0, 3, center.dx - anchor.dx * target)
      ..setEntry(1, 3, center.dy - anchor.dy * target);
  }

  final surface = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final page = widget.pages[index];
    Widget action(IconData icon, String tooltip, VoidCallback? f) => IconButton(
        icon: DesktopIcon(icon, size: 16), tooltip: tooltip, onPressed: f);
    return Dialog.fullscreen(
        child: CallbackShortcuts(
            bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => step(-1),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => step(1),
          const SingleActivator(LogicalKeyboardKey.minus): () => zoom(.8),
          const SingleActivator(LogicalKeyboardKey.equal): () => zoom(1.25),
          const SingleActivator(LogicalKeyboardKey.digit0): reset,
        },
            child: Focus(
                autofocus: true,
                child: SafeArea(
                    child: Column(children: [
                  Row(children: [
                    action(Icons.close, context.tr('Close', 'Lukk', 'Cerrar'),
                        () => Navigator.pop(context)),
                    Expanded(
                        child: Text(page.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (widget.pages.length > 1) ...[
                      action(
                          Icons.chevron_left,
                          context.tr('Previous page', 'Forrige side',
                              'Página anterior'),
                          index == 0 ? null : () => step(-1)),
                      Text('${index + 1} / ${widget.pages.length}'),
                      action(
                          Icons.chevron_right,
                          context.tr(
                              'Next page', 'Neste side', 'Página siguiente'),
                          index + 1 == widget.pages.length
                              ? null
                              : () => step(1)),
                    ],
                  ]),
                  const Divider(height: 1),
                  Expanded(
                      child: InteractiveViewer(
                          key: surface,
                          transformationController: transform,
                          maxScale: 6,
                          child: SizedBox.expand(
                              child: RotatedBox(
                                  quarterTurns: page.turns,
                                  child: _Thumbnail(
                                      key: ObjectKey(page),
                                      page: page,
                                      full: true,
                                      unavailable: context.tr(
                                          'Preview unavailable',
                                          'Forhåndsvisning utilgjengelig',
                                          'Vista previa no disponible')))))),
                  Wrap(children: [
                    action(
                        Icons.zoom_out,
                        context.tr('Zoom out', 'Zoom ut', 'Alejar'),
                        () => zoom(.8)),
                    action(
                        Icons.fit_screen_outlined,
                        context.tr(
                            'Fit page', 'Tilpass side', 'Ajustar página'),
                        reset),
                    action(
                        Icons.zoom_in,
                        context.tr('Zoom in', 'Zoom inn', 'Acercar'),
                        () => zoom(1.25)),
                    action(
                        Icons.rotate_right,
                        context.tr('Rotate right', 'Roter til høyre',
                            'Girar a la derecha'), () {
                      reset();
                      setState(() => page.turns = (page.turns + 1) % 4);
                    })
                  ])
                ])))));
  }
}
