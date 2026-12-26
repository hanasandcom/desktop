import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../destinations.dart';

/// An offline, orthographic viewport for a validated scene3d section.
class ChatScene extends StatefulWidget {
  const ChatScene(this.section, {super.key});
  final Map<String, dynamic> section;

  @override
  State<ChatScene> createState() => _ChatSceneState();
}

final _initialYaw = math.atan2(4, 7);
final _initialPitch = math.atan2(3, math.sqrt(65));

class _ChatSceneState extends State<ChatScene> {
  late List<_Triangle> triangles = _geometry(widget.section);
  double yaw = _initialYaw, pitch = _initialPitch;
  bool dragging = false;
  ui.Image? image;
  double floorWidth = 0, floorY = 0;
  bool rendering = false;
  _Frame? requested;

  @override
  void didUpdateWidget(ChatScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section) {
      triangles = _geometry(widget.section);
      image?.dispose();
      image = null;
      yaw = _initialYaw;
      pitch = _initialPitch;
    }
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  // Coalesce drag events. Never queue multiple full-resolution frame decodes.
  void _schedule(_Frame frame) {
    if (requested == frame) return;
    requested = frame;
    if (rendering) return;
    rendering = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _render());
  }

  Future<void> _render() async {
    while (mounted) {
      final frame = requested!;
      final result = _raster(frame);
      final buffer = await ui.ImmutableBuffer.fromUint8List(result.pixels);
      final descriptor = ui.ImageDescriptor.raw(buffer,
          width: result.width,
          height: result.height,
          pixelFormat: ui.PixelFormat.rgba8888);
      final codec = await descriptor.instantiateCodec();
      final next = (await codec.getNextFrame()).image;
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
      if (!mounted || frame.triangles != triangles) {
        next.dispose();
      } else {
        setState(() {
          image?.dispose();
          image = next;
          floorWidth = result.floorWidth;
          floorY = result.floorY;
        });
      }
      if (requested == frame) break;
    }
    rendering = false;
  }

  @override
  Widget build(BuildContext context) {
    if (triangles.isEmpty) return const SizedBox.shrink();
    return SizedBox(
        height: 260,
        width: double.infinity,
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight;
          if (w < 1 || h < 1) return const SizedBox.shrink();
          final scale = math.min(
              dragging ? 1.0 : 2.0, (dragging ? 540 : 1040) / math.max(w, h));
          _schedule((
            triangles: triangles,
            yaw: yaw,
            pitch: pitch,
            width: math.max(1, (w * scale).round()),
            height: math.max(1, (h * scale).round())
          ));
          return Semantics(
              label: context.tr(
                  '3D model, drag to rotate',
                  '3D-modell, dra for å rotere',
                  'Modelo 3D, arrastra para girar'),
              child: MouseRegion(
                  cursor: dragging
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab,
                  child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) => setState(() => dragging = true),
                      onPanUpdate: (event) => setState(() {
                            yaw -= event.delta.dx * .014;
                            pitch = (pitch + event.delta.dy * .014)
                                .clamp(-1.56, 1.56)
                                .toDouble();
                          }),
                      onPanCancel: () => setState(() => dragging = false),
                      onPanEnd: (_) => setState(() => dragging = false),
                      child: RepaintBoundary(
                          child: DecoratedBox(
                              decoration: const BoxDecoration(
                                  gradient: RadialGradient(
                                      center: Alignment(-.1, -.24),
                                      radius: .72,
                                      colors: [
                                    Color(0x1796a9be),
                                    Color(0x0096a9be)
                                  ])),
                              child: Stack(fit: StackFit.expand, children: [
                                if (image != null) ...[
                                  Positioned(
                                      left: w * (1 - floorWidth) / 2,
                                      top: h * (floorY - .08),
                                      width: w * floorWidth,
                                      height: h * .16,
                                      child: const DecoratedBox(
                                          decoration: BoxDecoration(
                                              gradient: RadialGradient(colors: [
                                        Color(0x77000000),
                                        Color(0x00000000)
                                      ], transform: _Stretch())))),
                                  RawImage(
                                      image: image,
                                      fit: BoxFit.fill,
                                      filterQuality: FilterQuality.medium),
                                ]
                              ]))))));
        }));
  }
}

class _Stretch extends GradientTransform {
  const _Stretch();

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final center = bounds.center;
    final diameter = math.max(.01, bounds.shortestSide);
    return Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(bounds.width / diameter, bounds.height / diameter, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
  }
}

typedef _Frame = ({
  List<_Triangle> triangles,
  double yaw,
  double pitch,
  int width,
  int height
});
typedef _V = (double, double, double);
typedef _Triangle = (_V, _V, _V, _V, _V, _V, _V);
_V _vec(List p) => (
      (p[0] as num).toDouble(),
      (p[1] as num).toDouble(),
      (p[2] as num).toDouble()
    );

