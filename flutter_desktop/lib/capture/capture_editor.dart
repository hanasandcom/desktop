import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../desktop_icon.dart';
import 'selection.dart';

enum CaptureTool { select, pen, line, arrow, rectangle, highlight, text }

class CaptureEditor extends StatefulWidget {
  const CaptureEditor({
    super.key,
    required this.image,
    required this.copy,
    required this.save,
    required this.share,
    this.printImage,
  });

  final ui.Image image;
  final Future<void> Function(Uint8List) copy, save, share;
  final Future<void> Function(Uint8List)? printImage;

  @override
  State<CaptureEditor> createState() => _CaptureEditorState();
}

class _CaptureEditorState extends State<CaptureEditor> {
  late final selection = CaptureSelection(Rect.fromLTWH(
      0, 0, widget.image.width.toDouble(), widget.image.height.toDouble()));
  final marks = <_Mark>[];
  _Mark? stroke;
  CaptureTool tool = CaptureTool.select;
  Color color = Colors.red;
  int revision = 0;
  bool actionInProgress = false;
  bool dragging = false;
  Future<void> clipboard = Future.value();

  Future<Uint8List> _render(Rect region) async {
    final pixels = Rect.fromLTRB(
        region.left.floorToDouble(),
        region.top.floorToDouble(),
        region.right.ceilToDouble(),
        region.bottom.ceilToDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.translate(-pixels.left, -pixels.top);
    canvas.drawImage(widget.image, Offset.zero, Paint());
    for (final mark in marks) {
      mark.draw(canvas);
    }
    final picture = recorder.endRecording();
    try {
      final output =
          await picture.toImage(pixels.width.toInt(), pixels.height.toInt());
      try {
        return (await output.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
      } finally {
        output.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  void _report(Object error) {
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Screenshot action failed: $error')));
    }
  }

  void _copy() {
    final region = selection.region;
    if (region == null) return;
    final current = ++revision;
    clipboard = clipboard.then((_) async {
      if (!mounted || current != revision) return;
      final bytes = await _render(region);
      if (mounted && current == revision) await widget.copy(bytes);
    }).catchError(_report);
  }

  Future<void> _action(Future<void> Function(Uint8List) action) async {
    final region = selection.region;
    if (region == null || actionInProgress) return;
    setState(() => actionInProgress = true);
    try {
      await action(await _render(region));
    } catch (error) {
      _report(error);
    } finally {
      if (mounted) setState(() => actionInProgress = false);
    }
  }

  void _undo() {
    if (marks.isEmpty) return;
    setState(marks.removeLast);
    _copy();
  }

  Future<void> _insertText(Offset at) async {
    var text = '';
    final value = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Add text'),
        content: TextField(
          autofocus: true,
          onChanged: (value) => text = value,
          onSubmitted: (value) => Navigator.pop(dialog, value),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(dialog, text),
              child: const Text('Add')),
        ],
      ),
    );
    if (!mounted || value == null || value.trim().isEmpty) return;
    setState(
        () => marks.add(_Mark(CaptureTool.text, color, [at], text: value)));
    _copy();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = selection.region != null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
        const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): _undo,
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(fit: StackFit.expand, children: [
            Center(
              child: AspectRatio(
                aspectRatio: widget.image.width / widget.image.height,
                child: LayoutBuilder(builder: (context, size) {
                  final scale = size.maxWidth / widget.image.width;
                  Offset imagePoint(Offset point) => point / scale;
                  return MouseRegion(
                    cursor: SystemMouseCursors.precise,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (event) {
                        final point = imagePoint(event.localPosition);
                        if (tool == CaptureTool.text &&
                            (selection.region?.contains(point) ?? false)) {
                          unawaited(_insertText(point));
                        }
                      },
                      dragStartBehavior: DragStartBehavior.down,
                      onPanStart: (event) {
                        final point = imagePoint(event.localPosition);
                        if (tool == CaptureTool.select) {
                          revision++;
                          selection.begin(point, handleRadius: 7 / scale);
                          setState(() => dragging = true);
                        } else if (tool != CaptureTool.text &&
                            (selection.region?.contains(point) ?? false)) {
                          stroke = _Mark(tool, color, [point]);
                        }
                      },
                      onPanUpdate: (event) {
                        final point = imagePoint(event.localPosition);
                        setState(() {
                          if (tool == CaptureTool.select)
                            selection.update(point);
                          stroke?.points.add(point);
                        });
                      },
                      onPanEnd: (_) {
                        setState(() {
                          dragging = false;
                          if (tool == CaptureTool.select) selection.finish();
                          if (stroke case final mark?) marks.add(mark);
                          stroke = null;
                        });
                        _copy();
                      },
                      onPanCancel: () {
                        setState(() {
                          dragging = false;
                          selection.finish();
                          stroke = null;
                        });
                      },
                      child: CustomPaint(
                        painter: _CapturePainter(
                            widget.image,
                            selection.region,
                            [...marks, if (stroke case final mark?) mark],
                            scale),
                      ),
                    ),
                  );
                }),
              ),
            ),
            if (enabled && !dragging)
              Positioned(
                left: 12,
                right: 12,
                bottom: 14,
                child: Center(
                  child: Material(
                    borderRadius: BorderRadius.circular(12),
                    elevation: 6,
                    child: Wrap(
                      children: [
                        for (final option in CaptureTool.values)
                          IconButton(
                            tooltip: option.name,
                            isSelected: tool == option,
                            onPressed: enabled || option == CaptureTool.select
                                ? () => setState(() => tool = option)
                                : null,
                            icon: DesktopIcon(switch (option) {
                              CaptureTool.select => Icons.crop_free,
                              CaptureTool.pen => Icons.edit,
                              CaptureTool.line => Icons.horizontal_rule,
                              CaptureTool.arrow => Icons.north_east,
                              CaptureTool.rectangle => Icons.crop_square,
                              CaptureTool.highlight => Icons.format_color_fill,
                              CaptureTool.text => Icons.title,
                            }),
                          ),
                        PopupMenuButton<Color>(
                          tooltip: 'Annotation color',
                          icon: DesktopIcon(Icons.circle, color: color),
                          onSelected: (value) => setState(() => color = value),
                          itemBuilder: (_) => [
                            for (final entry in {
                              'Red': Colors.red,
                              'Yellow': Colors.yellow,
                              'Green': Colors.green,
                              'Blue': Colors.blue,
                              'White': Colors.white,
                              'Black': Colors.black,
                            }.entries)
                              PopupMenuItem(
                                value: entry.value,
                                child: Text(entry.key),
                              )
                          ],
                        ),
                        IconButton(
                            tooltip: 'Undo',
                            onPressed: marks.isEmpty ? null : _undo,
                            icon: const DesktopIcon(Icons.undo)),
                        for (final (label, icon, action) in [
                          ('Copy', Icons.copy, widget.copy),
                          ('Save', Icons.save_alt, widget.save),
                          ('Share via Hanasand CDN', Icons.share, widget.share),
                          if (widget.printImage case final printImage?)
                            ('Print', Icons.print, printImage),
                        ])
                          IconButton(
                            tooltip: label,
                            onPressed: enabled && !actionInProgress
                                ? () => _action(action)
                                : null,
                            icon: DesktopIcon(icon),
                          ),
                        IconButton(
                            tooltip: 'Close (Esc)',
                            icon: const DesktopIcon(Icons.close),
                            onPressed: () => Navigator.maybePop(context)),
                      ],
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _CapturePainter extends CustomPainter {
  _CapturePainter(this.image, this.region, this.marks, this.scale);
  final ui.Image image;
  final Rect? region;
  final List<_Mark> marks;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(scale);
    canvas.drawImage(image, Offset.zero, Paint());
    final selected = region;
    final outside = Path()..fillType = PathFillType.evenOdd;
    outside.addRect(
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()));
    if (selected != null) {
      outside.addRect(selected);
      canvas.save();
      canvas.clipRect(selected);
      for (final mark in marks) {
        mark.draw(canvas);
      }
      canvas.restore();
    }
    canvas.drawPath(outside, Paint()..color = Colors.black54);
    if (selected == null) return;
    final outline = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 / scale;
    canvas.drawRect(selected, outline);
    for (final handle in AlignmentHandle.values) {
      canvas.drawCircle(
          handle.center(selected), 3 / scale, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_CapturePainter oldDelegate) => true;
}

class _Mark {
  _Mark(this.tool, this.color, this.points, {this.text = ''});
  final CaptureTool tool;
  final Color color;
  final List<Offset> points;
  final String text;

  void draw(Canvas canvas) {
    final start = points.first;
    final end = points.last;
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    switch (tool) {
      case CaptureTool.select:
        break;
      case CaptureTool.pen:
      case CaptureTool.highlight:
        if (tool == CaptureTool.highlight) {
          paint.color = color.withValues(alpha: .4);
          paint.strokeWidth = 17;
        }
        final path = Path()..moveTo(start.dx, start.dy);
        for (final point in points.skip(1)) {
          path.lineTo(point.dx, point.dy);
        }
        canvas.drawPath(path, paint);
      case CaptureTool.line:
      case CaptureTool.arrow:
        canvas.drawLine(start, end, paint);
        final delta = end - start;
        if (tool == CaptureTool.arrow && delta.distance > 0) {
          final axis = delta / delta.distance;
          final side = Offset(-axis.dy, axis.dx);
          canvas.drawLine(end, end - axis * 14 + side * 6, paint);
          canvas.drawLine(end, end - axis * 14 - side * 6, paint);
        }
      case CaptureTool.rectangle:
        canvas.drawRect(Rect.fromPoints(start, end), paint);
      case CaptureTool.text:
        final paragraph = TextPainter(
          text: TextSpan(
              text: text, style: TextStyle(color: color, fontSize: 22)),
          textDirection: TextDirection.ltr,
        )..layout();
        paragraph.paint(canvas, start);
        paragraph.dispose();
    }
  }
}
