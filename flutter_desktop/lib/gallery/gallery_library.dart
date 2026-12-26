import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../session.dart';

class GalleryPhoto {
  final String id;
  final String name;
  final DateTime? date;

  const GalleryPhoto._(this.id, this.name, this.date);

  static const _types = {
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/gif',
    'image/avif',
    'image/heic',
    'image/heif',
  };

  static GalleryPhoto decode(Object? raw, String owner) {
    if (raw is! Map ||
        raw['owner'] != null && raw['owner'] != owner ||
        !_types.contains(raw['type']) ||
        raw['id'] is! String) {
      throw const FormatException();
    }
    final id = raw['id'] as String;
    // A CDN result can supply an opaque identifier, never a URL or path.
    if (!RegExp(r'^[A-Za-z0-9_~-][A-Za-z0-9._~-]{0,127}$').hasMatch(id)) {
      throw const FormatException();
    }
    final name = raw['name'];
    DateTime? date(String snake, String camel) {
      final value = raw[snake] ?? raw[camel];
      return value is String ? DateTime.tryParse(value)?.toLocal() : null;
    }

    return GalleryPhoto._(
      id,
      name is String ? name.trim() : '',
      date('photo_taken_at', 'photoTakenAt') ??
          date('source_modified_at', 'sourceModifiedAt') ??
          date('uploaded_at', 'uploadedAt'),
    );
  }
}

class GalleryLibrary {
  GalleryLibrary(this.session);
  final DesktopSession session;
  static const pageSize = 60;

  Future<List<GalleryPhoto>> load(
      int offset, String search, bool favorites) async {
    final owner = session.userId;
    if (offset < 0 ||
        offset > 1000000 ||
        owner.isEmpty ||
        owner == '.' ||
        owner == '..' ||
        owner.contains('/') ||
        search.length > 120 ||
        search.contains('\x00')) {
      throw const FormatException();
    }
    final result = await session.getCdnJson('files/user/$owner', query: {
      'limit': '$pageSize',
      'offset': '$offset',
      'media': 'images',
      // The default CDN order is capture date, then source date, newest first.
      'search': search.trim(),
      if (favorites) 'favorites': 'true',
    });
    if (result is! List || result.length > pageSize)
      throw const FormatException();
    return [for (final row in result) GalleryPhoto.decode(row, owner)];
  }

  // Limit simultaneous image reads. Scrolled-off tiles release their slots
  // without starting obsolete requests. No bytes enter the global ImageCache.
  final _waiting = Queue<Completer<void>>();
  int _active = 0;

  Future<Uint8List?> read(
    GalleryPhoto photo, {
    required bool original,
    required bool Function() current,
  }) async {
    if (_active >= 4) {
      final slot = Completer<void>();
      _waiting.add(slot);
      await slot.future;
    } else {
      _active++;
    }
    try {
      if (!current()) return null;
      final path = 'files/${photo.id}';
      if (!original) {
        try {
          return await session
              .getCdnBytes(path, query: const {'variant': 'thumbnail'});
        } on SessionFailure catch (error) {
          // Some small images have no derivative. Never retry auth failures.
          if (error.status != 404 && error.status != 413) rethrow;
        }
      }
      if (!current()) return null;
      return await session.getCdnBytes(path);
    } finally {
      if (_waiting.isEmpty) {
        _active--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }
}
