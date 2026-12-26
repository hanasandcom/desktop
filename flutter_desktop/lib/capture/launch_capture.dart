import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../gallery/album_access.dart';
import '../gallery/gallery_actions.dart';
import '../gallery/gallery_library.dart';
import '../session.dart';
import 'capture_editor.dart';

const _capture = MethodChannel('com.hanasand.desktop/capture');

bool _captureInProgress = false;

VoidCallback listenForGlobalCapture(
    BuildContext context, DesktopSession? Function() currentSession) {
  if (!supportsCapture) return () {};
  _capture.setMethodCallHandler((call) async {
    if (call.method != 'globalCaptureRequested') {
      throw MissingPluginException();
    }
    if (context.mounted) {
      unawaited(launchCapture(context, currentSession));
    }
  });
  return () => _capture.setMethodCallHandler(null);
}

Future<void> launchCapture(
    BuildContext context, DesktopSession? Function() currentSession) async {
  if (_captureInProgress || !context.mounted) return;
  _captureInProgress = true;
  var overlay = false;
  try {
    final screenshot = await _capture.invokeMethod<Uint8List>('captureScreen');
    if (screenshot == null || !context.mounted) return;
    final codec = await ui.instantiateImageCodec(screenshot);
    try {
      final frame = await codec.getNextFrame();
      try {
        if (!context.mounted) return;
        overlay =
            await _capture.invokeMethod<bool>('enterCaptureOverlay') == true;
        if (!context.mounted) return;
        if (!overlay) throw StateError('Could not open the capture overlay.');
        final route = MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (editor) => CaptureEditor(
            image: frame.image,
            copy: (png) => _nativeAction('copyPng', png),
            printImage: !Platform.isWindows
                ? (png) => _nativeAction('printPng', png)
                : null,
            save: (png) async {
              final target =
                  await getSaveLocation(suggestedName: 'Screenshot.png');
              if (target != null) {
                await XFile.fromData(png, mimeType: 'image/png')
                    .saveTo(target.path);
              }
            },
            share: (png) => _share(editor, currentSession, png),
          ),
        );
        await Navigator.of(context).push(route);
        await route.completed;
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } catch (error) {
    if (!context.mounted) return;
    final message = error is PlatformException && error.message != null
        ? error.message!
        : 'Screen capture is unavailable.';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  } finally {
    try {
      if (overlay) await _capture.invokeMethod<bool>('exitCaptureOverlay');
    } on PlatformException {
      // Window teardown can race with application exit.
    } finally {
      _captureInProgress = false;
    }
  }
}

bool get supportsCapture =>
    Platform.isMacOS || Platform.isWindows || Platform.isLinux;

Future<void> _nativeAction(String method, Uint8List png) async {
  if (await _capture.invokeMethod<bool>(method, png) != true) {
    throw StateError('The system could not complete the screenshot action.');
  }
}

Future<void> _share(BuildContext context,
    DesktopSession? Function() currentSession, Uint8List png) async {
  final session = currentSession();
  if (session == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Sign in to share through Hanasand CDN.')));
    return;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Create a screenshot link?'),
      content: const Text('Anyone with the link can view this screenshot.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Create link')),
      ],
    ),
  );
  if (confirmed != true || !context.mounted || currentSession() != session)
    return;
  final actions = GalleryActions(session, () => currentSession() == session);
  final name =
      'Screenshot ${DateTime.now().toUtc().toIso8601String().split('.').first}Z';
  final fileId = await actions.upload(
      XFile.fromData(png, mimeType: 'image/png', name: 'Screenshot.png'));
  final albumId = await actions.saveName(name);
  final album = GalleryAlbum.decode({
    'id': albumId,
    'name': name,
    'owner': session.userId,
    'member_role': 'owner',
  }, session.userId);
  await actions.add(album, {fileId});
  final before = await actions.access(album);
  if (before.link == null) await actions.toggleLink(album, before);
  final link = (await actions.access(album)).link;
  if (link == null) throw StateError('The CDN did not return a sharing link.');
  if (!context.mounted || currentSession() != session) return;
  await Clipboard.setData(ClipboardData(text: link.toString()));
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Screenshot link copied.')));
  }
}
