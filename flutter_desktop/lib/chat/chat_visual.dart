import '../desktop_icon.dart';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import '../destinations.dart';
import 'chat_scene.dart';
import 'chat_visual_validation.dart';
export 'chat_visual_validation.dart' show validVisualization;

typedef _Map = Map<String, dynamic>;

class ChatVisual extends StatelessWidget {
  const ChatVisual(this.item, {super.key});
  final _Map item;
  @override
  Widget build(BuildContext context) {
    if (!validVisualization(item)) return const SizedBox.shrink();
    final data = item['data'] as _Map;
    final sections = (data['sections'] as List).cast<_Map>();
    final first = sections.first;
    final metric = first['type'] == 'metrics' &&
            first['title'] == null &&
            first['items'].length == 1
        ? first['items'].first as _Map
        : null;
    final compact =
        metric != null && metric['detail'] == null && metric['tone'] == null;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      constraints: const BoxConstraints(maxWidth: 680),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                  header: true,
                  child: Text(item['title'],
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold))),
              if (compact)
                Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(metric['label'], style: theme.textTheme.bodyMedium),
                      Text(
                          [
                            metric['value'],
                            if (first['unit'] != null) first['unit']
                          ].join(' '),
                          style: theme.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold))
                    ]),
            ]),
        if (data['subtitle'] != null)
          Text(data['subtitle'], style: theme.textTheme.bodySmall),
        for (final (section, alternate)
            in _groups(sections, compact ? 1 : 0)) ...[
          const Divider(height: 22),
          if (section['title'] != null)
            Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child:
                    Text(section['title'], style: theme.textTheme.titleSmall)),
          if (alternate != null)
            _Series(section, alternate)
          else
            switch (section['type']) {
              'drawing' => _drawing(section, colors.onSurface),
              'scene3d' => ChatScene(section),
              _ => _Chart(section),
            }
        ]
      ]),
    );
  }

  Widget _drawing(_Map s, Color ink) {
    final elements = (s['elements'] as List).cast<_Map>();
    return Semantics(
        label: elements
            .where((e) => e['type'] == 'text')
            .map((e) => e['text'])
            .join(', '),
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 520),
            child: AspectRatio(
                aspectRatio: s['width'] / s['height'],
                child: CustomPaint(painter: _Drawing(s, ink)))));
  }
}

// Adjacent views of the same series can share a plot. Compare every field,
// including labels, units, tones and details, before combining them.
Iterable<(_Map, _Map?)> _groups(List<_Map> sections, int start) sync* {
  for (int i = start; i < sections.length; i++) {
    final a = sections[i];
    final b = i + 1 < sections.length ? sections[i + 1] : null;
    if (b != null &&
        ((a['type'] == 'bars' && b['type'] == 'line') ||
            (a['type'] == 'line' && b['type'] == 'bars')) &&
        a['title'] == b['title'] &&
        a['unit'] == b['unit']) {
      final left = (a['items'] as List).cast<_Map>(),
          right = (b['items'] as List).cast<_Map>();
      if (left.length == right.length &&
          left.asMap().entries.every((e) => mapEquals(e.value, right[e.key]))) {
        yield (a, b);
        i++;
        continue;
      }
    }
    yield (a, null);
  }
}

class _Series extends StatefulWidget {
  const _Series(this.first, this.second);
  final _Map first, second;
  @override
  State<_Series> createState() => _SeriesState();
}

class _SeriesState extends State<_Series> {
  bool alternate = false;
  @override
  Widget build(BuildContext context) {
    final section = alternate ? widget.second : widget.first;
    final line = section['type'] == 'line';
    return Column(children: [
      Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
              style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.onSurface),
              onPressed: () => setState(() => alternate = !alternate),
              icon: DesktopIcon(line ? Icons.bar_chart : Icons.show_chart,
                  size: 16),
              label: Text(line
                  ? context.tr('Show bars', 'Vis stolper', 'Ver barras')
                  : context.tr('Show trend', 'Vis trend', 'Ver tendencia')))),
      _Chart(section)
    ]);
  }
}

