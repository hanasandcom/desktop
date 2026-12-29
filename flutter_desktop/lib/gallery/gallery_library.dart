import 'cdn_preview.dart';
import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/painting.dart' show MemoryImage, ResizeImage;

import '../session.dart';

String _id(Object? value) {
  if (value is! String ||
      !RegExp(r'^[A-Za-z0-9_~-][A-Za-z0-9._~-]{0,127}$').hasMatch(value)) {
    throw const FormatException();
  }
  return value;
}

final _validMonth = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');

class GalleryAlbum {
  const GalleryAlbum._(this.id, this.name, this.owner, this.role, this.pinned);
  final String id, name, owner, role;
  final bool pinned;

  static GalleryAlbum decode(Object? row, String user) {
    if (row is! Map) throw const FormatException();
    final name = row['name'], owner = row['owner'], role = row['member_role'];
    if (name is! String ||
        name.trim().isEmpty ||
        name.length > 120 ||
        owner is! String ||
        owner.isEmpty ||
        role is! String ||
        !const {'owner', 'contributor', 'viewer'}.contains(role) ||
        (role == 'owner') != (owner == user)) throw const FormatException();
    return GalleryAlbum._(
        _id(row['id']), name, owner, role, row['is_pinned'] == true);
  }
}

class GalleryPhoto {
  final String id;
  final String name;
  final DateTime? date;

  final bool favorite, canFavorite, trashed, image;
  final String _account;
  final String? addedBy;
  const GalleryPhoto._(this.id, this.name, this.date, this.favorite,
      this.canFavorite, this.trashed, this.image, this._account, this.addedBy);

  static const _types = {
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/gif',
    'image/avif',
    'image/heic',
    'image/heif',
  };

  static GalleryPhoto decode(Object? raw, String owner) => _decode(raw, owner);
  static GalleryPhoto _decode(Object? raw, String owner,
      {bool shared = false,
      bool trash = false,
      bool recent = false,
      bool videos = false}) {
    if (raw is! Map ||
        raw['type'] is! String ||
        (!trash &&
            (videos
                ? !CdnPreview.media.contains(raw['type']) ||
                    !(raw['type'] as String).startsWith('video/')
                : !_types.contains(raw['type']))) ||
        (!shared && raw['owner'] != null && raw['owner'] != owner) ||
        ((shared || trash) && (raw['owner'] is! String || raw['owner'] == '')))
      throw const FormatException();
    final id = _id(raw['id']);
    final name = raw['name'];
    DateTime? date(String snake, String camel) {
      final value = raw[snake] ?? raw[camel];
      return value is String ? DateTime.tryParse(value)?.toLocal() : null;
    }

    return GalleryPhoto._(
      id,
      name is String ? name.trim() : '',
      trash
          ? date('deleted_at', 'deletedAt')
          : recent
              ? date('uploaded_at', 'uploadedAt')
              : date('photo_taken_at', 'photoTakenAt') ??
                  date('source_modified_at', 'sourceModifiedAt') ??
                  date('uploaded_at', 'uploadedAt'),
      raw['owner'] == owner && raw['is_favorite'] == true,
      !trash && raw['owner'] == owner,
      trash,
      _types.contains(raw['type']),
      owner,
      raw["added_by"] as String?,
    );
  }
}

class GalleryLibrary {
  GalleryLibrary(this.session);
  final DesktopSession session;
  static const pageSize = 60;

  Future<List<GalleryPhoto>> load(
      int offset, String search, bool favorites) async {
    return (await page(offset, search, favorites: favorites)).photos;
  }

  Future<List<GalleryAlbum>> albums() async {
    final result = await session.getCdnJson('albums');
    if (result is! List) throw const FormatException();
    return [for (final row in result) GalleryAlbum.decode(row, session.userId)];
  }