extension on _V {
  _V operator -(_V v) => ($1 - v.$1, $2 - v.$2, $3 - v.$3);
  _V cross(_V v) =>
      ($2 * v.$3 - $3 * v.$2, $3 * v.$1 - $1 * v.$3, $1 * v.$2 - $2 * v.$1);
  double dot(_V v) => $1 * v.$1 + $2 * v.$2 + $3 * v.$3;
  _V unit() {
    final length = math.sqrt(dot(this));
    if (length == 0 || !length.isFinite) return (0, 0, 0);
    return ($1 / length, $2 / length, $3 / length);
  }
}

List<_Triangle> _geometry(Map<String, dynamic> section) {
  final triangles = <_Triangle>[];
  for (final obj in section['objects'] as List) {
    final tint = int.parse((obj['color'] as String).substring(1), radix: 16);
    final _V rgb =
        ((tint >> 16) / 255, ((tint >> 8) & 255) / 255, (tint & 255) / 255);
    final normals = <_V, _V>{};
    void add(_V a, _V b, _V c) {
      final n = (b - a).cross(c - a).unit();
      if (n.dot(n) == 0) return;
      triangles.add(
          (a, b, c, normals[a] ?? n, normals[b] ?? n, normals[c] ?? n, rgb));
    }

    final type = obj['type'];
    if (type == 'mesh') {
      final points = (obj['vertices'] as List).cast<List>().map(_vec).toList();
      for (final f in obj['faces'] as List) {
        add(points[(f[0] as num).toInt()], points[(f[1] as num).toInt()],
            points[(f[2] as num).toInt()]);
      }
      continue;
    }
    final pos = _vec(obj['position']), size = _vec(obj['size']);
    final rotation = _vec(obj['rotation'] ?? [0, 0, 0]);
    final rx = rotation.$1 * math.pi / 180,
        ry = rotation.$2 * math.pi / 180,
        rz = rotation.$3 * math.pi / 180;
    final cx = math.cos(rx),
        sx = math.sin(rx),
        cy = math.cos(ry),
        sy = math.sin(ry),
        cz = math.cos(rz),
        sz = math.sin(rz);
    _V rotate(double x, double y, double z) {
      final y1 = y * cx - z * sx, z1 = y * sx + z * cx;
      final x2 = x * cy + z1 * sy, z2 = z1 * cy - x * sy;
      return (x2 * cz - y1 * sz, x2 * sz + y1 * cz, z2);
    }

    final sphere = type == 'sphere', box = type == 'box';
    _V point(double x, double y, double z) {
      final q = rotate(x * size.$1 / 2, y * size.$2 / 2, z * size.$3 / 2);
      final p = (q.$1 + pos.$1, q.$2 + pos.$2, q.$3 + pos.$3);
      if (sphere)
        normals[p] = rotate(x / size.$1, y / size.$2, z / size.$3).unit();
      return p;
    }

    final sides = box ? 4 : 20, layers = sphere ? 12 : 1;
    final rings = List.generate(
        layers + 1,
        (j) => List.generate(sides, (i) {
              final angle = 2 * math.pi * i / sides,
                  latitude = math.pi * (j / layers - .5);
              if (box)
                return point(
                    i == 0 || i == 3 ? 1 : -1, j * 2.0 - 1, i < 2 ? 1 : -1);
              final radius = sphere
                  ? math.cos(latitude)
                  : type == 'cone'
                      ? 1.0 - j
                      : 1.0;
              return point(
                  radius * math.cos(angle),
                  sphere ? math.sin(latitude) : j * 2.0 - 1,
                  radius * math.sin(angle));
            }));
    for (var i = 0; i < sides; i++) {
      final next = (i + 1) % sides;
      for (var j = 0; j < layers; j++) {
        final a = rings[j][i],
            b = rings[j][next],
            c = rings[j + 1][next],
            d = rings[j + 1][i];
        add(a, b, c);
        add(c, d, a);
      }
      if (!sphere) {
        add(point(0, -1, 0), rings[0][next], rings[0][i]);
        add(point(0, 1, 0), rings[1][i], rings[1][next]);
      }
    }
  }
  return triangles;
}

final _keyLight = (-.55, .78, .55).unit();
final _fillLight = (.7, .25, .4).unit();
final _highlight = (-.36, .48, 1.0).unit();

_V _shade(_V n, _V color) {
  if (n.$3 < 0) n = (-n.$1, -n.$2, -n.$3);
  final key = math.max(0.0, n.dot(_keyLight)),
      fill = math.max(0.0, n.dot(_fillLight));
  final edge = 1 - n.$3;
  final rim = edge * edge * edge * math.max(0.0, n.$2 + .45) * .26;
  final gloss = math.pow(math.max(0.0, n.dot(_highlight)), 28).toDouble() * .28;
  final brightness = .45 + .58 * key + .22 * fill;
  return (
    color.$1 * brightness + .58 * rim + gloss,
    color.$2 * brightness + .76 * rim + .97 * gloss,
    color.$3 * brightness + rim + .9 * gloss
  );
}

