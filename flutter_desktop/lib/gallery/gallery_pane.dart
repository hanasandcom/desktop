import 'package:shared_preferences/shared_preferences.dart';
import '../desktop_sidebar.dart';
import '../destinations.dart';
import 'video_preview.dart';
import 'cdn_preview.dart';
import '../desktop_icon.dart';
import '../desktop_style.dart';
import '../desktop_theme.dart';
import 'dart:async';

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
      {super.key,
      required this.session,
      this.preferences,
      this.reviewRoute,
      this.reviewScrollToOlder = false});
  final DesktopSession session;
  final SharedPreferences? preferences;
  final String? reviewRoute;
  final bool reviewScrollToOlder;

  @override
  Widget build(BuildContext context) => _LibraryView(
      key: ObjectKey(session),
      session: session,
      preferences: preferences,
      reviewRoute: reviewRoute,
      reviewScrollToOlder: reviewScrollToOlder);
}

class _LibraryView extends StatefulWidget {
  const _LibraryView(
      {super.key,
      required this.session,
      required this.preferences,
      required this.reviewRoute,
      required this.reviewScrollToOlder});
  final DesktopSession session;
  final SharedPreferences? preferences;
  final String? reviewRoute;
  final bool reviewScrollToOlder;

  @override
  State<_LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<_LibraryView> {
  late final _library = GalleryLibrary(widget.session);
  final _jumps = ValueNotifier((oldest: false, newest: false));
  final _scroll = ScrollController(keepScrollOffset: false);
  final _input = TextEditingController();
  final _photos = <GalleryPhoto>[];
  List<MapEntry<DateTime?, List<int>>>? _groups;
  List<MapEntry<DateTime?, List<int>>>? _rowMapGroups;
  List<int> _groupRowEnds = const [];
  int _rowMapColumns = 0;
  final _seen = <String>{};
  int _offset = 0;
  int _version = 0, _scope = 0;
  bool _hasMore = true;
  bool _fetching = false;
  bool _failed = false;
  bool _favorites = false, _videos = false, _images = false, _recent = false;
  bool _trash = false, _writing = false, _albumError = false;
  GalleryPhoto? _confirm;
  GalleryAlbum? _album;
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
  // A lazy month list refines its estimated extent as headers enter view.
  // In the capture route follow those corrections through the second page.
  void _settleGalleryViewport() {
    if (!_active || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (widget.reviewScrollToOlder &&
        position.hasContentDimensions &&
        position.extentAfter > 0.5) {
      _scroll.jumpTo(position.maxScrollExtent);
    }
    _checkOlder();
  }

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
    if (widget.reviewRoute != null && widget.session.isVisualReview) {
      _favorites = widget.reviewRoute == 'gallery-favorites';
      _videos = widget.reviewRoute == 'gallery-videos';
      _images = widget.reviewRoute == 'gallery-images';
      _recent = widget.reviewRoute == 'gallery-recent';
      _trash = widget.reviewRoute == 'gallery-trash';
      if (widget.reviewRoute == 'gallery-no-matches') {
        _input.text = _search = 'fjord';
      }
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
    _library.dispose();
    super.dispose();
  }

  void _checkOlder() {
    if (!_active || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    // Swift 375, GalleryLibraryScrollTracker. This list starts at the newest end.
    final distance = position.extentBefore;
    _jumps.value = (
      oldest: position.extentAfter > 1 && distance >= 2200,
      newest: distance >= 1100,
    );
    if (!_failed && _hasMore && !_fetching && position.extentAfter < 300) {
      _load();
    }
  }

  Future<void> _loadAlbums() async {
    final request = ++_albumVersion;
    try {
      final albums = await _library.albums();
      if (!mounted || request != _albumVersion) return;
      setState(() {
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
      bool images = false,
      bool recent = false,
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
    if (widget.reviewRoute == 'gallery-loading' &&
        widget.session.isVisualReview) {
      return;
    }
    try {
      final result = await _library.page(start, _search,
          favorites: _favorites,
          videos: _videos,
          recent: _recent,
          mixed: !_videos && !_images && !_trash && _album == null,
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
          _seen.clear();
          _preview = null;
        }
        _groups = null;
        final oldLength = _photos.length;
        for (final photo in page) {
          if (_seen.add(photo.id)) _photos.add(photo);
        }
        // Offsets refer to the raw CDN page, including overlap on a moving feed.
        _offset = start + result.consumed;
        _hasMore = result.more &&
            (page.isEmpty || _photos.length > oldLength) &&
            _offset <= 1000000;
        _fetching = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (version != _version) return;
        if (page.isEmpty && result.more) {
          _load();
          return;
        }
        _settleGalleryViewport();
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
                DesktopSidebar.images(
                    initialWidth: widget.preferences
                            ?.getDouble(DesktopSidebar.imagesStorageKey) ??
                        220,
                    save: (width) => widget.preferences
                        ?.setDouble(DesktopSidebar.imagesStorageKey, width),
                    child: _sidebar()),
              Expanded(
                  child: Column(children: [
                if (_selecting)
                  _selectionBar()
                else
                  _toolbar(wide, bounds.maxWidth >= 960),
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

  String get _collection =>
      _album?.name ??
      (_trash
          ? _tr('Trash', 'Papirkurv', 'Papelera')
          : _favorites
              ? _tr('Favorites', 'Favoritter', 'Favoritos')
              : _videos
                  ? _tr('Videos', 'Videoer', 'Vídeos')
                  : _recent
                      ? _tr('Recent', 'Nylige', 'Recientes')
                      : _images
                          ? _tr('Images', 'Bilder', 'Imágenes')
                          : _tr('Library', 'Bibliotek', 'Biblioteca'));

  Widget _sidebar() {
    final theme = DesktopTheme.of(context);
    Widget section(String label) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 9),
        child: Text(label.toUpperCase(),
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: theme.textTertiary)));
    Widget entry(String label, IconData icon, bool selected, VoidCallback open,
        {bool create = false}) {
      final color = selected ? theme.accent : theme.textSecondary;
      return Padding(
          padding: EdgeInsets.only(bottom: 6, top: create ? 4 : 0),
          child: Semantics(
              selected: selected,
              button: true,
              child: Material(
                  color: selected ? theme.accentSoft : theme.cardRaised,
                  shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  child: InkWell(
                      onTap: open,
                      child: Container(
                          constraints:
                              BoxConstraints(minHeight: create ? 34 : 29),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 7),
                          child: Row(
                              mainAxisAlignment: create
                                  ? MainAxisAlignment.center
                                  : MainAxisAlignment.start,
                              children: [
                                DesktopIcon(icon, size: 12, color: color),
                                const SizedBox(width: 8),
                                Flexible(
                                    child: Text(label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: selected || create
                                                ? FontWeight.w500
                                                : FontWeight.w400,
                                            color: color)))
                              ]))))));
    }

    return ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: 10 + _albums.length + (_albumError ? 1 : 0),
        itemBuilder: (_, i) {
          switch (i) {
            case 0:
              return section(_tr('Library', 'Bibliotek', 'Biblioteca'));
            case 1:
              return entry(
                  _tr('All photos', 'Alle bilder', 'Todas las fotos'),
                  Icons.grid_view_outlined,
                  !_trash &&
                      !_videos &&
                      !_favorites &&
                      !_recent &&
                      !_images &&
                      _album == null,
                  () => _open());
            case 2:
              return entry(_tr('Recent', 'Nylige', 'Recientes'), Icons.schedule,
                  _recent, () => _open(recent: true));
            case 3:
              return section(_tr('Collections', 'Samlinger', 'Colecciones'));
            case 4:
              return entry(
                  _tr('Favorites', 'Favoritter', 'Favoritos'),
                  Icons.favorite_border,
                  _favorites,
                  () => _open(favorites: true));
            case 5:
              return entry(_tr('Images', 'Bilder', 'Imágenes'),
                  Icons.image_outlined, _images, () => _open(images: true));
            case 6:
              return entry(_tr('Videos', 'Videoer', 'Vídeos'),
                  Icons.videocam_outlined, _videos, () => _open(videos: true));
            case 7:
              return entry(_tr('Trash', 'Papirkurv', 'Papelera'),
                  Icons.delete_outline, _trash, () => _open(trash: true));
            case 8:
              return section(_tr('Albums', 'Album', 'Álbumes'));
          }
          if (i == 9 + _albums.length)
            return entry(
                _tr('New album', 'Nytt album', 'Nuevo álbum'), Icons.add, false,
                () {
              if (!_writing) _run('new', _album);
            }, create: true);
          if (i > 9 + _albums.length)
            return entry(
                _tr('Retry albums', 'Last inn album på nytt',
                    'Volver a cargar álbumes'),
                Icons.refresh,
                false,
                _loadAlbums);
          final album = _albums[i - 9];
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
          _open(
              favorites: i == -2,
              trash: i == -3,
              recent: i == -6,
              images: i == -7,
              videos: i == -5);
        },
        itemBuilder: (_) => [
          PopupMenuItem(
              value: -1,
              child: Text(_tr('All photos', 'Alle bilder', 'Todas las fotos'))),
          PopupMenuItem(
              value: -6, child: Text(_tr('Recent', 'Nylige', 'Recientes'))),
          PopupMenuItem(
              value: -7, child: Text(_tr('Images', 'Bilder', 'Imágenes'))),
          PopupMenuItem(
              value: -5, child: Text(_tr('Videos', 'Videoer', 'Vídeos'))),
          PopupMenuItem(
              value: -2,
              child: Text(_tr('Favorites', 'Favoritter', 'Favoritos'))),
          PopupMenuItem(
              value: -3, child: Text(_tr('Trash', 'Papirkurv', 'Papelera'))),
          if (_albumError)
            PopupMenuItem(
                value: -4,
                child: Text(_tr('Retry albums', 'Last inn album på nytt',
                    'Volver a cargar álbumes'))),
          if (_albums.isNotEmpty) const PopupMenuDivider(),
          for (final album in _albums)
            PopupMenuItem(value: album, child: Text(album.name)),
        ],
      );

  Widget _toolbar(bool wide, bool showLabels) {
    final theme = DesktopTheme.of(context);
    final refresh = _tr('Refresh', 'Oppdater', 'Actualizar');
    void reload() {
      _loadAlbums();
      _load(refresh: true);
    }

    final canReload = !_fetching && !_writing;
    // Swift 249-ActionButton and 375-GalleryLibraryNativePanel.
    Widget action(String label, IconData icon, VoidCallback? onPressed) =>
        TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.standard,
            minimumSize: const Size(34, 34),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            shape: const StadiumBorder(),
            foregroundColor: theme.text,
            backgroundColor: theme.cardRaised,
            side: BorderSide(
                color: theme.divider.withValues(alpha: theme.divider.a * .8)),
          ),
          onPressed: onPressed,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            DesktopIcon(icon, size: 13),
            const SizedBox(width: 9),
            Text(label,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    letterSpacing: 0))
          ]),
        );
    return DecoratedBox(
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.divider))),
        child: Padding(
          padding:
              EdgeInsets.symmetric(horizontal: wide ? 18 : 8, vertical: 12),
          child: Row(children: [
            if (!wide) _collectionMenu(),
            if (wide) ...[
              Expanded(
                  child: Text(_collection,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w600))),
              const SizedBox(width: 10)
            ],
            Flexible(
                flex: wide ? 2 : 1,
                fit: FlexFit.tight,
                child: Align(
                    alignment: Alignment.centerRight,
                    heightFactor: 1,
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: TextField(
                          controller: _input,
                          maxLength: 120,
                          style: DesktopStyle.label,
                          decoration: DesktopStyle(context)
                              .search(!wide || _trash
                                  ? _collection
                                  : _tr('Search photos', 'Søk i bilder',
                                      'Buscar fotos'))
                              .copyWith(
                                counterText: '',
                                suffixIcon: _input.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: _tr('Clear search', 'Tøm søk',
                                            'Borrar búsqueda'),
                                        icon: const DesktopIcon(Icons.close,
                                            size: 14),
                                        onPressed: () {
                                          _input.clear();
                                          setState(() {});
                                          _applyFilters();
                                        },
                                      ),
                              ),
                          onChanged: (_) {
                            setState(() {});
                            _debounce?.cancel();
                            _debounce = Timer(const Duration(milliseconds: 300),
                                _applyFilters);
                          },
                          onSubmitted: (_) => _applyFilters(),
                        )))),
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
            if (showLabels && !_trash) ...[
              const SizedBox(width: 10),
              action(
                  _tr('Upload', 'Last opp', 'Subir'),
                  Icons.vertical_align_top,
                  _writing ? null : () => _run('upload', _album)),
            ],
            if (showLabels) ...[
              const SizedBox(width: 10),
              action(
                  _fetching
                      ? _tr('Loading…', 'Laster …', 'Cargando…')
                      : refresh,
                  Icons.refresh,
                  canReload ? reload : null),
            ],
            _actionsMenu(),
            if (!showLabels)
              IconButton(
                tooltip: refresh,
                icon: const DesktopIcon(Icons.refresh, size: 16),
                onPressed: canReload ? reload : null,
              ),
          ]),
        ));
  }

  Widget _libraryMessage(String title, String message) => SingleChildScrollView(
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 33),
      child: desktopEmptyState(context, title, message));

  void _jumpToEnd(bool oldest) {
    if (!_scroll.hasClients) return;
    final target = oldest
        ? _scroll.position.maxScrollExtent
        : _scroll.position.minScrollExtent;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(target,
          duration: const Duration(milliseconds: 250), curve: Curves.easeInOut);
    }
  }

  Widget _jumpButton(bool oldest) {
    final theme = DesktopTheme.of(context);
    final label = oldest
        ? _tr('Go to oldest photos', 'Gå til de eldste bildene',
            'Ir a las fotos más antiguas')
        : _tr('Go to newest photos', 'Gå til de nyeste bildene',
            'Ir a las fotos más recientes');
    return IconButton(
      tooltip: label,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(42),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const CircleBorder(),
        side: BorderSide(color: theme.divider),
        backgroundColor:
            theme.cardRaised.withValues(alpha: theme.cardRaised.a * .96),
        foregroundColor: theme.text,
      ),
      onPressed: () => _jumpToEnd(oldest),
      icon: DesktopIcon(
          oldest ? Icons.arrow_upward_rounded : Icons.arrow_downward,
          size: 17,
          style: SymbolStyle.galleryJump,
          color: theme.text),
    );
  }

  Widget _grid() {
    if (_photos.isEmpty) {
      if (_failed) return _retry();
      if (!_initialized || _fetching) {
        return _libraryMessage(
          _tr('Loading files', 'Laster inn filer', 'Cargando archivos'),
          _tr(
            'Searching the signed-in account’s private CDN library.',
            'Søker i det private CDN-biblioteket til den innloggede kontoen.',
            'Buscando en la biblioteca CDN privada de la cuenta activa.',
          ),
        );
      }
      final title = switch (true) {
        _ when _album != null => _tr('No photos in this album',
            'Ingen bilder i dette albumet', 'No hay fotos en este álbum'),
        _ when _favorites => _tr('No favorites yet', 'Ingen favoritter ennå',
            'Aún no hay favoritos'),
        _ when _videos =>
          _tr('No videos yet', 'Ingen videoer ennå', 'Aún no hay vídeos'),
        _ when _images =>
          _tr('No images yet', 'Ingen bilder ennå', 'Aún no hay imágenes'),
        _ when _trash =>
          _tr('Trash is empty', 'Papirkurven er tom', 'La papelera está vacía'),
        _ when _search.isEmpty =>
          _tr('No photos yet', 'Ingen bilder ennå', 'Aún no hay fotos'),
        _ => _tr('No matching photos', 'Ingen bildetreff',
            'No hay fotos coincidentes'),
      };
      final message = switch (true) {
        _ when _album != null => _tr(
            'This album has no photos matching your search.',
            'Ingen bilder i albumet samsvarer med søket.',
            'Ninguna foto del álbum coincide con tu búsqueda.'),
        _ when _favorites => _tr(
            'Mark files as favorites to find them here.',
            'Merk filer som favoritter for å finne dem her.',
            'Marca archivos como favoritos para encontrarlos aquí.'),
        _ when _trash => _tr(
            'Deleted files will appear here until they expire.',
            'Slettede filer vises her til de utløper.',
            'Los archivos eliminados aparecerán aquí hasta que caduquen.'),
        _ when _search.isEmpty => _tr(
            'Upload photos to start your private library.',
            'Last opp bilder for å starte det private biblioteket.',
            'Sube fotos para empezar tu biblioteca privada.'),
        _ => _tr(
            'Try another search or choose a different collection.',
            'Prøv et annet søk eller velg en annen samling.',
            'Prueba otra búsqueda o elige otra colección.'),
      };
      return _libraryMessage(title, message);
    }
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _settleGalleryViewport();
        });
        return false;
      },
      child: Stack(fit: StackFit.expand, children: [
        LayoutBuilder(builder: (context, bounds) {
          // Swift 375-GalleryLibraryNativePanel uses adaptive 190pt columns.
          final columns = ((bounds.maxWidth - 36 + 12) / 202).floor();
          return CustomScrollView(
            controller: _scroll,
            reverse: true,
            slivers: [
              if (_trash)
                SliverPadding(
                  padding: const EdgeInsets.all(8),
                  sliver: SliverList.builder(
                    itemCount: _photos.length,
                    itemBuilder: (_, i) => _trashRow(_photos[i]),
                  ),
                )
              else
                _monthRows(columns < 1 ? 1 : columns),
              if (_failed)
                SliverToBoxAdapter(child: _retry())
              else if (_fetching)
                const SliverToBoxAdapter(
                    child: LinearProgressIndicator(minHeight: 2)),
            ],
          );
        }),
        Positioned(
            right: 16,
            bottom: 16,
            child: ValueListenableBuilder(
              valueListenable: _jumps,
              builder: (_, buttons, __) =>
                  Column(mainAxisSize: MainAxisSize.min, children: [
                if (buttons.oldest) ...[
                  _jumpButton(true),
                  const SizedBox(height: 8)
                ],
                if (buttons.newest) _jumpButton(false),
              ]),
            )),
      ]),
    );
  }

  // Keep preview and selection indices in server order. Group only when
  // membership changes, never while scrolling or when a thumbnail resolves.
  List<MapEntry<DateTime?, List<int>>> _groupPhotos() {
    final months = <DateTime?, List<int>>{};
    for (var i = 0; i < _photos.length; i++) {
      final date = _photos[i].date?.toLocal();
      final key = date == null ? null : DateTime(date.year, date.month);
      (months[key] ??= []).add(i);
    }
    final groups = months.entries.toList()
      ..sort((a, b) {
        if (a.key == null) return b.key == null ? 0 : -1;
        if (b.key == null) return 1;
        return b.key!.compareTo(a.key!);
      });
    for (final group in groups) {
      if (group.key == null) continue;
      group.value.sort((a, b) {
        final order = _photos[a].date!.compareTo(_photos[b].date!);
        return order == 0 ? a.compareTo(b) : order;
      });
    }
    return groups;
  }

  Widget _monthRows(int columns) {
    final groups = _groups ??= _groupPhotos();
    // Keep the sliver lazy even when a library has many pages. Building a
    // closure for every historical row on every pane rebuild made work grow
    // with the full library. Cache just group boundaries and binary-search the
    // visible row so scroll cost stays logarithmic in the number of months.
    if (!identical(_rowMapGroups, groups) || _rowMapColumns != columns) {
      _rowMapGroups = groups;
      _rowMapColumns = columns;
      var end = 0;
      _groupRowEnds = [
        for (final group in groups)
          end += (group.value.length + columns - 1) ~/ columns + 1,
      ];
    }
    final itemCount = _groupRowEnds.isEmpty ? 0 : _groupRowEnds.last;
    return SliverPadding(
      padding: const EdgeInsets.all(18),
      sliver: SliverList.builder(
        itemCount: itemCount,
        itemBuilder: (context, index) {
          var low = 0;
          var high = _groupRowEnds.length;
          while (low < high) {
            final middle = (low + high) >> 1;
            if (index < _groupRowEnds[middle]) {
              high = middle;
            } else {
              low = middle + 1;
            }
          }
          if (low >= groups.length) return const SizedBox.shrink();
          final group = groups[low];
          final indices = group.value;
          final groupStart = low == 0 ? 0 : _groupRowEnds[low - 1];
          final localIndex = index - groupStart;
          final rowCount = (indices.length + columns - 1) ~/ columns;
          if (localIndex < rowCount) {
            // The viewport grows upward. Reverse rows, keeping cells left
            // to right, matching the original native timeline ordering.
            final row = rowCount - 1 - localIndex;
            final start =
                group.key == null ? localIndex * columns : row * columns;
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                height: 184,
                child: Row(children: [
                  for (var column = 0; column < columns; column++) ...[
                    if (column > 0) const SizedBox(width: 12),
                    Expanded(
                      child: start + column >= indices.length
                          ? const SizedBox.shrink()
                          : ClipRSuperellipse(
                              borderRadius: BorderRadius.circular(10),
                              child: _tile(indices[start + column]),
                            ),
                    ),
                  ],
                ]),
              ),
            );
          }
          return Padding(
            padding: EdgeInsets.only(top: low == groups.length - 1 ? 8 : 22),
            child: Text(
              group.key == null
                  ? _tr('Recently added', 'Nylig lagt til',
                      'Añadidos recientemente')
                  : MaterialLocalizations.of(context)
                      .formatMonthYear(group.key!),
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: DesktopTheme.of(context).text),
            ),
          );
        },
      ),
    );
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
          _groups = null;
          _photos.remove(photo);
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
