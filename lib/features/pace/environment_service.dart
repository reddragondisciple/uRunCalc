/// Сборка окружения: OSM + погода + множители.
///
/// Сервис не знает о Flutter: провайдеры можно подменить в тестах, а результат
/// [EnvironmentData] уже готов для плана и графика.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/cancellable_http_client.dart';
import '../gpx/parsed_track.dart';
import 'cog_tile_reader.dart';
import 'copernicus_lc100_provider.dart';
import 'environment_data.dart';
import 'environment_disk_cache.dart';
import 'environment_factors.dart';
import 'environment_sampling.dart';
import 'ice_estimate.dart';
import 'ice_provider.dart';
import 'factor_profile.dart';
import 'io_lulc_provider.dart';
import 'jrc_water_provider.dart';
import 'met_no_provider.dart';
import 'meteoblue_provider.dart';
import 'nasa_power_provider.dart';
import 'osm_provider.dart';
import 'raster_comparison.dart';
import 'raster_coverage.dart';
import 'raster_sources.dart';
import 'start_time_zone_resolver.dart';
import 'weather_fallback_provider.dart';
import 'weather_provider.dart';
import 'weather_settings_store.dart';
import 'weather_supplement_provider.dart';
import 'worldcover_provider.dart';

/// Короткое описание сетевой ошибки для предупреждения и logcat.
///
/// Полный стек в SnackBar не нужен: важны тип ошибки и начало сообщения.
/// Лимит достаточен, чтобы показать `reason` от Open-Meteo целиком.
String environmentErrorReason(Object error) {
  final text = error.toString().replaceAll('\n', ' ');
  final reason = text.length > 160 ? '${text.substring(0, 160)}…' : text;
  debugPrint('uRunCalc environment: $reason');
  return reason;
}

/// Считает покрытие, погоду, снег и итоговые множители для трека.
class EnvironmentService {
  EnvironmentService({
    OsmProvider? osm,
    WeatherProvider? weather,
    this._visualCrossing,
    this._metNorway,
    this._meteoblue,
    RasterCoverageProvider? raster,
    Map<SurfaceRasterSource, RasterCoverageProvider>? rasterProviders,
    this._water,
    this._ice,
    EnvironmentDiskCache? diskCache,
    this.httpClient,
    this.timeZoneResolver,
  }) : _osm =
           osm ??
           FallbackOsmProvider(
             primary: OverpassOsmProvider(),
             fallback: OsmApiProvider(),
           ),
       _weather =
           weather ??
           FallbackWeatherProvider(
             primary: OpenMeteoProvider(),
             fallback: NasaPowerProvider(),
           ),
       _raster = raster ?? const NoopRasterCoverageProvider(),
       _rasterProviders = rasterProviders ?? const {},
       _diskCache = diskCache ?? const NoopEnvironmentDiskCache();

  /// Сервис с реальными сетевыми источниками для приложения.
  factory EnvironmentService.withDefaultRasters({
    DateTime Function(DateTime utc)? toLocal,
  }) {
    final http = CancellableHttpClient();
    final localize = toLocal ?? (DateTime utc) => utc.toLocal();
    final keyStore = WeatherApiKeyStore();
    final quotaStore = WeatherQuotaStore();
    final meteoblueKeyStore = WeatherApiKeyStore(
      storageKey: WeatherApiKeyStore.meteoblueStorageKey,
    );
    final meteoblueQuotaStore = MeteoblueQuotaStore();
    final openMeteo = FallbackWeatherProvider(
      primary: OpenMeteoProvider(client: http, toLocal: localize),
      fallback: NasaPowerProvider(client: http),
    );
    return EnvironmentService(
      httpClient: http,
      ice: NasaPowerIceProvider(client: http),
      osm: FallbackOsmProvider(
        primary: OverpassOsmProvider(client: http),
        fallback: OsmApiProvider(client: http),
      ),
      weather: openMeteo,
      visualCrossing: FallbackWeatherProvider(
        primary: VisualCrossingProvider(
          apiKeyProvider: keyStore.read,
          quotaSink: quotaStore,
          client: http,
          toLocal: localize,
        ),
        fallback: openMeteo,
        primaryLabel: 'Visual Crossing',
        fallbackLabel: 'Open-Meteo',
        fallbackForForecast: true,
      ),
      metNorway: SupplementedWeatherProvider(
        primary: MetNoProvider(client: http),
        supplement: openMeteo,
        primaryLabel: 'MET Norway (yr.no)',
        supplementLabel: 'Open-Meteo',
      ),
      meteoblue: SupplementedWeatherProvider(
        primary: MeteoblueProvider(
          apiKeyProvider: meteoblueKeyStore.read,
          quotaSink: meteoblueQuotaStore,
          client: http,
        ),
        supplement: openMeteo,
        primaryLabel: 'meteoblue',
        supplementLabel: 'Open-Meteo',
      ),
      rasterProviders: {
        SurfaceRasterSource.worldCover2021: WorldCoverProvider(
          reader: CogWorldCoverTileReader(client: http),
        ),
        SurfaceRasterSource.ioLulc2021: IoLulcProvider(
          reader: CogIoLulcTileReader(reader: CogTileReader(client: http)),
        ),
        SurfaceRasterSource.copernicusLc1002019: CopernicusLc100Provider(
          reader: CogCopernicusLc100TileReader(
            reader: CogTileReader(client: http),
          ),
        ),
      },
      water: JrcWaterProvider(
        reader: CogJrcWaterTileReader(reader: CogTileReader(client: http)),
      ),
      diskCache: createEnvironmentDiskCache(),
      timeZoneResolver: OpenMeteoTimeZoneResolver(client: http),
    );
  }

