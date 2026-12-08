import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import '../gpx/gpx_import.dart' show formatWaypointLabel;
import '../gpx/gpx_parser.dart' show haversineMeters;
import '../pace/weather_wind_style.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_controller.dart';
import 'live_checkpoint.dart';
import 'live_history_store.dart';
import 'live_location_panel.dart';
import 'live_location_store.dart';
import 'live_position_source.dart';
import 'main_track_style.dart';
import 'manual_coverage_mark.dart';
import 'map_basemap.dart';
import 'map_tile_cache.dart';
import 'track_color_scale.dart';
import 'track_map_data.dart';

/// Подмена файлового кэша карты в тестах.
///
/// В виджетных тестах `path_provider` недоступен, и создание настоящего
/// кэша зависает до конца виртуального времени. Тест подставляет пустой
/// менеджер, чтобы экран карты успел построиться.
MapTileCacheManager? debugMapTileCacheOverride;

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
    this.pointInfoResolver,
    this.onPointPicked,
    this.raceStart,
    this.positionSource,
    this.now,
    this.tourMode = false,
    this.onTourSaved,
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

  /// Сводка о точке трека для нижней панели. `null` — панель не показываем.
  final TrackMapPointInfo? Function(LatLng point)? pointInfoResolver;

  /// Режим выбора точки: тап по карте отдаёт притянутую к треку координату
  /// и не открывает карточку места. `null` — обычная карта.
  final ValueChanged<LatLng>? onPointPicked;

  /// Дата и время старта гонки (локальные). Нужны, чтобы отличать день гонки
  /// от календарного и правильно считать лимиты после полуночи.
  final DateTime? raceStart;

  /// Тестовая подмена GPS. `null` — обычный `geolocator` на телефоне.
  final LivePositionSource? positionSource;

  /// Тестовые часы: позволяют проверять пейсы и просроченные лимиты.
  final DateTime Function()? now;

  /// Обучающий тур: сохранение района не спрашивает подтверждение, а экран
  /// сам подписывает «Далее» на кнопку сохранения.
  final bool tourMode;

  /// Тур: район сохранён (или попытка завершилась сообщением).
  final VoidCallback? onTourSaved;

  @override
  State<TrackMapScreen> createState() => _TrackMapScreenState();
}

