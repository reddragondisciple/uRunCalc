import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import 'manual_coverage_mark.dart';
import 'map_basemap.dart';
import 'map_tile_cache.dart';
import 'track_map_data.dart';

/// Полноэкранная карта трека.
///
/// Слой подложки переключается без пересоздания экрана, кнопка сохранения
/// защищает уже загруженные тайлы текущего района, а переключатель «все треки»
/// подгружает остальные дистанции мероприятия по требованию.
class TrackMapScreen extends StatefulWidget {
  const TrackMapScreen({
    super.key,
    required this.data,
    this.allTracksLoader,
    this.initialBasemap,
    this.cacheManager,
    this.tileProviderBuilder,
    this.basemapStore,
    this.manualMarks = const <ManualCoverageMark>[],
    this.onManualMarksChanged,
    this.distanceResolver,
  });

  final TrackMapData data;

  /// Догружает остальные треки мероприятия. `null` — переключателя нет.
  final Future<List<TrackMapTrack>> Function()? allTracksLoader;

  /// Начальная подложка. `null` — читаем сохранённую настройку.
  final MapBasemap? initialBasemap;

  /// Тестовая подмена кэша. `null` — создаём файловый кэш приложения.
  final MapTileCacheManager? cacheManager;

  /// Тестовая подмена сетевого слоя тайлов.
  final TileProvider Function(MapBasemap basemap)? tileProviderBuilder;

  /// Тестовая подмена хранилища выбранной подложки.
  final MapBasemapStore? basemapStore;

  /// Ручные метки покрытия текущей дистанции.
  final List<ManualCoverageMark> manualMarks;

  /// Вызывается после добавления, правки или удаления метки. `null` — метки
  /// только показываются, редактор скрыт.
  final ValueChanged<List<ManualCoverageMark>>? onManualMarksChanged;

  /// Километраж от `Start` для точки карты. `null` — расстояние не считается.
  final double Function(LatLng point)? distanceResolver;

  @override
  State<TrackMapScreen> createState() => _TrackMapScreenState();
}

class _TrackMapScreenState extends State<TrackMapScreen> {
  static const String _userAgent =
      'uRunCalc/2.0 (com.reddragondisciple.uruncalc)';

  /// Заголовки сетевых тайлов.
  ///
  /// Каждый провайдер получает собственную изменяемую карту: `flutter_map`
  /// дописывает в неё `User-Agent` через `putIfAbsent`, а на `const`-карте это
  /// падает с «Cannot modify unmodifiable map». В release такое исключение
  /// заменяет весь экран серым `ErrorWidget` без текста.
  static Map<String, String> _tileHeaders() => {'User-Agent': _userAgent};

  final MapController _mapController = MapController();
  final List<TileProvider> _providers = [];

  late final MapBasemapStore _basemapStore =
      widget.basemapStore ?? MapBasemapStore();

  MapBasemap _basemap = MapBasemap.cyclOsm;
  MapTileCacheManager? _cache;
  String? _cacheRootPath;
  TileProvider? _tileProvider;
  bool _ready = false;

  bool _showAllTracks = false;
  bool _allTracksLoaded = false;
  bool _loadingAllTracks = false;
  List<TrackMapTrack> _allTracks = const <TrackMapTrack>[];

  List<ManualCoverageMark> _manualMarks = const <ManualCoverageMark>[];
  bool _addingMark = false;

  @override
  void initState() {
    super.initState();
    _basemap = widget.initialBasemap ?? MapBasemap.cyclOsm;
    _manualMarks = List<ManualCoverageMark>.of(widget.manualMarks);
    unawaited(_init());
  }

  Future<void> _init() async {
    if (widget.initialBasemap == null) {
      _basemap = await _basemapStore.load();
    }

    var cache = widget.cacheManager;
    if (cache == null) {
      if (kIsWeb) {
        // На web файловый кэш не нужен: работает кэш браузера.
        cache = createMapTileCacheManager(rootPath: '');
      } else {
        try {
          final support = await getApplicationSupportDirectory();
          _cacheRootPath = '${support.path}/map_cache';
          cache = createMapTileCacheManager(rootPath: _cacheRootPath!);
        } catch (error) {
          // Без каталога поддержки карта работает, но без файлового кэша.
          debugPrint('uRunCalc: кэш карты недоступен: $error');
        }
      }
    }

    if (!mounted) return;
    final provider = _buildTileProvider(_basemap);
    setState(() {
      _cache = cache;
      _tileProvider = provider;
      _ready = true;
    });
    if (cache != null) unawaited(cache.prune());
  }