  /// Общий отменяемый клиент сетевых провайдеров. `null` — провайдеры
  /// используют собственные клиенты (тесты и точечные сервисы).
  final CancellableHttpClient? httpClient;

  /// Определение пояса старта по координатам. `null` — в тестах и точечных
  /// сервисах пояс не запрашивается.
  final StartTimeZoneResolver? timeZoneResolver;

  final OsmProvider _osm;
  final WeatherProvider _weather;

  /// Необязательный источник Visual Crossing. Если он не задан, таблица
  /// продолжает работать на Open-Meteo даже при выбранном Visual Crossing.
  final WeatherProvider? _visualCrossing;

  /// MET Norway (yr.no) с дополнением снега и почвы из Open-Meteo.
  final WeatherProvider? _metNorway;

  /// meteoblue с дополнением снега и почвы из Open-Meteo.
  final WeatherProvider? _meteoblue;

  /// Старый одиночный провайдер: используется тестами и как fallback, если
  /// в карте нет выбранного источника.
  final RasterCoverageProvider _raster;
  final Map<SurfaceRasterSource, RasterCoverageProvider> _rasterProviders;
  final JrcWaterProvider? _water;
  final IceEstimateProvider? _ice;

  /// Сырые ответы OSM и растров переживают перезапуск и смену времени старта.
  final EnvironmentDiskCache _diskCache;

  RasterCoverageProvider _rasterFor(SurfaceRasterSource source) =>
      _rasterProviders[source] ?? _raster;

  /// Сколько вариантов трека/настроек держим в памяти. Этого хватает, чтобы
  /// переключатель источников и кроссовок не дёргал сеть повторно.
  static const int _maxCachedVariants = 8;

  /// OSM не зависит от покрытия и погоды: один и тот же трек переиспользуется
  /// при смене растра, кроссовок и времени старта.
  final Map<String, OsmData> _osmCache = {};

  /// Ключи треков, для которых OSM уже не ответил. Итерации времени прибытия
  /// переиспользуют неудачу, чтобы не ждать сеть по второму кругу.
  final Map<String, String> _osmFailed = {};

  /// Готовые участки покрытия (OSM + растр) по ключу трека и растра.
  /// Переключение источника туда-обратно не пересчитывает покрытие.
  final Map<String, OsmSurfaceResult> _surfaceCache = {};

  /// Погода по сигнатуре запроса. Смена кроссовок не меняет точков погоды,
  /// поэтому повторного запроса к API нет.
  final Map<String, WeatherFetchResult> _weatherCache = {};

  /// Ключ трека/растра, для которого растр уже не ответил.
  String? _rasterFailedKey;
  String? _rasterFailedReason;

  /// Пояс стартовой точки по её координатам и календарной дате.
  ///
  /// Один запрос на старт: результат сохраняется в настройках дистанции.
  Future<StartTimeZoneInfo?> resolveStartTimeZone({
    required double lat,
    required double lon,
    required DateTime localDate,
  }) {
    final resolver = timeZoneResolver;
    if (resolver == null) return Future<StartTimeZoneInfo?>.value(null);
    return resolver.resolve(lat: lat, lon: lon, localDate: localDate);
  }

  /// Прерывает сетевые запросы незавершённого расчёта.
  ///
  /// Результат отменённого расчёта уже не относится к текущему треку; сервис
  /// при этом остаётся рабочим — следующий вызов создаст новый клиент.
  void cancelPending() => httpClient?.cancelPending();

  /// Закрывает HTTP-клиент. После этого сервис использовать нельзя.
  void dispose() => httpClient?.close();

