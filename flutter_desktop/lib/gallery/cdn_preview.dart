import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

typedef CdnResponse = ({Uint8List bytes, String type, String disposition});
typedef PublicGet = Future<CdnResponse> Function(Uri uri, int limit);

const fileLimit = 50 * 1024 * 1024;

Uri fileUri(String id, {bool thumbnail = false}) {
  if (!RegExp(r'^[a-zA-Z0-9._~-]{1,200}$').hasMatch(id) ||
      id == '.' ||
      id == '..') throw const FormatException();
  return Uri.https('cdn.hanasand.com', '/api/files/$id',
      thumbnail ? {'variant': 'thumbnail'} : null);
}

Future<CdnResponse> fetchCdn(Uri uri, int limit,
    {Map<String, String> headers = const {}}) async {
  if (uri.origin != 'https://cdn.hanasand.com' ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      !uri.path.startsWith('/api/')) throw const FormatException();
  final client = HttpClient();
  Future<CdnResponse> read() async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    headers.forEach((k, v) => request.headers.set(k, v));
    request.headers.set('Cache-Control', 'no-store');
    final response = await request.close();
    if (response.statusCode != 200 || response.contentLength > limit)
      throw const FormatException();
    final bytes = BytesBuilder(copy: false);
    await for (final part in response) {
      if (bytes.length + part.length > limit) throw const FormatException();
      bytes.add(part);
    }
    return (
      bytes: bytes.takeBytes(),
      type: response.headers.contentType?.mimeType.toLowerCase() ?? '',
      disposition: response.headers.value('content-disposition') ?? ''
    );
  }

  try {
    return await read().timeout(const Duration(seconds: 30));
  } catch (_) {
    throw const HttpException('CDN request failed');
  } finally {
    client.close(force: true);
  }
}

class CdnPreview {
  final String id, type, name, disposition;
  final Uint8List bytes;
  CdnPreview._(this.id, this.type, this.name, this.bytes, this.disposition);
  static const media = {
    'image/jpeg',
    'image/png',
    'image/gif',
    'image/webp',
    'image/avif',
    'image/heic',
    'image/heif',
    'video/mp4',
    'video/quicktime',
    'video/webm',
    'video/ogg'
  };
  factory CdnPreview.decode(String id, CdnResponse result) {
    fileUri(id);
    if (result.bytes.isEmpty ||
        result.bytes.length > fileLimit ||
        !{...media, 'application/pdf', 'application/octet-stream'}
            .contains(result.type)) throw const FormatException();
    if (result.type == 'application/pdf' &&
        (result.bytes.length < 5 ||
            ascii.decode(result.bytes.take(5).toList()) != '%PDF-'))
      throw const FormatException();
    final raw = result.disposition;
    final encoded = RegExp("filename\\*=UTF-8''([^;]+)", caseSensitive: false)
        .firstMatch(raw)
        ?.group(1);
    final plain = RegExp(r'filename="([^"]+)"', caseSensitive: false)
        .firstMatch(raw)
        ?.group(1);
    var name = (encoded == null ? plain ?? id : Uri.decodeComponent(encoded))
        .split(RegExp(r'[/\\]'))
        .last
        .trim();
    if (name.isEmpty ||
        name.length > 180 ||
        name.endsWith('.') ||
        RegExp(r'[\x00-\x1f<>:"|?*\u202a-\u202e]').hasMatch(name)) name = id;
    return CdnPreview._(
        id, result.type, name, result.bytes, raw.split(';').first);
  }
  String? get text {
    if (type != 'application/octet-stream' ||
        !const {
          'txt',
          'md',
          'json',
          'csv',
          'xml',
          'yaml',
          'yml',
          'log',
          'swift',
          'ts',
          'tsx',
          'js',
          'css',
          'html',
          'sh',
          'py'
        }.contains(name.split('.').last.toLowerCase()) ||
        bytes.contains(0)) return null;
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return null;
    }
  }
}

typedef AlbumEntry = ({String id, String name, String type, int? size});
typedef AlbumPage = ({
  String id,
  String name,
  List<AlbumEntry> items,
  int total,
  Map<String, int> months
});

class PublicAlbum {
  final PublicGet get;
  final String _token;
  PublicAlbum(this._token, {this.get = fetchCdn}) {
    if (!RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(_token))
      throw const FormatException();
  }
  static final _month = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');
  Future<AlbumPage> load(
      {String search = '', String month = '', int offset = 0}) async {
    final term = search.trim();
    if (utf8.encode(term).length > 120 ||
        term.contains('\x00') ||
        month.isNotEmpty && !_month.hasMatch(month) ||
        offset < 0 ||
        offset > 1000000) throw const FormatException();
    const limit = 2 * 1024 * 1024;
    final result = await get(
        Uri.https('cdn.hanasand.com', '/api/albums/public/$_token', {
          'search': term,
          'month': month,
          'limit': '24',
          'offset': '$offset'
        }),
        limit);
    if (result.type != 'application/json' || result.bytes.length > limit)
      throw const FormatException();
    final page = jsonDecode(utf8.decode(result.bytes)) as Map;
    final String id = page['id'], name = page['name'];
    final int total = page['total'];
    final List rows = page['items'], timeline = page['timeline'];
    if (id.isEmpty ||
        utf8.encode(name).length > 512 ||
        total < 0 ||
        page['offset'] != offset ||
        page['limit'] != 24 ||
        rows.length > 24 ||
        timeline.length > 2000 ||
        page['month'] != month) throw const FormatException();
    final items = <AlbumEntry>[];
    final months = <String, int>{};
    for (final item in timeline) {
      final String key = item['month_key'];
      final int count = item['photo_count'];
      if (!_month.hasMatch(key) || count < 0 || months.containsKey(key))
        throw const FormatException();
      months[key] = count;
    }
    for (final row in rows) {
      final String file = row['id'], title = row['name'], type = row['type'];
      fileUri(file);
      final size = row['size_bytes'] == null
          ? null
          : int.parse(row['size_bytes'].toString());
      if (file.length > 128 ||
          utf8.encode(title).length > 512 ||
          !CdnPreview.media.contains(type) ||
          size != null && (size < 0 || size > 10000000000) ||
          items.any((e) => e.id == file)) throw const FormatException();
      items.add((id: file, name: title, type: type, size: size));
    }
    return (id: id, name: name, items: items, total: total, months: months);
  }

  final _waiting = <Completer<void>>[];
  int _active = 0;
  Future<CdnPreview> media(AlbumEntry item, {bool thumbnail = false}) async {
    if (!thumbnail) return _media(item);
    if (_active >= 4) {
      final slot = Completer<void>();
      _waiting.add(slot);
      await slot.future;
    } else {
      _active++;
    }
    try {
      return await _media(item, thumbnail: true);
    } finally {
      if (_waiting.isEmpty) {
        _active--;
      } else {
        _waiting.removeAt(0).complete();
      }
    }
  }

  Future<CdnPreview> _media(AlbumEntry item, {bool thumbnail = false}) async {
    if (thumbnail && !item.type.startsWith('image/'))
      throw const FormatException();
    final uri = fileUri(item.id, thumbnail: thumbnail);
    final file = CdnPreview.decode(
        item.id, await get(uri, thumbnail ? 5 * 1024 * 1024 : fileLimit));
    if (!file.type
        .startsWith(item.type.startsWith('image/') ? 'image/' : 'video/'))
      throw const FormatException();
    return file;
  }
}
