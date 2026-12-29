import '../desktop_icon.dart';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../gallery/gallery_image.dart';
import '../gallery/gallery_library.dart';

const previewPrefix = 'data:image/jpeg;base64,';
const imageBudget = 20 * 1024 * 1024;

class ChatImage {
  ChatImage({this.photo, this.preview});
  GalleryPhoto? photo;
  Uint8List? preview;

  static GalleryPhoto? reference(Object? raw, String owner) {
    if (raw is! Map ||
        raw['name'] is! String ||
        (raw['name'] as String).trim().isEmpty ||
        (raw['name'] as String).length > 240) return null;
    try {
      return GalleryPhoto.decode(raw, owner);
    } on FormatException {
      return null;
    }
  }

  static Uint8List? decodePreview(Object? value) {
    if (value is! String ||
        value.length > 12288 ||
        !value.startsWith(previewPrefix + '/9j/') ||
        !RegExp(r'^[A-Za-z0-9+/]+={0,2}$')
            .hasMatch(value.substring(previewPrefix.length))) return null;
    try {
      final bytes = base64Decode(value.substring(previewPrefix.length));
      if (bytes.length >= 4 &&
          bytes[bytes.length - 2] == 255 &&
          bytes.last == 217) return bytes;
    } on FormatException {
      return null;
    }
    return null;
  }
}

class ChatUpload {
  ChatUpload(this.name, this.jpeg, this.preview, this.inputBytes);
  final String name;
  final Uint8List jpeg, preview;
  final int inputBytes;
  String? uploadedId;
  String draftType = 'image/jpeg';
  Uint8List? _original;
  Uint8List get draftBytes => _original ?? jpeg;
  bool get sendable => jpeg.isNotEmpty;

  static Future<ChatUpload> fromDraft(
      String name, String type, Uint8List bytes) async {
    if (type.startsWith('image/') && bytes.length <= imageBudget) {
      try {
        final upload = await prepare(
            XFile.fromData(bytes, name: name, mimeType: type), imageBudget);
        return upload
          ..draftType = type
          .._original = bytes;
      } catch (_) {
        /* Retain undecodable images as files rather than dropping them. */
      }
    }
    return ChatUpload(name, Uint8List(0), Uint8List(0), bytes.length)
      ..draftType = type
      .._original = bytes;
  }

  Map<String, dynamic> get file =>
      {'id': uploadedId!, 'name': name, 'type': 'image/jpeg'};

  static Future<ChatUpload> prepare(XFile file, int remaining) async {
    final size = await file.length();
    if (size <= 0 || size > remaining) throw const FormatException();
    final bytes = await file.readAsBytes();
    if (size != bytes.length) throw const FormatException();
    final name = file.name.replaceAll(RegExp(r'[\x00-\x1f\x7f/\\]'), '').trim();
    final safeName =
        name.isNotEmpty && utf8.encode(name).length <= 180 ? name : 'image.jpg';
    final pixels = await _pixels(bytes, 2048);
    try {
      final data = await pixels.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw const FormatException();
      final width = pixels.width, height = pixels.height;
      // Re-encode oriented pixels, without copying source EXIF or location data.
      return await Isolate.run(
          () => _encode(data, width, height, safeName, size));
    } finally {
      pixels.dispose();
    }
  }

  static ChatUpload _encode(
      ByteData data, int width, int height, String name, int size) {
    final image = img.Image.fromBytes(
        width: width, height: height, bytes: data.buffer, numChannels: 4);
    final jpeg = img.encodeJpg(image, quality: 82);
    if (jpeg.length > 4 * 1024 * 1024) throw const FormatException();
    for (final maxSide in [192, 128, 96]) {
      final ratio = math.min(1.0, maxSide / math.max(width, height));
      final scaled = img.copyResize(image,
          width: math.max(1, (width * ratio).round()),
          height: math.max(1, (height * ratio).round()));
      final thumbnail = img.encodeJpg(scaled, quality: 35);
      if (thumbnail.length <= 8192)
        return ChatUpload(name, jpeg, thumbnail, size);
    }
    throw const FormatException();
  }
}

Future<ui.Image> _pixels(Uint8List bytes, int limit) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width * descriptor.height > 64000000)
        throw const FormatException();
      final ratio =
          math.min(1.0, limit / math.max(descriptor.width, descriptor.height));
      final codec = await descriptor.instantiateCodec(
          targetWidth: math.max(1, (descriptor.width * ratio).round()),
          targetHeight: math.max(1, (descriptor.height * ratio).round()));
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

class ChatImages extends StatelessWidget {
  const ChatImages(this.images, this.library, {super.key, this.strip = false});
  final bool strip;
  final List<ChatImage> images;
  final GalleryLibrary library;
  @override
  Widget build(BuildContext context) => strip
      ? SizedBox(
          height: 108,
          child: ListView.separated(
              scrollDirection: Axis.horizontal,
              reverse: true,
              itemCount: images.length > 25 ? 25 : images.length,
              separatorBuilder: (_, __) => const SizedBox(width: 7),
              itemBuilder: (context, i) => _tile(context,
                  images[(images.length > 25 ? 25 : images.length) - 1 - i])))
      : Wrap(spacing: 6, runSpacing: 6, children: [
          for (final image in images) _tile(context, image),
        ]);

  Widget _tile(BuildContext context, ChatImage image) {
    final photo = image.photo;
    final preview = image.preview;
    final name = photo?.name ?? 'Image';
    return Semantics(
        label: name,
        button: photo != null,
        child: InkWell(
          onTap: photo == null
              ? null
              : () => showDialog<void>(
                  context: context,
                  builder: (dialog) => Dialog(
                          child: Stack(fit: StackFit.expand, children: [
                        InteractiveViewer(
                            maxScale: 6,
                            child: GalleryImage(
                                photo: photo,
                                library: library,
                                original: true)),
                        Align(
                            alignment: Alignment.topRight,
                            child: CloseButton(
                                onPressed: () => Navigator.pop(dialog))),
                      ]))),
          child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox.square(
                dimension: strip ? 108 : 112,
                child: photo != null
                    ? GalleryImage(
                        key: ValueKey((library, photo.id)),
                        photo: photo,
                        library: library)
                    : preview != null
                        ? PrivatePreview(preview, key: ObjectKey(preview))
                        : ColoredBox(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            child: const Center(
                                child: DesktopIcon(Icons.image_outlined))),
              )),
        ));
  }
}

// Keep transient JPEGs out of Flutter's process-wide ImageCache.
class PrivatePreview extends StatefulWidget {
  const PrivatePreview(this.bytes, {super.key});
  final Uint8List bytes;
  @override
  State<PrivatePreview> createState() => _PrivatePreviewState();
}

class _PrivatePreviewState extends State<PrivatePreview> {
  ui.Image? image;
  @override
  void initState() {
    super.initState();
    _pixels(widget.bytes, 256).then((value) {
      if (!mounted) {
        value.dispose();
        return;
      }
      setState(() => image = value);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => image == null
      ? const DesktopIcon(Icons.image_outlined)
      : RawImage(image: image, fit: BoxFit.cover);
}
