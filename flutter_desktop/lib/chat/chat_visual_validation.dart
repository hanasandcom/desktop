// Wire v1 limits apply cumulatively across repeated sections in one artifact.
typedef _Map = Map<String, dynamic>;

final _unsafe = RegExp(
    r'[<>\x60\p{Cc}\p{Cf}]|(?:[a-z][\w+.\-]*://|javascript:|data:|mailto:|www\.|\b[\w\-]+\.[a-z]{2,}\b|\]\s*\()',
    unicode: true,
    caseSensitive: false);
final _hex = RegExp(r'^#[0-9a-fA-F]{6}$');

bool _fields(_Map obj, Set<String> keys) => obj.keys.every(keys.contains);
bool _plain(Object? s, int limit) =>
    s is String &&
    s.length <= limit &&
    s.trim().isNotEmpty &&
    !_unsafe.hasMatch(s);
bool _optional(_Map m, String key, int limit) =>
    !m.containsKey(key) || _plain(m[key], limit);
bool _between(Object? n, num min, num max) =>
    n is num && n.isFinite && n >= min && n <= max;
bool _color(Object? s) => s is String && _hex.hasMatch(s);
bool _triple(Object? v, {bool positive = false}) =>
    v is List &&
    v.length == 3 &&
    v.every((n) => _between(n, -1000, 1000) && (!positive || n > 0));

bool validVisualization(Object? item) {
  if (item is! _Map ||
      !_fields(item, {'kind', 'title', 'data'}) ||
      item['kind'] != 'visualization' ||
      !_plain(item['title'], 120)) return false;
  final data = item['data'];
  if (data is! _Map ||
      !_fields(data, {'version', 'subtitle', 'sections'}) ||
      data['version'] != 1 ||
      !_optional(data, 'subtitle', 240)) return false;
  final sections = data['sections'];
  if (sections is! List || sections.isEmpty || sections.length > 6)
    return false;
  final budget = _Budget();
  for (final s in sections) {
    if (s is! _Map || !_optional(s, 'title', 96)) return false;
    final ok = switch (s['type']) {
      'scene3d' => budget.scene(s),
      'drawing' => budget.drawing(s),
      'metrics' || 'line' || 'bars' || 'steps' || 'table' => budget.chart(s),
      _ => false,
    };
    if (!ok) return false;
  }
  return true;
}

class _Budget {
  int items = 0,
      elements = 0,
      commands = 0,
      objects = 0,
      vertices = 0,
      faces = 0;

  bool chart(_Map s) {
    final rows = s['items'];
    if (!_fields(s, {'type', 'title', 'unit', 'items'}) ||
        !_optional(s, 'unit', 16) ||
        rows is! List ||
        rows.isEmpty ||
        rows.length > 24 ||
        (items += rows.length) > 64) return false;
    for (final row in rows) {
      if (row is! _Map ||
          !_fields(row, {'label', 'value', 'detail', 'tone'}) ||
          !_plain(row['label'], 96) ||
          !_optional(row, 'detail', 240)) return false;
      if (row.containsKey('tone') &&
          !const {'neutral', 'warning', 'positive', 'negative'}
              .contains(row['tone'])) return false;
      if ((row.containsKey('value') ||
              const {'metrics', 'bars', 'line'}.contains(s['type'])) &&
          !_between(row['value'], -1e12, 1e12)) return false;
    }
    return true;
  }

  bool drawing(_Map s) {
    final w = s['width'], h = s['height'], shapes = s['elements'];
    if (!_fields(s, {'type', 'title', 'width', 'height', 'elements'}) ||
        !_between(w, 1, 2048) ||
        !_between(h, 1, 2048) ||
        w > 4 * h ||
        h > 4 * w ||
        shapes is! List ||
        shapes.isEmpty ||
        (elements += shapes.length) > 128) return false;
    for (final el in shapes) {
      if (el is! _Map || el.containsKey('fill') && !_color(el['fill']))
        return false;
      if (el['type'] == 'text') {
        if (!_fields(el, {'type', 'x', 'y', 'text', 'size', 'fill'}) ||
            !_between(el['x'], -8192, 8192) ||
            !_between(el['y'], -8192, 8192) ||
            !_plain(el['text'], 96) ||
            el.containsKey('size') && !_between(el['size'], 4, 120))
          return false;
        continue;
      }
      final path = el['commands'];
      if (el['type'] != 'path' ||
          !_fields(el, {'type', 'commands', 'fill', 'stroke', 'strokeWidth'}) ||
          !el.containsKey('fill') && !el.containsKey('stroke') ||
          el.containsKey('stroke') && !_color(el['stroke']) ||
          el.containsKey('strokeWidth') &&
              !_between(el['strokeWidth'], 0.1, 32) ||
          path is! List ||
          path.isEmpty ||
          (commands += path.length) > 1024) return false;
      const arity = {'M': 3, 'L': 3, 'Q': 5, 'C': 7, 'Z': 1};
      for (final cmd in path) {
        if (cmd is! List ||
            cmd.isEmpty ||
            cmd.length != arity[cmd.first] ||
            !cmd.skip(1).every((v) => _between(v, -8192, 8192))) return false;
      }
      if (path.first.first != 'M') return false;
    }
    return true;
  }

  bool scene(_Map s) {
    final shapes = s['objects'];
    if (!_fields(s, {'type', 'title', 'objects'}) ||
        shapes is! List ||
        shapes.isEmpty ||
        (objects += shapes.length) > 96) return false;
    for (final obj in shapes) {
      if (obj is! _Map || !_color(obj['color'])) return false;
      if (obj['type'] == 'mesh') {
        final points = obj['vertices'], triangles = obj['faces'];
        if (!_fields(obj, {'type', 'color', 'vertices', 'faces'}) ||
            points is! List ||
            points.length < 3 ||
            (vertices += points.length) > 1024 ||
            !points.every((v) => _triple(v)) ||
            triangles is! List ||
            triangles.isEmpty ||
            (faces += triangles.length) > 2048) return false;
        for (final face in triangles) {
          if (face is! List ||
              face.length != 3 ||
              face.toSet().length != 3 ||
              !face.every((i) =>
                  i is num && i >= 0 && i < points.length && i == i.toInt()))
            return false;
        }
      } else if (!_fields(
              obj, {'type', 'position', 'size', 'rotation', 'color'}) ||
          !const {'box', 'sphere', 'cone', 'cylinder'}.contains(obj['type']) ||
          !_triple(obj['position']) ||
          !_triple(obj['size'], positive: true) ||
          obj.containsKey('rotation') && !_triple(obj['rotation']))
        return false;
    }
    return true;
  }
}
