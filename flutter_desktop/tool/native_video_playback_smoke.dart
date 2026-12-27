import 'dart:async';
import 'dart:io';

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

      stdout.writeln(
          'NATIVE_VIDEO_PLAYBACK_PASS ${size.width.toInt()}x${size.height.toInt()}');
      await _controller.pause();
      await _controller.dispose().timeout(const Duration(seconds: 5));
      exit(0);
    } catch (error, stack) {
      stderr.writeln('NATIVE_VIDEO_PLAYBACK_FAIL $error\n$stack');
      try {
        await _controller.dispose().timeout(const Duration(seconds: 5));
      } catch (_) {
        // Preserve the original decoder failure as the process result.
      }
      exit(1);
    }
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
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
                  child: VideoPlayer(_controller),
                );
              },
            ),
          ),
        ),
      );
}
