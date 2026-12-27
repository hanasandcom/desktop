import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

const _videoPath = String.fromEnvironment('VIDEO_SMOKE_PATH');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _PlaybackSmokeApp());
}

class _PlaybackSmokeApp extends StatefulWidget {
  const _PlaybackSmokeApp();

  @override
  State<_PlaybackSmokeApp> createState() => _PlaybackSmokeAppState();
}

class _PlaybackSmokeAppState extends State<_PlaybackSmokeApp> {
  late final VideoPlayerController _controller;
  final GlobalKey _videoFrameKey = GlobalKey();
  bool _exiting = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(_videoPath));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_verifyPlayback());
    });
  }

  Future<void> _verifyPlayback() async {
    try {
      if (_videoPath.isEmpty) throw StateError('VIDEO_SMOKE_PATH is empty');
      await _controller.initialize().timeout(const Duration(seconds: 20));
      final size = _controller.value.size;
      if (!_controller.value.isInitialized ||
          size.width <= 0 ||
          size.height <= 0 ||
          _controller.value.duration <= Duration.zero) {
        throw StateError('Native decoder returned invalid video metadata');
      }

      await _controller.setLooping(true);
      await WidgetsBinding.instance.endOfFrame;
      await _controller.play();
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      var previous = _controller.value.position;
      var advanced = false;
      while (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final value = _controller.value;
        if (value.hasError)
          throw StateError(value.errorDescription ?? 'Decode failed');
        if (value.position > previous + const Duration(milliseconds: 100)) {
          advanced = true;
          break;
        }
        previous = value.position;
      }
      if (!advanced) throw StateError('Playback position did not advance');

      // Verify the decoded native texture is composited into Flutter, not just
      // that metadata loads and the playback clock advances.
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final renderObject = _videoFrameKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw StateError('Video frame boundary was not mounted');
      }
      final frame = await renderObject.toImage(pixelRatio: 1);
      try {
        final rgba = await frame.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (rgba == null)
          throw StateError('Could not read rendered video frame');
        final pixels =
            rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes);
        var visiblePixels = 0;
        for (var i = 0; i < pixels.length; i += 4) {
          if (pixels[i] > 24 || pixels[i + 1] > 24 || pixels[i + 2] > 24) {
            visiblePixels++;
          }
        }
        if (visiblePixels < frame.width * frame.height ~/ 10) {
          throw StateError(
              'Native video texture rendered as a black/empty frame');
        }
      } finally {
        frame.dispose();
      }

      stdout.writeln(
          'NATIVE_VIDEO_PLAYBACK_PASS ${size.width.toInt()}x${size.height.toInt()}');
      await _controller.pause();
      await _finish(0);
    } catch (error, stack) {
      stderr.writeln('NATIVE_VIDEO_PLAYBACK_FAIL $error\n$stack');
      await _finish(1);
    }
  }

  Future<void> _finish(int code) async {
    if (_exiting) return;
    _exiting = true;

    // Remove VideoPlayer and its texture listener before disposing the native
    // controller. Otherwise disposal notifies the still-mounted widget after
    // its Windows texture has been unregistered, producing a teardown error
    // after an otherwise successful playback assertion.
    runApp(const SizedBox.shrink());
    await WidgetsBinding.instance.endOfFrame;
    try {
      await _controller.dispose().timeout(const Duration(seconds: 5));
    } catch (error, stack) {
      if (code == 0) {
        stderr.writeln('NATIVE_VIDEO_TEARDOWN_FAIL $error\n$stack');
        code = 1;
      }
    }
    exit(code);
  }

  @override
  void dispose() {
    if (!_exiting) unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: _controller,
              builder: (context, value, _) {
                if (!value.isInitialized || value.aspectRatio <= 0) {
                  return const CircularProgressIndicator();
                }
                return SizedBox(
                  width: value.size.width,
                  height: value.size.height,
                  child: RepaintBoundary(
                    key: _videoFrameKey,
                    child: VideoPlayer(_controller),
                  ),
                );
              },
            ),
          ),
        ),
      );
}