  Future<
          ({
            List<GalleryPhoto> photos,
            List<String> months,
            bool more,
            int consumed
          })>
      page(int offset, String search,
          {bool favorites = false,
          bool videos = false,
          bool mixed = false,
          bool recent = false,
          bool trash = false,
          GalleryAlbum? album,
          String month = ''}) async {
    final owner = session.userId;
    if (videos && (trash || favorites || mixed || recent) ||
        (recent && (trash || favorites || album != null)) ||
        offset < 0 ||
        offset > 1000000 ||
        owner.isEmpty ||
        owner == '.' ||
        owner == '..' ||
        owner.contains('/') ||
        search.length > 120 ||
        search.contains('\x00') ||
        (month.isNotEmpty && (album == null || !_validMonth.hasMatch(month))) ||
        (album != null && (trash || favorites)) ||
        (trash && favorites)) throw const FormatException();
    final path = album != null
        ? 'albums/${album.id}'
        : trash
            ? 'files/trash'
            : 'files/user/$owner';
    final allMedia = mixed || recent || (album != null && !videos);
    final result = await session.getCdnJson(path, query: {
      'limit': '$pageSize',
      'offset': '$offset',
      'search': search.trim(),
      if (recent) 'sort': 'uploaded',
      if (!trash)
        'media': allMedia
            ? 'all'
            : videos
                ? 'videos'
                : 'images',
      if (favorites) 'favorites': 'true',
      if (month.isNotEmpty) 'month': month,
    });
    final months = <String>{};
    Object? items = result;
    int? total;
    if (album != null) {
      if (result is! Map ||
          result['id'] != album.id ||
          result['owner'] != album.owner ||
          result['role'] != album.role ||
          result['offset'] != offset ||
          result['limit'] != pageSize ||
          result['month'] != month ||
          result['total'] is! int ||
          result['timeline'] is! List) {
        throw const FormatException();
      }
      total = result['total'] as int;
      if (total < 0) throw const FormatException();
      for (final row in result['timeline'] as List) {
        final key = row is Map ? row['month_key'] : null;
        if (key is String && _validMonth.hasMatch(key)) months.add(key);
      }
      items = result['items'];
    }
    if (items is! List || items.length > pageSize)
      throw const FormatException();
    bool video(Object? row) =>
        row is Map &&
        row['type'] is String &&
        (row['type'] as String).startsWith('video/') &&
        CdnPreview.media.contains(row['type']);
    final photos = [
      for (final row in items)
        if (!allMedia ||
            row is! Map ||
            row['type'] is! String ||
            GalleryPhoto._types.contains(row['type']) ||
            video(row))
          GalleryPhoto._decode(row, owner,
              shared: album != null,
              trash: trash,
              recent: recent,
              videos: videos || (allMedia && video(row)))
    ];
    return (
      consumed: items.length,
      photos: photos,
      months: months.toList(),
      more: total == null
          ? items.length == pageSize
          : offset + items.length < total
    );
  }

  Future<GalleryPhoto> toggleFavorite(GalleryPhoto photo) async {
    if (!photo.canFavorite || photo._account != session.userId)
      throw const FormatException();
    final next = !photo.favorite;
    final result = await session
        .patchCdnJson('files/${photo.id}/favorite', {'favorite': next});
    if (result is! Map ||
        result['id'] != photo.id ||
        result['favorite'] != next) throw const FormatException();
    return GalleryPhoto._(photo.id, photo.name, photo.date, next, true, false,
        true, photo._account, photo.addedBy);
  }

  Future<void> restore(GalleryPhoto photo) async {
    if (!photo.trashed || photo._account != session.userId)
      throw const FormatException();
    final result = await session.postCdnJson('files/${photo.id}/restore', {});
    if (result is! Map || result['restored'] != photo.id)
      throw const FormatException();
  }

  // Limit simultaneous image reads. Scrolled-off tiles release their slots
  // without starting obsolete requests. Keep a small session-owned thumbnail
  // byte LRU so scrolling back over a tile reuses the same ImageProvider key
  // and Flutter can reuse its decoded frame from ImageCache.
  final _waiting = Queue<Completer<void>>();
  static const _thumbnailBudget = 16 * 1024 * 1024;
  final _thumbnails = LinkedHashMap<String, Uint8List>();
  int _thumbnailBytes = 0;
  int _active = 0;

  void _rememberThumbnail(String id, Uint8List bytes) {
    final previous = _thumbnails.remove(id);
    if (previous != null) _thumbnailBytes -= previous.length;
    if (bytes.length > _thumbnailBudget) return;
    _thumbnails[id] = bytes;
    _thumbnailBytes += bytes.length;
    while (_thumbnailBytes > _thumbnailBudget && _thumbnails.isNotEmpty) {
      final oldest = _thumbnails.keys.first;
      final removed = _thumbnails.remove(oldest)!;
      _thumbnailBytes -= removed.length;
      unawaited(
          ResizeImage.resizeIfNeeded(420, null, MemoryImage(removed)).evict());
    }
  }

  Uint8List? _cachedThumbnail(String id) {
    final bytes = _thumbnails.remove(id);
    if (bytes != null) _thumbnails[id] = bytes;
    return bytes;
  }

  void dispose() {
    for (final bytes in _thumbnails.values) {
      unawaited(
          ResizeImage.resizeIfNeeded(420, null, MemoryImage(bytes)).evict());
    }
    _thumbnails.clear();
    _thumbnailBytes = 0;
  }

  Future<CdnPreview> video(GalleryPhoto photo) async {
    if (photo._account != session.userId || photo.trashed || photo.image)
      throw const FormatException();
    final file = await session.previewFile(photo.id);
    if (file.id != photo.id || !file.type.startsWith('video/'))
      throw const FormatException();
    return file;
  }

  Future<Uint8List?> read(
    GalleryPhoto photo, {
    required bool original,
    required bool Function() current,
  }) async {
    if (photo._account != session.userId ||
        (original && (!photo.image || photo.trashed)))
      throw const FormatException();
    if (!original && !photo.trashed && current()) {
      final cached = _cachedThumbnail(photo.id);
      if (cached != null) return cached;
    }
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
      if (photo.trashed)
        return await session.getCdnBytes(path,
            query: const {'variant': 'thumbnail', 'trash': '1'});
      if (!original) {
        try {
          final bytes = await session
              .getCdnBytes(path, query: const {'variant': 'thumbnail'});
          if (current()) _rememberThumbnail(photo.id, bytes);
          return bytes;
        } on SessionFailure catch (error) {
          // Some small images have no derivative. Never retry auth failures.
          if (error.status != 404 && error.status != 413) rethrow;
          if (!photo.image) return null;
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