  Future<EnvironmentData> compute({
    required ParsedTrack parsed,
    required EnvironmentSettings settings,
    required FactorProfile profile,
    required double flatPaceSecPerKm,
    double Function(double distanceM)? movingSecAt,

    /// Повторять ли сетевые запросы, которые уже завершились ошибкой для
    /// этого трека. Итерации времени прибытия передают `false`.
    bool retryFailed = true,
  }) async {
    if (!settings.anyEnabled) {
      return EnvironmentData(settings: settings);
    }
    if (parsed.track.length < 2) {
      return EnvironmentData(
        settings: settings,
        warning: 'В треке меньше двух точек',
      );
    }

    final surfacePoints = sampleTrackPoints(parsed);
    var warning = <String>[];

    final startUtc = settings.startUtc;
    final weatherPace = flatPaceSecPerKm > 0 ? flatPaceSecPerKm : 360.0;
    final weatherProvider = _weatherProviderFor(settings);

    // Погода не зависит от OSM: базовые точки берутся из трека сразу.
    // Дополнительные точки у границ покрытия и бродов появятся только после
    // OSM — их запросим вторым пакетом. Пакеты не удорожают квоту Visual
    // Crossing: она считается по точкам, а не по числу запросов.
    var baseWeatherPoints = const <WeatherSamplePoint>[];
    Future<WeatherFetchResult>? baseWeatherFuture;
    if (settings.weatherEnabled && startUtc != null) {
      baseWeatherPoints = selectWeatherPoints(parsed);
      baseWeatherFuture = _fetchWeather(
        queries: _weatherQueries(
          points: baseWeatherPoints,
          startUtc: startUtc,
          pace: weatherPace,
          movingSecAt: movingSecAt,
        ),
        profile: profile,
        source: settings.weatherSource,
        provider: weatherProvider,
        warning: warning,
      );
    }
    final pointsKey = _pointsKey(surfacePoints);
    final needsRaster = settings.surfaceEnabled || settings.shoesEnabled;
    final source = settings.surfaceRaster;
    final rasterKey = needsRaster ? '${source.id}@${source.version}' : 'none';
    final surfaceKey = '$pointsKey|raster:$rasterKey';
    OsmSurfaceResult surfaceResult;
    final cachedSurface = _surfaceCache[surfaceKey];
    if (cachedSurface != null) {
      surfaceResult = cachedSurface;
    } else {
      final osm = await _fetchOsm(
        points: surfacePoints,
        pointsKey: pointsKey,
        warning: warning,
        retryFailed: retryFailed,
      );
      final osmData = osm.data;
      final osmOk = osm.ok;

      var rasterSamples = const <RasterCandidate?>[];
      var rasterOk = true;
      final rasterCacheKey = '$pointsKey|$rasterKey';
      if (needsRaster) {
        // Растровые коды статичны: после перезапуска и смены времени старта
        // берём их с диска, не перечитывая COG по HTTP Range.
        final cachedRaster = await _diskCache.readRaster(rasterCacheKey);
        if (cachedRaster != null) {
          rasterSamples = cachedRaster.candidates;
          _rasterFailedKey = null;
          _rasterFailedReason = null;
        } else if (!retryFailed && _rasterFailedKey == rasterCacheKey) {
          warning.add(_rasterWarning(_rasterFailedReason, source.shortLabel));
          rasterOk = false;
        } else {
          try {
            final rasterResult = await _rasterFor(source)
                .sample(points: surfacePoints);
            rasterSamples = rasterResult.candidates;
            if (rasterResult.warning != null) {
              warning.add(rasterResult.warning!);
              _rasterFailedKey = rasterCacheKey;
              _rasterFailedReason = rasterResult.warning;
              rasterOk = false;
            } else {
              _rasterFailedKey = null;
              _rasterFailedReason = null;
              await _diskCache.writeRaster(rasterCacheKey, rasterResult);
            }
          } catch (error) {
            _rasterFailedKey = rasterCacheKey;
            _rasterFailedReason = environmentErrorReason(error);
            warning.add(_rasterWarning(_rasterFailedReason, source.shortLabel));
            rasterOk = false;
          }
        }
      }

      surfaceResult = buildOsmSurfaceResult(
        points: surfacePoints,
        data: osmData,
        profile: profile,
        rasterSamples: rasterSamples,
      );
      if (osmOk && rasterOk) {
        _remember(_surfaceCache, surfaceKey, surfaceResult);
      }
    }

    var weatherSamples = <WeatherSample>[];
    var hasWeatherBand = false;
    String? weatherSourceLabel;
    WeatherOutlook? weatherOutlook;
    if (settings.weatherEnabled) {
      if (startUtc == null) {
        warning.add('Не задано время старта: погода не загружена');
      } else {
        final points = selectWeatherPoints(
          parsed,
          surfaceRuns: surfaceResult.runs,
          fords: surfaceResult.fords,
        );
        final known = {for (final point in baseWeatherPoints) point.distanceM};
        var extraPoints = [
          for (final point in points)
            if (!known.contains(point.distanceM)) point,
        ];
        // Тарифицируемый провайдер ограничивает точки в одном запросе.
        // Второй пакет не должен выходить за общий лимит: иначе разбиение
        // удвоило бы расход записей Visual Crossing.
        final limit = weatherProvider is WeatherPointLimit
            ? (weatherProvider as WeatherPointLimit).pointLimit
            : null;
        if (limit != null) {
          final room = math.max(0, limit - baseWeatherPoints.length);
          extraPoints = _thinWeatherPoints(extraPoints, room);
        }
        var result = await baseWeatherFuture!;
        if (extraPoints.isNotEmpty) {
          final extraResult = await _fetchWeather(
            queries: _weatherQueries(
              points: extraPoints,
              startUtc: startUtc,
              pace: weatherPace,
              movingSecAt: movingSecAt,
            ),
            profile: profile,
            source: settings.weatherSource,
            provider: weatherProvider,
            warning: warning,
          );
          result = _mergeWeather(result, extraResult);
        }
        weatherSamples = [...result.samples]
          ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
        hasWeatherBand = result.hasWeatherBand;
        weatherOutlook = result.outlook;
        weatherSourceLabel = result.sourceLabel;
      }
    }

    final runs = <SurfaceRun>[];
    final snowEstimates = <SnowEstimate>[];
    final startLocal = settings.startWallLocal ?? startUtc?.toLocal();
    for (final run in surfaceResult.runs) {
      final weather = _nearestWeather(
        weatherSamples,
        (run.startM + run.endM) / 2,
      );
      final wetness = weather == null
          ? Wetness.dry
          : wetnessFromSoil(weather.soilMoistureEff, profile);
      // Вода зимой — это лёд озера, а не грунт. Отдельный тип нужен, чтобы
      // не путать его с льдом на тропе и с озером летом. Ориентируемся на
      // дату гонки, а не на температуру в моменте: в оттепель лёд толщиной
      // 10–15 см не превращается в грунт.
      final isLakeIce =
          run.isWater &&
          (startLocal == null
              ? (weather?.tempC ?? 0) < 0
              : _isIceSeason(startLocal));
      final bogBase = run.isBog
          ? bogFactor(
              kind: run.bogKind ?? 'bog',
              snowDepthM: weather?.snowDepthM ?? 0,
              avgTemp5C: weather?.avgTemp5C ?? 0,
              frozenDays: weather?.frozenDays ?? 0,
              profile: profile,
              groomed: settings.groomedSnow,
            )
          : 1.0;
      // Растровый wetland — низкая уверенность: тянем множитель к 1.00.
      final bogConfidence = run.bogConfidence.clamp(0.0, 1.0).toDouble();
      final bog = run.isBog ? 1 + (bogBase - 1) * bogConfidence : 1.0;

      final effectiveSnow = weather == null
          ? 0.0
          : effectiveSnowDepth(
              snowDepthM: weather.snowDepthM,
              urbanity: run.urbanity,
              roadClass: run.roadClass,
              groomed: settings.groomedSnow,
              profile: profile,
            );
      final excludeWetness =
          weather != null &&
          snowExcludesWetness(
            snowDepthM: effectiveSnow,
            tempC: weather.tempC,
            prevAvgTempC: weather.avgTemp5C,
          );
      final heat = weather == null
          ? 1.0
          : heatFactor(weather.apparentC, profile);
      var snow = weather == null
          ? 1.0
          : snowFactor(
              snowDepthM: weather.snowDepthM,
              tempC: weather.tempC,
              freshSnowCm: weather.snowfallCm,
              urbanity: run.urbanity,
              roadClass: run.roadClass,
              groomed: settings.groomedSnow,
              profile: profile,
              // На льду оттепель с дождём даёт чёрный/мокрый лёд, а не
              // снежную корку: штраф за корку здесь не применяем.
              priorTmaxC: isLakeIce ? 0 : weather.priorTmaxC,
              priorPrecipMm: isLakeIce ? 0 : weather.priorPrecipMm,
            );
      if (weather != null && isLakeIce) {
        snow *= snowOnIceFactor(
          snowDepthM: weather.snowDepthM,
          profile: profile,
        );
      }
      // Когда снег скрывает влажность, мокрая почва не превращает покрытие
      // в грязь: тип остаётся базовым (трава/грунт), а мокрость — сухой.
      final type = isLakeIce
          ? SurfaceType.lakeIce
          : excludeWetness
          ? effectiveSurfaceType(run.type)
          : surfaceAfterMud(
              surface: run.type,
              wetness: wetness,
              tempC: weather?.tempC ?? 0,
            );
      final factorWetness = excludeWetness ? Wetness.dry : wetness;
      final snowOnGround = weather != null && snow > 1.0;
      final shoeSnowCovered =
          snowOnGround &&
          !run.isBog &&
          type != SurfaceType.lakeIce &&
          type != SurfaceType.snowPacked &&
          type != SurfaceType.snowDeep;
      final shoeSurface = shoeSnowCovered
          ? _snowShoeSurface(
              run: run,
              weather: weather,
              settings: settings,
              profile: profile,
            )
          : type;
      final shoe = settings.shoesEnabled
          ? shoeFactor(
              shoe: settings.shoe,
              surface: shoeSurface,
              wetness: factorWetness,
              profile: profile,
              isFord: run.isFord,
            )
          : 1.0;
      final surfacePart = settings.surfaceEnabled
          ? surfaceFactor(
              surface: type,
              wetness: factorWetness,
              profile: profile,
              isBog: run.isBog,
              bogFactor: bog,
              snowDepthM: effectiveSnow,
            )
          : 1.0;
      final weatherPart = settings.weatherEnabled ? heat * snow : 1.0;
      final factor = clampDouble(
        surfacePart * weatherPart * shoe,
        profile.clampMin,
        profile.clampMax,
      );
      final crust = weather == null
          ? 1.0
          : crustFactor(
              snowDepthM: effectiveSnow,
              tempC: weather.tempC,
              priorTmaxC: isLakeIce ? 0 : weather.priorTmaxC,
              priorPrecipMm: isLakeIce ? 0 : weather.priorPrecipMm,
              profile: profile,
            );

      runs.add(
        SurfaceRun(
          startM: run.startM,
          endM: run.endM,
          type: type,
          wetness: wetness,
          confidence: run.confidence,
          isBog: run.isBog,
          bogKind: run.bogKind,
          bogFactor: bog,
          bogConfidence: run.bogConfidence,
          surfaceSource: run.surfaceSource,
          urbanity: run.urbanity,
          roadClass: run.roadClass,
          isFord: run.isFord,
          isWater: run.isWater,
          factor: factor,
          surfaceFactor: surfacePart,
          heatFactor: heat,
          snowFactor: snow,
          shoeFactor: shoe,
          effectiveSnowDepthM: effectiveSnow,
          tempC: weather?.tempC,
          freshSnowCm: weather?.snowfallCm ?? 0,
          crustFactor: crust,
        ),
      );

      if (weather != null && settings.weatherEnabled) {
        snowEstimates.add(
          _snowEstimate(
            run: run,
            weather: weather,
            settings: settings,
            profile: profile,
          ),
        );
      }
    }

    if (weatherSamples.isEmpty && settings.weatherEnabled) {
      hasWeatherBand = false;
    }

    IceEstimate? ice;
    if (_ice != null &&
        settings.weatherEnabled &&
        startLocal != null &&
        _isIceSeason(startLocal)) {
      final waterRun = _longestWaterRun(surfaceResult.runs);
      final point = waterRun == null
          ? null
          : _pointAtDistance(
              surfacePoints,
              (waterRun.startM + waterRun.endM) / 2,
            );
      if (point != null) {
        try {
          ice = await _ice.estimate(
            lat: point.lat,
            lon: point.lon,
            startLocal: startLocal,
          );
        } catch (error) {
          warning.add('Лёд: $error');
        }
      }
    }

    return EnvironmentData(
      settings: settings,
      weather: weatherSamples,
      weatherSourceLabel: weatherSourceLabel,
      surface: runs,
      settlements: surfaceResult.settlements,
      snow: snowEstimates,
      fords: surfaceResult.fords,
      surfaceCoverage: surfaceResult.coverage,
      rasterCoverage: surfaceResult.rasterCoverage,
      hasForecast: hasWeatherBand,
      outlook: weatherOutlook,
      ice: ice,
      updatedAt: DateTime.now().toUtc(),
      // Итерации времени прибытия могут повторить то же предупреждение.
      warning: warning.isEmpty ? null : warning.toSet().join('; '),
    );
  }

