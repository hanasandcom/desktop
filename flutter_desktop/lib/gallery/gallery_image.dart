import 'dart:typed_data';
import '../desktop_icon.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'gallery_library.dart';

/// Private, widget-owned image. Dispose decoded pixels when the tile leaves
/// the viewport or the signed-in session changes.
class GalleryImage extends StatefulWidget {
  const GalleryImage({
    super.key,
    required this.photo,
    required this.library,
    this.original = false,
  }) : source = null;
  const GalleryImage.fromBytes(
      {super.key, required this.source, this.original = false})
      : photo = null,
        library = null;
  final Future<Uint8List> Function()? source;
  final GalleryPhoto? photo;
  final GalleryLibrary? library;
  final bool original;

  @override
  State<GalleryImage> createState() => _GalleryImageState();
}

class _GalleryImageState extends State<GalleryImage> {
  ui.Image? _image;
  bool _failed = false;
  bool _loading = false;
  bool _active = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.valuesOf(context).enabled;
    if (_image == null && !_failed && !_loading && _active) {
      _load();
    }
  }

  Future<void> _load() async {
    _loading = true;
    try {
      final bytes = widget.source != null
          ? await widget.source!()
          : await widget.library!.read(
              widget.photo!,
              original: widget.original,
              current: () => mounted && _active,
            );
      if (!mounted || bytes == null) return;
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (!mounted) return;
          final limit = widget.original ? 4096 : 420;
          final longest = math.max(descriptor.width, descriptor.height);
          final codec = await descriptor.instantiateCodec(
            targetWidth: longest <= limit
                ? null
                : math.max(1, (descriptor.width * limit / longest).round()),
            targetHeight: longest <= limit
                ? null
                : math.max(1, (descriptor.height * limit / longest).round()),
          );
          try {
            final frame = await codec.getNextFrame();
            if (!mounted) {
              frame.image.dispose();
              return;
            }
            setState(() => _image = frame.image);
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      if (!widget.original)
        return const Center(
            child: DesktopIcon(Icons.broken_image_outlined, size: 16));
      return Center(
          child: IconButton(
        tooltip: switch (Localizations.localeOf(context).languageCode) {
          'nb' => 'Prøv igjen',
          'es' => 'Reintentar',
          _ => 'Retry',
        },
        icon: const DesktopIcon(Icons.refresh, size: 16),
        onPressed: () {
          setState(() => _failed = false);
          _load();
        },
      ));
    }
    if (_image == null) {
      return widget.original
          ? const Center(child: CircularProgressIndicator.adaptive())
          : ColoredBox(color: Theme.of(context).colorScheme.surfaceContainer);
    }
    return RawImage(
        image: _image, fit: widget.original ? BoxFit.contain : BoxFit.cover);
  }
}