class _Drawing extends CustomPainter {
  _Drawing(this.data, this.ink);
  final _Map data;
  final Color ink;
  Color color(String hex) =>
      Color(0xff000000 | int.parse(hex.substring(1), radix: 16));
  @override
  void paint(Canvas canvas, Size size) {
    final w = data['width'] as num, h = data['height'] as num;
    final scale = math.min(size.width / w, size.height / h);
    if (scale <= 0) return;
    canvas.save();
    canvas.translate(
        (size.width - scale * w) / 2, (size.height - scale * h) / 2);
    canvas.scale(scale);
    canvas.clipRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
    for (final el in data['elements']) {
      if (el['type'] == 'text') {
        final label = TextPainter(
            textDirection: TextDirection.ltr,
            text: TextSpan(
                text: el['text'],
                style: TextStyle(
                    fontSize: (el['size'] ?? 16).toDouble(),
                    color: el['fill'] == null ? ink : color(el['fill']))))
          ..layout();
        label.paint(canvas, Offset(el['x'].toDouble(), el['y'].toDouble()));
        label.dispose();
        continue;
      }
      final path = Path();
      for (final cmd in el['commands']) {
        double n(int i) => cmd[i].toDouble();
        switch (cmd[0]) {
          case 'M':
            path.moveTo(n(1), n(2));
          case 'L':
            path.lineTo(n(1), n(2));
          case 'Q':
            path.quadraticBezierTo(n(1), n(2), n(3), n(4));
          case 'C':
            path.cubicTo(n(1), n(2), n(3), n(4), n(5), n(6));
          case 'Z':
            path.close();
        }
      }
      if (el['fill'] != null)
        canvas.drawPath(path, Paint()..color = color(el['fill']));
      if (el['stroke'] != null)
        canvas.drawPath(
            path,
            Paint()
              ..color = color(el['stroke'])
              ..style = PaintingStyle.stroke
              ..strokeJoin = StrokeJoin.round
              ..strokeCap = StrokeCap.round
              ..strokeWidth = (el['strokeWidth'] ?? 2).toDouble());
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Drawing old) => old.data != data || old.ink != ink;
}

class _Chart extends StatefulWidget {
  const _Chart(this.section);
  final _Map section;
  @override
  State<_Chart> createState() => _ChartState();
}

class _ChartState extends State<_Chart> {
  int selected = 0;
  void select(int i) {
    if (i != selected) setState(() => selected = i);
  }