  /// Зимний сезон северного полушария: вода может быть подо льдом.
  ///
  /// Без этой проверки летняя гонка через озеро получила бы толщину по
  /// прошлой зиме: архив начинается с 1 октября и не знает, что лёд растаял.
  static bool _isIceSeason(DateTime date) =>
      date.month >= 10 || date.month <= 5;

  static SurfaceRun? _longestWaterRun(List<SurfaceRun> runs) {
    SurfaceRun? best;
    var bestLength = 0.0;
    for (final run in runs) {
      if (!run.isWater) continue;
      final length = run.endM - run.startM;
      if (length > bestLength && length >= 50) {
        best = run;
        bestLength = length;
      }
    }
    return best;
  }

  static TrackSamplePoint? _pointAtDistance(
    List<TrackSamplePoint> points,
    double distanceM,
  ) {
    if (points.isEmpty) return null;
    var best = points.first;
    var bestDelta = (best.distanceM - distanceM).abs();
    for (final point in points) {
      final delta = (point.distanceM - distanceM).abs();
      if (delta < bestDelta) {
        best = point;
        bestDelta = delta;
      }
    }
    return best;
  }

  /// Сравнивает несколько растровых источников на одном треке.
  ///
  /// OSM запрашивается один раз и переиспользуется; вода JRC — отдельный
  /// слой, в расчёт темпа не попадает. Экран сравнения вызывает этот метод
  /// и показывает таблицу, расхождения и водные пересечения.
  Future<RasterComparison> compareSources({
    required ParsedTrack parsed,
    required EnvironmentSettings settings,
    required FactorProfile profile,
    List<SurfaceRasterSource> sources = defaultComparisonSources,
    bool includeWater = true,
    bool retryFailed = true,
    void Function(SurfaceRasterSource source)? onSourceStart,
  }) async {
    if (parsed.track.length < 2) {
      return const RasterComparison(
        sources: [],
        disagreements: [],
        totalM: 0,
        warning: 'В треке меньше двух точек',
      );
    }

    final points = sampleTrackPoints(parsed);
    final pointsKey = _pointsKey(points);
    final warnings = <String>[];
    final osm = await _fetchOsm(
      points: points,
      pointsKey: pointsKey,
      warning: warnings,
      retryFailed: retryFailed,
    );
    final osmBaseline = computeOsmBaseline(
      points: points,
      result: buildOsmSurfaceResult(
        points: points,
        data: osm.data,
        profile: profile,
      ),
    );

    final results = <SurfaceRasterSource, RasterCoverageResult>{};
    final stats = <RasterSourceStats>[];
    for (final source in sources) {
      onSourceStart?.call(source);
      try {
        final cacheKey = '$pointsKey|${source.id}@${source.version}';
        var result = await _diskCache.readRaster(cacheKey);
        if (result == null) {
          result = await _rasterFor(source).sample(points: points);
          if (result.warning == null) {
            await _diskCache.writeRaster(cacheKey, result);
          }
        }
        results[source] = result;
        final reference = source == SurfaceRasterSource.worldCover2021
            ? null
            : results[SurfaceRasterSource.worldCover2021];
        stats.add(
          computeRasterStats(
            source: source,
            points: points,
            result: result,
            reference: reference,
          ),
        );
        if (result.warning != null) warnings.add(result.warning!);
      } catch (error) {
        final reason = environmentErrorReason(error);
        warnings.add('${source.shortLabel}: $reason');
        stats.add(
          RasterSourceStats(
            source: source,
            coverage: 0,
            shares: const {},
            wetlandShare: 0,
            waterShare: 0,
            noDataShare: 0,
            warning: reason,
            failed: true,
          ),
        );
      }
    }

    // Второй источник для сравнения — выбранный пользователем, если он
    // попал в список; иначе первый ответивший. Copernicus поэтому не
    // участвует, пока его не выбрали явно.
    final worldCoverSource = SurfaceRasterSource.worldCover2021;
    SurfaceRasterSource? secondary;
    for (final source in sources) {
      if (source == worldCoverSource || results[source] == null) continue;
      secondary = source;
      if (source == settings.surfaceRaster) break;
    }
    final worldCover = results[worldCoverSource];
    final secondaryResult = secondary == null ? null : results[secondary];
    if (worldCover != null && secondaryResult != null) {
      final index = stats.indexWhere((item) => item.source == worldCoverSource);
      if (index >= 0) {
        stats[index] = computeRasterStats(
          source: worldCoverSource,
          points: points,
          result: worldCover,
          reference: secondaryResult,
        );
      }
    }

    final disagreements =
        worldCover != null && secondary != null && secondaryResult != null
        ? findDisagreements(
            points: points,
            leftSource: worldCoverSource,
            left: worldCover,
            rightSource: secondary,
            right: secondaryResult,
          )
        : const <SurfaceDisagreement>[];

    WaterStats? water;
    if (includeWater && _water != null) {
      try {
        final waterResult = await _water.sample(points: points);
        water = computeWaterStats(points: points, result: waterResult);
        if (waterResult.warning != null) warnings.add(waterResult.warning!);
      } catch (error) {
        warnings.add('JRC вода: ${environmentErrorReason(error)}');
      }
    }

    return RasterComparison(
      sources: stats,
      disagreements: disagreements,
      totalM: points.isEmpty ? 0 : points.last.distanceM,
      water: water,
      osm: osmBaseline,
      warning: warnings.isEmpty ? null : warnings.toSet().join('; '),
    );
  }

