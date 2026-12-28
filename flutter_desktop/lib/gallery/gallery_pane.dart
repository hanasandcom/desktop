import '../desktop_style.dart';
import '../destinations.dart';
import 'video_preview.dart';
import 'cdn_preview.dart';
import '../desktop_icon.dart';
import '../desktop_sidebar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../desktop_theme.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:file_selector/file_selector.dart';
import 'gallery_actions.dart';
import 'local_review.dart';
import 'album_access.dart';
import 'album_dialog.dart';
import '../session.dart';
import 'gallery_image.dart';
import 'gallery_library.dart';

part 'gallery_toolbar.dart';

class GalleryPane extends StatelessWidget {
  const GalleryPane(
      {super.key, required this.session, this.reviewRoute, this.preferences});
  final DesktopSession session;
  final String? reviewRoute;
  final SharedPreferences? preferences;

  @override
  Widget build(BuildContext context) => _LibraryView(
      key: ObjectKey(session),
      session: session,
      reviewRoute: reviewRoute,
      preferences: preferences);
}

class _LibraryView extends StatefulWidget {
  const _LibraryView(
      {super.key, required this.session, this.reviewRoute, this.preferences});
  final DesktopSession session;
  final String? reviewRoute;
  final SharedPreferences? preferences;

  @override
  State<_LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<_LibraryView> {
  late final _library = GalleryLibrary(widget.session);
  final _jumps = ValueNotifier((oldest: false, newest: false));
  final _scroll = ScrollController(keepScrollOffset: false);
  final _input = TextEditingController();
  final _photos = <GalleryPhoto>[];
  // Rows refer back to the CDN list so preview navigation and edits retain
  // their original file identity. Only data or column-count changes regroup.
  final _rows = <({DateTime? month, List<int> indices})>[];
  int _columns = 0;
  void _invalidateGrid() {
    _columns = 0;
    _rows.clear();
  }

  final _seen = <String>{};
  int _offset = 0;
  int _version = 0, _scope = 0;
  bool _hasMore = true;
  bool _fetching = false;
  bool _failed = false;
  bool _favorites = false, _videos = false, _recent = false, _images = false;
  bool _trash = false, _writing = false, _albumError = false;
  GalleryPhoto? _confirm;
  GalleryAlbum? _album;
  bool _albumsLoaded = false;
  List<GalleryAlbum> _albums = [];
  List<String> _months = [];
  String _month = '';
  int _albumVersion = 0;

  void _updateToolbar(VoidCallback edit) => setState(edit);
  final _picked = <String>{};
  bool _selecting = false;
  String? _progress;
  bool _active = false;
  bool _initialized = false;
  String _search = '';
  Timer? _debounce;
  int? _preview;

  String _tr(String en, String nb, String es) =>
      switch (Localizations.localeOf(context).languageCode) {
        'nb' || 'no' => nb,
        'es' => es,
        _ => en,
      };

  @override
  void initState() {
    super.initState();
    _recent = widget.reviewRoute == 'gallery-recent';
    _favorites = widget.reviewRoute == 'gallery-favorites';
    _images = widget.reviewRoute == 'gallery-images';
    _videos = widget.reviewRoute == 'gallery-videos';
    _trash = widget.reviewRoute == 'gallery-trash';
    if (widget.reviewRoute == 'gallery-search-empty') {
      _input.text = _search = 'mountains';
    }
    _scroll.addListener(_checkOlder);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.valuesOf(context).enabled;
    if (!_active) _scope++;
    if (_active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_active) return;
        if (!_initialized) {
          _loadAlbums();
          _load();
        } else {
          _checkOlder();
        }
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    _scroll.dispose();
    _jumps.dispose();
    super.dispose();
  }

  // The lazy sliver revises its estimated extent after laying out the last rows.
  void _revealReviewStart(int version, int attempts) {
    if (!mounted || version != _version || !_scroll.hasClients || attempts == 0)
      return;
    final position = _scroll.position;
    if (!position.hasContentDimensions || position.extentAfter < .5) return;
    _scroll.jumpTo(position.maxScrollExtent);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _revealReviewStart(version, attempts - 1));
  }