  @override
  void didUpdateWidget(_Chart old) {
    super.didUpdateWidget(old);
    if (old.section != widget.section) selected = 0;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.section, type = s['type'];
    final rows = (s['items'] as List).cast<_Map>();
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    Color tint(int i) => switch (rows[i]['tone']) {
          'negative' => colors.error,
          'positive' => dark ? Colors.green.shade300 : Colors.green.shade800,
          'warning' => dark ? Colors.amber.shade300 : Colors.orange.shade900,
          _ => colors.onSurface,
        };
    String value(int i) {
      final n = rows[i]['value'] as num?;
      if (n == null) return '';
      final number = n.toInt() == n ? n.toInt().toString() : n.toString();
      return [number, if (s['unit'] != null) s['unit']].join(' ');
    }

    final values = [
      for (final row in rows) ((row['value'] ?? 0) as num).toDouble()
    ];
    final bounds = [...values, if (type == 'bars') 0.0];
    final low = bounds.reduce(math.min), high = bounds.reduce(math.max);
    double fraction(double n) => high == low ? 0.5 : (n - low) / (high - low);
    if (type == 'line') {
      final last = rows.length - 1;
      final labels = {0, selected, values.indexOf(high), last}.toList()..sort();
      String caption(int i) => [rows[i]['label'], value(i)].join(' ');
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (_, box) {
          void inspect(Offset p) => select(
              (((p.dx - 7) / math.max(1, box.maxWidth - 14)).clamp(0, 1) * last)
                  .round());
          return Semantics(
              value: caption(selected),
              increasedValue: selected < last ? caption(selected + 1) : null,
              decreasedValue: selected > 0 ? caption(selected - 1) : null,
              onIncrease: selected < last ? () => select(selected + 1) : null,
              onDecrease: selected > 0 ? () => select(selected - 1) : null,
              child: MouseRegion(
                  onHover: (e) => inspect(e.localPosition),
                  child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (e) => inspect(e.localPosition),
                      onHorizontalDragUpdate: (e) => inspect(e.localPosition),
                      child: CustomPaint(
                          size: Size(box.maxWidth, 92),
                          painter: _Trend(
                              [for (final n in values) fraction(n)],
                              List.generate(rows.length, tint),
                              selected,
                              colors)))));
        }),
        Wrap(spacing: 6, alignment: WrapAlignment.spaceBetween, children: [
          for (final i in labels)
            TextButton(
                onPressed: () => select(i),
                style: TextButton.styleFrom(
                    foregroundColor: selected == i
                        ? colors.onSurface
                        : colors.onSurfaceVariant),
                child: Text(caption(i)))
        ]),
        if (rows[selected]['detail'] != null) Text(rows[selected]['detail']),
      ]);
    }
    final metric = type == 'metrics';
    return LayoutBuilder(builder: (_, box) {
      final width = metric && box.maxWidth >= 300 && rows.length > 1
          ? (box.maxWidth - 6) / 2
          : box.maxWidth;
      Widget item(int i) {
        final row = rows[i], active = selected == i;
        final amount = Text(value(i),
            style: TextStyle(
                color: tint(i),
                fontWeight: FontWeight.bold,
                fontSize: metric ? 23 : 14));
        final zero = fraction(0), end = fraction(values[i]);
        final label = Text(row['label']);
        return SizedBox(
            width: width,
            child: Semantics(
                selected: active,
                button: true,
                child: Material(
                    color: active
                        ? colors.primary.withValues(alpha: .09)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => select(i),
                        child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (metric) ...[label, amount] else
                                    Row(children: [
                                      if (type == 'steps')
                                        Text('${i + 1}.  ',
                                            style: TextStyle(
                                                color: tint(i),
                                                fontWeight: FontWeight.bold)),
                                      Expanded(child: label),
                                      if (row['value'] != null)
                                        Flexible(
                                            child: Align(
                                                alignment:
                                                    Alignment.centerRight,
                                                child: amount)),
                                    ]),
                                  if (type == 'bars')
                                    Padding(
                                        padding: const EdgeInsets.only(top: 5),
                                        child: LayoutBuilder(
                                            builder: (_, track) => SizedBox(
                                                height: 7,
                                                child: Stack(children: [
                                                  Positioned.fill(
                                                      child: DecoratedBox(
                                                          decoration: BoxDecoration(
                                                              color: colors
                                                                  .outlineVariant,
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          4)))),
                                                  Positioned(
                                                      top: 0,
                                                      bottom: 0,
                                                      left: math.min(
                                                              zero, end) *
                                                          track.maxWidth,
                                                      width:
                                                          (end - zero).abs() *
                                                              track.maxWidth,
                                                      child: DecoratedBox(
                                                          decoration: BoxDecoration(
                                                              color: tint(i) ==
                                                                      colors
                                                                          .onSurface
                                                                  ? colors
                                                                      .primary
                                                                  : tint(i),
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          4)))),
                                                ])))),
                                  if (row['detail'] != null &&
                                      (active ||
                                          type == 'steps' ||
                                          type == 'table'))
                                    Text(row['detail'],
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall),
                                ]))))));
      }

      return Wrap(
          spacing: 4,
          runSpacing: 4,
          children: List.generate(rows.length, item));
    });
  }
}

class _Trend extends CustomPainter {
  _Trend(this.points, this.tints, this.active, this.colors);
  final List<double> points;
  final List<Color> tints;
  final int active;
  final ColorScheme colors;
  @override
  void paint(Canvas canvas, Size size) {
    final guide = Paint()..color = colors.outlineVariant;
    for (final y in [8.0, 46.0, 84.0])
      canvas.drawLine(Offset(0, y), Offset(size.width, y), guide);
    Offset at(int i) => Offset(
        points.length == 1
            ? size.width / 2
            : 7 + i * (size.width - 14) / (points.length - 1),
        84 - 76 * points[i]);
    final path = Path()..addPolygon(List.generate(points.length, at), false);
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round
          ..color = colors.primary);
    for (int i = 0; i < points.length; i++)
      canvas.drawCircle(at(i), i == active ? 5 : 3, Paint()..color = tints[i]);
  }

  @override
  bool shouldRepaint(_Trend old) => true;
}