  /// Помещает результат в кэш, вытесняя самый старый вариант. Порядок
  /// вставки в Dart-карте стабилен, поэтому `keys.first` — самый старый.
  void _remember<T>(Map<String, T> cache, String key, T value) {
    cache.remove(key);
    cache[key] = value;
    while (cache.length > _maxCachedVariants) {
      cache.remove(cache.keys.first);
    }
  }

  /// Сигнатура погодного запроса. Сюда не входят кроссовки, покрытие и
  /// другие множители: они меняют только итог, но не сами сэмплы погоды.
  ///
  /// Время округляется до часа: Open-Meteo отдаёт почасовые значения, а
  /// уточнение плана сдвигает время прибытия на минуты. Без округления
  /// каждый проход считал бы ключ новым и повторял сетевой запрос.
  static String _weatherKey(
    List<WeatherQuery> queries,
    FactorProfile profile,
    WeatherSource source,
  ) {
    const hourMs = Duration.millisecondsPerHour;
    final buffer = StringBuffer();
    for (final query in queries) {
      buffer
        ..write(query.timeUtc.millisecondsSinceEpoch ~/ hourMs)
        ..write(':')
        ..write(query.point.lat.toStringAsFixed(4))
        ..write(',')
        ..write(query.point.lon.toStringAsFixed(4))
        ..write(',')
        ..write(query.point.elevationM.toStringAsFixed(0))
        ..write(';');
    }
    return '$buffer|${source.name}|${jsonEncode(profile.toJson())}';
  }