class _TrackMapScreenState extends State<TrackMapScreen>
    with WidgetsBindingObserver {
  static const String _userAgent =
      'uRunCalc/2.0 (com.reddragondisciple.uruncalc)';

  /// Не чаще какого интервала GPS обновляет интерфейс.
  static const Duration _liveUiInterval = Duration(seconds: 2);

  /// Сдвиг, при котором точка обновляется раньше интервала.
  static const double _liveUiMinMeters = 2;

  /// Окно истории для фактического темпа.
  static const Duration _liveHistoryWindow = Duration(minutes: 20);

  /// Разрыв, после которого история темпа начинается заново.
  static const Duration _liveHistoryGap = Duration(minutes: 3);

  /// Как часто история сбрасывается на диск во время работы.
  static const Duration _liveHistorySaveInterval = Duration(seconds: 60);

  static const int _liveHistoryLimit = 500;

  /// Через сколько секунд без измерений статус становится «GPS старый».
  static const int _liveStaleSeconds = 60;

  /// Ключ последней полной очистки кэша тайлов.
  static const String _lastTilePruneKey = 'map_cache_last_prune_v1';

  /// Полный `prune()` обходит все тайлы на диске. При открытии карты это
  /// лишние десятки тысяч `stat` на каждое открытие, поэтому запускаем его
  /// не чаще раза в неделю; сохранение района по-прежнему чистит сразу.
  static const Duration _tilePruneInterval = Duration(days: 7);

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

  // Сервис локации.

  late final LivePositionSource _positionSource =
      widget.positionSource ?? const GeolocatorPositionSource();
  late final LiveLocationStore _liveStore = LiveLocationStore();
  late final LiveHistoryStore _liveHistoryStore = LiveHistoryStore();

  StreamSubscription<LivePosition>? _liveSubscription;
  Timer? _liveStaleTimer;

  /// Живое состояние карты. Отдельный нотификатор нужен, чтобы измерения
  /// перерисовывали только live-слой и панель, а не всю карту с подписями.
  final _LiveLocationModel _liveModel = _LiveLocationModel();

  /// Последняя показанная точка GPS и её производные: километраж по треку и
  /// расстояние до линии трека. Считаются один раз на измерение.
  LivePosition? _livePosition;
  double? _liveDistanceM;
  double? _liveOffTrackM;

  /// Время показа последней точки: по нему ограничивается частота обновлений.
  DateTime? _liveShownAt;

  /// История для фактического темпа по окну последних минут.
  final List<LivePosition> _liveHistory = <LivePosition>[];
  DateTime? _liveHistorySavedAt;

  /// Камера следует за точкой, пока та не вышла из «мёртвой зоны» кадра.
  bool _liveFollow = true;

  /// Поток остановлен из-за сворачивания приложения, но сервис включён.
  bool _livePaused = false;

  bool _liveEnabled = false;
  bool _liveStarting = false;
  bool _liveStateLoaded = false;

  /// Раскрыта ли панель локации. Сворачивание не выключает сам сервис.
  bool _liveExpanded = true;
  int? _liveTargetIndex;

  /// Кэш статических слоёв: пока трек, слои и подписи не менялись, GPS его
  /// не пересобирает.
  List<Polyline>? _polylinesCache;
  List<Marker>? _markersCache;

  /// Ручной выбор чекпойнта. `null` — авто-режим.
  String? _manualLiveMarkerKey;

  DateTime _now() => (widget.now ?? DateTime.now)();

  /// Жёлтая линейка хорошо видна на тёмном треке, но сливается с жёлтым.
  Color get _rulerColor {
    final trackColor = _primaryColorValue == null
        ? AppColors.accent
        : Color(_primaryColorValue!);
    final hsl = HSLColor.fromColor(trackColor);
    final yellowTrack = hsl.hue >= 35 && hsl.hue <= 65 && hsl.saturation >= 0.4;
    return yellowTrack ? Colors.cyanAccent : Colors.amberAccent;
  }

  String get _liveTrackId => _primaryTrack?.id ?? widget.data.title;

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

  // Подсказка о точке трека и линейка.

  TrackMapPointInfo? _pointInfo;
  LatLng? _pointInfoPoint;

  bool _rulerActive = false;
  LatLng? _rulerStart;
  LatLng? _rulerEnd;
  double? _rulerDistanceM;
  List<LatLng> _rulerLine = const <LatLng>[];

  static const double _rulerOnTrackMeters = 100;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.tourMode) {
      // «Далее» на шаге карты сохраняет район.
      UltraTourController.instance.bindAdvance(_saveRegion);
    }
    _basemap = widget.initialBasemap ?? MapBasemap.cyclOsm;
    _manualMarks = List<ManualCoverageMark>.of(widget.manualMarks);
    unawaited(_init());
    unawaited(_initLiveState());
  }

  Future<void> _init() async {
    if (widget.initialBasemap == null) {
      _basemap = await _basemapStore.load();
    }

    var cache = widget.cacheManager ?? debugMapTileCacheOverride;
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
    if (cache != null) unawaited(_pruneTileCacheIfDue(cache));
    unawaited(_loadOtherTracks());
  }

  /// Очищает кэш тайлов, если с прошлой очистки прошла неделя. Ошибки
  /// хранилища не должны мешать карте: тайлы продолжат работать без очистки.
  Future<void> _pruneTileCacheIfDue(MapTileCacheManager cache) async {
    if (!cache.isSupported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final last = prefs.getInt(_lastTilePruneKey) ?? 0;
      if (now - last < _tilePruneInterval.inMilliseconds) return;
      await cache.prune();
      await prefs.setInt(_lastTilePruneKey, now);
    } catch (error) {
      debugPrint('uRunCalc: кэш тайлов не очищен: $error');
    }
  }

  Future<void> _recordTilePrune() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        _lastTilePruneKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (error) {
      debugPrint('uRunCalc: отметка очистки кэша не сохранена: $error');
    }
  }

  // Сервис локации.

  Future<void> _initLiveState() async {
    await Future.wait([_liveStore.load(), _liveHistoryStore.load()]);
    if (!mounted) return;
    _liveStateLoaded = true;
    final state = _liveStore.stateFor(_liveTrackId);
    _manualLiveMarkerKey = state.manualMarkerKey;
    _restoreLiveHistory();
    if (!state.enabled || !_positionSource.isSupported) {
      _refreshLiveTarget();
      return;
    }
    final permission = await _positionSource.ensurePermission(request: false);
    if (!mounted) return;
    if (permission != LiveLocationPermission.granted) {
      _liveEnabled = false;
      _persistLiveState();
      _refreshLiveTarget();
      return;
    }
    await _startLive(requestPermission: false);
  }

  /// Поднимает сохранённую историю темпа и обрезает её по окну.
  void _restoreLiveHistory() {
    _liveHistory
      ..clear()
      ..addAll(_liveHistoryStore.historyFor(_liveTrackId));
    _pruneLiveHistory();
  }

  Future<void> _toggleLive() async {
    if (_liveStarting) return;
    if (_liveEnabled) {
      await _stopLive();
    } else {
      await _startLive();
    }
  }

  Future<void> _startLive({bool requestPermission = true}) async {
    if (_liveStarting || _liveEnabled) return;
    final source = _positionSource;
    if (!source.isSupported) {
      if (requestPermission) {
        _showMessage(AppStrings.trackMapLiveUnsupported);
      }
      return;
    }

    setState(() => _liveStarting = true);
    final permission = await source.ensurePermission(
      request: requestPermission,
    );
    if (!mounted) return;
    if (permission != LiveLocationPermission.granted) {
      setState(() => _liveStarting = false);
      if (requestPermission) {
        _showMessage(_livePermissionMessage(permission));
      }
      return;
    }

    await _liveStore.load();
    if (!mounted) return;
    _liveStateLoaded = true;
    if (_liveHistory.isEmpty) _restoreLiveHistory();
    setState(() {
      _liveEnabled = true;
      _liveStarting = false;
      _liveFollow = true;
      _livePaused = false;
    });
    _invalidateLayers();
    _persistLiveState();

    final last = await source.lastKnownPosition();
    if (!mounted) return;
    if (last != null) _handleLivePosition(last);

    await _subscribePositions();
    _refreshLiveTarget(fit: true);
  }

  Future<void> _stopLive() async {
    _liveStaleTimer?.cancel();
    _liveStaleTimer = null;
    final subscription = _liveSubscription;
    _liveSubscription = null;
    await subscription?.cancel();
    _liveHistory.clear();
    _liveHistorySavedAt = null;
    _liveHistoryStore.clear(_liveTrackId);
    if (!mounted) return;
    setState(() {
      _liveEnabled = false;
      _liveStarting = false;
      _livePosition = null;
      _liveDistanceM = null;
      _liveOffTrackM = null;
      _liveShownAt = null;
      _liveTargetIndex = null;
      _liveFollow = true;
      _livePaused = false;
    });
    _invalidateLayers();
    _liveModel.notify();
    _persistLiveState();
  }

  /// Подписка на поток измерений. Отдельный метод, чтобы запуск и возврат из
  /// фона не дублировали обработку ошибок.
  Future<void> _subscribePositions() async {
    await _liveSubscription?.cancel();
    if (!mounted) return;
    _liveSubscription = _positionSource.positions.listen(
      _handleLivePosition,
      onError: (Object error) {
        debugPrint('uRunCalc: поток GPS прерван: $error');
        if (mounted) _showMessage(AppStrings.trackMapLiveNoSignal);
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(_pauseLive());
      case AppLifecycleState.resumed:
        unawaited(_resumeLive());
      case AppLifecycleState.inactive:
        break;
    }
  }

  /// Сворачивание: GPS выключается, история темпа сохраняется.
  Future<void> _pauseLive() async {
    if (!_liveEnabled || _livePaused) return;
    _livePaused = true;
    _liveStaleTimer?.cancel();
    _liveStaleTimer = null;
    final subscription = _liveSubscription;
    _liveSubscription = null;
    await subscription?.cancel();
    _persistLiveHistory(force: true);
    await _liveHistoryStore.flush();
  }

  /// Возврат на экран: поток поднимается заново, история остаётся.
  Future<void> _resumeLive() async {
    if (!_liveEnabled || !_livePaused) return;
    _livePaused = false;
    final permission = await _positionSource.ensurePermission(request: false);
    if (!mounted || !_liveEnabled || _livePaused) return;
    if (permission != LiveLocationPermission.granted) {
      await _stopLive();
      return;
    }
    final last = await _positionSource.lastKnownPosition();
    if (!mounted || !_liveEnabled) return;
    if (last != null) _handleLivePosition(last);
    await _subscribePositions();
  }

  void _persistLiveState() {
    if (!_liveStateLoaded) return;
    _liveStore.save(
      _liveTrackId,
      LiveLocationState(
        enabled: _liveEnabled,
        manualMarkerKey: _manualLiveMarkerKey,
      ),
    );
  }

  String _livePermissionMessage(LiveLocationPermission permission) =>
      switch (permission) {
        LiveLocationPermission.denied => AppStrings.trackMapLiveDenied,
        LiveLocationPermission.deniedForever =>
          AppStrings.trackMapLiveDeniedForever,
        LiveLocationPermission.servicesDisabled =>
          AppStrings.trackMapLiveServicesDisabled,
        LiveLocationPermission.unsupported =>
          AppStrings.trackMapLiveUnsupported,
        LiveLocationPermission.granted => '',
      };

  void _handleLivePosition(LivePosition position) {
    if (!mounted || !_liveEnabled || _livePaused) return;

    final distance = widget.distanceResolver?.call(position.point);
    final snap = widget.snapResolver;
    double? offTrack;
    if (snap != null) {
      final snapped = snap(position.point);
      offTrack = haversineMeters(
        position.point.latitude,
        position.point.longitude,
        snapped.latitude,
        snapped.longitude,
      );
    }

    final accurate = position.accuracyM == null || position.accuracyM! <= 100;
    if (accurate) {
      if (_liveHistory.isNotEmpty &&
          position.time.difference(_liveHistory.last.time) > _liveHistoryGap) {
        // Долгий разрыв (свёрнутое приложение, отдых): старые точки не
        // должны разбавлять текущий темп.
        _liveHistory.clear();
      }
      _liveHistory.add(position);
      if (_liveHistory.length > 1 &&
          position.time.isBefore(_liveHistory[_liveHistory.length - 2].time)) {
        _liveHistory.sort((a, b) => a.time.compareTo(b.time));
      }
      _pruneLiveHistory();
    }

    final show = _shouldShowLive(position);
    final first = _livePosition == null;
    if (show) {
      _livePosition = position;
      _liveDistanceM = distance;
      _liveOffTrackM = offTrack;
      _liveShownAt = position.time;
    }
    _refreshLiveTarget(distanceM: distance);
    _scheduleLiveStaleTimer(position);
    _persistLiveHistory();
    if (!show) return;
    _liveModel.notify();
    if (first) {
      // Первая точка: показываем её вместе с целью, как при включении сервиса.
      _fitLiveToTarget();
    } else {
      _maybeFollowLive(position);
    }
  }

  /// Ограничивает частоту обновлений интерфейса, не трогая историю темпа.
  bool _shouldShowLive(LivePosition position) {
    final shown = _livePosition;
    final shownAt = _liveShownAt;
    if (shown == null || shownAt == null) return true;
    if (position.time.difference(shownAt) >= _liveUiInterval) return true;
    return haversineMeters(
          position.point.latitude,
          position.point.longitude,
          shown.point.latitude,
          shown.point.longitude,
        ) >=
        _liveUiMinMeters;
  }

  /// Одноразовый таймер: в простое не пересобирает карту, а только сообщает
  /// панели, что данные устарели.
  void _scheduleLiveStaleTimer(LivePosition position) {
    _liveStaleTimer?.cancel();
    final deadline = position.time.add(
      const Duration(seconds: _liveStaleSeconds + 1),
    );
    final delay = deadline.difference(_now());
    _liveStaleTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      if (mounted) _liveModel.notify();
    });
  }

  void _pruneLiveHistory() {
    if (_liveHistory.isEmpty) return;
    final end = _liveHistory.last.time;
    final cutoff = end.subtract(_liveHistoryWindow);
    _liveHistory.removeWhere((sample) => sample.time.isBefore(cutoff));
    if (_liveHistory.length > _liveHistoryLimit) {
      _liveHistory.removeRange(0, _liveHistory.length - _liveHistoryLimit);
    }
  }

  void _persistLiveHistory({bool force = false}) {
    if (!_liveStateLoaded || _liveHistory.isEmpty) return;
    final now = _now();
    final savedAt = _liveHistorySavedAt;
    if (!force &&
        savedAt != null &&
        now.difference(savedAt) < _liveHistorySaveInterval) {
      return;
    }
    _liveHistorySavedAt = now;
    _liveHistoryStore.save(_liveTrackId, List<LivePosition>.of(_liveHistory));
  }

  /// Ведёт камеру за точкой, только когда та вышла из «мёртвой зоны».
  void _maybeFollowLive(LivePosition position) {
    if (!_liveFollow || !_liveEnabled) return;
    final camera = _tryCamera();
    if (camera == null) return;
    final size = camera.nonRotatedSize;
    if (size.width <= 0 || size.height <= 0) return;
    final offset = camera.latLngToScreenOffset(position.point);
    final dx = (offset.dx - size.width / 2).abs();
    final dy = (offset.dy - size.height / 2).abs();
    if (dx <= size.width * 0.35 && dy <= size.height * 0.35) return;
    _mapController.move(position.point, camera.zoom);
  }

  List<LiveCheckpoint> _liveCheckpoints() {
    final primary = _primaryTrack;
    if (primary == null) return const <LiveCheckpoint>[];
    return buildLiveCheckpoints(primary, _raceStartDateTime());
  }

  DateTime _raceStartDateTime() {
    final provided = widget.raceStart;
    if (provided != null) return provided;
    final now = _now();
    final clock = _firstLiveClock();
    final date = DateTime(now.year, now.month, now.day);
    return clock == null ? date : date.add(Duration(minutes: clock));
  }

  int? _firstLiveClock() {
    final primary = _primaryTrack;
    if (primary == null) return null;
    for (final marker in primary.markers) {
      if (marker.limitClockMinutes != null) return marker.limitClockMinutes;
      if (marker.planClockMinutes != null) return marker.planClockMinutes;
    }
    return null;
  }

  void _refreshLiveTarget({bool fit = false, double? distanceM}) {
    final checkpoints = _liveCheckpoints();
    final previous = _liveTargetIndex;
    final current = distanceM ?? _liveDistanceM;
    int? next;
    if (checkpoints.isNotEmpty) {
      final manualKey = _manualLiveMarkerKey;
      if (manualKey != null) {
        final index = checkpoints.indexWhere(
          (checkpoint) => liveMarkerKey(checkpoint.marker) == manualKey,
        );
        if (index >= 0) {
          next = index;
        } else {
          _manualLiveMarkerKey = null;
          _persistLiveState();
        }
      }
      next ??= autoLiveCheckpointIndex(checkpoints, current);
    }

    if (previous != next) {
      setState(() => _liveTargetIndex = next);
      _invalidateLayers(markers: true);
    }
    if (fit || (previous != next && _liveFollow && _livePosition != null)) {
      _fitLiveToTarget();
    }
  }

  TrackMapMarker? _liveTargetMarker() {
    if (!_liveEnabled) return null;
    final checkpoints = _liveCheckpoints();
    final index = _liveTargetIndex;
    if (index == null || index < 0 || index >= checkpoints.length) return null;
    return checkpoints[index].marker;
  }

  void _selectLiveTarget(int index) {
    final checkpoints = _liveCheckpoints();
    if (index < 0 || index >= checkpoints.length) return;
    setState(() {
      _liveTargetIndex = index;
      _manualLiveMarkerKey = liveMarkerKey(checkpoints[index].marker);
    });
    _invalidateLayers(markers: true);
    _persistLiveState();
    _fitLiveToTarget();
  }

  void _selectLiveAuto() {
    setState(() => _manualLiveMarkerKey = null);
    _persistLiveState();
    _refreshLiveTarget(fit: true);
  }

  int? _livePreviousIndex(int index) {
    final checkpoints = _liveCheckpoints();
    for (var candidate = index - 1; candidate >= 0; candidate--) {
      if (!checkpoints[candidate].isStart) return candidate;
    }
    return null;
  }

  int? _liveNextIndex(int index) {
    final checkpoints = _liveCheckpoints();
    return index + 1 < checkpoints.length ? index + 1 : null;
  }

  void _fitLiveToTarget() {
    _liveFollow = true;
    final position = _livePosition;
    if (position == null) return;
    final target = _liveTargetMarker();
    final bounds = TrackMapBounds.tryFromPoints([
      position.point,
      if (target != null) target.point,
    ]);
    if (bounds == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_hasArea(bounds)) {
        _mapController.move(bounds.center, 16);
        return;
      }
      final landscape =
          MediaQuery.orientationOf(context) == Orientation.landscape;
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: _latLngBounds(bounds),
          padding: EdgeInsets.fromLTRB(
            landscape ? (!_liveEnabled ? 68 : (_liveExpanded ? 320 : 260)) : 40,
            landscape ? 90 : (_liveEnabled && _liveExpanded ? 230 : 90),
            40,
            90,
          ),
          maxZoom: 16,
        ),
      );
    });
  }

  LiveLocationPanelData _buildLivePanelData() {
    final checkpoints = _liveCheckpoints();
    final index = _liveTargetIndex;
    if (checkpoints.isEmpty ||
        index == null ||
        index < 0 ||
        index >= checkpoints.length) {
      return LiveLocationPanelData.empty();
    }

    final now = _now();
    final target = checkpoints[index];
    final marker = target.marker;
    final currentM = _liveDistanceM ?? (_livePosition == null ? 0.0 : null);
    final remaining = currentM == null ? null : marker.distanceM! - currentM;
    final planPace = requiredPaceSecPerKm(
      now: now,
      targetAt: target.planAt,
      remainingM: remaining,
    );
    final limitPace = requiredPaceSecPerKm(
      now: now,
      targetAt: target.limitAt,
      remainingM: remaining,
    );
    var actualPace = actualPaceSecPerKm(
      history: _liveHistory,
      distanceResolver: widget.distanceResolver,
    );
    actualPace ??= fallbackActualPaceSecPerKm(
      now: now,
      raceStart: _raceStartDateTime(),
      currentDistanceM: _liveDistanceM,
    );
    final eta = estimatedArrival(
      now: now,
      remainingM: remaining,
      paceSecPerKm: actualPace,
    );
    final status = _liveStatus(now);

    final planDiff = target.planAt?.difference(now);
    final limitDiff = target.limitAt?.difference(now);
    final planExpired = planDiff != null && planDiff.isNegative;
    final limitExpired = limitDiff != null && limitDiff.isNegative;
    String paceText(int? pace) =>
        pace == null || pace < 0 ? '—' : formatPace(pace);

    final badge = _liveBadge(marker);

    return LiveLocationPanelData(
      targetLabel: _liveTargetLabel(marker),
      targetBadgeText: badge.$1,
      targetBadgeIcon: badge.$2,
      targetIndex: index,
      options: [
        for (final checkpoint in checkpoints)
          _liveTargetLabel(checkpoint.marker),
      ],
      autoMode: _manualLiveMarkerKey == null,
      raceDayLabel:
          '${AppStrings.trackMapLiveRaceDay} '
          '${raceDayNumber(_raceStartDateTime(), now)}',
      trackRemaining: formatLiveDistance(
        remaining == null ? null : math.max(0, remaining),
      ),
      directRemaining: formatLiveDistance(
        directDistanceM(target, _livePosition?.point),
      ),
      planClock: formatClockMinutes(marker.planClockMinutes),
      planElapsed: marker.planMinutes == null
          ? '—'
          : _formatElapsed(marker.planMinutes!),
      limitClock: formatClockMinutes(marker.limitClockMinutes),
      limitElapsed: marker.limitMinutes == null
          ? '—'
          : _formatElapsed(marker.limitMinutes!),
      planPace: paceText(planPace),
      limitPace: paceText(limitPace),
      planCountdown: formatCountdown(planDiff),
      limitCountdown: formatCountdown(limitDiff),
      planExpired: planExpired,
      limitExpired: limitExpired,
      actualPace: formatPace(actualPace),
      eta: formatArrivalClock(eta, relativeTo: now),
      gpsStatus: status.$1,
      gpsWarning: status.$2,
      hasData: true,
    );
  }

  /// Значок цели в свёрнутой панели: как на карте — номер ПП, `С`/`Ф`, а для
  /// совпадающих старта и финиша — флаг.
  (String?, IconData?) _liveBadge(TrackMapMarker marker) {
    final primary = _primaryTrack;
    TrackMapMarker? start;
    TrackMapMarker? finish;
    if (primary != null) {
      for (final candidate in primary.markers) {
        if (candidate.kind == TrackMapMarkerKind.start && start == null) {
          start = candidate;
        }
        if (candidate.kind == TrackMapMarkerKind.finish && finish == null) {
          finish = candidate;
        }
      }
    }
    final merged =
        start != null &&
        finish != null &&
        _distanceMeters(start.point, finish.point) <= _startFinishMergeMeters;
    if (merged &&
        (marker.kind == TrackMapMarkerKind.start ||
            marker.kind == TrackMapMarkerKind.finish)) {
      return (null, Icons.flag);
    }
    return (liveBadgeText(marker), null);
  }

  String _liveTargetLabel(TrackMapMarker marker) {
    if (marker.kind == TrackMapMarkerKind.start) {
      return AppStrings.paceTrackStartLabel;
    }
    if (marker.kind == TrackMapMarkerKind.finish) {
      return AppStrings.paceTrackFinishLabel;
    }
    final label = marker.label.trim();
    final number = marker.number;
    if (number == null) return label;
    final prefix = 'ПП $number';
    if (label.isEmpty || label == prefix) return prefix;
    return '$prefix · $label';
  }

  (String, bool) _liveStatus(DateTime now) {
    final position = _livePosition;
    if (position == null) {
      return (AppStrings.trackMapLiveWaiting, false);
    }
    final age = now.difference(position.time).inSeconds;
    if (age > 60) return (AppStrings.trackMapLiveStale, true);

    final offTrack = _liveOffTrackM;
    if (offTrack != null && offTrack > 250) {
      return (
        '${AppStrings.trackMapLiveOffTrack} ${formatLiveDistance(offTrack)}',
        true,
      );
    }

    final accuracy = position.accuracyM;
    if (accuracy == null) return ('GPS', false);
    final rounded = accuracy.round();
    if (accuracy > 50) return (AppStrings.trackMapLiveBad, true);
    return ('±$rounded м', false);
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
    WidgetsBinding.instance.removeObserver(this);
    _liveStaleTimer?.cancel();
    unawaited(_liveSubscription?.cancel());
    _persistLiveHistory(force: true);
    _liveStore.dispose();
    _liveHistoryStore.dispose();
    _liveModel.dispose();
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
        // Слои знаковых мест включаем сразу: иначе их маркеры не видны.
        _selectedTrackIds.addAll([
          for (final track in colored)
            if (track.isWaypointLayer) track.id,
        ]);
        _loadingTracks = false;
      });
      _invalidateLayers();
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
    // Слои точек не дистанции: их нулевая длина не должна сдвигать шкалу.
    final ranked = [
      for (final track in others)
        if (!track.isWaypointLayer) track,
    ];
    final lengths = <double>[
      primary.lengthM,
      for (final track in ranked) track.lengthM,
    ];
    final colors = trackColorsByLength(lengths);
    _primaryColorValue = colors.isEmpty ? null : colors.first;
    return [
      for (final track in others)
        if (track.isWaypointLayer)
          track.copyWith(colorValue: Colors.grey.shade400.toARGB32())
        else
          track.copyWith(
            colorValue: colors.length > ranked.indexOf(track) + 1
                ? colors[ranked.indexOf(track) + 1]
                : track.colorValue,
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
    final tour = widget.tourMode;
    // В туре сохранение — демонстрация шага. Даже если кэш или тайлы ещё не
    // готовы, сценарий не должен застрять: показываем результат и идём дальше.
    if (!tour) {
      if (cache == null || !cache.isSupported) {
        _showMessage(AppStrings.trackMapCacheUnavailable);
        return;
      }
      if (!_basemap.hasTiles) {
        _showMessage(AppStrings.trackMapSaveNeedsBasemap);
        return;
      }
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

    final previous = await cache?.loadPinnedRegion();
    if (!mounted) return;
    if (previous != null && !tour) {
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

    await cache?.savePinnedRegion(region);
    await cache?.prune();
    unawaited(_recordTilePrune());
    if (!mounted) return;
    _showMessage(AppStrings.trackMapSaved, highlight: tour);
    if (tour) widget.onTourSaved?.call();
  }

  void _showMessage(String message, {bool highlight = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: highlight
            ? TourAnchor(id: 'track-map-saved', child: Text(message))
            : Text(message),
      ),
    );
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
      _rulerActive = false;
      _rulerStart = null;
      _rulerEnd = null;
      _rulerDistanceM = null;
      _rulerLine = const <LatLng>[];
      _pointInfo = null;
      _pointInfoPoint = null;
      _pendingKind = result.kind;
      _pendingComment = result.comment;
      _sectionStart = null;
      _sectionStartM = null;
    });
    _invalidateLayers();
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
    final onPicked = widget.onPointPicked;
    if (onPicked != null && !_rulerActive && _pendingKind == null) {
      onPicked(widget.snapResolver?.call(point) ?? point);
      return;
    }
    if (_rulerActive) {
      _handleRulerTap(point);
      return;
    }
    final kind = _pendingKind;
    if (kind == null) {
      final info = widget.pointInfoResolver?.call(point);
      final snapped = widget.snapResolver?.call(point) ?? point;
      setState(() {
        _pointInfo = info;
        _pointInfoPoint = info == null ? null : snapped;
      });
      _invalidateLayers(markers: true);
      return;
    }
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
      _invalidateLayers();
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
    _invalidateLayers();
    _notifyMarksChanged();
    _showMessage(AppStrings.trackMapMarkSectionAdded);
  }

  // Линейка.

  void _toggleRuler() {
    setState(() {
      _rulerActive = !_rulerActive;
      _rulerStart = null;
      _rulerEnd = null;
      _rulerDistanceM = null;
      _rulerLine = const <LatLng>[];
      _pointInfo = null;
      _pointInfoPoint = null;
      if (_rulerActive) _pendingKind = null;
    });
    _invalidateLayers();
  }

  void _clearRuler() {
    setState(() {
      _rulerStart = null;
      _rulerEnd = null;
      _rulerDistanceM = null;
      _rulerLine = const <LatLng>[];
    });
    _invalidateLayers();
  }

  void _handleRulerTap(LatLng point) {
    final start = _rulerStart;
    if (start == null) {
      setState(() {
        _rulerStart = point;
        _rulerEnd = null;
        _rulerDistanceM = null;
        _rulerLine = const <LatLng>[];
      });
      _invalidateLayers();
      return;
    }

    final snappedStart = widget.snapResolver?.call(start) ?? start;
    final snappedEnd = widget.snapResolver?.call(point) ?? point;
    final offStart = haversineMeters(
      start.latitude,
      start.longitude,
      snappedStart.latitude,
      snappedStart.longitude,
    );
    final offEnd = haversineMeters(
      point.latitude,
      point.longitude,
      snappedEnd.latitude,
      snappedEnd.longitude,
    );
    final alongTrack =
        offStart <= _rulerOnTrackMeters &&
        offEnd <= _rulerOnTrackMeters &&
        widget.distanceResolver != null;

    late final double distance;
    late final List<LatLng> line;
    if (alongTrack) {
      final from = widget.distanceResolver!(snappedStart);
      final to = widget.distanceResolver!(snappedEnd);
      distance = (to - from).abs();
      final trackPoints = _primaryWithColor?.pointsBetween(from, to) ?? [];
      line = trackPoints.length >= 2 ? trackPoints : [start, point];
    } else {
      distance = haversineMeters(
        start.latitude,
        start.longitude,
        point.latitude,
        point.longitude,
      );
      line = [start, point];
    }

    setState(() {
      _rulerEnd = point;
      _rulerDistanceM = distance;
      _rulerLine = line;
    });
    _invalidateLayers();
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
    _invalidateLayers();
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
              _invalidateLayers();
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
                    else if (_secondary.every((track) => track.isWaypointLayer))
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(AppStrings.trackMapLayersNoTracks),
                      )
                    else
                      for (final track in _secondary)
                        if (!track.isWaypointLayer)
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
                    if (_secondary.any((track) => track.isWaypointLayer))
                      const _SectionLabel(AppStrings.pacePlacesLayerLabel),
                    for (final layer in _secondary)
                      if (layer.isWaypointLayer)
                        CheckboxListTile(
                          key: ValueKey('track-map-place-${layer.id}'),
                          value: _selectedTrackIds.contains(layer.id),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          secondary: const Icon(Icons.place_outlined),
                          title: Text(layer.label),
                          onChanged: (value) {
                            refresh(() {
                              if (value ?? false) {
                                _selectedTrackIds.add(layer.id);
                              } else {
                                _selectedTrackIds.remove(layer.id);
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
    final livePanel = _liveEnabled && _liveExpanded;
    final panelWidth = !_liveEnabled ? 52 : (_liveExpanded ? 300 : 240);
    final hintTop = padding.top + (landscape ? 8 : (livePanel ? 232 : 72));
    final hintLeft = padding.left + (landscape ? panelWidth + 16 : 12);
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
              top: hintTop,
              left: hintLeft,
              right: padding.right + 12,
              child: _buildAddMarkHint(),
            ),
          if (_rulerActive && _rulerStart == null)
            Positioned(
              top: hintTop,
              left: hintLeft,
              right: padding.right + 12,
              child: _buildRulerHint(),
            ),
          if (widget.onPointPicked != null)
            Positioned(
              top: hintTop,
              left: hintLeft,
              right: padding.right + 12,
              child: _buildPickPointHint(),
            ),
          if (_pointInfo != null)
            Positioned(
              left: padding.left + (landscape ? panelWidth + 16 : 56),
              right: padding.right + 12,
              bottom: padding.bottom + 8,
              child: _buildPointInfoPanel(),
            ),
          if (widget.onPointPicked == null)
            Positioned(
              left: padding.left + (landscape ? panelWidth + 16 : 12),
              bottom: padding.bottom + (landscape ? 12 : 56),
              child: _rulerButton(),
            ),
          if (landscape && _pointInfo == null)
            // В горизонтальном режиме легенда живёт справа, чтобы не
            // налезать на боковую панель.
            Positioned(
              right: padding.right + 12,
              bottom: padding.bottom + 12,
              child: _buildProjectionLegend(),
            )
          else if (_pointInfo == null)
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
        PolylineLayer(polylines: _staticPolylines(primary, secondary)),
        ListenableBuilder(
          listenable: _liveModel,
          builder: (context, _) {
            final line = _liveTargetPolyline();
            return PolylineLayer(
              polylines: line == null ? const <Polyline>[] : [line],
            );
          },
        ),
        ListenableBuilder(
          listenable: _liveModel,
          builder: (context, _) => _buildAccuracyCircle(),
        ),
        MarkerLayer(markers: _staticMarkers()),
        ListenableBuilder(
          listenable: _liveModel,
          builder: (context, _) {
            if (_livePosition == null) return const SizedBox.shrink();
            return MarkerLayer(markers: [_livePositionMarker()]);
          },
        ),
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

  /// Сбрасывает кэш статических слоёв. Вызывается только при изменениях,
  /// которые действительно меняют линии или метки, а не на каждое измерение.
  void _invalidateLayers({bool polylines = true, bool markers = true}) {
    if (polylines) _polylinesCache = null;
    if (markers) _markersCache = null;
  }

  /// Статические линии трека, меток и линейки. Пока их состав не менялся,
  /// список не пересобирается: GPS-измерения не сбрасывают кэш проекции
  /// `flutter_map`.
  List<Polyline> _staticPolylines(
    TrackMapTrack? primary,
    List<TrackMapTrack> secondary,
  ) {
    final cached = _polylinesCache;
    if (cached != null) return cached;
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
      if (_rulerLine.length >= 2 && _rulerDistanceM != null)
        Polyline(
          points: _rulerLine,
          strokeWidth: 3,
          color: _rulerColor.withValues(alpha: 0.9),
        ),
    ];
    return _polylinesCache = List<Polyline>.unmodifiable(polylines);
  }

  /// Прямая от текущей позиции до целевого ПП: тонкая пунктирная линия.
  /// Живёт отдельно от статических слоёв и обновляется на каждое измерение.
  Polyline? _liveTargetPolyline() {
    final position = _livePosition;
    final target = _liveTargetMarker();
    if (position == null || target == null) return null;
    return Polyline(
      points: [position.point, target.point],
      strokeWidth: 2,
      color: AppColors.accent.withValues(alpha: 0.9),
      pattern: StrokePattern.dashed(segments: [8, 8]),
    );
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

  Widget _buildAccuracyCircle() {
    final position = _livePosition;
    final accuracy = position?.accuracyM;
    if (position == null || accuracy == null || !accuracy.isFinite) {
      return const SizedBox.shrink();
    }
    return CircleLayer(
      circles: [
        CircleMarker(
          point: position.point,
          radius: accuracy.clamp(5, 500),
          useRadiusInMeter: true,
          color: Colors.lightBlue.withValues(alpha: 0.12),
          borderColor: Colors.lightBlue.withValues(alpha: 0.45),
          borderStrokeWidth: 1,
        ),
      ],
    );
  }

  /// Статические маркеры: ПП, второстепенные точки, ручные метки, линейка.
  /// Live-точка рисуется отдельным слоем и сюда не попадает.
  List<Marker> _staticMarkers() {
    final cached = _markersCache;
    if (cached != null) return cached;
    final markers = <Marker>[];
    final primary = _primaryWithColor;
    final groups = primary == null
        ? const <_CheckpointGroup>[]
        : _markerGroups(primary.markers);
    final target = _liveTargetMarker();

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
            isTarget: target != null && identical(group.anchor, target),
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
        if (marker.kind == TrackMapMarkerKind.waypoint) {
          // Author waypoints of regular tracks stay hidden on secondary
          // lines; separate place layers exist to show their names.
          if (!track.isWaypointLayer) continue;
          markers.add(_waypointLayerMarker(track, marker));
          continue;
        }
        if (hiddenSecondary.contains(_secondaryMarkerKey(track, marker))) {
          continue;
        }
        markers.add(_secondaryMarker(track, marker));
      }
    }
    final selectedPoint = _pointInfoPoint;
    if (selectedPoint != null) {
      markers.add(
        Marker(
          point: selectedPoint,
          width: 16,
          height: 16,
          child: Container(
            key: const ValueKey('track-map-point-marker'),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent.withValues(alpha: 0.85),
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      );
    }
    markers.addAll(_manualMarkers());
    if (_rulerEnd != null && _rulerDistanceM != null) {
      markers.addAll(_rulerMarkers());
    }
    return _markersCache = List<Marker>.unmodifiable(markers);
  }

  /// Подпись линейки и крестик у её конца для сброса.
  List<Marker> _rulerMarkers() {
    final midpoint = _rulerLine.isEmpty
        ? _rulerEnd!
        : _rulerLine[(_rulerLine.length - 1) ~/ 2];
    final text = formatLiveDistance(_rulerDistanceM);
    return [
      Marker(
        point: midpoint,
        width: 140,
        height: 26,
        child: Center(
          child: Material(
            color: AppColors.surface.withValues(alpha: 0.9),
            borderRadius: const BorderRadius.all(Radius.circular(6)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                text,
                key: const ValueKey('track-map-ruler-distance'),
                style: const TextStyle(fontSize: 11, color: Colors.white),
              ),
            ),
          ),
        ),
      ),
      Marker(
        point: _rulerEnd!,
        width: 28,
        height: 28,
        child: IconButton(
          key: const ValueKey('track-map-ruler-clear'),
          icon: const Icon(Icons.close, size: 18),
          color: AppColors.danger,
          tooltip: AppStrings.cancel,
          onPressed: _clearRuler,
        ),
      ),
    ];
  }

  Marker _livePositionMarker() {
    final position = _livePosition!;
    return Marker(
      key: const ValueKey('track-map-live-position'),
      point: position.point,
      width: 30,
      height: 30,
      child: Semantics(
        label: AppStrings.trackMapLiveMe,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.lightBlue,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [
              BoxShadow(color: Colors.black54, blurRadius: 6, spreadRadius: 1),
            ],
          ),
          child: const Center(
            child: SizedBox(
              width: 7,
              height: 7,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
    _CaptionPlacement placement, {
    bool isTarget = false,
  }) {
    final markers = <Marker>[_primaryBadge(group, color, isTarget: isTarget)];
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
  Marker _primaryBadge(
    _CheckpointGroup group,
    Color color, {
    bool isTarget = false,
  }) {
    final outline = isTarget ? AppColors.warning : color;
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
              border: Border.all(color: outline, width: isTarget ? 3.5 : 2),
              boxShadow: isTarget
                  ? [
                      BoxShadow(
                        color: AppColors.warning.withValues(alpha: 0.55),
                        blurRadius: 8,
                        spreadRadius: 2,
                      ),
                    ]
                  : null,
            ),
            child: SizedBox(
              width: 26,
              height: 26,
              child: Center(child: _badgeContent(group, outline)),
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
    final windKmh = _groupWindKmh(group);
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
      width: 340,
      height: 190,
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
              constraints: const BoxConstraints(maxWidth: 300),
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
                          child: Text.rich(
                            windHighlightSpan(
                              detail,
                              windKmh,
                              const TextStyle(
                                fontSize: 10,
                                color: Colors.white70,
                                height: 1.2,
                              ),
                            ),
                            key: ValueKey(
                              'track-map-marker-detail-${group.stateKey}',
                            ),
                            maxLines: group.merged ? 8 : 5,
                            overflow: TextOverflow.ellipsis,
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
      math.min(300.0, math.max(titleWidth, detailWidth)),
    );
    final height = detail == null ? 22.0 : 80.0;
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
    _invalidateLayers(markers: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _captionLayoutScheduled = false;
      if (mounted) setState(() {});
    });
  }

  void _onMapPositionChanged(MapCamera camera, bool hasGesture) {
    // Жест пользователя отключает слежение: карта не должна «вырываться»
    // из-под пальца при следующем измерении.
    if (hasGesture) _liveFollow = false;
    final last = _captionZoom;
    if (last != null && (camera.zoom - last).abs() < 0.05) return;
    _captionZoom = camera.zoom;
    _scheduleCaptionLayout();
  }

  /// Максимальная скорость ветра среди совмещённых маркеров группы.
  double? _groupWindKmh(_CheckpointGroup group) {
    double? result;
    for (final marker in group.markers) {
      final wind = marker.weatherWindKmh;
      if (wind == null) continue;
      result = result == null ? wind : math.max(result, wind);
    }
    return result;
  }

  /// Подсказка метки. Для старта и финиша работают те же данные ПП, что и для
  /// обычного чекпойнта. Если старт и финиш совпадают, подсказка одна: сверху
  /// данные старта, ниже — финиша.
  String? _markerDetail(_CheckpointGroup group) {
    final details = <String>[];
    for (final marker in group.markers) {
      final detail = _singleMarkerDetail(marker);
      if (detail == null) continue;
      if (group.merged) {
        final label = switch (marker.kind) {
          TrackMapMarkerKind.start => AppStrings.paceTrackStartLabel,
          TrackMapMarkerKind.finish => AppStrings.paceTrackFinishLabel,
          _ => marker.label,
        };
        details.add('$label: $detail');
      } else {
        details.add(detail);
      }
    }
    return details.isEmpty ? null : details.join(group.merged ? '\n' : ', ');
  }

  String? _singleMarkerDetail(TrackMapMarker marker) {
    if (marker.kind == TrackMapMarkerKind.waypoint) return null;
    final parts = <String>[];
    if (marker.distanceM != null) {
      parts.add(_formatDistance(marker.distanceM!));
    }
    final limitLabel = AppStrings.trackMapCheckpointLimit.toLowerCase();
    if (marker.limitClockMinutes != null) {
      final elapsed = marker.limitMinutes;
      parts.add(
        '$limitLabel ${formatClockMinutes(marker.limitClockMinutes)}'
        '${elapsed == null ? '' : ' (${_formatElapsed(elapsed)})'}',
      );
    } else if (marker.limitMinutes != null) {
      parts.add('$limitLabel ${_formatElapsed(marker.limitMinutes!)}');
    }
    final planLabel = AppStrings.trackMapCheckpointPlan.toLowerCase();
    if (marker.planClockMinutes != null) {
      final elapsed = marker.planMinutes;
      parts.add(
        '$planLabel ${formatClockMinutes(marker.planClockMinutes)}'
        '${elapsed == null ? '' : ' (${_formatElapsed(elapsed)})'}',
      );
    } else if (marker.planMinutes != null) {
      parts.add('$planLabel ${_formatElapsed(marker.planMinutes!)}');
    }
    if (marker.weather != null) {
      final base = parts.join(', ');
      return base.isEmpty ? marker.weather : '$base\n${marker.weather}';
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
    _invalidateLayers(markers: true);
  }

  /// Маркер знакового места на отдельном слое: иконка и название точки.
  Marker _waypointLayerMarker(TrackMapTrack track, TrackMapMarker marker) {
    final color = Color(track.colorValue);
    final distance = widget.distanceResolver?.call(marker.point);
    final label = distance == null
        ? marker.label
        : formatWaypointLabel(distance, marker.label);
    return Marker(
      point: marker.point,
      width: 200,
      height: 30,
      child: Row(
        key: ValueKey('track-map-waypoint-${track.id}-$label'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.place, size: 15, color: color),
          const SizedBox(width: 2),
          Flexible(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: const BorderRadius.all(Radius.circular(4)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: color),
                ),
              ),
            ),
          ),
        ],
      ),
    );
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
      color: AppColors.surface.withValues(alpha: 0.9),
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _closeButton(),
              _liveButton(),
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
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: _liveEnabled
                ? (_liveExpanded ? _buildLivePanel() : _buildMinimizedPanel())
                : const SizedBox(height: 0),
          ),
        ],
      ),
    );
  }

  /// Вертикальная панель для горизонтального режима.
  ///
  /// В свёрнутом виде — узкая полоса с повёрнутым заголовком. При включённом
  /// сервисе локации расширяется вправо и показывает те же данные, что и
  /// верхняя панель в портрете.
  Widget _buildSideBar() {
    return Material(
      key: const ValueKey('track-map-panel'),
      color: AppColors.surface.withValues(alpha: 0.9),
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.topLeft,
        child: _liveEnabled
            ? SizedBox(
                width: _liveExpanded ? 300 : 240,
                child: _buildExpandedSideBar(),
              )
            : SizedBox(width: 52, child: _buildCollapsedSideBar()),
      ),
    );
  }

  Widget _buildCollapsedSideBar() {
    return Column(
      children: [
        _closeButton(),
        _liveButton(),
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
    );
  }

  Widget _buildExpandedSideBar() {
    return Column(
      children: [
        Row(
          children: [
            _closeButton(),
            _liveButton(),
            Expanded(
              child: Text(
                widget.data.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            child: _liveExpanded ? _buildLivePanel() : _buildMinimizedPanel(),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            if (widget.onManualMarksChanged != null) _addMarkButton(),
            _layersButton(),
            _saveButton(),
          ],
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _buildLivePanel() {
    return ListenableBuilder(
      listenable: _liveModel,
      builder: (context, _) {
        final data = _buildLivePanelData();
        final previous = data.hasData
            ? _livePreviousIndex(data.targetIndex)
            : null;
        final next = data.hasData ? _liveNextIndex(data.targetIndex) : null;
        return LiveLocationPanel(
          data: data,
          onSelect: _selectLiveTarget,
          onPrevious: previous == null
              ? null
              : () => _selectLiveTarget(previous),
          onNext: next == null ? null : () => _selectLiveTarget(next),
          onAuto: _selectLiveAuto,
          onRecenter: _fitLiveToTarget,
          onMinimize: () => setState(() => _liveExpanded = false),
        );
      },
    );
  }

  Widget _buildMinimizedPanel() {
    return ListenableBuilder(
      listenable: _liveModel,
      builder: (context, _) {
        return LiveLocationMinimizedPanel(
          data: _buildLivePanelData(),
          onExpand: () => setState(() => _liveExpanded = true),
        );
      },
    );
  }

  Widget _liveButton() {
    if (!_positionSource.isSupported) return const SizedBox.shrink();
    if (_liveStarting) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return IconButton(
      key: const ValueKey('track-map-live-toggle'),
      tooltip: AppStrings.trackMapLive,
      icon: Icon(
        _liveEnabled ? Icons.pause_circle_filled : Icons.play_circle_outline,
      ),
      color: _liveEnabled ? AppColors.accent : null,
      onPressed: _toggleLive,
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

  Widget _rulerButton() {
    return IconButton(
      key: const ValueKey('track-map-ruler'),
      tooltip: AppStrings.trackMapRuler,
      icon: Icon(_rulerActive ? Icons.straighten : Icons.straighten_outlined),
      color: _rulerActive ? AppColors.accent : null,
      onPressed: _toggleRuler,
    );
  }

  Widget _buildRulerHint() {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.straighten, size: 20, color: AppColors.accent),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                AppStrings.trackMapRulerHint,
                style: TextStyle(fontSize: 13),
              ),
            ),
            TextButton(
              key: const ValueKey('track-map-ruler-cancel'),
              onPressed: _toggleRuler,
              child: const Text(AppStrings.cancel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPointInfoPanel() {
    final info = _pointInfo!;
    return Material(
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.place_outlined,
                  size: 16,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 6),
                Text(
                  '${info.km.toStringAsFixed(2)} км',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                  key: const ValueKey('track-map-point-km'),
                ),
                const Spacer(),
                IconButton(
                  key: const ValueKey('track-map-point-close'),
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    setState(() {
                      _pointInfo = null;
                      _pointInfoPoint = null;
                    });
                    _invalidateLayers(markers: true);
                  },
                ),
              ],
            ),
            if (info.nextCheckpoint != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${AppStrings.trackMapPointNext}: ${info.nextCheckpoint}',
                  key: const ValueKey('track-map-point-next'),
                ),
              ),
            for (final row in info.rows)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '${row.label}: '),
                      windHighlightSpan(row.value, row.windKmh, null),
                    ],
                  ),
                  key: ValueKey('track-map-point-${row.label}'),
                ),
              ),
          ],
        ),
      ),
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
    return TourAnchor(
      id: 'track-map-save',
      child: IconButton(
        key: const ValueKey('track-map-save'),
        tooltip: AppStrings.trackMapSave,
        icon: const Icon(Icons.download_for_offline_outlined),
        onPressed: _saveRegion,
      ),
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

  /// Подсказка режима выбора точки для сравнения погоды.
  Widget _buildPickPointHint() {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.touch_app_outlined, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                AppStrings.weatherComparisonMapHint,
                style: TextStyle(fontSize: 13),
              ),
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

/// Живое состояние карты: точка, километраж и отметка устаревания.
///
/// Вынесено в отдельный [ChangeNotifier], чтобы GPS-измерения перерисовывали
/// только live-слой и панель, а не всю карту со статическими треками.
class _LiveLocationModel extends ChangeNotifier {
  void notify() => notifyListeners();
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

/// Открывает карту в режиме выбора одной точки.
///
/// Возвращает координату, притянутую к треку, или `null`, если пользователь
/// закрыл карту без выбора.
Future<LatLng?> showTrackPointPicker(
  BuildContext context, {
  required TrackMapData data,
  LatLng Function(LatLng point)? snapResolver,
}) {
  return Navigator.of(context, rootNavigator: true).push<LatLng>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (routeContext) => TrackMapScreen(
        data: data,
        snapResolver: snapResolver,
        onPointPicked: (point) => Navigator.pop(routeContext, point),
      ),
    ),
  );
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
  TrackMapPointInfo? Function(LatLng point)? pointInfoResolver,
  DateTime? raceStart,
  LivePositionSource? positionSource,
  DateTime Function()? now,
  bool tourMode = false,
  VoidCallback? onTourSaved,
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
        pointInfoResolver: pointInfoResolver,
        raceStart: raceStart,
        positionSource: positionSource,
        now: now,
        tourMode: tourMode,
        onTourSaved: onTourSaved,
      ),
    ),
  );
}
