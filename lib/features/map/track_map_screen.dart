import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import '../gpx/gpx_parser.dart' show haversineMeters;
import 'main_track_style.dart';
import 'manual_coverage_mark.dart';
import 'map_basemap.dart';
import 'map_tile_cache.dart';
import 'track_color_scale.dart';
import 'track_map_data.dart';

/// Полноэкранная карта трека.
///
/// Слой подложки, набор треков и вид основного трека переключаются в шторке
/// «Слои карты», кнопка сохранения защищает уже загруженные тайлы текущего
/// района. Ручные метки ставятся с выбором типа и меняют покрытие участка.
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
    this.snapResolver,
  });

  final TrackMapData data;

  /// Догружает треки остальных дистанций мероприятия. `null` — других нет.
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

  /// Ближайшая точка трека: касание по карте притягивается к линии.
  final LatLng Function(LatLng point)? snapResolver;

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

  /// Треки остальных дистанций и слотов мероприятия.
  List<TrackMapTrack> _secondary = const <TrackMapTrack>[];
  final Set<String> _selectedTrackIds = <String>{};
  bool _loadingTracks = false;
  bool _tracksRequested = false;
  int? _primaryColorValue;

  MainTrackDisplay _display = MainTrackDisplay.color;

  List<ManualCoverageMark> _manualMarks = const <ManualCoverageMark>[];

  /// Раскрытые подписи чекпойнтов: нажатие на метку показывает детали в
  /// самой подписи, без всплывающего окна.
  final Set<String> _expandedMarkerKeys = <String>{};

  /// Масштаб, для которого разложены подписи. При зуме подписи пересобираются,
  /// чтобы не накладываться друг на друга.
  double? _captionZoom;
  bool _captionLayoutScheduled = false;

  /// Выбранный тип метки и подсказка: ждём точку или конец участка.
  ManualCoverageKind? _pendingKind;
  String _pendingComment = '';
  LatLng? _sectionStart;
  double? _sectionStartM;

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
    unawaited(_loadOtherTracks());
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

  /// Догружает треки мероприятия в фоне: по их длине считаются цвета, а в
  /// «Слоях карты» появляются чекбоксы.
  Future<void> _loadOtherTracks() async {
    final loader = widget.allTracksLoader;
    if (loader == null || _tracksRequested) return;
    _tracksRequested = true;
    if (!mounted) return;
    setState(() => _loadingTracks = true);
    try {
      final tracks = await loader();
      if (!mounted) return;
      final colored = _applyLengthColors(tracks);
      setState(() {
        _secondary = colored;
        _loadingTracks = false;
      });
    } catch (error) {
      debugPrint('uRunCalc: не удалось загрузить треки мероприятия: $error');
      if (!mounted) return;
      setState(() => _loadingTracks = false);
      _showMessage(AppStrings.trackMapLoadError);
    }
  }

  /// Красит треки по длине: основной — самый длинный или по своему месту.
  List<TrackMapTrack> _applyLengthColors(List<TrackMapTrack> others) {
    final primary = _primaryTrack;
    if (primary == null) return others;
    final lengths = <double>[
      primary.lengthM,
      for (final track in others) track.lengthM,
    ];
    final colors = trackColorsByLength(lengths);
    _primaryColorValue = colors.isEmpty ? null : colors.first;
    return [
      for (var index = 0; index < others.length; index++)
        others[index].copyWith(
          colorValue: colors.length > index + 1
              ? colors[index + 1]
              : others[index].colorValue,
        ),
    ];
  }

  TrackMapTrack? get _primaryTrack {
    for (final track in widget.data.tracks) {
      if (!track.isEmpty) return track;
    }
    return widget.data.tracks.isEmpty ? null : widget.data.tracks.first;
  }

  TrackMapTrack? get _primaryWithColor {
    final primary = _primaryTrack;
    if (primary == null) return null;
    final color = _primaryColorValue;
    return color == null ? primary : primary.copyWith(colorValue: color);
  }

  List<TrackMapTrack> get _visibleTracks => [
    ?_primaryWithColor,
    for (final track in _secondary)
      if (_selectedTrackIds.contains(track.id)) track,
  ];

  TrackMapBounds? get _visibleBounds {
    TrackMapBounds? bounds;
    for (final track in _visibleTracks) {
      final trackBounds = track.bounds;
      if (trackBounds == null) continue;
      bounds = bounds == null ? trackBounds : bounds.union(trackBounds);
    }
    for (final mark in _manualMarks) {
      if (!mark.isValid) continue;
      final markBounds = TrackMapBounds.tryFromPoints([
        LatLng(mark.lat, mark.lon),
        if (mark.isSection) LatLng(mark.endLat!, mark.endLon!),
      ]);
      if (markBounds == null) continue;
      bounds = bounds == null ? markBounds : bounds.union(markBounds);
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

  // Ручные метки.

  Future<void> _startMarkPlacement() async {
    if (widget.onManualMarksChanged == null) return;
    final result = await _showMarkDialog(
      title: AppStrings.trackMapMarkTypeTitle,
      initialKind: ManualCoverageKind.ford,
    );
    if (result == null || !mounted) return;
    setState(() {
      _pendingKind = result.kind;
      _pendingComment = result.comment;
      _sectionStart = null;
      _sectionStartM = null;
    });
  }

  void _cancelPlacement() {
    setState(() {
      _pendingKind = null;
      _pendingComment = '';
      _sectionStart = null;
      _sectionStartM = null;
    });
  }

  void _handleMapTap(LatLng point) {
    final kind = _pendingKind;
    if (kind == null) return;
    final snapped = widget.snapResolver?.call(point) ?? point;
    final distance = widget.distanceResolver?.call(snapped);

    if (!kind.isSection) {
      final mark = ManualCoverageMark(
        lat: snapped.latitude,
        lon: snapped.longitude,
        kind: kind,
        comment: _pendingComment,
        distanceM: distance,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      setState(() {
        _manualMarks = [..._manualMarks, mark];
        _pendingKind = null;
        _pendingComment = '';
      });
      _notifyMarksChanged();
      _showMessage(AppStrings.trackMapMarkAdded);
      return;
    }

    if (_sectionStart == null) {
      setState(() {
        _sectionStart = snapped;
        _sectionStartM = distance;
      });
      return;
    }

    final startM = _sectionStartM;
    final endM = distance;
    if (startM == null || endM == null) {
      // Без километража участок не построить: трек не загружен.
      _showMessage(AppStrings.trackMapMarkOffTrack);
      return;
    }
    if ((endM - startM).abs() < 20) {
      _showMessage(AppStrings.trackMapMarkTooShort);
      return;
    }

    final start = _sectionStart!;
    final startDistance = math.min(startM, endM);
    final endDistance = math.max(startM, endM);
    final startPoint = startM <= endM ? start : snapped;
    final endPoint = startM <= endM ? snapped : start;
    final mark = ManualCoverageMark(
      lat: startPoint.latitude,
      lon: startPoint.longitude,
      distanceM: startDistance,
      endLat: endPoint.latitude,
      endLon: endPoint.longitude,
      endDistanceM: endDistance,
      kind: kind,
      comment: _pendingComment,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    setState(() {
      _manualMarks = [..._manualMarks, mark];
      _pendingKind = null;
      _pendingComment = '';
      _sectionStart = null;
      _sectionStartM = null;
    });
    _notifyMarksChanged();
    _showMessage(AppStrings.trackMapMarkSectionAdded);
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
                        subtitle: option.isSection
                            ? const Text(AppStrings.trackMapMarkEndHint)
                            : null,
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

  String _markKindLabel(ManualCoverageKind kind) => kind.label;

  IconData _markKindIcon(ManualCoverageKind kind) => kind.icon;

  Color _markKindColor(ManualCoverageKind kind) => kind.color;

  // Слои карты.

  Future<void> _showLayersSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            void refresh(VoidCallback action) {
              setSheetState(action);
              if (mounted) setState(action);
            }

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppStrings.trackMapLayers,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const _SectionLabel(AppStrings.trackMapBasemap),
                    for (final basemap in MapBasemap.values)
                      RadioListTile<MapBasemap>(
                        key: ValueKey('track-map-basemap-${basemap.id}'),
                        value: basemap,
                        // ignore: deprecated_member_use
                        groupValue: _basemap,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(basemap.label),
                        // ignore: deprecated_member_use
                        onChanged: (value) {
                          if (value == null) return;
                          refresh(() => _setBasemap(value));
                        },
                      ),
                    const Divider(),
                    const _SectionLabel(AppStrings.trackMapLayersTracks),
                    if (_loadingTracks)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(AppStrings.trackMapLayersLoading),
                            ),
                          ],
                        ),
                      )
                    else if (_secondary.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(AppStrings.trackMapLayersNoTracks),
                      )
                    else
                      for (final track in _secondary)
                        CheckboxListTile(
                          key: ValueKey('track-map-track-${track.id}'),
                          value: _selectedTrackIds.contains(track.id),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          secondary: _TrackColorDot(
                            color: Color(track.colorValue),
                          ),
                          title: Text(track.label),
                          onChanged: (value) {
                            refresh(() {
                              if (value ?? false) {
                                _selectedTrackIds.add(track.id);
                              } else {
                                _selectedTrackIds.remove(track.id);
                              }
                            });
                            if (value ?? false) _fitVisibleTracks();
                          },
                        ),
                    const Divider(),
                    const _SectionLabel(AppStrings.trackMapLayersMainTrack),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final mode in MainTrackDisplay.values)
                          ChoiceChip(
                            key: ValueKey('track-map-display-${mode.name}'),
                            label: Text(_displayLabel(mode)),
                            selected: _display == mode,
                            onSelected: (_) => refresh(() => _display = mode),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _displayLabel(MainTrackDisplay mode) => switch (mode) {
    MainTrackDisplay.color => AppStrings.trackMapDisplayColor,
    MainTrackDisplay.elevation => AppStrings.trackMapDisplayElevation,
    MainTrackDisplay.coverage => AppStrings.trackMapDisplayCoverage,
  };

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final bounds = _visibleBounds;
    final padding = MediaQuery.paddingOf(context);
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: _buildMap(bounds)),
          if (landscape)
            // Горизонтальный режим: панель остаётся сбоку (слева), а не
            // растягивается по верхней кромке экрана. Иконки внутри не
            // поворачиваются — так они читаются без лишней нагрузки.
            Positioned(
              top: padding.top + 8,
              bottom: padding.bottom + 8,
              left: padding.left + 8,
              child: _buildSideBar(),
            )
          else
            Positioned(
              top: padding.top + 8,
              left: padding.left + 8,
              right: padding.right + 8,
              child: _buildTopBar(),
            ),
          if (_pendingKind != null)
            Positioned(
              top: padding.top + (landscape ? 8 : 72),
              left: padding.left + (landscape ? 68 : 12),
              right: padding.right + 12,
              child: _buildAddMarkHint(),
            ),
          if (landscape)
            // В горизонтальном режиме легенда живёт справа, чтобы не
            // налезать на боковую панель.
            Positioned(
              right: padding.right + 12,
              bottom: padding.bottom + 12,
              child: _buildProjectionLegend(),
            )
          else
            Positioned(
              left: padding.left + 12,
              bottom: padding.bottom + 12,
              child: _buildProjectionLegend(),
            ),
        ],
      ),
    );
  }

  Widget _buildMap(TrackMapBounds? bounds) {
    final primary = _primaryWithColor;
    final secondary = [
      for (final track in _secondary)
        if (_selectedTrackIds.contains(track.id)) track,
    ];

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
        onTap: (_, point) => _handleMapTap(point),
        onMapReady: _scheduleCaptionLayout,
        onPositionChanged: _onMapPositionChanged,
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
        PolylineLayer(polylines: _buildPolylines(primary, secondary)),
        MarkerLayer(markers: _buildMarkers()),
        if (_basemap.hasTiles)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: RichAttributionWidget(
              showFlutterMapAttribution: false,
              attributions: [TextSourceAttribution(_basemap.attribution)],
            ),
          ),
      ],
    );
  }

  List<Polyline> _buildPolylines(
    TrackMapTrack? primary,
    List<TrackMapTrack> secondary,
  ) {
    final polylines = <Polyline>[
      // Второстепенные треки — тоньше основного, но полностью непрозрачные.
      for (final track in secondary)
        ...buildTrackPolylines(
          track,
          display: MainTrackDisplay.color,
          strokeWidth: secondaryTrackWidth,
          color: Color(track.colorValue),
        ),
      if (primary != null)
        ...buildOverlapHalos(primary: primary, secondary: secondary),
      if (primary != null)
        ...buildTrackPolylines(
          primary,
          display: _display,
          strokeWidth: primaryTrackWidth,
        ),
      ..._manualSectionPolylines(primary),
    ];
    return polylines;
  }

  /// Участки ручных меток — поверх трека, цветом типа покрытия.
  List<Polyline> _manualSectionPolylines(TrackMapTrack? primary) {
    if (primary == null) return const [];
    final result = <Polyline>[];
    for (final mark in _manualMarks) {
      if (!mark.isSection || !mark.isValid) continue;
      final from = mark.fromDistanceM;
      final to = mark.toDistanceM;
      if (from == null || to == null) continue;
      final points = primary.pointsBetween(from, to);
      if (points.length < 2) continue;
      result.add(
        Polyline(
          points: points,
          strokeWidth: primaryTrackWidth + 3,
          color: _markKindColor(mark.kind).withValues(alpha: 0.55),
        ),
      );
    }
    return result;
  }

  /// Старт и финиш ближе этого расстояния сливаются в одну подпись.
  static const double _startFinishMergeMeters = 200;

  /// Чекпойнты второстепенных треков ближе этого расстояния попадают во флаг.
  static const double _secondaryFlagMeters = 100;

  List<Marker> _buildMarkers() {
    final markers = <Marker>[];
    final primary = _primaryWithColor;
    final groups = primary == null
        ? const <_CheckpointGroup>[]
        : _markerGroups(primary.markers);

    // Второстепенные метки рядом с основным чекпойнтом не дублируем: они
    // показаны числами во флаге основной метки.
    final hiddenSecondary = <String>{};
    if (primary != null) {
      final color = Color(primary.colorValue);
      final placements = _captionPlacements(groups, primary);
      for (final group in groups) {
        markers.addAll(
          _primaryGroupMarkers(
            group,
            color,
            placements[group] ?? _CaptionPlacement.above,
          ),
        );
        if (!group.isWaypoint) {
          hiddenSecondary.addAll(_secondaryNear(group));
        }
      }
    }

    for (final track in _secondary) {
      if (!_selectedTrackIds.contains(track.id)) continue;
      for (final marker in track.markers) {
        if (marker.kind == TrackMapMarkerKind.waypoint) continue;
        if (hiddenSecondary.contains(_secondaryMarkerKey(track, marker))) {
          continue;
        }
        markers.add(_secondaryMarker(track, marker));
      }
    }
    markers.addAll(_manualMarkers());
    return markers;
  }

  /// Группирует маркеры основного трека. Совпадающие старт и финиш дают одну
  /// подпись «Старт / Финиш».
  List<_CheckpointGroup> _markerGroups(List<TrackMapMarker> markers) {
    final groups = <_CheckpointGroup>[];
    // Одинаковые названия у нескольких точек (например, много «Бродов» из
    // GPX) не должны давать одинаковые ключи: иначе `Stack` карты путает
    // маркеры и оставляет их старые копии на экране.
    final usedKeys = <String, int>{};
    _CheckpointGroup groupOf(List<TrackMapMarker> list) {
      if (list.length > 1) {
        return _CheckpointGroup(list, stateKey: 'start-finish');
      }
      final anchor = list.first;
      final base = '${anchor.label}-${anchor.kind.name}';
      final count = usedKeys[base] ?? 0;
      usedKeys[base] = count + 1;
      return _CheckpointGroup(
        list,
        stateKey: count == 0 ? base : '$base-#$count',
      );
    }

    TrackMapMarker? start;
    TrackMapMarker? finish;
    for (final marker in markers) {
      if (marker.kind == TrackMapMarkerKind.start && start == null) {
        start = marker;
        continue;
      }
      if (marker.kind == TrackMapMarkerKind.finish && finish == null) {
        finish = marker;
        continue;
      }
      groups.add(groupOf(<TrackMapMarker>[marker]));
    }
    if (start != null &&
        finish != null &&
        _distanceMeters(start.point, finish.point) <= _startFinishMergeMeters) {
      groups.insert(0, groupOf(<TrackMapMarker>[start, finish]));
    } else {
      if (start != null) {
        groups.add(groupOf(<TrackMapMarker>[start]));
      }
      if (finish != null) {
        groups.add(groupOf(<TrackMapMarker>[finish]));
      }
    }
    return groups;
  }

  List<Marker> _primaryGroupMarkers(
    _CheckpointGroup group,
    Color color,
    _CaptionPlacement placement,
  ) {
    final markers = <Marker>[_primaryBadge(group, color)];
    if (!group.isWaypoint) {
      final parts = _secondaryFlagParts(group);
      if (parts.isNotEmpty) {
        markers.add(_secondaryFlagMarker(group, parts));
      }
    }
    markers.add(_primaryCaption(group, placement));
    return markers;
  }

  /// Метка ровно в точке трека: номер ПП цветом трека крупным шрифтом.
  Marker _primaryBadge(_CheckpointGroup group, Color color) {
    return Marker(
      point: group.anchor.point,
      width: 44,
      height: 44,
      alignment: Alignment.center,
      child: Center(
        child: GestureDetector(
          key: ValueKey(group.markerKey),
          behavior: HitTestBehavior.deferToChild,
          onTap: group.isWaypoint ? null : () => _toggleMarker(group.stateKey),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.78),
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 2),
            ),
            child: SizedBox(
              width: 26,
              height: 26,
              child: Center(child: _badgeContent(group, color)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _badgeContent(_CheckpointGroup group, Color color) {
    if (group.merged) {
      return Icon(Icons.flag, size: 16, color: color);
    }
    final marker = group.anchor;
    if (marker.kind == TrackMapMarkerKind.waypoint) {
      return Icon(Icons.place, size: 15, color: color);
    }
    final label = marker.number != null
        ? '${marker.number}'
        : marker.kind == TrackMapMarkerKind.start
        ? 'С'
        : 'Ф';
    return Text(
      label,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: color,
        height: 1,
      ),
    );
  }

  /// Подпись рядом с меткой. Положение выбирается по направлению трека и
  /// свободному месту, чтобы соседние подписи не накладывались.
  Marker _primaryCaption(_CheckpointGroup group, _CaptionPlacement placement) {
    final expanded = _expandedMarkerKeys.contains(group.stateKey);
    final detail = expanded ? _markerDetail(group) : null;
    final title = expanded ? group.label : _captionTitle(group);
    final (alignment, childAlignment, padding) = switch (placement) {
      _CaptionPlacement.above => (
        Alignment.topCenter,
        Alignment.bottomCenter,
        const EdgeInsets.only(bottom: 26),
      ),
      _CaptionPlacement.below => (
        Alignment.bottomCenter,
        Alignment.topCenter,
        const EdgeInsets.only(top: 26),
      ),
      _CaptionPlacement.left => (
        Alignment.centerLeft,
        Alignment.centerRight,
        const EdgeInsets.only(right: 26),
      ),
      _CaptionPlacement.right => (
        Alignment.centerRight,
        Alignment.centerLeft,
        const EdgeInsets.only(left: 26),
      ),
    };
    return Marker(
      key: ValueKey(
        'track-map-caption-placement-${group.stateKey}-${placement.name}',
      ),
      point: group.anchor.point,
      width: 260,
      height: 160,
      alignment: alignment,
      child: Align(
        alignment: childAlignment,
        child: Padding(
          padding: padding,
          child: GestureDetector(
            key: ValueKey('track-map-marker-caption-${group.stateKey}'),
            behavior: HitTestBehavior.deferToChild,
            onTap: group.isWaypoint
                ? null
                : () => _toggleMarker(group.stateKey),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (detail != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            detail,
                            key: ValueKey(
                              'track-map-marker-detail-${group.stateKey}',
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.white70,
                              height: 1.2,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// В свёрнутой подписи номерного ПП показываем километраж, а не название.
  String _captionTitle(_CheckpointGroup group) {
    final marker = group.anchor;
    if (!group.merged && marker.number != null && marker.distanceM != null) {
      return _formatDistance(marker.distanceM!);
    }
    return group.label;
  }

  /// Раскладывает подписи по четырём сторонам метки: сначала предпочтительные
  /// для направления трека, затем остальные. Пересечения с уже занятыми
  /// подписями и метками штрафуются.
  Map<_CheckpointGroup, _CaptionPlacement> _captionPlacements(
    List<_CheckpointGroup> groups,
    TrackMapTrack track,
  ) {
    final result = <_CheckpointGroup, _CaptionPlacement>{};
    if (groups.isEmpty) return result;

    final camera = _tryCamera();
    final screen = <_CheckpointGroup, Offset>{};
    if (camera != null) {
      for (final group in groups) {
        screen[group] = camera.latLngToScreenOffset(group.anchor.point);
      }
    }

    // Бейджи меток тоже занимают место: подпись не должна их перекрывать.
    final occupied = <Rect>[
      for (final point in screen.values)
        Rect.fromCenter(center: point, width: 34, height: 34),
    ];
    // Флаг соседних чекпойнтов стоит справа от метки — подпись туда не ставим.
    for (final group in groups) {
      final point = screen[group];
      if (point == null || group.isWaypoint) continue;
      if (_secondaryFlagParts(group).isEmpty) continue;
      occupied.add(Rect.fromLTWH(point.dx + 16, point.dy - 9, 110, 18));
    }

    final ordered = List<_CheckpointGroup>.of(groups)
      ..sort((a, b) {
        final left = a.anchor.distanceM ?? double.infinity;
        final right = b.anchor.distanceM ?? double.infinity;
        return left.compareTo(right);
      });

    final viewport = camera == null
        ? null
        : Offset.zero & camera.nonRotatedSize;

    for (final group in ordered) {
      final expanded = _expandedMarkerKeys.contains(group.stateKey);
      final size = _captionSize(group, expanded);
      final candidates = _captionCandidates(group, track, camera);
      final point = screen[group];
      if (camera == null || point == null) {
        result[group] = candidates.first;
        continue;
      }

      var best = candidates.first;
      var bestScore = double.infinity;
      for (final candidate in candidates) {
        final rect = _captionRect(point, size, candidate);
        var score = 0.0;
        for (final other in occupied) {
          final overlap = rect.intersect(other);
          if (overlap.width > 0 && overlap.height > 0) {
            score += overlap.width * overlap.height;
          }
        }
        if (viewport != null) {
          final visible = rect.intersect(viewport);
          final visibleArea = visible.width > 0 && visible.height > 0
              ? visible.width * visible.height
              : 0.0;
          // Подпись за краем карты так же плоха, как наложение.
          score += (rect.width * rect.height - visibleArea) * 2;
        }
        if (score < bestScore) {
          best = candidate;
          bestScore = score;
        }
        if (score == 0) break;
      }
      result[group] = best;
      occupied.add(_captionRect(point, size, best));
    }
    return result;
  }

  /// Предпочтительные стороны: у вертикального трека — справа/слева, у
  /// горизонтального — сверху/снизу.
  List<_CaptionPlacement> _captionCandidates(
    _CheckpointGroup group,
    TrackMapTrack track,
    MapCamera? camera,
  ) {
    final direction = _trackDirection(group, track, camera);
    final vertical = direction == null
        ? true
        : direction.dy.abs() >= direction.dx.abs();
    return vertical
        ? const <_CaptionPlacement>[
            _CaptionPlacement.right,
            _CaptionPlacement.left,
            _CaptionPlacement.above,
            _CaptionPlacement.below,
          ]
        : const <_CaptionPlacement>[
            _CaptionPlacement.above,
            _CaptionPlacement.below,
            _CaptionPlacement.right,
            _CaptionPlacement.left,
          ];
  }

  Offset? _trackDirection(
    _CheckpointGroup group,
    TrackMapTrack track,
    MapCamera? camera,
  ) {
    final distance = group.anchor.distanceM;
    if (distance == null) return null;
    const windowM = 150.0;
    final before = track.pointAtDistance(distance - windowM);
    final after = track.pointAtDistance(distance + windowM);
    if (before == null || after == null) return null;
    if (camera != null) {
      return camera.latLngToScreenOffset(after) -
          camera.latLngToScreenOffset(before);
    }
    // Без камеры хватает знака компонент: масштаб по широте и долготе
    // отличается только косинусом широты.
    final lon =
        (after.longitude - before.longitude) *
        math.cos(before.latitude * math.pi / 180);
    return Offset(lon, after.latitude - before.latitude);
  }

  ({double width, double height}) _captionSize(
    _CheckpointGroup group,
    bool expanded,
  ) {
    final title = expanded ? group.label : _captionTitle(group);
    final detail = expanded ? _markerDetail(group) : null;
    final titleWidth = title.length * 6.4 + 16;
    final detailWidth = detail == null ? 0.0 : detail.length * 5.3 + 16;
    final width = math.max(
      56.0,
      math.min(220.0, math.max(titleWidth, detailWidth)),
    );
    final height = detail == null ? 22.0 : 40.0;
    return (width: width, height: height);
  }

  Rect _captionRect(
    Offset point,
    ({double width, double height}) size,
    _CaptionPlacement placement,
  ) {
    const gap = 26.0;
    final w = size.width;
    final h = size.height;
    return switch (placement) {
      _CaptionPlacement.above => Rect.fromLTWH(
        point.dx - w / 2,
        point.dy - gap - h,
        w,
        h,
      ),
      _CaptionPlacement.below => Rect.fromLTWH(
        point.dx - w / 2,
        point.dy + gap,
        w,
        h,
      ),
      _CaptionPlacement.left => Rect.fromLTWH(
        point.dx - gap - w,
        point.dy - h / 2,
        w,
        h,
      ),
      _CaptionPlacement.right => Rect.fromLTWH(
        point.dx + gap,
        point.dy - h / 2,
        w,
        h,
      ),
    };
  }

  MapCamera? _tryCamera() {
    try {
      return _mapController.camera;
    } catch (_) {
      return null;
    }
  }

  void _scheduleCaptionLayout() {
    if (_captionLayoutScheduled) return;
    _captionLayoutScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _captionLayoutScheduled = false;
      if (mounted) setState(() {});
    });
  }

  void _onMapPositionChanged(MapCamera camera, bool hasGesture) {
    final last = _captionZoom;
    if (last != null && (camera.zoom - last).abs() < 0.05) return;
    _captionZoom = camera.zoom;
    _scheduleCaptionLayout();
  }

  String? _markerDetail(_CheckpointGroup group) {
    if (group.merged) return null;
    final marker = group.anchor;
    if (marker.kind == TrackMapMarkerKind.waypoint) return null;
    final parts = <String>[];
    if (marker.distanceM != null) {
      parts.add(_formatDistance(marker.distanceM!));
    }
    if (marker.limitMinutes != null) {
      parts.add(
        '${AppStrings.trackMapCheckpointLimit.toLowerCase()} '
        '${_formatElapsed(marker.limitMinutes!)}',
      );
    }
    if (marker.planMinutes != null) {
      parts.add(
        '${AppStrings.trackMapCheckpointPlan.toLowerCase()} '
        '${_formatElapsed(marker.planMinutes!)}',
      );
    }
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// Флаг рядом с меткой: номера чекпойнтов второстепенных треков в 100 м.
  Marker _secondaryFlagMarker(
    _CheckpointGroup group,
    List<(String, Color)> parts,
  ) {
    return Marker(
      point: group.anchor.point,
      width: 170,
      height: 26,
      alignment: Alignment.centerRight,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              key: ValueKey('track-map-secondary-flag-${group.stateKey}'),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.flag_outlined,
                      size: 11,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 3),
                    for (var index = 0; index < parts.length; index++) ...[
                      if (index > 0)
                        const Text(
                          ', ',
                          style: TextStyle(fontSize: 10, color: Colors.white70),
                        ),
                      Text(
                        parts[index].$1,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: parts[index].$2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<(String, Color)> _secondaryFlagParts(_CheckpointGroup group) {
    final parts = <(String, Color)>[];
    for (final track in _secondary) {
      if (!_selectedTrackIds.contains(track.id)) continue;
      for (final marker in track.markers) {
        if (marker.kind == TrackMapMarkerKind.waypoint) continue;
        if (_distanceMeters(group.anchor.point, marker.point) >
            _secondaryFlagMeters) {
          continue;
        }
        parts.add((_secondaryFlagLabel(marker), Color(track.colorValue)));
      }
    }
    return parts;
  }

  Set<String> _secondaryNear(_CheckpointGroup group) {
    final keys = <String>{};
    for (final track in _secondary) {
      if (!_selectedTrackIds.contains(track.id)) continue;
      for (final marker in track.markers) {
        if (marker.kind == TrackMapMarkerKind.waypoint) continue;
        if (_distanceMeters(group.anchor.point, marker.point) <=
            _secondaryFlagMeters) {
          keys.add(_secondaryMarkerKey(track, marker));
        }
      }
    }
    return keys;
  }

  String _secondaryFlagLabel(TrackMapMarker marker) {
    if (marker.number != null) return '${marker.number}';
    return switch (marker.kind) {
      TrackMapMarkerKind.start => 'старт',
      TrackMapMarkerKind.finish => 'финиш',
      _ => marker.label,
    };
  }

  String _secondaryMarkerKey(TrackMapTrack track, TrackMapMarker marker) =>
      '${track.id}|${marker.point.latitude}|${marker.point.longitude}'
      '|${marker.kind.name}';

  double _distanceMeters(LatLng a, LatLng b) =>
      haversineMeters(a.latitude, a.longitude, b.latitude, b.longitude);

  void _toggleMarker(String key) {
    setState(() {
      if (!_expandedMarkerKeys.remove(key)) {
        _expandedMarkerKeys.add(key);
      }
    });
  }

  Marker _secondaryMarker(TrackMapTrack track, TrackMapMarker marker) {
    final color = Color(track.colorValue);
    final label = marker.number != null
        ? '${marker.number}'
        : marker.kind == TrackMapMarkerKind.start
        ? 'С'
        : 'Ф';
    return Marker(
      point: marker.point,
      width: 24,
      height: 24,
      child: DecoratedBox(
        key: ValueKey('track-map-secondary-marker-${track.id}-$label'),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.65),
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 1.6),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ),
    );
  }

  List<Marker> _manualMarkers() {
    final markers = <Marker>[];
    for (var index = 0; index < _manualMarks.length; index++) {
      final mark = _manualMarks[index];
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
              key: ValueKey('track-map-manual-mark-$index'),
              onTap: widget.onManualMarksChanged == null
                  ? null
                  : () => unawaited(_editMarkAt(index)),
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
      if (mark.isSection) {
        markers.add(
          Marker(
            point: LatLng(mark.endLat!, mark.endLon!),
            width: 18,
            height: 18,
            child: GestureDetector(
              key: ValueKey('track-map-manual-mark-end-$index'),
              onTap: widget.onManualMarksChanged == null
                  ? null
                  : () => unawaited(_editMarkAt(index)),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.85),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black54, width: 1.5),
                ),
              ),
            ),
          ),
        );
      }
    }
    return markers;
  }

  String _formatDistance(double meters) {
    final km = meters / 1000;
    return '${km.toStringAsFixed(km >= 10 ? 0 : 1)} км';
  }

  String _formatElapsed(int minutes) {
    if (minutes <= 0) return AppStrings.trackMapNoTime;
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return '$hours:${rest.toString().padLeft(2, '0')}';
  }

  Widget _buildTopBar() {
    return Material(
      key: const ValueKey('track-map-panel'),
      color: AppColors.surface.withValues(alpha: 0.78),
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      child: Row(
        children: [
          _closeButton(),
          Expanded(
            child: Text(
              widget.data.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (widget.onManualMarksChanged != null) _addMarkButton(),
          _layersButton(),
          _saveButton(),
        ],
      ),
    );
  }

  /// Вертикальная панель для горизонтального режима.
  ///
  /// Заголовок повёрнут вдоль полосы, кнопки остаются прямыми. Панель
  /// прижата к левой кромке и не перестраивается под верхнюю кромку
  /// ландшафтного экрана.
  Widget _buildSideBar() {
    return Material(
      key: const ValueKey('track-map-panel'),
      color: AppColors.surface.withValues(alpha: 0.78),
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 52,
        child: Column(
          children: [
            _closeButton(),
            Expanded(
              child: RotatedBox(
                quarterTurns: 3,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      widget.data.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.onManualMarksChanged != null) _addMarkButton(),
            _layersButton(),
            _saveButton(),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Widget _closeButton() {
    return IconButton(
      key: const ValueKey('track-map-close'),
      tooltip: AppStrings.elevationChartClose,
      icon: const Icon(Icons.close),
      onPressed: () => Navigator.of(context).maybePop(),
    );
  }

  Widget _addMarkButton() {
    return IconButton(
      key: const ValueKey('track-map-add-mark'),
      tooltip: AppStrings.trackMapAddMark,
      icon: Icon(
        _pendingKind != null
            ? Icons.add_location_alt
            : Icons.add_location_alt_outlined,
      ),
      color: _pendingKind != null ? AppColors.accent : null,
      onPressed: _pendingKind != null ? _cancelPlacement : _startMarkPlacement,
    );
  }

  Widget _layersButton() {
    return IconButton(
      key: const ValueKey('track-map-basemap'),
      tooltip: AppStrings.trackMapLayers,
      icon: const Icon(Icons.layers_outlined),
      onPressed: _showLayersSheet,
    );
  }

  Widget _saveButton() {
    return IconButton(
      key: const ValueKey('track-map-save'),
      tooltip: AppStrings.trackMapSave,
      icon: const Icon(Icons.download_for_offline_outlined),
      onPressed: _saveRegion,
    );
  }

  Widget _buildAddMarkHint() {
    final kind = _pendingKind!;
    final text = !kind.isSection
        ? AppStrings.trackMapMarkPointHint
        : _sectionStart == null
        ? AppStrings.trackMapMarkStartHint
        : AppStrings.trackMapMarkEndHint;
    return Material(
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(_markKindIcon(kind), size: 20, color: _markKindColor(kind)),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
            TextButton(
              key: const ValueKey('track-map-add-mark-cancel'),
              onPressed: _cancelPlacement,
              child: const Text(AppStrings.cancel),
            ),
          ],
        ),
      ),
    );
  }

  /// Подпись к режиму «подъём» и «покрытие»: без неё цвета не читаются.
  Widget _buildProjectionLegend() {
    if (_display == MainTrackDisplay.color) return const SizedBox.shrink();
    const labels = <(String, Color)>[
      ('ровно', Color(0xFF4CAF50)),
      ('3%', Color(0xFFCDDC39)),
      ('6%', Color(0xFFFF9800)),
      ('10%', Color(0xFFF44336)),
      ('15%+', Color(0xFFB71C1C)),
    ];
    final items = _display == MainTrackDisplay.elevation
        ? labels
        : const <(String, Color)>[
            ('асфальт', Color(0xFFB0BEC5)),
            ('грунт', Color(0xFF8D6E63)),
            ('трава', Color(0xFF66BB6A)),
            ('песок', Color(0xFFE6C86E)),
            ('грязь', Color(0xFF4E342E)),
          ];
    return Material(
      color: AppColors.surface.withValues(alpha: 0.82),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 10, height: 4, color: item.$2),
                    const SizedBox(width: 4),
                    Text(item.$1, style: const TextStyle(fontSize: 10)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Сторона метки, с которой стоит подпись.
enum _CaptionPlacement { above, below, left, right }

/// Один чекпойнт основного трека. Может объединять старт и финиш, если они
/// стоят в пределах 200 м друг от друга.
class _CheckpointGroup {
  const _CheckpointGroup(this.markers, {required this.stateKey});

  final List<TrackMapMarker> markers;

  /// Уникальный ключ подписи. Одинаковые названия соседних точек получают
  /// суффикс `-#n`, чтобы ключи не повторялись.
  final String stateKey;

  TrackMapMarker get anchor => markers.first;

  bool get merged => markers.length > 1;

  bool get isWaypoint => anchor.kind == TrackMapMarkerKind.waypoint;

  String get label => merged
      ? '${AppStrings.paceTrackStartLabel} / '
            '${AppStrings.paceTrackFinishLabel}'
      : anchor.label;

  /// Ключ метки. Для одиночных точек сохранён прежний формат.
  String get markerKey => merged
      ? 'track-map-marker-$label-start-finish'
      : 'track-map-marker-$stateKey';
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.labelLarge?.copyWith(color: AppColors.result),
      ),
    );
  }
}

class _TrackColorDot extends StatelessWidget {
  const _TrackColorDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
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
  LatLng Function(LatLng point)? snapResolver,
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
        snapResolver: snapResolver,
      ),
    ),
  );
}