  /// Провайдер для выбранного источника. Visual Crossing и MET Norway без
  /// экземпляра (тесты) откатываются на Open-Meteo.
  WeatherProvider _weatherProviderFor(EnvironmentSettings settings) {
    return switch (settings.weatherSource) {
      WeatherSource.openMeteo => _weather,
      WeatherSource.visualCrossing => _visualCrossing ?? _weather,
      WeatherSource.metNorway => _metNorway ?? _weather,
      WeatherSource.meteoblue => _meteoblue ?? _weather,
    };
  }

  /// Прореживает дополнительные точки, если тарифицируемый провайдер
  /// не готов принять их все.
  static List<WeatherSamplePoint> _thinWeatherPoints(
    List<WeatherSamplePoint> points,
    int max,
  ) {
    if (max <= 0) return const [];
    if (points.length <= max) return points;
    if (max == 1) return [points.first];
    final step = (points.length - 1) / (max - 1);
    return [for (var i = 0; i < max; i++) points[(i * step).round()]];
  }

  /// Запросы погоды для точек: время прибытия считается от старта и темпа.
  static List<WeatherQuery> _weatherQueries({
    required List<WeatherSamplePoint> points,
    required DateTime startUtc,
    required double pace,
    required double Function(double distanceM)? movingSecAt,
  }) {
    return [
      for (final point in points)
        WeatherQuery(
          point: point,
          timeUtc: startUtc.add(
            Duration(
              seconds:
                  (movingSecAt?.call(point.distanceM) ??
                          point.distanceM / 1000 * pace)
                      .round(),
            ),
          ),
        ),
    ];
  }

