import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import '../gpx/gpx_import.dart' show formatWaypointLabel;
import '../gpx/gpx_parser.dart' show haversineMeters;
import '../pace/weather_wind_style.dart';
import '../race_live/race_live_controller.dart';
import '../race_live/race_live_map_window.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_controller.dart';
import 'live_checkpoint.dart';
import 'live_history_store.dart';
import 'live_location_panel.dart';
import 'live_location_store.dart';
import 'live_position_source.dart';
import 'live_start_zone_monitor.dart';
import 'main_track_style.dart';
import 'manual_coverage_mark.dart';
import 'map_basemap.dart';
import 'map_tile_cache.dart';
import 'sos_message.dart';
import 'track_color_scale.dart';
import 'track_map_data.dart';

part 'track_map_live_part.dart';
part 'track_map_race_live_part.dart';
part 'track_map_layers_part.dart';
part 'track_map_interaction_part.dart';
part 'track_map_markers_part.dart';
part 'track_map_panels_part.dart';
part 'track_map_sos_part.dart';

/// Подмена файлового кэша карты в тестах.
///
/// В виджетных тестах `path_provider` недоступен, и создание настоящего
/// кэша зависает до конца виртуального времени. Тест подставляет пустой
/// менеджер, чтобы экран карты успел построиться.
MapTileCacheManager? debugMapTileCacheOverride;

/// Запуск внешнего приложения для SOS-сообщения (SMS).
typedef SosUriLauncher = Future<bool> Function(Uri uri);

