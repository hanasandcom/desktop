import 'dart:convert';
import 'dart:typed_data';

Uint8List chatUploadBody(String boundary, String name, Uint8List jpeg) {
  if (jpeg.length < 4 ||
      jpeg.length > 25 * 1024 * 1024 ||
      jpeg[0] != 0xff ||
      jpeg[1] != 0xd8 ||
      jpeg[jpeg.length - 2] != 0xff ||
      jpeg.last != 0xd9) {
    throw const FormatException('Invalid chat image');
  }
  final safeName = name.trim();
  if (safeName.isEmpty ||
      safeName.length > 255 ||
      RegExp(r'[\x00-\x1f\x7f/\\]').hasMatch(safeName)) {
    throw const FormatException('Invalid image name');
  }
  final data = BytesBuilder(copy: false);
  void write(String s) => data.add(utf8.encode(s));
  for (final entry in {
    'name': safeName,
    'description': 'Private AI chat image',
    'type': 'image/jpeg',
    'restorePrivate': 'true',
  }.entries) {
    write(
        '--$boundary\r\nContent-Disposition: form-data; name="${entry.key}"\r\n\r\n${entry.value}\r\n');
  }
  write(
      '--$boundary\r\nContent-Disposition: form-data; name="file"; filename="upload"\r\nContent-Type: image/jpeg\r\n\r\n');
  data.add(jpeg);
  write('\r\n--$boundary--\r\n');
  return data.takeBytes();
}

String privateUploadId(Object? result, String owner) {
  if (result is Map && owner.isNotEmpty && result['owner'] == owner) {
    final id = result['id'];
    if (id is String && RegExp(r'^[A-Za-z0-9_-]{1,160}$').hasMatch(id))
      return id;
  }
  throw const FormatException('Invalid private upload response');
}