  /// Склеивает пакеты погоды: базовые точки и добавленные после OSM.
  static WeatherFetchResult _mergeWeather(
    WeatherFetchResult first,
    WeatherFetchResult second,
  ) {
    final samples = [...first.samples, ...second.samples]
      ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
    final base = first.samples.isEmpty ? second : first;
    return WeatherFetchResult(
      samples: samples,
      mode: base.mode,
      hasWeatherBand: base.hasWeatherBand,
      outlook: first.outlook ?? second.outlook,
      sourceLabel: _mergeSourceLabels(first.sourceLabel, second.sourceLabel),
    );
  }

  /// Один оператор — как есть; разные (пакеты ушли в резерв по-разному) —
  /// перечисляем через плюс, чтобы подсказка не приписывала данные одному.
  static String? _mergeSourceLabels(String? first, String? second) {
    if (first == null) return second;
    if (second == null || second == first) return first;
    return '$first + $second';
  }

  /// Погода кэшируется по точкам, времени и источнику. Ошибки не кэшируются:
  /// кнопка «Обновить» должна иметь возможность повторить запрос.
  Future<WeatherFetchResult> _fetchWeather({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
    required WeatherSource source,
    required WeatherProvider provider,
    required List<String> warning,
  }) async {
    final key = _weatherKey(queries, profile, source);
    final cached = _weatherCache[key];
    if (cached != null) return cached;

    try {
      final result = await provider.fetch(queries: queries, profile: profile);
      if (result.warning == null) {
        _remember(_weatherCache, key, result);
      } else {
        warning.add(result.warning!);
      }
      return result;
    } catch (error) {
      final text = _weatherWarning(environmentErrorReason(error));
      warning.add(text);
      return WeatherFetchResult(
        samples: const [],
        mode: WeatherMode.historical,
        hasWeatherBand: false,
        warning: text,
      );
    }
  }

  Future<_OsmFetchResult> _fetchOsm({
    required List<TrackSamplePoint> points,
    required String pointsKey,
    required List<String> warning,
    required bool retryFailed,
  }) async {
    // Версия разбора OSM: после появления воды-мультиполигона старый
    // файловый кэш без колец больше не подходит.
    final cacheKey = 'osm-v2:$pointsKey';
    final cached = _osmCache[cacheKey];
    if (cached != null) {
      if (cached.warning != null) warning.add(cached.warning!);
      return _OsmFetchResult(cached, true);
    }
    final failed = _osmFailed[cacheKey];
    if (!retryFailed && failed != null) {
      warning.add(_osmWarning(failed));
      return const _OsmFetchResult(OsmData(), false);
    }

    // Диск переживает перезапуск: смена времени старта не должна заново
    // тянуть тот же OSM-район.
    final fromDisk = await _diskCache.readOsm(cacheKey);
    if (fromDisk != null &&
        (fromDisk.features.isNotEmpty || fromDisk.places.isNotEmpty)) {
      _remember(_osmCache, cacheKey, fromDisk);
      _osmFailed.remove(cacheKey);
      if (fromDisk.warning != null) warning.add(fromDisk.warning!);
      return _OsmFetchResult(fromDisk, true);
    }

    try {
      final data = await _osm.fetch(points: points);
      _remember(_osmCache, cacheKey, data);
      _osmFailed.remove(cacheKey);
      if (data.features.isNotEmpty || data.places.isNotEmpty) {
        await _diskCache.writeOsm(cacheKey, data);
      }
      if (data.warning != null) warning.add(data.warning!);
      return _OsmFetchResult(data, true);
    } catch (error) {
      final reason = environmentErrorReason(error);
      _osmFailed[cacheKey] = reason;
      warning.add(_osmWarning(reason));
      return const _OsmFetchResult(OsmData(), false);
    }
  }