  TileProvider _buildTileProvider(MapBasemap basemap) {
    final builder = widget.tileProviderBuilder;
    if (builder != null) {
      final provider = builder(basemap);
      _providers.add(provider);
      return provider;
    }
    if (!basemap.hasTiles) {
      final provider = NetworkTileProvider(headers: _tileHeaders());
      _providers.add(provider);
      return provider;
    }
    final root = _cacheRootPath;
    final cache = _cache;
    if (root != null && (cache?.isSupported ?? false)) {
      final provider = createCachedTileProvider(
        rootPath: root,
        sourceId: basemap.id,
        headers: _tileHeaders(),
      );
      _providers.add(provider);
      return provider;
    }
    final provider = NetworkTileProvider(headers: _tileHeaders());
    _providers.add(provider);
    return provider;
  }

  @override
  void dispose() {
    for (final provider in _providers) {
      provider.dispose();
    }
    _mapController.dispose();
    super.dispose();
  }

  void _setBasemap(MapBasemap basemap) {
    if (basemap.id == _basemap.id) return;
    setState(() {
      _basemap = basemap;
      _tileProvider = _buildTileProvider(basemap);
    });
    unawaited(_basemapStore.save(basemap));
  }

  List<TrackMapTrack> get _visibleTracks => [
    ...widget.data.tracks,
    if (_showAllTracks) ..._allTracks,
  ];

  TrackMapBounds? get _visibleBounds {
    TrackMapBounds? bounds;
    for (final track in _visibleTracks) {
      final trackBounds = track.bounds;
      if (trackBounds == null) continue;
      bounds = bounds == null ? trackBounds : bounds.union(trackBounds);
    }
    return bounds;
  }

  LatLngBounds _latLngBounds(TrackMapBounds bounds) => LatLngBounds(
    LatLng(bounds.south, bounds.west),
    LatLng(bounds.north, bounds.east),
  );

  bool _hasArea(TrackMapBounds bounds) =>
      (bounds.north - bounds.south).abs() > 1e-9 ||
      (bounds.east - bounds.west).abs() > 1e-9;

