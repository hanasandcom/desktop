import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../session.dart';
import 'gallery_image.dart';
import 'gallery_library.dart';

class GalleryPane extends StatelessWidget {
  const GalleryPane({super.key, required this.session});
  final DesktopSession session;

  @override
  Widget build(BuildContext context) =>
      _LibraryView(key: ObjectKey(session), session: session);
}

class _LibraryView extends StatefulWidget {
  const _LibraryView({super.key, required this.session});
  final DesktopSession session;

  @override
  State<_LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<_LibraryView> {
  late final _library = GalleryLibrary(widget.session);
  final _scroll = ScrollController(keepScrollOffset: false);
  final _input = TextEditingController();
  final _photos = <GalleryPhoto>[];
  final _seen = <String>{};
  int _offset = 0;
  int _version = 0;
  bool _hasMore = true;
  bool _fetching = false;
  bool _failed = false;
  bool _favorites = false;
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
    _scroll.addListener(_checkOlder);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.valuesOf(context).enabled;
    if (_active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_active) return;
        if (!_initialized) {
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
    super.dispose();
  }

  void _checkOlder() {
    if (!_active || _failed || !_hasMore || _fetching || !_scroll.hasClients)
      return;
    final position = _scroll.position;
    if (position.hasContentDimensions && position.extentAfter < 300) _load();
  }

  void _applyFilters({bool? favorites}) {
    _debounce?.cancel();
    final query = _input.text.trim();
    if (query == _search && favorites == null) return;
    _version++;
    setState(() {
      _search = query;
      _favorites = favorites ?? _favorites;
      _photos.clear();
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
      final page = await _library.load(start, _search, _favorites);
      if (!mounted || version != _version) return;
      setState(() {
        if (refresh) {
          _photos.clear();
          _seen.clear();
          _preview = null;
        }
        final oldLength = _photos.length;
        for (final photo in page) {
          if (_seen.add(photo.id)) _photos.add(photo);
        }
        // Offsets refer to the raw CDN page, including overlap on a moving feed.
        _offset = start + page.length;
        _hasMore = page.length == GalleryLibrary.pageSize &&
            _photos.length > oldLength &&
            _offset <= 1000000;
        _fetching = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkOlder();
      });
    } catch (error) {
      if (!mounted || version != _version) return;
      setState(() {
        if (error is SessionFailure &&
            (error.status == 401 || error.status == 403)) {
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
          child: Column(children: [
            _toolbar(),
            Expanded(child: _grid()),
          ]),
        ),
      ),
      if (selected != null) _viewer(selected),
    ]);
  }

  Widget _toolbar() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          Expanded(
              child: TextField(
            controller: _input,
            maxLength: 120,
            decoration: InputDecoration(
              counterText: '',
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              hintText: _tr('Search photos', 'Søk i bilder', 'Buscar fotos'),
              suffixIcon: _input.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip:
                          _tr('Clear search', 'Tøm søk', 'Borrar búsqueda'),
                      icon: const Icon(Icons.close),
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
              _debounce =
                  Timer(const Duration(milliseconds: 300), _applyFilters);
            },
            onSubmitted: (_) => _applyFilters(),
          )),
          IconButton(
            tooltip: _tr('Favorites', 'Favoritter', 'Favoritos'),
            isSelected: _favorites,
            icon: const Icon(Icons.favorite_border),
            selectedIcon: const Icon(Icons.favorite),
            onPressed: () => _applyFilters(favorites: !_favorites),
          ),
          IconButton(
            tooltip: _tr('Refresh', 'Oppdater', 'Actualizar'),
            icon: const Icon(Icons.refresh),
            onPressed: _fetching ? null : () => _load(refresh: true),
          ),
        ]),
      );

  Widget _grid() {
    if (_photos.isEmpty) {
      if (_failed) return _retry();
      if (!_initialized || _fetching)
        return const Center(child: CircularProgressIndicator.adaptive());
      return Center(
          child: Text(_search.isEmpty && !_favorites
              ? _tr('No photos', 'Ingen bilder', 'Sin fotos')
              : _tr('No matching photos', 'Ingen bilder funnet',
                  'No hay fotos coincidentes')));
    }
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _checkOlder();
        });
        return false;
      },
      child: CustomScrollView(
        controller: _scroll,
        reverse: true,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(8),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 172,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: _photos.length,
              itemBuilder: (_, i) => _tile(i),
            ),
          ),
          if (_failed)
            SliverToBoxAdapter(child: _retry())
          else if (_fetching)
            const SliverToBoxAdapter(
                child: LinearProgressIndicator(minHeight: 2)),
        ],
      ),
    );
  }

  Widget _retry() => Center(
          child: TextButton.icon(
        icon: const Icon(Icons.refresh),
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

  Widget _tile(int index) {
    final photo = _photos[index];
    return Tooltip(
      key: ObjectKey(photo),
      message: _label(photo),
      child: Stack(fit: StackFit.expand, children: [
        GalleryImage(photo: photo, library: _library),
        Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () {
                FocusScope.of(context).unfocus();
                setState(() => _preview = index);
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
                  icon: const Icon(Icons.close),
                  onPressed: close),
              Expanded(
                  child: Text(_label(photo),
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
              IconButton(
                  tooltip: _tr('Older', 'Eldre', 'Anterior'),
                  icon: const Icon(Icons.chevron_left),
                  onPressed: index + 1 < _photos.length
                      ? () => _step(index + 1)
                      : null),
              IconButton(
                  tooltip: _tr('Newer', 'Nyere', 'Siguiente'),
                  icon: const Icon(Icons.chevron_right),
                  onPressed: index > 0 ? () => _step(index - 1) : null),
            ]),
            Expanded(
                child: InteractiveViewer(
              key: ObjectKey(photo),
              maxScale: 6,
              child:
                  GalleryImage(photo: photo, library: _library, original: true),
            )),
          ])),
    );
  }
}
