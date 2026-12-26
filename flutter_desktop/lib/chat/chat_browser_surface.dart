part of 'chat_browser.dart';

Widget _surface(
    BuildContext context, BrowserFrame frame, bool expanded, _Send? send) {
  final colors = Theme.of(context).colorScheme;
  final size = frame.size;
  return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: AspectRatio(
          aspectRatio: size.aspectRatio,
          child: LayoutBuilder(builder: (context, box) {
            void point(String type, Offset at) {
              if (!(Offset.zero & box.biggest).contains(at)) return;
              send?.call({
                'type': type,
                'x': (at.dx * size.width / box.maxWidth).floor(),
                'y': (at.dy * size.height / box.maxHeight).floor()
              });
            }

            final view = CustomPaint(
                foregroundPainter: frame.cursor == null
                    ? null
                    : _Pointer(frame, expanded, colors),
                child: _Raster(
                    frame.image!,
                    size,
                    const Center(
                        child: DesktopIcon(Icons.broken_image_outlined))));
            if (send == null) return view;
            return Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent &&
                      event.scrollDelta.dy != 0) {
                    GestureBinding.instance.pointerSignalResolver
                        .register(event, (_) {
                      send({
                        'type': 'scroll',
                        'deltaY': event.scrollDelta.dy.clamp(-4096, 4096)
                      });
                    });
                  }
                },
                child: MouseRegion(
                    onHover: (e) => point('move', e.localPosition),
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (e) => point('click', e.localPosition),
                        child: view)));
          })));
}

// Session pixels bypass Flutter's global image cache. Only one decode is
// active per surface, with newer incoming frames replacing queued work.
class _Raster extends StatefulWidget {
  const _Raster(this.bytes, this.viewport, this.fallback);
  final Uint8List bytes;
  final Size? viewport;
  final Widget fallback;
  @override
  State<_Raster> createState() => _RasterState();
}

class _RasterState extends State<_Raster> {
  ui.Image? image;
  bool failed = false, busy = false;
  @override
  void initState() {
    super.initState();
    decode();
  }

  @override
  void didUpdateWidget(_Raster oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.bytes != oldWidget.bytes) decode();
  }

  Future<void> decode() async {
    if (busy) return;
    busy = true;
    final bytes = widget.bytes, viewport = widget.viewport;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? next;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (viewport == null
          ? descriptor.width <= 1024 && descriptor.height <= 1024
          : descriptor.width == viewport.width &&
              descriptor.height == viewport.height) {
        codec = await descriptor.instantiateCodec(
            targetWidth: viewport == null ? 44 : null);
        if (codec.frameCount == 1) next = (await codec.getNextFrame()).image;
      }
    } catch (_) {
      // Malformed or unsupported raster. Keep the fallback local.
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
      busy = false;
    }
    if (!mounted) {
      next?.dispose();
      return;
    }
    setState(() {
      image?.dispose();
      image = next;
      failed = next == null;
    });
    if (bytes != widget.bytes) decode();
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => image == null
      ? (failed ? widget.fallback : const SizedBox.expand())
      : RawImage(image: image, fit: BoxFit.contain);
}

class _Pointer extends CustomPainter {
  _Pointer(this.frame, this.expanded, this.colors);
  final BrowserFrame frame;
  final bool expanded;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final p = frame.cursor!;
    final (start, end, edge, glow) = colors.brightness == Brightness.light
        ? (
            const Color(0xffffffff),
            const Color(0xffe3e5e7),
            const Color(0xff24262a),
            const Color(0xfffff4d6)
          )
        : colors.surface == const Color(0xff101112)
            ? (
                const Color(0xff505967),
                const Color(0xff171b23),
                const Color(0xfff3f5f8),
                const Color(0xffc7deff)
              )
            : (
                const Color(0xff494947),
                const Color(0xff171719),
                const Color(0xfffffaf0),
                const Color(0xffffefce)
              );
    canvas.save();
    canvas.translate(p.dx * size.width / frame.size.width,
        p.dy * size.height / frame.size.height);
    const center = Offset(8, 9);
    canvas.drawCircle(
        center,
        36,
        Paint()
          ..shader = ui.Gradient.radial(center, 36, [
            glow.withValues(alpha: .32),
            glow.withValues(alpha: .11),
            glow.withValues(alpha: 0)
          ], const [
            0,
            .45,
            .71
          ]));
    if (frame.clicked)
      canvas.drawCircle(
          Offset.zero,
          12,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = edge.withValues(alpha: .85)
            ..strokeWidth = 1.5);
    canvas.scale(expanded ? 1 : 20 / 24);
    canvas.translate(-2, -2);
    final shape = Path()
      ..moveTo(2, 3)
      ..quadraticBezierTo(1, .7, 3.5, 1.6)
      ..lineTo(21, 9.2)
      ..quadraticBezierTo(23.6, 10.4, 20.8, 11.7)
      ..lineTo(13, 14.6)
      ..lineTo(9.7, 23)
      ..quadraticBezierTo(8.6, 25.5, 7.6, 22.8)
      ..close();
    canvas.drawShadow(shape, const Color(0x50000000), 3, false);
    canvas.drawPath(
        shape,
        Paint()
          ..shader = ui.Gradient.linear(
              Offset.zero, const Offset(17, 26), [start, end]));
    canvas.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = edge
          ..strokeWidth = 1.4);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Pointer old) =>
      frame != old.frame || expanded != old.expanded || colors != old.colors;
}