  void _fitVisibleTracks() {
    final bounds = _visibleBounds;
    if (bounds == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_hasArea(bounds)) {
        // Одна точка: CameraFit.bounds на вырожденном прямоугольнике даёт NaN.
        _mapController.move(bounds.center, 14);
        return;
      }
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: _latLngBounds(bounds),
          padding: const EdgeInsets.fromLTRB(28, 90, 28, 90),
          maxZoom: 16,
        ),
      );
    });
  }

  Future<void> _toggleAllTracks(bool value) async {
    if (!value) {
      setState(() => _showAllTracks = false);
      _fitVisibleTracks();
      return;
    }
    setState(() => _showAllTracks = true);

    final loader = widget.allTracksLoader;
    if (loader == null) return;
    if (_allTracksLoaded) {
      _fitVisibleTracks();
      return;
    }

    setState(() => _loadingAllTracks = true);
    try {
      final tracks = await loader();
      if (!mounted) return;
      setState(() {
        _allTracks = tracks;
        _allTracksLoaded = true;
      });
      if (tracks.isEmpty) {
        _showMessage(AppStrings.trackMapAllEmpty);
      } else {
        _fitVisibleTracks();
      }
    } catch (error) {
      debugPrint('uRunCalc: не удалось загрузить треки мероприятия: $error');
      if (mounted) _showMessage(AppStrings.trackMapLoadError);
    } finally {
      if (mounted) setState(() => _loadingAllTracks = false);
    }
  }

  Future<void> _saveRegion() async {
    final cache = _cache;
    if (cache == null || !cache.isSupported) {
      _showMessage(AppStrings.trackMapCacheUnavailable);
      return;
    }
    if (!_basemap.hasTiles) {
      _showMessage(AppStrings.trackMapSaveNeedsBasemap);
      return;
    }

    final visible = _mapController.camera.visibleBounds;
    // Защищаем не только текущий кадр, но и весь район трека: иначе
    // сохранение на крупном зуме оставило бы обзорные тайлы без защиты.
    final trackBounds = _visibleBounds;
    var south = trackBounds == null
        ? visible.south
        : math.min(visible.south, trackBounds.south);
    var west = trackBounds == null
        ? visible.west
        : math.min(visible.west, trackBounds.west);
    var north = trackBounds == null
        ? visible.north
        : math.max(visible.north, trackBounds.north);
    var east = trackBounds == null
        ? visible.east
        : math.max(visible.east, trackBounds.east);

    // Ручные метки тоже должны попасть в защищённый район.
    for (final mark in _manualMarks) {
      if (!mark.isValid) continue;
      south = math.min(south, mark.lat);
      west = math.min(west, mark.lon);
      north = math.max(north, mark.lat);
      east = math.max(east, mark.lon);
    }

    final region = PinnedMapRegion(
      sourceId: _basemap.id,
      south: south,
      west: west,
      north: north,
      east: east,
      savedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    final previous = await cache.loadPinnedRegion();
    if (!mounted) return;
    if (previous != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text(AppStrings.trackMapSaveTitle),
            content: const Text(AppStrings.trackMapSaveWarning),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                key: const ValueKey('track-map-save-confirm'),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text(AppStrings.save),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !mounted) return;
    }

    await cache.savePinnedRegion(region);
    await cache.prune();
    if (!mounted) return;
    _showMessage(AppStrings.trackMapSaved);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _notifyMarksChanged() {
    widget.onManualMarksChanged?.call(
      List<ManualCoverageMark>.unmodifiable(_manualMarks),
    );
  }

  Future<void> _addMarkAt(LatLng point) async {
    if (widget.onManualMarksChanged == null) return;
    final result = await _showMarkDialog(
      title: AppStrings.trackMapAddMark,
      initialKind: ManualCoverageKind.ford,
    );
    if (result == null || !mounted) return;

    final mark = ManualCoverageMark(
      lat: point.latitude,
      lon: point.longitude,
      kind: result.kind,
      comment: result.comment,
      distanceM: widget.distanceResolver?.call(point),
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() {
      _manualMarks = [..._manualMarks, mark];
      _addingMark = false;
    });
    _notifyMarksChanged();
    _showMessage(AppStrings.trackMapMarkAdded);
  }

  Future<void> _editMarkAt(int index) async {
    if (widget.onManualMarksChanged == null) return;
    if (index < 0 || index >= _manualMarks.length) return;
    final mark = _manualMarks[index];
    final result = await _showMarkDialog(
      title: AppStrings.trackMapEditMark,
      initialKind: mark.kind,
      initialComment: mark.comment,
      allowDelete: true,
    );
    if (result == null || !mounted) return;

    setState(() {
      final next = List<ManualCoverageMark>.of(_manualMarks);
      if (result.delete) {
        next.removeAt(index);
      } else {
        next[index] = mark.copyWith(kind: result.kind, comment: result.comment);
      }
      _manualMarks = next;
    });
    _notifyMarksChanged();
    _showMessage(
      result.delete
          ? AppStrings.trackMapMarkDeleted
          : AppStrings.trackMapMarkSaved,
    );
  }

  Future<({ManualCoverageKind kind, String comment, bool delete})?>
  _showMarkDialog({
    required String title,
    required ManualCoverageKind initialKind,
    String initialComment = '',
    bool allowDelete = false,
  }) {
    var kind = initialKind;
    var comment = initialComment;
    return showDialog<({ManualCoverageKind kind, String comment, bool delete})>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final option in ManualCoverageKind.values)
                      ListTile(
                        key: ValueKey('track-map-mark-kind-${option.name}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _markKindIcon(option),
                          color: _markKindColor(option),
                        ),
                        title: Text(_markKindLabel(option)),
                        trailing: kind == option
                            ? const Icon(Icons.check, color: AppColors.accent)
                            : null,
                        onTap: () => setDialogState(() => kind = option),
                      ),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const ValueKey('track-map-mark-comment'),
                      initialValue: initialComment,
                      maxLength: 120,
                      decoration: const InputDecoration(
                        labelText: AppStrings.trackMapMarkComment,
                      ),
                      onChanged: (value) => comment = value,
                    ),
                  ],
                ),
              ),
              actions: [
                if (allowDelete)
                  TextButton(
                    key: const ValueKey('track-map-mark-delete'),
                    onPressed: () => Navigator.pop(dialogContext, (
                      kind: kind,
                      comment: comment.trim(),
                      delete: true,
                    )),
                    child: const Text(AppStrings.trackMapMarkDelete),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text(AppStrings.cancel),
                ),
                FilledButton(
                  key: const ValueKey('track-map-mark-confirm'),
                  onPressed: () => Navigator.pop(dialogContext, (
                    kind: kind,
                    comment: comment.trim(),
                    delete: false,
                  )),
                  child: const Text(AppStrings.save),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _markKindLabel(ManualCoverageKind kind) => switch (kind) {
    ManualCoverageKind.ford => AppStrings.trackMapMarkFord,
    ManualCoverageKind.bog => AppStrings.trackMapMarkBog,
    ManualCoverageKind.sand => AppStrings.trackMapMarkSand,
    ManualCoverageKind.other => AppStrings.trackMapMarkOther,
  };

  IconData _markKindIcon(ManualCoverageKind kind) => switch (kind) {
    ManualCoverageKind.ford => Icons.waves,
    ManualCoverageKind.bog => Icons.grass,
    ManualCoverageKind.sand => Icons.landscape_outlined,
    ManualCoverageKind.other => Icons.place_outlined,
  };

  Color _markKindColor(ManualCoverageKind kind) => switch (kind) {
    ManualCoverageKind.ford => const Color(0xFF40C4FF),
    ManualCoverageKind.bog => const Color(0xFF8D6E63),
    ManualCoverageKind.sand => const Color(0xFFFFB74D),
    ManualCoverageKind.other => Colors.grey,
  };

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final bounds = _visibleBounds;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: _buildMap(bounds)),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 8,
            right: 8,
            child: _buildTopBar(),
          ),
          if (_addingMark)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 72,
              left: 12,
              right: 12,
              child: _buildAddMarkHint(),
            ),
          if (widget.allTracksLoader != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: MediaQuery.paddingOf(context).bottom + 12,
              child: _buildAllTracksCard(),
            ),
        ],
      ),
    );
  }

  Widget _buildMap(TrackMapBounds? bounds) {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: bounds?.center ?? const LatLng(55.7558, 37.6173),
        initialZoom: 12,
        initialCameraFit: bounds == null || !_hasArea(bounds)
            ? null
            : CameraFit.bounds(
                bounds: _latLngBounds(bounds),
                padding: const EdgeInsets.fromLTRB(28, 90, 28, 90),
                maxZoom: 16,
              ),
        minZoom: 2,
        maxZoom: 20,
        backgroundColor: AppColors.background,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onTap: (_, point) {
          if (_addingMark) unawaited(_addMarkAt(point));
        },
      ),
      children: [
        if (_basemap.hasTiles && _tileProvider != null)
          TileLayer(
            urlTemplate: _basemap.urlTemplate,
            subdomains: _basemap.subdomains,
            maxNativeZoom: _basemap.maxNativeZoom,
            maxZoom: 20,
            userAgentPackageName: 'com.reddragondisciple.uruncalc',
            tileProvider: _tileProvider,
          ),
        PolylineLayer(
          simplificationTolerance: 0.4,
          polylines: [
            for (final track in _visibleTracks)
              for (final segment in track.segments)
                if (segment.length >= 2)
                  Polyline(
                    points: segment,
                    strokeWidth: 4,
                    color: Color(track.colorValue),
                    borderStrokeWidth: 1.2,
                    borderColor: Colors.black54,
                  ),
          ],
        ),
        MarkerLayer(markers: _buildMarkers()),
        if (_basemap.hasTiles)
          // Карточка «все треки» занимает низ экрана: приподнимаем подпись
          // источника, чтобы она не оказалась под ней.
          Padding(
            padding: EdgeInsets.only(
              bottom: widget.allTracksLoader == null ? 0 : 92,
            ),
            child: RichAttributionWidget(
              showFlutterMapAttribution: false,
              attributions: [TextSourceAttribution(_basemap.attribution)],
            ),
          ),
      ],
    );
  }

  List<Marker> _buildMarkers() {
    final markers = <Marker>[];
    for (final track in _visibleTracks) {
      for (final marker in track.markers) {
        final (icon, color) = switch (marker.kind) {
          TrackMapMarkerKind.start => (Icons.play_arrow, AppColors.focus),
          TrackMapMarkerKind.finish => (Icons.flag, AppColors.accent),
          TrackMapMarkerKind.checkpoint => (Icons.circle, AppColors.result),
          TrackMapMarkerKind.waypoint => (Icons.place, Colors.lightBlue),
        };
        markers.add(
          Marker(
            point: marker.point,
            width: 26,
            height: 26,
            child: Tooltip(
              message: marker.label,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 1.5),
                ),
                child: Icon(icon, size: 16, color: color),
              ),
            ),
          ),
        );
      }
    }
    for (var i = 0; i < _manualMarks.length; i++) {
      final mark = _manualMarks[i];
      if (!mark.isValid) continue;
      final color = _markKindColor(mark.kind);
      markers.add(
        Marker(
          point: LatLng(mark.lat, mark.lon),
          width: 30,
          height: 30,
          child: Tooltip(
            message: mark.comment.isEmpty
                ? _markKindLabel(mark.kind)
                : '${_markKindLabel(mark.kind)}: ${mark.comment}',
            child: GestureDetector(
              key: ValueKey('track-map-manual-mark-$i'),
              onTap: widget.onManualMarksChanged == null
                  ? null
                  : () => unawaited(_editMarkAt(i)),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 2),
                ),
                child: Icon(_markKindIcon(mark.kind), size: 17, color: color),
              ),
            ),
          ),
        ),
      );
    }
    return markers;
  }

  Widget _buildTopBar() {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.92),
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('track-map-close'),
            tooltip: AppStrings.elevationChartClose,
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(
              widget.data.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (widget.onManualMarksChanged != null)
            IconButton(
              key: const ValueKey('track-map-add-mark'),
              tooltip: AppStrings.trackMapAddMark,
              icon: Icon(
                _addingMark
                    ? Icons.add_location_alt
                    : Icons.add_location_alt_outlined,
              ),
              color: _addingMark ? AppColors.accent : null,
              onPressed: () => setState(() => _addingMark = !_addingMark),
            ),
          PopupMenuButton<MapBasemap>(
            key: const ValueKey('track-map-basemap'),
            tooltip: AppStrings.trackMapBasemap,
            initialValue: _basemap,
            onSelected: _setBasemap,
            icon: const Icon(Icons.layers_outlined),
            itemBuilder: (context) => [
              for (final basemap in MapBasemap.values)
                PopupMenuItem<MapBasemap>(
                  value: basemap,
                  child: Row(
                    children: [
                      if (basemap.id == _basemap.id)
                        const Icon(
                          Icons.check,
                          size: 18,
                          color: AppColors.accent,
                        )
                      else
                        const SizedBox(width: 18),
                      const SizedBox(width: 8),
                      Text(basemap.label),
                    ],
                  ),
                ),
            ],
          ),
          IconButton(
            key: const ValueKey('track-map-save'),
            tooltip: AppStrings.trackMapSave,
            icon: const Icon(Icons.download_for_offline_outlined),
            onPressed: _saveRegion,
          ),
        ],
      ),
    );
  }

  Widget _buildAddMarkHint() {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.touch_app, size: 20, color: AppColors.accent),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                AppStrings.trackMapAddMarkHint,
                style: TextStyle(fontSize: 13),
              ),
            ),
            TextButton(
              key: const ValueKey('track-map-add-mark-cancel'),
              onPressed: () => setState(() => _addingMark = false),
              child: const Text(AppStrings.cancel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAllTracksCard() {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.92),
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      child: SwitchListTile(
        key: const ValueKey('track-map-show-all'),
        value: _showAllTracks,
        onChanged: _loadingAllTracks ? null : _toggleAllTracks,
        secondary: _loadingAllTracks
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.route_outlined),
        title: const Text(AppStrings.trackMapShowAll),
        subtitle: const Text(AppStrings.trackMapShowAllHint),
        dense: true,
      ),
    );
  }
}

/// Открывает полноэкранную карту трека.
Future<void> showTrackMap(
  BuildContext context, {
  required TrackMapData data,
  Future<List<TrackMapTrack>> Function()? allTracksLoader,
  List<ManualCoverageMark> manualMarks = const <ManualCoverageMark>[],
  ValueChanged<List<ManualCoverageMark>>? onManualMarksChanged,
  double Function(LatLng point)? distanceResolver,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => TrackMapScreen(
        data: data,
        allTracksLoader: allTracksLoader,
        manualMarks: manualMarks,
        onManualMarksChanged: onManualMarksChanged,
        distanceResolver: distanceResolver,
      ),
    ),
  );
}