/// Открытие системного меню «Поделиться» для SOS-сообщения.
typedef SosTextSharer = Future<bool> Function(String text);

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
    this.startZoneMonitor,
    this.now,
    this.sosUriLauncher,
    this.sosTextSharer,
    this.tourMode = false,
    this.onTourSaved,
    this.raceLiveController,
    this.raceLiveEventName,
    this.raceLiveDistanceName,
    this.raceLiveFinishKm,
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

  /// Тестовая подмена системной геозоны старта. `null` — платформенный канал.
  final LiveStartZoneMonitor? startZoneMonitor;

  /// Тестовые часы: позволяют проверять пейсы и просроченные лимиты.
  final DateTime Function()? now;

  /// Тестовая подмена запуска SMS. `null` — `url_launcher`.
  final SosUriLauncher? sosUriLauncher;

  /// Тестовая подмена системного «Поделиться». `null` — `share_plus`.
  final SosTextSharer? sosTextSharer;

  /// Обучающий тур: сохранение района не спрашивает подтверждение, а экран
  /// сам подписывает «Далее» на кнопку сохранения.
  final bool tourMode;

  /// Тур: район сохранён (или попытка завершилась сообщением).
  final VoidCallback? onTourSaved;

  /// Готовый контроллер онлайн-результатов (для тестов и внешнего запуска).
  final RaceLiveController? raceLiveController;

  /// Мероприятие и дистанция для сохранённой привязки RaceResult на карте.
  final String? raceLiveEventName;
  final String? raceLiveDistanceName;
  final double? raceLiveFinishKm;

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

  /// Максимальная погрешность точки, которой можно зафиксировать старт.
  static const double _liveAnchorAccuracyM = 50;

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
  late final LiveStartZoneMonitor _startZoneMonitor =
      widget.startZoneMonitor ?? const PlatformLiveStartZoneMonitor();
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

  /// Зафиксированный старт гонки. `null` — ждём выхода из стартовой зоны.
  LiveStartAnchor? _liveStartAnchor;

  /// Выбранный при включении радиус стартовой зоны, м.
  double? _liveStartZoneRadiusM;

  /// Пользователь находился внутри стартовой зоны в текущей сессии.
  bool _liveStartZoneInside = false;

  /// Фоновая геозона старта уже зарегистрирована.
  bool _liveStartZoneMonitorStarted = false;

  /// Раскрыта ли панель локации. Сворачивание не выключает сам сервис.
  bool _liveExpanded = true;
  int? _liveTargetIndex;

  /// Окно онлайн-результатов RaceResult поверх карты в live-режиме.
  RaceLiveController? _raceLive;
  bool _ownsRaceLive = false;
  bool _raceLiveExpanded = true;

  /// Кэш статических слоёв: пока трек, слои и подписи не менялись, GPS его
  /// не пересобирает.
  List<Polyline>? _polylinesCache;
  List<Marker>? _markersCache;

  /// Ручной выбор чекпойнта. `null` — авто-режим.
  String? _manualLiveMarkerKey;

  DateTime _now() => (widget.now ?? DateTime.now)();

  /// Обёртка над защищённым `setState` для part-файлов.
  void _rebuild(VoidCallback fn) => setState(fn);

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

  /// Идёт запрос координат для SOS-кнопки.
  bool _sosLoading = false;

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
    unawaited(_initRaceLiveResults());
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
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _liveStaleTimer?.cancel();
    unawaited(_liveSubscription?.cancel());
    _persistLiveHistory(force: true);
    _disposeRaceLiveResults();
    _liveStore.dispose();
    _liveHistoryStore.dispose();
    _liveModel.dispose();
    for (final provider in _providers) {
      provider.dispose();
    }
    _mapController.dispose();
    super.dispose();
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
    final showStartZoneHint =
        _liveEnabled &&
        _liveStartAnchor == null &&
        _liveStartPoint != null &&
        _pendingKind == null &&
        !(_rulerActive && _rulerStart == null) &&
        widget.onPointPicked == null;
    final hintTop =
        padding.top +
        (landscape ? 8 : (livePanel ? (showStartZoneHint ? 272 : 250) : 72));
    final hintLeft = padding.left + (landscape ? panelWidth + 16 : 12);
    final controlsLeft = padding.left + (landscape ? panelWidth + 16 : 12);
    // Подпись провайдера карты (`SimpleAttributionLayer`) занимает около
    // 26 px у нижней кромки. Легенду и нижние кнопки поднимаем над ней с
    // небольшим зазором, чтобы они не перекрывались.
    final legendBottom = padding.bottom + (_basemap.hasTiles ? 34.0 : 12.0);
    final showLegend = _pointInfo == null && _display != MainTrackDisplay.color;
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
          if (showStartZoneHint)
            Positioned(
              top: hintTop,
              left: hintLeft,
              right: padding.right + 12,
              child: _buildLiveStartZoneHint(),
            ),
          if (_pointInfo != null)
            Positioned(
              // Слева оставляем место колонке кнопок линейки и SOS.
              left: controlsLeft + 56,
              right: padding.right + 12,
              bottom: padding.bottom + 8,
              child: _buildPointInfoPanel(),
            ),
          if (showLegend && landscape)
            // В горизонтальном режиме легенда живёт справа, чтобы не
            // налезать на боковую панель. Поднята над подписью провайдера
            // карты, которая прижата к правому нижнему углу.
            Positioned(
              right: padding.right + 12,
              bottom: legendBottom,
              child: _buildProjectionLegend(),
            )
          else if (showLegend)
            // В портретном режиме легенда слева, поэтому кнопки линейки и
            // SOS ставим над ней одной колонкой — так они не перекрываются
            // при любой высоте легенды.
            Positioned(
              left: padding.left + 12,
              bottom: legendBottom,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.onPointPicked == null) ...[
                    _buildBottomControls(),
                    const SizedBox(height: 8),
                  ],
                  _buildProjectionLegend(),
                ],
              ),
            ),
          if (widget.onPointPicked == null && (landscape || !showLegend))
            Positioned(
              left: controlsLeft,
              bottom: legendBottom,
              child: _buildBottomControls(),
            ),
          if (_liveEnabled &&
              _raceLive != null &&
              _pointInfo == null &&
              widget.onPointPicked == null)
            Positioned(
              right: padding.right + 8,
              bottom: legendBottom + 8,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: _raceLiveWindowMaxWidth(context, landscape),
                ),
                child: RaceLiveMapWindow(
                  controller: _raceLive!,
                  expanded: _raceLiveExpanded,
                  onToggle: () =>
                      _rebuild(() => _raceLiveExpanded = !_raceLiveExpanded),
                ),
              ),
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
        if (_showLiveStartZone) _buildLiveStartZoneCircle(),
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
          SimpleAttributionLayer(
            builder: (context) => Text(_basemap.attribution),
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
  LiveStartZoneMonitor? startZoneMonitor,
  DateTime Function()? now,
  bool tourMode = false,
  VoidCallback? onTourSaved,
  RaceLiveController? raceLiveController,
  String? raceLiveEventName,
  String? raceLiveDistanceName,
  double? raceLiveFinishKm,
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
        startZoneMonitor: startZoneMonitor,
        now: now,
        tourMode: tourMode,
        onTourSaved: onTourSaved,
        raceLiveController: raceLiveController,
        raceLiveEventName: raceLiveEventName,
        raceLiveDistanceName: raceLiveDistanceName,
        raceLiveFinishKm: raceLiveFinishKm,
      ),
    ),
  );
}