// A software depth buffer keeps intersecting surfaces correct without native
// graphics plug-ins. Bound the work for pathological overdraw on the UI thread.
({int width, int height, Uint8List pixels, double floorWidth, double floorY})
    _raster(_Frame frame) {
  var w = frame.width, h = frame.height;
  final c = math.cos(frame.yaw),
      s = math.sin(frame.yaw),
      a = math.cos(frame.pitch),
      b = math.sin(frame.pitch);
  _V project(_V v) {
    final d = s * v.$1 + c * v.$3;
    return (c * v.$1 - s * v.$3, a * v.$2 - b * d, a * d + b * v.$2);
  }

  var left = double.infinity,
      bottom = double.infinity,
      right = double.negativeInfinity,
      top = double.negativeInfinity;
  final projected = <_V, _V>{};
  for (final face in frame.triangles) {
    for (final point in [face.$1, face.$2, face.$3]) {
      final p = projected[point] ??= project(point);
      left = math.min(left, p.$1);
      right = math.max(right, p.$1);
      bottom = math.min(bottom, p.$2);
      top = math.max(top, p.$2);
    }
  }
  double fit() => math.min(.89 * w / math.max(.000001, right - left),
      .825 * h / math.max(.000001, top - bottom));
  var scale = fit();
  // Reduce sampling density rather than dropping geometry when many broad
  // triangles overlap. Budget each face's projected bounding rectangle.
  double boundsArea = 0;
  for (final face in frame.triangles) {
    final p = projected[face.$1]!,
        q = projected[face.$2]!,
        r = projected[face.$3]!;
    final dx = math.max(p.$1, math.max(q.$1, r.$1)) -
        math.min(p.$1, math.min(q.$1, r.$1));
    final dy = math.max(p.$2, math.max(q.$2, r.$2)) -
        math.min(p.$2, math.min(q.$2, r.$2));
    boundsArea += dx * dy;
  }
  final work = boundsArea * scale * scale;
  const budget = 8000000;
  if (work > budget) {
    final ratio = math.sqrt(budget / work);
    w = math.max(1, (w * ratio).floor());
    h = math.max(1, (h * ratio).floor());
    scale = fit();
  }
  final pixels = Uint8List(w * h * 4);
  final depth = Float64List(w * h)
    ..fillRange(0, w * h, double.negativeInfinity);
  _V screen(_V point) {
    final p = projected[point]!;
    return (
      (p.$1 - (left + right) / 2) * scale + w / 2,
      ((top + bottom) / 2 - p.$2) * scale + h / 2,
      p.$3
    );
  }

  int byte(double value) => math.min(255, math.max(0, (value * 255).round()));

  for (final face in frame.triangles) {
    final p = screen(face.$1), q = screen(face.$2), r = screen(face.$3);
    final u = q - p, v = r - p;
    final det = u.$1 * v.$2 - u.$2 * v.$1;
    if (det.abs() < .000001) continue;
    final x0 = math.min(p.$1, math.min(q.$1, r.$1)).floor();
    final x1 = math.max(p.$1, math.max(q.$1, r.$1)).ceil();
    final y0 = math.min(p.$2, math.min(q.$2, r.$2)).floor();
    final y1 = math.max(p.$2, math.max(q.$2, r.$2)).ceil();

    final color = _shade(project(face.$4), face.$7);
    final du = face.$4 == face.$5
        ? (0.0, 0.0, 0.0)
        : _shade(project(face.$5), face.$7) - color;
    final dv = face.$4 == face.$6
        ? (0.0, 0.0, 0.0)
        : _shade(project(face.$6), face.$7) - color;
    for (var y = y0; y < y1; y++) {
      final dy = y + .5 - p.$2;
      for (var x = x0; x < x1; x++) {
        final dx = x + .5 - p.$1;
        final i = (dx * v.$2 - dy * v.$1) / det;
        if (i < -.000001 || i > 1.000001) continue;
        final j = (dy * u.$1 - dx * u.$2) / det;
        if (j < -.000001 || i + j > 1.000001) continue;
        final z = p.$3 + i * u.$3 + j * v.$3;
        final index = y * w + x;
        if (depth[index] >= z) continue;
        depth[index] = z;
        final offset = index * 4;
        pixels[offset] = byte(color.$1 + i * du.$1 + j * dv.$1);
        pixels[offset + 1] = byte(color.$2 + i * du.$2 + j * dv.$2);
        pixels[offset + 2] = byte(color.$3 + i * du.$3 + j * dv.$3);
        pixels[offset + 3] = 255;
      }
    }
  }
  return (
    width: w,
    height: h,
    pixels: pixels,
    floorWidth: (right - left) * scale / w,
    floorY: .5 + (top - bottom) * scale / (2 * h)
  );
}