  // 375-GalleryLibraryNativePanel. Only the controls listen to threshold changes.
  Widget _jumpControls() => ValueListenableBuilder(
      valueListenable: _jumps,
      builder: (context, visible, _) {
        final theme = DesktopTheme.of(context);
        Widget jump(bool oldest) => SizedBox.square(
            dimension: 42,
            child: IconButton(
                tooltip: oldest
                    ? _tr('Go to oldest photos', 'Gå til eldste bilder',
                        'Ir a las fotos más antiguas')
                    : _tr('Go to newest photos', 'Gå til nyeste bilder',
                        'Ir a las fotos más recientes'),
                style: IconButton.styleFrom(
                    shape: const CircleBorder(),
                    side: BorderSide(color: theme.divider),
                    backgroundColor: theme.cardRaised
                        .withValues(alpha: theme.cardRaised.a * .96)),
                icon: DesktopIcon(
                    oldest ? Icons.arrow_upward_rounded : Icons.arrow_downward,
                    size: 17,
                    style: SymbolStyle.upload,
                    color: theme.text),
                onPressed: () {
                  if (!_scroll.hasClients) return;
                  final target =
                      oldest ? _scroll.position.maxScrollExtent : 0.0;
                  if (MediaQuery.disableAnimationsOf(context)) {
                    _scroll.jumpTo(target);
                  } else {
                    _scroll.animateTo(target,
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeInOut);
                  }
                }));
        return Column(mainAxisSize: MainAxisSize.min, children: [
          if (visible.oldest) ...[jump(true), const SizedBox(height: 8)],
          if (visible.newest) jump(false),
        ]);
      });

