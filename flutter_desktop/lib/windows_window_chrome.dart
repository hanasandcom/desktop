import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'desktop_theme.dart';
import 'desktop_icon.dart';

/// Windows caption controls overlay the full app content like Swift's hidden
/// titlebar. The overlay doesn't reserve vertical space from the route.
class WindowsWindowChrome extends StatefulWidget {
  const WindowsWindowChrome({required this.child, super.key});

  final Widget child;

  @override
  State<WindowsWindowChrome> createState() => _WindowsWindowChromeState();
}

class _WindowsWindowChromeState extends State<WindowsWindowChrome> {
  static const _channel = MethodChannel('com.hanasand.desktop/window');
  static const _captionControlsWidth = 46.0 * 3;
  static const _titlebarHeight = 32.0;
  bool _maximized = false;
  bool _captureOverlay = false;
  final Set<int> _titlebarMousePointers = <int>{};
  Duration? _lastTitlebarClickAt;
  Offset? _lastTitlebarClickPosition;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_onNativeCall);
    unawaited(_loadWindowState());
  }

  Future<void> _loadWindowState() async {
    try {
      final maximized = await _channel.invokeMethod<bool>('isMaximized');
      if (mounted && maximized != null) setState(() => _maximized = maximized);
    } on MissingPluginException {
      // The widget is omitted on non-Windows targets; this protects test hosts.
    } on PlatformException {
      // Keep the controls available if initial state inspection fails.
    }
  }

  Future<void> _onNativeCall(MethodCall call) async {
    final args = call.arguments;
    if (!mounted) return;
    if (call.method == 'captureOverlayChanged') {
      if (args is bool) setState(() => _captureOverlay = args);
    } else if (call.method == 'windowStateChanged' &&
        args is Map &&
        args['maximized'] is bool) {
      setState(() => _maximized = args['maximized'] as bool);
    }
  }

  bool _isInDragRegion(Offset point, double width) =>
      point.dy >= 0 &&
      point.dy <= _titlebarHeight &&
      point.dx >= 0 &&
      point.dx < width - _captionControlsWidth;

  void _onPointerDown(PointerDownEvent event, double width) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons & kPrimaryButton == 0 ||
        !_isInDragRegion(event.localPosition, width)) {
      _lastTitlebarClickAt = null;
      _lastTitlebarClickPosition = null;
      return;
    }
    _titlebarMousePointers.add(event.pointer);
  }

  void _onPointerUp(PointerUpEvent event, double width) {
    if (!_titlebarMousePointers.remove(event.pointer) ||
        !_isInDragRegion(event.localPosition, width)) {
      return;
    }
    final previousAt = _lastTitlebarClickAt;
    final previousPosition = _lastTitlebarClickPosition;
    if (previousAt != null &&
        previousPosition != null &&
        event.timeStamp - previousAt <= const Duration(milliseconds: 500) &&
        (event.localPosition - previousPosition).distance <= 8) {
      _lastTitlebarClickAt = null;
      _lastTitlebarClickPosition = null;
      unawaited(_invoke('toggleMaximize'));
      return;
    }
    _lastTitlebarClickAt = event.timeStamp;
    _lastTitlebarClickPosition = event.localPosition;
  }

  Future<void> _invoke(String method) async {
    try {
      final maximized = await _channel.invokeMethod<bool>(method);
      if (method == 'toggleMaximize' && mounted && maximized != null) {
        setState(() => _maximized = maximized);
      }
    } on MissingPluginException {
      // Native window actions exist only in the Windows runner.
    } on PlatformException {
      // The OS remains responsible for the window if an action is unavailable.
    }
  }

  Widget _captionButton(
    BuildContext context, {
    required String label,
    required IconData icon,
    required String method,
    bool close = false,
  }) {
    final colors = DesktopTheme.of(context);
    return IconButton(
      key: ValueKey('windows.window.$method'),
      tooltip: null,
      onPressed: () => unawaited(_invoke(method)),
      icon: DesktopIcon(icon,
          size: 12,
          color: close ? colors.text : colors.textMuted,
          semanticLabel: label),
      style: ButtonStyle(
        fixedSize: const WidgetStatePropertyAll(Size(46, 32)),
        minimumSize: const WidgetStatePropertyAll(Size(46, 32)),
        maximumSize: const WidgetStatePropertyAll(Size(46, 32)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            close && states.contains(WidgetState.hovered)
                ? const Color(0xfff1f3ee)
                : colors.textMuted),
        backgroundColor: WidgetStateProperty.resolveWith(
            (states) => close && states.contains(WidgetState.hovered)
                ? const Color(0xffc42b1c)
                : states.contains(WidgetState.hovered)
                    ? colors.accentSoft
                    : Colors.transparent),
        shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.zero)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).platform != TargetPlatform.windows) {
      return widget.child;
    }
    if (_captureOverlay) return widget.child;

    return LayoutBuilder(
      builder: (context, constraints) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) => _onPointerDown(event, constraints.maxWidth),
        onPointerUp: (event) => _onPointerUp(event, constraints.maxWidth),
        onPointerCancel: (event) {
          _titlebarMousePointers.remove(event.pointer);
          _lastTitlebarClickAt = null;
          _lastTitlebarClickPosition = null;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanStart: (details) {
            _lastTitlebarClickAt = null;
            _lastTitlebarClickPosition = null;
            if (_isInDragRegion(details.localPosition, constraints.maxWidth)) {
              unawaited(_invoke('startDrag'));
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              Positioned(
                key: const ValueKey('windows.window.titlebar'),
                top: 0,
                left: 0,
                right: 0,
                height: _titlebarHeight,
                child: Row(
                  children: [
                    const Expanded(child: SizedBox.expand()),
                    _captionButton(context,
                        label: 'Minimize',
                        icon: Icons.remove,
                        method: 'minimize'),
                    _captionButton(context,
                        label: _maximized ? 'Restore' : 'Maximize',
                        icon: _maximized ? Icons.copy : Icons.crop_square,
                        method: 'toggleMaximize'),
                    _captionButton(context,
                        label: 'Close',
                        icon: Icons.close,
                        method: 'close',
                        close: true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
