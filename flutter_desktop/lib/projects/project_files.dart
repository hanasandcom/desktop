import 'dart:convert';
import 'dart:io';

class ProjectIndex {
  ProjectIndex(this.paths, this.limited);
  final List<String> paths;
  final bool limited;

  static Future<ProjectIndex> scan(String root) async {
    final queue = [Directory(root)];
    final result = <String>[];
    var visited = 0;
    var limited = false;
    while (queue.isNotEmpty && !limited) {
      final next = queue.removeLast();
      if (await FileSystemEntity.type(next.path, followLinks: false) !=
          FileSystemEntityType.directory) continue;
      try {
        await for (final entry in next.list(followLinks: false)) {
          if (++visited > 20000 || result.length >= 5000) {
            limited = true;
            break;
          }
          final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
          if (entry is Directory) {
            if (!{
              '.git',
              '.dart_tool',
              'build',
              'node_modules',
              '.idea',
              'Pods',
              '.gradle',
              '.next',
              'target',
              '__pycache__'
            }.contains(name)) queue.add(entry);
          } else if (entry is File && name != '.DS_Store') {
            result.add(entry.path.substring(
                root.endsWith(Platform.pathSeparator)
                    ? root.length
                    : root.length + 1));
          }
        }
      } on FileSystemException {
        if (next.path == root) rethrow;
        limited = true;
      }
    }
    result.sort();
    return ProjectIndex(result, limited);
  }
}

class FileChanged implements Exception {
  const FileChanged();
}

class ProjectFile {
  ProjectFile(this.path, this.original, this.bom, this.crlf);
  final String? path;
  String original;
  final bool bom, crlf;
  static const limit = 2 * 1024 * 1024;
  String get name => path?.split(Platform.pathSeparator).last ?? 'Untitled';
  String get text => original.replaceAll('\r\n', '\n');

  static Future<ProjectFile> read(String path, {String? root}) async {
    final f = File(path);
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) throw const FormatException();
    final resolved = await f.resolveSymbolicLinks();
    if (root != null &&
        !resolved.startsWith(root.endsWith(Platform.pathSeparator)
            ? root
            : '$root${Platform.pathSeparator}')) throw const FormatException();
    final stream = await File(resolved).open();
    try {
      final bytes = await stream.read(limit + 1);
      if (bytes.length > limit || bytes.contains(0))
        throw const FormatException();
      final raw = utf8.decode(bytes);
      return ProjectFile(
          resolved,
          raw,
          bytes.length >= 3 &&
              bytes[0] == 239 &&
              bytes[1] == 187 &&
              bytes[2] == 191,
          raw.contains('\r\n') && !raw.replaceAll('\r\n', '').contains('\n'));
    } finally {
      await stream.close();
    }
  }

  Future<ProjectFile> save(String value, String target) async {
    if (value.contains('\x00')) throw const FormatException();
    final data = crlf ? value.replaceAll('\n', '\r\n') : value;
    final encoded = utf8.encode(bom ? '\ufeff$data' : data);
    if (encoded.length > limit) throw const FormatException();
    final type = await FileSystemEntity.type(target, followLinks: false);
    final file = File(target);
    if (target == path) {
      if (type != FileSystemEntityType.file) throw const FileChanged();
      final disk = await read(target);
      if (disk.path != path || disk.original != original || disk.bom != bom)
        throw const FileChanged();
    } else {
      if (type != FileSystemEntityType.notFound) throw const FileChanged();
      await file.create(exclusive: true);
    }
    await file.writeAsBytes(encoded, flush: true);
    return ProjectFile(await file.resolveSymbolicLinks(), data, bom, crlf);
  }
}