  void _checkOlder() {
    if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
      final p = _scroll.position;
      _jumps.value = (
        oldest: p.pixels >= 2200 && p.extentAfter > 1,
        newest: p.pixels >= 1100
      );
    }
    if (!_active || _failed || !_hasMore || _fetching || !_scroll.hasClients)
      return;
    final position = _scroll.position;
    if (position.hasContentDimensions && position.extentAfter < 300) _load();
  }

  Future<void> _loadAlbums() async {
    final request = ++_albumVersion;
    try {
      final albums = await _library.albums();
      if (!mounted || request != _albumVersion) return;
      setState(() {
        _albumsLoaded = true;
        _albums = albums;
        for (final a in albums) {
          if (a.id == _album?.id &&
              a.owner == _album?.owner &&
              a.role == _album?.role) _album = a;
        }
        _albumError = false;
      });
      if (_album != null &&
          !albums.any((a) =>
              a.id == _album!.id &&
              a.role == _album!.role &&
              a.owner == _album!.owner)) _open();
    } catch (error) {
      if (!mounted || request != _albumVersion) return;
      setState(() {
        _albumError = true;
        if (error is SessionFailure &&
            (error.status == 401 || error.status == 403)) _albums = [];
      });
      if (_albums.isEmpty && _album != null) _open();
    }
  }

  void _open(
      {GalleryAlbum? album,
      bool favorites = false,
      bool trash = false,
      bool recent = false,
      bool images = false,
      bool videos = false}) {
    _input.clear();
    _album = album;
    _favorites = favorites;
    _videos = videos;
    _recent = recent;
    _images = images;
    _trash = trash;
    _months = [];
    _month = '';
    _applyFilters(force: true);
  }

  void _applyFilters({bool force = false}) {
    _debounce?.cancel();
    final query = _input.text.trim();
    if (query == _search && !force) return;
    _version++;
    _scope++;
    setState(() {
      _search = query;
      _confirm = null;
      _photos.clear();
      _invalidateGrid();
      _picked.clear();
      _selecting = false;
      _seen.clear();
      _preview = null;
      _offset = 0;
      _hasMore = true;
      _fetching = false;
      _failed = false;
      _initialized = false;
    });
    if (_active) _load();
  }

  Future<void> _load({bool refresh = false}) async {
    if (!_active || _fetching || (!_hasMore && !refresh)) return;
    final version = ++_version;
    final start = refresh ? 0 : _offset;
    setState(() {
      _fetching = true;
      _initialized = true;
      _failed = false;
    });
    try {
      final result = await _library.page(start, _search,
          favorites: _favorites,
          videos: _videos,
          recent: _recent,
          mixed: !_images && !_videos && !_trash && _album == null,
          trash: _trash,
          album: _album,
          month: _month);
      final page = result.photos;
      if (!mounted || version != _version) return;
      setState(() {
        _months = result.months;
        if (refresh) {
          _confirm = null;
          _photos.clear();
          _invalidateGrid();
          _seen.clear();
          _preview = null;
        }
        final oldLength = _photos.length;
        for (final photo in page) {
          if (_seen.add(photo.id)) _photos.add(photo);
        }
        if (_photos.length != oldLength) _invalidateGrid();
        // Offsets refer to the raw CDN page, including overlap on a moving feed.
        _offset = start + page.length;
        _hasMore =
            result.more && _photos.length > oldLength && _offset <= 1000000;
        _fetching = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (start == 0 && widget.reviewRoute == 'gallery-oldest') {
          _revealReviewStart(version, 4);
        }
        _checkOlder();
      });
    } catch (error) {
      if (!mounted || version != _version) return;
      setState(() {
        if (error is SessionFailure &&
            (error.status == 401 ||
                error.status == 403 ||
                (_album != null && error.status == 404))) {
          _confirm = null;
          _months = [];
          _photos.clear();
          _invalidateGrid();
          _seen.clear();
          _preview = null;
          _offset = 0;
        }
        _fetching = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _preview;
    return Stack(fit: StackFit.expand, children: [
      Offstage(
        offstage: selected != null,
        child: ExcludeFocus(
          excluding: selected != null,
          child: LayoutBuilder(builder: (_, bounds) {
            final wide = bounds.maxWidth >= 680;
            return Row(children: [
              if (wide)
                ImagesSidebar(
                  initialWidth:
                      widget.preferences?.getDouble(ImagesSidebar.storageKey) ??
                          220,
                  save: (value) => widget.preferences
                      ?.setDouble(ImagesSidebar.storageKey, value),
                  child: _sidebar(),
                ),
              Expanded(
                  child: Column(children: [
                if (_selecting) _selectionBar() else _toolbar(wide),
                if (_progress != null)
                  LinearProgressIndicator(
                      semanticsLabel: _progress, minHeight: 2),
                Expanded(child: _grid()),
              ])),
            ]);
          }),
        ),
      ),
      if (selected != null) _viewer(selected),
    ]);
  }

  List<({String label, IconData icon, VoidCallback open, bool active})>
      get _filters => [
            (
              label: _tr('All photos', 'Alle bilder', 'Todas las fotos'),
              icon: Icons.grid_view,
              open: () => _open(),
              active: _album == null &&
                  !_trash &&
                  !_favorites &&
                  !_images &&
                  !_videos &&
                  !_recent
            ),
            (
              label: _tr('Recent', 'Nylige', 'Recientes'),
              icon: Icons.schedule,
              open: () => _open(recent: true),
              active: _recent
            ),
            (
              label: _tr('Favorites', 'Favoritter', 'Favoritos'),
              icon: Icons.favorite_border,
              open: () => _open(favorites: true),
              active: _favorites
            ),
            (
              label: _tr('Images', 'Bilder', 'Imágenes'),
              icon: Icons.image_outlined,
              open: () => _open(images: true),
              active: _images
            ),
            (
              label: _tr('Videos', 'Videoer', 'Vídeos'),
              icon: Icons.videocam_outlined,
              open: () => _open(videos: true),
              active: _videos
            ),
            (
              label: _tr('Trash', 'Papirkurv', 'Papelera'),
              icon: Icons.delete_outline,
              open: () => _open(trash: true),
              active: _trash
            ),
          ];
  String get _collection =>
      _album?.name ?? _filters.firstWhere((f) => f.active).label;

  Widget _sidebar() {
    final theme = DesktopTheme.of(context);
    final filters = _filters;
    Widget heading(String label) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 3),
        child: Text(label.toUpperCase(),
            style: TextStyle(
                fontSize: 10,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: theme.textTertiary,
                letterSpacing: 0.8)));
    Widget entry(String label, IconData icon, bool selected, VoidCallback open,
        {bool create = false}) {
      final color = selected ? theme.accent : theme.textSecondary;
      return Semantics(
          selected: selected,
          button: true,
          child: Material(
              color: selected ? theme.accentSoft : theme.cardRaised,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                  onTap: create && _writing ? null : open,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                      constraints: BoxConstraints(minHeight: create ? 34 : 29),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 7),
                      child: Row(
                          mainAxisAlignment: create
                              ? MainAxisAlignment.center
                              : MainAxisAlignment.start,
                          children: [
                            DesktopIcon(icon, size: 13, color: color),
                            const SizedBox(width: 8),
                            Flexible(
                                child: Text(label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 12,
                                        height: 1.25,
                                        fontWeight: selected || create
                                            ? FontWeight.w500
                                            : FontWeight.w400,
                                        color: color)))
                          ])))));
    }

    final rows = <Widget>[
      Row(children: [
        Expanded(child: heading(_tr('Library', 'Bibliotek', 'Biblioteca'))),
        if (!_selecting)
          SizedBox.square(dimension: 28, child: _actionsMenu(true)),
      ]),
      for (final f in filters.take(2)) entry(f.label, f.icon, f.active, f.open),
      heading(_tr('Collections', 'Samlinger', 'Colecciones')),
      for (final f in filters.skip(2)) entry(f.label, f.icon, f.active, f.open),
      heading(_tr('Albums', 'Album', 'Álbumes')),
      if (_albumsLoaded && !_albumError && _albums.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Text(
              _tr('No albums yet', 'Ingen album ennå', 'Aún no hay álbumes'),
              style: TextStyle(fontSize: 12, color: theme.textTertiary)),
        ),
    ];
    return ListView.separated(
        primary: false,
        padding: const EdgeInsets.all(14),
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemCount: rows.length + _albums.length + 1 + (_albumError ? 1 : 0),
        itemBuilder: (_, i) {
          if (i < rows.length) return rows[i];
          final index = i - rows.length;
          if (index == _albums.length)
            return entry(_tr('New album', 'Nytt album', 'Nuevo álbum'),
                Icons.add, false, () => _run('new', null),
                create: true);
          if (index > _albums.length)
            return entry(
                _tr('Retry albums', 'Last album på nytt', 'Reintentar álbumes'),
                Icons.refresh,
                false,
                _loadAlbums);
          final album = _albums[index];
          return entry(
              album.name,
              album.pinned
                  ? Icons.push_pin_outlined
                  : album.role == 'owner'
                      ? Icons.photo_album_outlined
                      : Icons.people_outline,
              _album?.id == album.id,
              () => _open(album: album));
        });
  }

  Widget _collectionMenu() => PopupMenuButton<Object>(
        tooltip: _collection,
        icon: const DesktopIcon(Icons.folder_open, size: 16),
        onSelected: (i) {
          if (i == -4) {
            _loadAlbums();
            return;
          }
          if (i is GalleryAlbum) {
            if (_albums.contains(i)) _open(album: i);
            return;
          }
          if (i is int) _filters[i].open();
        },
        itemBuilder: (_) => [
          for (final (index, filter) in _filters.indexed)
            CheckedPopupMenuItem(
                value: index,
                checked: filter.active,
                child: Text(filter.label)),
          if (_albumError)
            PopupMenuItem(
                value: -4,
                child: Text(_tr('Retry albums', 'Last album på nytt',
                    'Reintentar álbumes'))),
          if (_albums.isNotEmpty) const PopupMenuDivider(),
          for (final album in _albums)
            PopupMenuItem(value: album, child: Text(album.name)),
        ],
      );

  Widget _toolbar(bool wide) => LayoutBuilder(builder: (_, bounds) {
        final theme = DesktopTheme.of(context);
        final full = wide &&
            // At the 1080pt reference width both sidebars leave 595pt.
            // Leave extra space for the month picker and scaled labels.
            bounds.maxWidth >=
                (_album == null &&
                        MediaQuery.textScalerOf(context).scale(13) <= 13
                    ? 575
                    : 700) &&
            MediaQuery.textScalerOf(context).scale(13) <= 16;
        final title = _filters.first.active
            ? _tr('Library', 'Bibliotek', 'Biblioteca')
            : _collection;
        final refresh = _tr('Refresh', 'Oppdater', 'Actualizar');
        final VoidCallback? reload = _fetching || _writing
            ? null
            : () {
                _loadAlbums();
                _load(refresh: true);
              };
        Widget action(String label, IconData icon, VoidCallback? onPressed) =>
            TextButton(
                onPressed: onPressed,
                style: TextButton.styleFrom(
                    visualDensity: VisualDensity.standard,
                    foregroundColor: theme.text,
                    backgroundColor: theme.cardRaised,
                    shape: const StadiumBorder(),
                    side: BorderSide(
                        color: theme.divider
                            .withValues(alpha: theme.divider.a * .8)),
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w400)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  DesktopIcon(icon, size: 13),
                  const SizedBox(width: 9),
                  Text(label, maxLines: 1)
                ]));
        return Container(
          padding: EdgeInsets.symmetric(
              horizontal: wide ? 18 : 12, vertical: wide ? 12 : 8),
          key: const ValueKey('gallery-toolbar'),
          foregroundDecoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: theme.divider))),
          child: Row(children: [
            if (wide) ...[
              ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: bounds.maxWidth * .25),
                  child: Text(title,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: theme.text),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 28),
            ],
            if (!wide) _collectionMenu(),
            Expanded(
                flex: 3,
                child: Align(
                    alignment: Alignment.centerRight,
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: CallbackShortcuts(
                            bindings: {
                              const SingleActivator(LogicalKeyboardKey.escape):
                                  () {
                                _input.clear();
                                _applyFilters();
                              },
                            },
                            child: TextField(
                              controller: _input,
                              inputFormatters: [
                                LengthLimitingTextInputFormatter(120)
                              ],
                              style: TextStyle(
                                  fontSize: 13,
                                  height: 1.2,
                                  fontWeight: FontWeight.w400,
                                  letterSpacing: 0,
                                  color: theme.text),
                              textAlignVertical: TextAlignVertical.center,
                              onTapOutside: (_) =>
                                  FocusScope.of(context).unfocus(),
                              decoration: InputDecoration(
                                hintText: wide
                                    ? _tr('Search photos', 'Søk i bilder',
                                        'Buscar fotos')
                                    : _collection,
                                hintStyle: TextStyle(
                                    color: theme.textTertiary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: 0),
                                // Let the border fill the constrained field, not just the text line.
                                isDense: false,
                                filled: true,
                                fillColor: theme.field,
                                constraints: BoxConstraints.tightFor(
                                    height: math.max(
                                        20.0,
                                        MediaQuery.textScalerOf(context)
                                                    .scale(13) *
                                                1.2 +
                                            4)),
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(5),
                                    borderSide:
                                        BorderSide(color: theme.divider)),
                                focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(5),
                                    borderSide:
                                        BorderSide(color: theme.textSecondary)),
                              ),
                              onChanged: (_) {
                                _debounce?.cancel();
                                _debounce = Timer(
                                    const Duration(milliseconds: 300),
                                    _applyFilters);
                              },
                              onSubmitted: (_) => _applyFilters(),
                            ))))),
            if (_album != null && (_months.isNotEmpty || _month.isNotEmpty))
              PopupMenuButton<String>(
                tooltip: _month.isEmpty
                    ? _tr('All months', 'Alle måneder', 'Todos los meses')
                    : _month,
                initialValue: _month,
                icon: DesktopIcon(
                    _month.isEmpty
                        ? Icons.calendar_today_outlined
                        : Icons.filter_alt,
                    size: 16),
                onSelected: (month) {
                  _month = month;
                  _applyFilters(force: true);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: '',
                      child: Text(_tr(
                          'All months', 'Alle måneder', 'Todos los meses'))),
                  for (final month in _months)
                    PopupMenuItem(
                        value: month,
                        child: Text(MaterialLocalizations.of(context)
                            .formatMonthYear(DateTime.parse('$month-01')))),
                ],
              ),
            if (full && !_trash) ...[
              const SizedBox(width: 10),
              action(
                  _tr('Upload', 'Last opp', 'Subir'),
                  Icons.vertical_align_top,
                  _writing ? null : () => _run('upload', _album)),
            ],
            if (full) ...[
              const SizedBox(width: 10),
              action(
                  _fetching ? _tr('Loading…', 'Laster…', 'Cargando…') : refresh,
                  Icons.refresh,
                  reload),
            ],
            if (!wide) _actionsMenu(false),
            if (!full)
              IconButton(
                  tooltip: refresh,
                  icon: const DesktopIcon(Icons.refresh, size: 16),
                  onPressed: reload),
          ]),
        );
      });

  Widget _monthRows(double width) {
    final columns = math.max(1, ((width + 12) / 202).floor());
    if (_columns != columns) {
      _invalidateGrid();
      _columns = columns;
      final groups = <DateTime?, List<int>>{};
      for (final (i, photo) in _photos.indexed) {
        final date = photo.date;
        final month = date == null ? null : DateTime(date.year, date.month);
        (groups[month] ??= []).add(i);
      }
      final months = groups.keys.whereType<DateTime>().toList()
        ..sort((a, b) => b.compareTo(a));
      // The scroll view grows upwards. Emit each month's last row first,
      // keeping the items inside a row in left-to-right date order.
      for (final month in [if (groups.containsKey(null)) null, ...months]) {
        final indices = groups[month]!;
        indices.sort((a, b) {
          final order = _photos[a].date?.compareTo(_photos[b].date!) ?? 0;
          return order != 0 ? order : b.compareTo(a);
        });
        for (int start = ((indices.length - 1) ~/ columns) * columns;
            start >= 0;
            start -= columns) {
          _rows.add((
            month: month,
            indices: indices.sublist(
                start, math.min(start + columns, indices.length))
          ));
        }
        _rows.add((month: month, indices: const <int>[]));
      }
    }
    final tileWidth = (width - 12 * (columns - 1)) / columns;
    return SliverList.builder(
        itemCount: _rows.length,
        itemBuilder: (_, i) {
          final row = _rows[i];
          if (row.indices.isEmpty) {
            return Padding(
                padding: const EdgeInsets.only(top: 22, bottom: 12),
                child: Text(
                    row.month == null
                        ? _tr('Recently added', 'Nylig lagt til',
                            'Añadidos recientemente')
                        : MaterialLocalizations.of(context)
                            .formatMonthYear(row.month!),
                    style: TextStyle(
                        fontSize: 16,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: DesktopTheme.of(context).text)));
          }
          return Padding(
              padding: EdgeInsets.only(
                  bottom: i == 0 || _rows[i - 1].indices.isEmpty ? 0 : 12),
              child: Row(children: [
                for (final (column, index) in row.indices.indexed) ...[
                  if (column > 0) const SizedBox(width: 12),
                  SizedBox(
                      width: tileWidth,
                      height: 184,
                      child: ClipRSuperellipse(
                          borderRadius: BorderRadius.circular(10),
                          child: _tile(index))),
                ]
              ]));
        });
  }

  Widget _emptyLibrary() {
    final theme = DesktopTheme.of(context);
    final loading = !_initialized || _fetching;
    final title = loading
        ? _tr('Loading files', 'Laster filer', 'Cargando archivos')
        : _album != null
            ? _tr('No photos in this album', 'Ingen bilder i dette albumet',
                'No hay fotos en este álbum')
            : _favorites
                ? _tr('No favorites yet', 'Ingen favoritter ennå',
                    'Sin favoritos todavía')
                : _videos
                    ? _tr('No videos yet', 'Ingen videoer ennå',
                        'Sin vídeos todavía')
                    : _images
                        ? _tr('No images yet', 'Ingen bilder ennå',
                            'Sin imágenes todavía')
                        : _trash
                            ? _tr('Trash is empty', 'Papirkurven er tom',
                                'La papelera está vacía')
                            : _search.isEmpty
                                ? _tr('No photos yet', 'Ingen bilder',
                                    'Sin fotos')
                                : _tr(
                                    'No matching photos',
                                    'Ingen bilder funnet',
                                    'No hay fotos coincidentes');
    final message = loading
        ? _tr(
            'Searching the signed-in account’s private CDN library.',
            'Søker i kontoens private CDN-bibliotek.',
            'Buscando en la biblioteca CDN privada de la cuenta.')
        : _album != null
            ? _tr(
                'This album has no photos matching your search.',
                'Ingen bilder i albumet samsvarer med søket.',
                'No hay fotos en este álbum que coincidan con tu búsqueda.')
            : _favorites
                ? _tr(
                    'Mark files as favorites to find them here.',
                    'Merk filer som favoritter for å finne dem her.',
                    'Marca archivos como favoritos para encontrarlos aquí.')
                : _trash
                    ? _tr(
                        'Deleted files will appear here until they expire.',
                        'Slettede filer vises her til de utløper.',
                        'Los archivos eliminados aparecerán aquí hasta que caduquen.')
                    : _search.isEmpty
                        ? _tr(
                            'Upload photos to start your private library.',
                            'Last opp bilder for å starte ditt private bibliotek.',
                            'Sube fotos para iniciar tu biblioteca privada.')
                        : _tr(
                            'Try another search or choose a different collection.',
                            'Prøv et annet søk eller velg en annen samling.',
                            'Prueba otra búsqueda o elige otra colección.');
    return Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
            primary: false,
            // Match Swift's 18pt inset, 1pt oldest anchor and 14pt stack gap.
            padding: const EdgeInsets.fromLTRB(18, 33, 18, 18),
            child: desktopGroup(
                context,
                title,
                Row(children: [
                  Container(
                      width: 38,
                      height: 38,
                      decoration: ShapeDecoration(
                          color: theme.accentSoft,
                          shape: RoundedSuperellipseBorder(
                              borderRadius: BorderRadius.circular(14))),
                      alignment: Alignment.center,
                      child: DesktopIcon(Icons.inbox_outlined,
                          style: SymbolStyle.nativeEmpty,
                          size: 16,
                          color: theme.accent)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(message,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: theme.textSecondary)))
                ]))));
  }

  Widget _grid() {
    if (_photos.isEmpty) return _failed ? _retry() : _emptyLibrary();
    return Stack(fit: StackFit.expand, children: [
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _checkOlder();
          });
          return false;
        },
        child: LayoutBuilder(
            builder: (_, bounds) => CustomScrollView(
                  controller: _scroll,
                  reverse: true,
                  slivers: [
                    SliverPadding(
                      // The reverse list starts at Swift's 1pt anchor plus 14pt spacing.
                      padding: _trash
                          ? const EdgeInsets.all(18)
                          : const EdgeInsets.fromLTRB(18, 19, 18, 33),
                      sliver: _trash
                          ? SliverList.builder(
                              itemCount: _photos.length,
                              itemBuilder: (_, i) => _trashRow(_photos[i]),
                            )
                          : _monthRows(math.max(0.0, bounds.maxWidth - 36)),
                    ),
                    if (_failed)
                      SliverToBoxAdapter(child: _retry())
                    else if (_fetching)
                      const SliverToBoxAdapter(
                          child: LinearProgressIndicator(minHeight: 2)),
                  ],
                )),
      ),
      if (!_trash) Positioned(right: 16, bottom: 16, child: _jumpControls())
    ]);
  }

  Widget _retry() => Center(
          child: TextButton.icon(
        icon: const DesktopIcon(Icons.refresh, size: 16),
        label: Text(_tr(
            'Could not load photos. Retry',
            'Kunne ikke laste bilder. Prøv igjen',
            'No se pudieron cargar las fotos. Reintentar')),
        onPressed: () => _load(refresh: _photos.isEmpty || !_hasMore),
      ));

  String _label(GalleryPhoto photo) {
    final name =
        photo.name.isEmpty ? _tr('Photo', 'Bilde', 'Foto') : photo.name;
    final date = photo.date;
    return date == null
        ? name
        : '$name · ${MaterialLocalizations.of(context).formatMediumDate(date)}';
  }

  Future<void> _change(GalleryPhoto photo) async {
    if (_writing || !_photos.contains(photo)) return;
    setState(() => _writing = true);
    try {
      final GalleryPhoto? updated;
      if (photo.trashed) {
        if (_confirm != photo) return;
        await _library.restore(photo);
        updated = null;
      } else {
        updated = await _library.toggleFavorite(photo);
      }
      if (!mounted || !_photos.contains(photo)) return;
      setState(() {
        _confirm = null;
        if (updated == null || (_favorites && !updated.favorite)) {
          _preview = null;
          _photos.remove(photo);
          _invalidateGrid();
          _seen.remove(photo.id);
          _offset--;
          _version++;
          _fetching = false;
        } else {
          _photos[_photos.indexOf(photo)] = updated;
        }
      });
      if (_photos.isEmpty && _hasMore) _load();
    } catch (_) {
      if (mounted && _active && _photos.contains(photo)) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(photo.trashed
                ? _tr('Could not restore file', 'Kunne ikke gjenopprette filen',
                    'No se pudo restaurar el archivo')
                : _tr(
                    'Could not update favorites',
                    'Kunne ikke oppdatere favoritter',
                    'No se pudieron actualizar los favoritos'))));
      }
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  Widget _trashRow(GalleryPhoto photo) {
    final confirm = _confirm == photo;
    return ListTile(
      key: ObjectKey(photo),
      leading: SizedBox.square(
          dimension: 42,
          child: photo.image
              ? GalleryImage(photo: photo, library: _library)
              : const DesktopIcon(Icons.insert_drive_file_outlined, size: 16)),
      title: Text(photo.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: confirm
          ? Text(_tr('Restore this file?', 'Gjenopprette filen?',
              '¿Restaurar este archivo?'))
          : photo.date == null
              ? null
              : Text(MaterialLocalizations.of(context)
                  .formatMediumDate(photo.date!)),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (confirm)
          IconButton(
              tooltip: _tr('Cancel', 'Avbryt', 'Cancelar'),
              onPressed:
                  _writing ? null : () => setState(() => _confirm = null),
              icon: const DesktopIcon(Icons.close, size: 14)),
        IconButton(
            tooltip: confirm
                ? _tr('Confirm restore', 'Bekreft gjenoppretting',
                    'Confirmar restauración')
                : _tr('Restore', 'Gjenopprett', 'Restaurar'),
            onPressed: _writing
                ? null
                : () {
                    if (confirm) {
                      _change(photo);
                    } else {
                      setState(() => _confirm = photo);
                    }
                  },
            icon: DesktopIcon(confirm ? Icons.check : Icons.restore, size: 16)),
      ]),
    );
  }

  Widget _tile(int index) {
    final photo = _photos[index];
    return Tooltip(
      key: ObjectKey(photo),
      message: _label(photo),
      child: Stack(fit: StackFit.expand, children: [
        GalleryImage(photo: photo, library: _library),
        if (!photo.image)
          Positioned(
            bottom: 8,
            right: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child:
                    DesktopIcon(Icons.videocam, size: 14, color: Colors.white),
              ),
            ),
          ),
        if (_selecting)
          Positioned(
              left: 6,
              top: 6,
              child: IgnorePointer(
                  child: CircleAvatar(
                      radius: 12,
                      backgroundColor: _picked.contains(photo.id)
                          ? Colors.white
                          : Colors.black54,
                      child: DesktopIcon(
                          _picked.contains(photo.id)
                              ? Icons.check
                              : Icons.circle_outlined,
                          color: _picked.contains(photo.id)
                              ? Colors.black
                              : Colors.white,
                          size: 18)))),
        if (photo.favorite)
          const Positioned(
              right: 6,
              bottom: 6,
              child: DecoratedBox(
                  decoration: BoxDecoration(
                      shape: BoxShape.circle, color: Colors.black54),
                  child: Padding(
                      padding: EdgeInsets.all(3),
                      child: DesktopIcon(Icons.favorite,
                          color: Colors.white, size: 16)))),
        Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () {
                FocusScope.of(context).unfocus();
                if (_selecting) {
                  setState(() {
                    if (!_picked.remove(photo.id) && _picked.length < 500)
                      _picked.add(photo.id);
                  });
                } else {
                  setState(() => _preview = index);
                }
              },
            )),
      ]),
    );
  }

  void _step(int index) {
    if (index < 0 || index >= _photos.length) return;
    setState(() => _preview = index);
    if (index + 3 >= _photos.length && !_failed) _load();
  }

  Widget _viewer(int index) {
    final photo = _photos[index];
    void close() => setState(() => _preview = null);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): close,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _step(index + 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _step(index - 1),
      },
      child: Focus(
          autofocus: true,
          child: Column(children: [
            Row(children: [
              IconButton(
                  tooltip: _tr('Close', 'Lukk', 'Cerrar'),
                  icon: const DesktopIcon(Icons.close, size: 14),
                  onPressed: close),
              Expanded(
                  child: Text(_label(photo),
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (_album?.role == 'owner' ||
                  (_album?.role == 'contributor' &&
                      photo.addedBy == widget.session.userId))
                IconButton(
                    tooltip: _tr('Remove from album', 'Fjern fra album',
                        'Quitar del álbum'),
                    icon: const DesktopIcon(Icons.remove_circle_outline,
                        size: 16),
                    onPressed: _writing
                        ? null
                        : () => _run('remove', _album, photo: photo)),
              if (photo.canFavorite)
                IconButton(
                    tooltip: photo.favorite
                        ? _tr('Remove from favorites', 'Fjern fra favoritter',
                            'Quitar de favoritos')
                        : _tr('Add to favorites', 'Legg til i favoritter',
                            'Añadir a favoritos'),
                    icon: DesktopIcon(
                        photo.favorite ? Icons.favorite : Icons.favorite_border,
                        size: 16),
                    onPressed: _writing ? null : () => _change(photo)),
              IconButton(
                  tooltip: _tr('Older', 'Eldre', 'Anterior'),
                  icon: const DesktopIcon(Icons.chevron_left, size: 16),
                  onPressed: index + 1 < _photos.length
                      ? () => _step(index + 1)
                      : null),
              IconButton(
                  tooltip: _tr('Newer', 'Nyere', 'Siguiente'),
                  icon: const DesktopIcon(Icons.chevron_right, size: 16),
                  onPressed: index > 0 ? () => _step(index - 1) : null),
            ]),
            Expanded(
                child: !photo.image
                    ? (_active
                        ? _GalleryVideo(
                            key: ObjectKey(photo),
                            library: _library,
                            photo: photo)
                        : const SizedBox.shrink())
                    : InteractiveViewer(
                        key: ObjectKey(photo),
                        maxScale: 6,
                        child: GalleryImage(
                            photo: photo, library: _library, original: true),
                      )),
          ])),
    );
  }
}

class _GalleryVideo extends StatefulWidget {
  const _GalleryVideo({super.key, required this.library, required this.photo});
  final GalleryLibrary library;
  final GalleryPhoto photo;
  @override
  State<_GalleryVideo> createState() => _GalleryVideoState();
}

class _GalleryVideoState extends State<_GalleryVideo> {
  late Future<CdnPreview> result = widget.library.video(widget.photo);
  @override
  Widget build(BuildContext context) => FutureBuilder<CdnPreview>(
      future: result,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return Center(
              child: IconButton(
                  tooltip: context.tr('Retry', 'Prøv igjen', 'Reintentar'),
                  onPressed: () => setState(
                      () => result = widget.library.video(widget.photo)),
                  icon: const DesktopIcon(Icons.refresh, size: 16)));
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator.adaptive());
        return VideoPreview(file: snapshot.data!);
      });
}
