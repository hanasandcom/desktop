import '../desktop_icon.dart';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../destinations.dart';

part 'chat_browser_surface.dart';

class BrowserFrame {
  BrowserFrame._(this.id, this.title, this.host, this.image, this.size,
      this.icon, this.cursor, this.clicked);
  BrowserFrame.closed(String id)
      : this._(id, '', '', null, Size.zero, null, null, false);
  final String id, title, host;
  final Uint8List? image, icon;
  final Size size;
  final Offset? cursor;
  final bool clicked;
  bool get live => image != null;
}

Uint8List? _decode(String input) {
  if (!RegExp(r'^[a-zA-Z0-9+/]+={0,2}$').hasMatch(input)) return null;
  try {
    return base64Decode(input);
  } on FormatException {
    return null;
  }
}

Uint8List? _favicon(Object? url) {
  if (url is! String || url.length > 32768) return null;
  final prefix = RegExp(r'^data:image/(png|jpeg|webp);base64,').firstMatch(url);
  if (prefix == null) return null;
  final bytes = _decode(url.substring(prefix.end));
  if (bytes == null || bytes.length < 12) return null;
  final b = ByteData.sublistView(bytes);
  return switch (prefix[1]) {
    'jpeg'
        when b.getUint16(0) == 0xffd8 &&
            b.getUint16(bytes.length - 2) == 0xffd9 =>
      bytes,
    'png' when b.getUint32(0) == 0x89504e47 && b.getUint32(4) == 0x0d0a1a0a =>
      bytes,
    'webp' when b.getUint32(0) == 0x52494646 && b.getUint32(8) == 0x57454250 =>
      bytes,
    _ => null
  };
}

String _label(Object? value) => value is String && value.length <= 160
    ? value
        .replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'), '')
        .trim()
    : '';

BrowserFrame? readBrowserFrame(Object? browser) {
  if (browser is! Map) return null;
  final id = browser['id'];
  if (id is! String || !RegExp(r'^[\w.:-]{1,160}$').hasMatch(id)) return null;
  if (browser['state'] == 'closed') return BrowserFrame.closed(id);
  final frame = browser['frame'];
  if (browser['state'] != 'live' ||
      frame is! Map ||
      frame['encoding'] != 'jpeg') return null;
  final width = frame['width'],
      height = frame['height'],
      image = frame['image'];
  if (width is! int ||
      width < 1 ||
      width > 4096 ||
      height is! int ||
      height < 1 ||
      height > 4096 ||
      image is! String ||
      image.length > 262144 ||
      !image.startsWith('/9j/')) return null;
  final bytes = _decode(image);
  if (bytes == null ||
      bytes.length < 4 ||
      bytes[bytes.length - 2] != 255 ||
      bytes.last != 217) return null;
  final pointer = browser['cursor'];
  Offset? cursor;
  if (pointer is Map) {
    final x = pointer['x'], y = pointer['y'];
    if (x is num && y is num && x >= 0 && x < width && y >= 0 && y < height)
      cursor = Offset(x.toDouble(), y.toDouble());
  }
  return BrowserFrame._(
      id,
      _label(browser['title']),
      _label(browser['host']),
      bytes,
      Size(width.toDouble(), height.toDouble()),
      _favicon(browser['favicon']),
      cursor,
      pointer is Map && pointer['clicked'] == true);
}

typedef _Send = void Function(Map<String, dynamic>);

class ChatBrowser extends StatelessWidget {
  const ChatBrowser(this.frames, this.send, {super.key});
  final ValueNotifier<BrowserFrame> frames;
  final _Send? send;
  Future<void> popOut(BuildContext context) =>
      showDialog<void>(context: context, builder: (_) => _Viewer(frames, send));

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: frames,
      builder: (context, frame, _) {
        if (!frame.live) return const SizedBox.shrink();
        return Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
                width: 324,
                child: Material(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                        onTap: () => popOut(context),
                        child: Padding(
                            padding: const EdgeInsets.all(11),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _heading(context, frame),
                                  const SizedBox(height: 9),
                                  SizedBox(
                                      height: 160,
                                      child: Center(
                                          child: _surface(
                                              context, frame, false, null))),
                                ]))))));
      });
}

Widget _heading(BuildContext context, BrowserFrame frame) {
  final theme = Theme.of(context);
  const globe = DesktopIcon(Icons.public, size: 22);
  return Row(children: [
    SizedBox.square(
        dimension: 22,
        child: frame.icon == null ? globe : _Raster(frame.icon!, null, globe)),
    const SizedBox(width: 10),
    Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          frame.title.isEmpty
              ? context.tr('Browser', 'Nettleser', 'Navegador')
              : frame.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall),
      if (frame.host.isNotEmpty)
        Text(frame.host,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    ])),
  ]);
}

class _Viewer extends StatefulWidget {
  const _Viewer(this.frames, this.send);
  final ValueNotifier<BrowserFrame> frames;
  final _Send? send;
  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  final keys = FocusNode();
  final elapsed = Stopwatch()..start();
  int last = -100;
  @override
  void dispose() {
    keys.dispose();
    super.dispose();
  }

  void send(Map<String, dynamic> input) {
    if (mounted &&
        widget.frames.value.live &&
        ModalRoute.of(context)?.isCurrent == true) {
      if (input['type'] == 'move') {
        final now = elapsed.elapsedMilliseconds;
        if (now - last < 100) return;
        last = now;
      } else if (input['type'] == 'click') {
        keys.requestFocus();
      }
      widget.send?.call(input);
    }
  }

  KeyEventResult key(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) return KeyEventResult.ignored;
    final command = {
      LogicalKeyboardKey.enter: 'Enter',
      LogicalKeyboardKey.numpadEnter: 'Enter',
      LogicalKeyboardKey.tab: 'Tab',
      LogicalKeyboardKey.backspace: 'Backspace',
      LogicalKeyboardKey.delete: 'Delete',
      LogicalKeyboardKey.arrowUp: 'ArrowUp',
      LogicalKeyboardKey.arrowDown: 'ArrowDown',
      LogicalKeyboardKey.arrowLeft: 'ArrowLeft',
      LogicalKeyboardKey.arrowRight: 'ArrowRight',
    }[event.logicalKey];
    final value = event.character;
    if (command != null) {
      send({'type': 'key', 'key': command});
    } else if (value != null &&
        value.isNotEmpty &&
        value.length <= 1024 &&
        !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
      send({'type': 'text', 'text': value});
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: widget.frames,
      builder: (context, frame, _) {
        if (!frame.live) {
          final route = ModalRoute.of(context);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && route != null && route.isActive)
              Navigator.of(context).removeRoute(route);
          });
          return const SizedBox.shrink();
        }
        return Dialog(
            insetPadding: const EdgeInsets.all(20),
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Expanded(child: _heading(context, frame)),
                    const CloseButton()
                  ]),
                  const SizedBox(height: 8),
                  Flexible(
                      child: Focus(
                          focusNode: keys,
                          autofocus: widget.send != null,
                          onKeyEvent: widget.send == null ? null : key,
                          child: _surface(context, frame, true,
                              widget.send == null ? null : send))),
                ])));
      });
}