  /// Ключ кэша OSM: трек и его координаты, без времени и погоды.
  static String _pointsKey(List<TrackSamplePoint> points) {
    if (points.isEmpty) return 'empty';
    final first = points.first;
    final last = points.last;
    return '${points.length}:'
        '${first.lat.toStringAsFixed(5)},${first.lon.toStringAsFixed(5)}:'
        '${last.lat.toStringAsFixed(5)},${last.lon.toStringAsFixed(5)}:'
        '${last.distanceM.round()}';
  }

  static String _osmWarning(String? reason) => reason == null
      ? 'OSM недоступен: покрытие считается грунтом'
      : 'OSM недоступен ($reason): покрытие считается грунтом';

  static String _rasterWarning(String? reason, [String? label]) {
    final name = label == null ? 'Растр' : 'Растр $label';
    return reason == null
        ? '$name недоступен: уточнение только по OSM'
        : '$name недоступен ($reason): уточнение только по OSM';
  }

  static String _weatherWarning(String? reason) => reason == null
      ? 'Погода недоступна: множитель 1.00'
      : 'Погода недоступна ($reason): множитель 1.00';

  static WeatherSample? _nearestWeather(
    List<WeatherSample> samples,
    double distanceM,
  ) {
    if (samples.isEmpty) return null;
    var best = samples.first;
    var bestDelta = (best.distanceM - distanceM).abs();
    for (final sample in samples) {
      final delta = (sample.distanceM - distanceM).abs();
      if (delta < bestDelta) {
        best = sample;
        bestDelta = delta;
      }
    }
    return best;
  }

  /// Класс обуви под сезонным снегом: укатанный или глубокий.
  ///
  /// Маршрут выбирает его по той же эффективной глубине, что и снеговой
  /// множитель, чтобы дорожные кроссовки не получали выигрыш от асфальта
  /// или грунта, скрытых снегом.
  SurfaceType _snowShoeSurface({
    required SurfaceRun run,
    required WeatherSample weather,
    required EnvironmentSettings settings,
    required FactorProfile profile,
  }) {
    final effective = effectiveSnowDepth(
      snowDepthM: weather.snowDepthM,
      urbanity: run.urbanity,
      roadClass: run.roadClass,
      groomed: settings.groomedSnow,
      profile: profile,
    );
    final packed =
        settings.groomedSnow ||
        (run.urbanity >= 0.3 && effective < profile.snowState.packedBelowM);
    return packed ? SurfaceType.snowPacked : SurfaceType.snowDeep;
  }

  SnowEstimate _snowEstimate({
    required SurfaceRun run,
    required WeatherSample weather,
    required EnvironmentSettings settings,
    required FactorProfile profile,
  }) {
    final effective = effectiveSnowDepth(
      snowDepthM: weather.snowDepthM,
      urbanity: run.urbanity,
      roadClass: run.roadClass,
      groomed: settings.groomedSnow,
      profile: profile,
    );

    final probabilities = <SnowState, double>{};
    if (effective < profile.snow.thresholdM) {
      probabilities[SnowState.asphalt] = 1.0;
    } else if (weather.tempC > 1) {
      probabilities[SnowState.slush] = 1.0;
    } else if (weather.tempC > -1 && run.urbanity >= 0.3) {
      probabilities[SnowState.ice] = 0.6;
      probabilities[SnowState.packed] = 0.4;
    } else if (effective < profile.snowState.packedBelowM &&
        run.urbanity >= 0.3) {
      probabilities[SnowState.packed] = 0.8;
      probabilities[SnowState.loose] = 0.2;
    } else {
      probabilities[SnowState.loose] = 1.0;
    }
    if (settings.groomedSnow && probabilities.containsKey(SnowState.loose)) {
      final shift = math.min(
        profile.groomed.packedShift,
        probabilities[SnowState.loose] ?? 0,
      );
      probabilities[SnowState.loose] =
          (probabilities[SnowState.loose] ?? 0) - shift;
      probabilities[SnowState.packed] =
          (probabilities[SnowState.packed] ?? 0) + shift;
    }

    return SnowEstimate(
      startM: run.startM,
      endM: run.endM,
      effectiveDepthM: effective,
      probabilities: probabilities,
    );
  }
}

class _OsmFetchResult {
  const _OsmFetchResult(this.data, this.ok);

  final OsmData data;
  final bool ok;
}
