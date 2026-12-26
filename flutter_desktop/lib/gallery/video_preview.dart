import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../desktop_icon.dart';
import '../destinations.dart';
import 'cdn_preview.dart';

// Only pass a private local file to the OS decoder. Never forward CDN request
// credentials, user-controlled filenames or a remote URL to a media plugin.
String containerExtension(CdnPreview file) {
  final bytes = file.bytes;
  bool signature(int offset, String magic) =>
      bytes.length >= offset + magic.length &&
      String.fromCharCodes(bytes, offset, offset + magic.length) == magic;
  switch (file.type) {
    case 'video/mp4':
    case 'video/quicktime':
      if (signature(4, 'ftyp') || signature(4, 'moov') || signature(4, 'mdat'))
        return file.type == 'video/mp4' ? 'mp4' : 'mov';
    case 'video/ogg':
      if (signature(0, 'OggS')) return 'ogv';
    case 'video/webm':
      if (signature(0, '\x1a\x45\xdf\xa3')) return 'webm';
  }
  throw const FormatException();
}

class VideoPreview extends StatefulWidget {
  const VideoPreview({super.key, required this.file});
  final CdnPreview file;
  @override
  State<VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<VideoPreview> {
  VideoPlayerController? player;
  Directory? folder;
  bool failed = false;
  int epoch = 0;
  @override
  void initState() {
    super.initState();
    prepare();
  }

  @override
  void didUpdateWidget(VideoPreview old) {
    super.didUpdateWidget(old);
    if (old.file != widget.file) {
      release();
      failed = false;
      prepare();
    }
  }

  Future<void> prepare() async {
    final generation = ++epoch;
    final file = widget.file;
    Directory? dir;
    VideoPlayerController? controller;
    try {
      final ext = containerExtension(file);
      dir = await Directory.systemTemp.createTemp('hanasand-preview-');
      if (!mounted || generation != epoch) return;
      final local = File.fromUri(dir.uri.resolve('media.$ext'));
      await local.writeAsBytes(file.bytes, flush: true);
      if (!mounted || generation != epoch) return;
      controller = VideoPlayerController.file(local);
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (!mounted || generation != epoch) return;
      setState(() {
        player = controller;
        folder = dir;
      });
      controller = null;
      dir = null;
    } catch (_) {
      if (mounted && generation == epoch) setState(() => failed = true);
    } finally {
      await cleanup(controller, dir);
    }
  }

  static Future<void> cleanup(
      VideoPlayerController? controller, Directory? dir) async {
    try {
      await controller?.dispose().timeout(const Duration(seconds: 5));
    } catch (_) {
      /* Still remove the temporary copy if the native player stopped. */
    }
    if (dir == null) return;
    for (var i = 0; i < 4; i++) {
      try {
        await dir.delete(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(Duration(milliseconds: 100 * (i + 1)));
      }
    }
  }

  void release() {
    epoch++;
    unawaited(cleanup(player, folder));
    player = null;
    folder = null;
  }

  @override
  void dispose() {
    release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final controller = player;
    final unavailable = Text(tr('Video preview unavailable',
        'Videoen kan ikke vises', 'Vista previa de vídeo no disponible'));
    if (failed) return unavailable;
    if (controller == null)
      return const Center(child: CircularProgressIndicator.adaptive());
    return ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: controller,
        builder: (context, state, child) {
          if (state.hasError) return unavailable;
          final duration = state.duration.inMilliseconds;
          return Column(children: [
            Flexible(
                child: Center(
                    child: AspectRatio(
                        aspectRatio: state.aspectRatio, child: child))),
            Row(children: [
              IconButton(
                  tooltip: state.isPlaying
                      ? tr('Pause', 'Pause', 'Pausa')
                      : tr('Play', 'Spill av', 'Reproducir'),
                  icon: DesktopIcon(
                      state.isPlaying ? Icons.pause_rounded : Icons.play_arrow,
                      size: 18),
                  onPressed: () async {
                    try {
                      if (state.isPlaying) {
                        await controller.pause();
                      } else {
                        if (state.isCompleted)
                          await controller.seekTo(Duration.zero);
                        if (mounted && player == controller)
                          await controller.play();
                      }
                    } catch (_) {
                      if (mounted && player == controller)
                        setState(() => failed = true);
                    }
                  }),
              Expanded(
                  child: Slider(
                      value: state.position.inMilliseconds
                          .clamp(0, duration)
                          .toDouble(),
                      max: duration > 0 ? duration.toDouble() : 1,
                      semanticFormatterCallback: (value) =>
                          Duration(milliseconds: value.round())
                              .toString()
                              .split('.')
                              .first,
                      onChanged: duration <= 0
                          ? null
                          : (v) async {
                              try {
                                await controller
                                    .seekTo(Duration(milliseconds: v.round()));
                              } catch (_) {
                                if (mounted && player == controller)
                                  setState(() => failed = true);
                              }
                            })),
              Text(state.position.toString().split('.').first)
            ])
          ]);
        },
        child: Semantics(
            label: tr('Video preview', 'Videovisning', 'Vista previa de vídeo'),
            child: VideoPlayer(controller)));
  }
}
