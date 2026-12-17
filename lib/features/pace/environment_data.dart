/// Погода, покрытие, кроссовки и снег для таблицы Pace/Ultra.
///
/// Настройки хранятся вместе с таблицей; вычисленные данные (погодные
/// сэмплы, участки покрытия) живут в памяти и не сериализуются. Старые
/// таблицы без блока `environment` читаются как «всё выключено».
library;

import 'ice_estimate.dart';
import 'race_time.dart';
import 'raster_sources.dart';

/// Откуда взята погода.
enum WeatherMode { forecast, normals, historical }

/// Источник погодных данных. Open-Meteo работает без ключа и остаётся
/// источником по умолчанию; Visual Crossing и meteoblue включаются по ключу,
/// MET Norway (yr.no) — бесплатный прогноз на 9 дней.
enum WeatherSource { openMeteo, visualCrossing, metNorway, meteoblue }

/// Тип покрытия. `unknown` при расчёте заменяется на `dirt`.
enum SurfaceType {
  asphalt,
  concrete,
  pavingStones,
  compacted,
  dirt,
  ground,
  grass,
  sand,
  mud,
  snowPacked,
  snowDeep,
  rock,
  ice,
  lakeIce,
  unknown,
}

/// Состояние мокрости участка.
enum Wetness { dry, damp, wet, saturated, bog }

/// Тип обуви. `null` в настройках означает «не выбрано» — считаем трейловые.
enum ShoeKind { road, trail, spikes }

/// Контекст населённого пункта для расчистки снега.
enum SettlementContext { urban, town, village, rural }

/// Класс дороги для расчистки снега.
enum RoadClass { pavedMajor, pavedLocal, footway, unpaved }

/// Состояние снега на участке.
enum SnowState { none, asphalt, packed, ice, loose, slush }

/// Настройки окружения одной таблицы.
class EnvironmentSettings {
  const EnvironmentSettings({
    this.surfaceEnabled = false,
    this.weatherEnabled = false,
    this.shoesEnabled = false,
    this.groomedSnow = false,
    this.surfaceRaster = defaultSurfaceRasterSource,
    this.weatherSource = WeatherSource.openMeteo,
    this.startUtc,
    this.startWallMs,
    this.startOffsetMinutes,
    this.startZoneId,
    this.startZonePointKey,
    this.startOffsetKey,
    this.shoe,
  });

  static const EnvironmentSettings empty = EnvironmentSettings();

  final bool surfaceEnabled;
  final bool weatherEnabled;
  final bool shoesEnabled;

  /// Растровый источник, уточняющий покрытие. Старые таблицы без поля
  /// читаются как WorldCover 2021.
  final SurfaceRasterSource surfaceRaster;

  /// Укатанный/натоптанный снег. По умолчанию выключено.
  final bool groomedSnow;

  /// Источник погоды для этой таблицы.
  final WeatherSource weatherSource;

  /// Время старта в UTC. Нужно для прогноза/архива.
  final DateTime? startUtc;

  /// Стенное время старта без привязки к поясу устройства.
  ///
  /// Компоненты даты и времени — то, что ввёл пользователь. Хранится
  /// отдельно, чтобы пояс старта можно было уточнить позже, уже после
  /// сохранения.
  final int? startWallMs;

  /// Смещение пояса старта от UTC в минутах. `null` — ещё не определено,
  /// используется пояс устройства.
  final int? startOffsetMinutes;

  /// IANA-имя пояса старта из ответа погоды (`Europe/Moscow`), если провайдер
  /// его вернул. Нужно для подписи, а не для расчёта.
  final String? startZoneId;

  /// Координаты старта, для которых определён [startZoneId]. Если трек
  /// заменили, ключ перестаёт совпадать и пояс запрашивается заново.
  final String? startZonePointKey;

  /// Ключ, для которого определено смещение: координаты старта, дата и время.
  /// Если трек или дата изменились, пояс запрашивается заново.
  final String? startOffsetKey;

  /// Стенное время старта в виде локального `DateTime` без флага UTC.
  DateTime? get startWallLocal =>
      startWallMs == null ? null : wallClockFromMs(startWallMs!);

  /// Выбранная обувь. `null` — множитель обуви 1.00.
  final ShoeKind? shoe;

  bool get anyEnabled => surfaceEnabled || weatherEnabled || shoesEnabled;

  /// Совпадают ли настройки, влияющие на расчёт окружения.
  ///
  /// Стенное время старта, имя пояса и ключ автоопределения на результат не
  /// влияют: их добавление не должно сбрасывать сохранённый кэш.
  bool sameCalculationInputs(EnvironmentSettings other) =>
      surfaceEnabled == other.surfaceEnabled &&
      weatherEnabled == other.weatherEnabled &&
      shoesEnabled == other.shoesEnabled &&
      groomedSnow == other.groomedSnow &&
      surfaceRaster == other.surfaceRaster &&
      weatherSource == other.weatherSource &&
      startUtc == other.startUtc &&
      startOffsetMinutes == other.startOffsetMinutes &&
      shoe == other.shoe;

  EnvironmentSettings copyWith({
    bool? surfaceEnabled,
    bool? weatherEnabled,
    bool? shoesEnabled,
    bool? groomedSnow,
    SurfaceRasterSource? surfaceRaster,
    WeatherSource? weatherSource,
    DateTime? startUtc,
    int? startWallMs,
    int? startOffsetMinutes,
    String? startZoneId,
    String? startZonePointKey,
    String? startOffsetKey,
    ShoeKind? shoe,
    bool clearStart = false,
    bool clearShoe = false,
  }) {
    return EnvironmentSettings(
      surfaceEnabled: surfaceEnabled ?? this.surfaceEnabled,
      weatherEnabled: weatherEnabled ?? this.weatherEnabled,
      shoesEnabled: shoesEnabled ?? this.shoesEnabled,
      groomedSnow: groomedSnow ?? this.groomedSnow,
      surfaceRaster: surfaceRaster ?? this.surfaceRaster,
      weatherSource: weatherSource ?? this.weatherSource,
      startUtc: clearStart ? null : (startUtc ?? this.startUtc),
      startWallMs: clearStart ? null : (startWallMs ?? this.startWallMs),
      startOffsetMinutes: clearStart
          ? null
          : (startOffsetMinutes ?? this.startOffsetMinutes),
      startZoneId: clearStart ? null : (startZoneId ?? this.startZoneId),
      startZonePointKey: clearStart
          ? null
          : (startZonePointKey ?? this.startZonePointKey),
      startOffsetKey: clearStart
          ? null
          : (startOffsetKey ?? this.startOffsetKey),
      shoe: clearShoe ? null : (shoe ?? this.shoe),
    );
  }

  Map<String, dynamic> toJson() => {
    'surfaceEnabled': surfaceEnabled,
    'weatherEnabled': weatherEnabled,
    'shoesEnabled': shoesEnabled,
    'groomedSnow': groomedSnow,
    'surfaceRaster': surfaceRaster.id,
    'weatherSource': weatherSource.name,
    if (startUtc != null) 'startUtcMs': startUtc!.millisecondsSinceEpoch,
    if (startWallMs != null) 'startWallMs': startWallMs,
    if (startOffsetMinutes != null) 'startOffsetMinutes': startOffsetMinutes,
    if (startZoneId != null) 'startZoneId': startZoneId,
    if (startZonePointKey != null) 'startZonePointKey': startZonePointKey,
    if (startOffsetKey != null) 'startOffsetKey': startOffsetKey,
    if (shoe != null) 'shoe': shoe!.name,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EnvironmentSettings &&
          surfaceEnabled == other.surfaceEnabled &&
          weatherEnabled == other.weatherEnabled &&
          shoesEnabled == other.shoesEnabled &&
          groomedSnow == other.groomedSnow &&
          surfaceRaster == other.surfaceRaster &&
          weatherSource == other.weatherSource &&
          startUtc == other.startUtc &&
          startWallMs == other.startWallMs &&
          startOffsetMinutes == other.startOffsetMinutes &&
          startZoneId == other.startZoneId &&
          startZonePointKey == other.startZonePointKey &&
          startOffsetKey == other.startOffsetKey &&
          shoe == other.shoe;

  @override
  int get hashCode => Object.hash(
    surfaceEnabled,
    weatherEnabled,
    shoesEnabled,
    groomedSnow,
    surfaceRaster,
    weatherSource,
    startUtc,
    startWallMs,
    startOffsetMinutes,
    startZoneId,
    startZonePointKey,
    startOffsetKey,
    shoe,
  );

  static EnvironmentSettings tryFromJson(dynamic raw) {
    if (raw is! Map) return empty;
    return EnvironmentSettings(
      surfaceEnabled: raw['surfaceEnabled'] is bool
          ? raw['surfaceEnabled'] as bool
          : false,
      weatherEnabled: raw['weatherEnabled'] is bool
          ? raw['weatherEnabled'] as bool
          : false,
      shoesEnabled: raw['shoesEnabled'] is bool
          ? raw['shoesEnabled'] as bool
          : false,
      groomedSnow: raw['groomedSnow'] is bool
          ? raw['groomedSnow'] as bool
          : false,
      surfaceRaster: surfaceRasterSourceFromId(
        raw['surfaceRaster'] is String ? raw['surfaceRaster'] as String : null,
      ),
      weatherSource:
          _readEnum(WeatherSource.values, raw['weatherSource']) ??
          WeatherSource.openMeteo,
      startUtc: _readDateTime(raw['startUtcMs']),
      startWallMs: _readInt(raw['startWallMs']),
      startOffsetMinutes: _readInt(raw['startOffsetMinutes']),
      startZoneId: raw['startZoneId'] is String
          ? raw['startZoneId'] as String
          : null,
      startZonePointKey: raw['startZonePointKey'] is String
          ? raw['startZonePointKey'] as String
          : null,
      startOffsetKey: raw['startOffsetKey'] is String
          ? raw['startOffsetKey'] as String
          : null,
      shoe: _readShoe(raw['shoe']),
    );
  }

  static int? _readInt(dynamic value) {
    if (value is! num || !value.isFinite) return null;
    return value.round();
  }

  static DateTime? _readDateTime(dynamic value) {
    if (value is! num || !value.isFinite) return null;
    return DateTime.fromMillisecondsSinceEpoch(value.round(), isUtc: true);
  }

  static ShoeKind? _readShoe(dynamic value) {
    if (value is! String) return null;
    // Старое имя `minimal` теперь называется `spikes`.
    if (value == 'minimal') return ShoeKind.spikes;
    for (final shoe in ShoeKind.values) {
      if (shoe.name == value) return shoe;
    }
    return null;
  }

  static T? _readEnum<T extends Enum>(List<T> values, dynamic raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}

/// Сводка погоды за период: календарные сутки, день или ночь.
class WeatherPeriodSummary {
  const WeatherPeriodSummary({
    required this.tempMinC,
    required this.tempMaxC,
    this.apparentMinC,
    this.apparentMaxC,
    this.humidityMinPct,
    this.humidityMaxPct,
    this.precipMm,
    this.precipMaxMm,
    this.windMaxKmh,
    this.windDirectionDeg,
    this.soilMoistureEff,
    this.snowDepthM,
  });

  final double tempMinC;
  final double tempMaxC;
  final double? apparentMinC;
  final double? apparentMaxC;

  final double? humidityMinPct;
  final double? humidityMaxPct;

  /// Сумма осадков за период. `null`, если сводка собрана по отдельным
  /// сэмплам и суммы в ней нет.
  final double? precipMm;

  /// Максимум осадков в отдельном часе/сэмпле.
  final double? precipMaxMm;

  final double? windMaxKmh;

  /// Направление ветра в градусах: откуда дует.
  final double? windDirectionDeg;

  /// Эффективная влажность почвы, доля 0..1.
  final double? soilMoistureEff;

  /// Максимальная глубина снега за период, м.
  final double? snowDepthM;

  bool get hasApparent => apparentMinC != null && apparentMaxC != null;

  bool get hasHumidity =>
      humidityMinPct != null && humidityMaxPct != null && humidityMaxPct! > 0;

  bool get hasPrecipitation => precipMm != null || precipMaxMm != null;

  bool get hasWind => windMaxKmh != null;

  bool get hasSoilMoisture => soilMoistureEff != null && soilMoistureEff! > 0;

  bool get hasSnow => snowDepthM != null && snowDepthM! > 0.005;

  Map<String, dynamic> toJson() => {
    'tempMin': tempMinC,
    'tempMax': tempMaxC,
    if (apparentMinC != null) 'apparentMin': apparentMinC,
    if (apparentMaxC != null) 'apparentMax': apparentMaxC,
    if (humidityMinPct != null) 'humidityMin': humidityMinPct,
    if (humidityMaxPct != null) 'humidityMax': humidityMaxPct,
    if (precipMm != null) 'precip': precipMm,
    if (precipMaxMm != null) 'precipMax': precipMaxMm,
    if (windMaxKmh != null) 'windMax': windMaxKmh,
    if (windDirectionDeg != null) 'windDir': windDirectionDeg,
    if (soilMoistureEff != null) 'soil': soilMoistureEff,
    if (snowDepthM != null) 'snow': snowDepthM,
  };

  static WeatherPeriodSummary? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final min = raw['tempMin'];
    final max = raw['tempMax'];
    if (min is! num || !min.isFinite || max is! num || !max.isFinite) {
      return null;
    }
    return WeatherPeriodSummary(
      tempMinC: min.toDouble(),
      tempMaxC: max.toDouble(),
      apparentMinC: _weatherDouble(raw['apparentMin']),
      apparentMaxC: _weatherDouble(raw['apparentMax']),
      humidityMinPct: _weatherDouble(raw['humidityMin']),
      humidityMaxPct: _weatherDouble(raw['humidityMax']),
      precipMm: _weatherDouble(raw['precip']),
      precipMaxMm: _weatherDouble(raw['precipMax']),
      windMaxKmh: _weatherDouble(raw['windMax']),
      windDirectionDeg: _weatherDouble(raw['windDir']),
      soilMoistureEff: _weatherDouble(raw['soil']),
      snowDepthM: _weatherDouble(raw['snow']),
    );
  }
}

/// Суточная сводка: целые сутки и, если есть часы, день и ночь.
class WeatherDaySummary {
  const WeatherDaySummary({
    required this.date,
    required this.summary,
    this.day,
    this.night,
  });

  /// Календарная дата. UTC-полночь — только контейнер компонентов: дата
  /// показывается как есть, без пересчёта в другой часовой пояс.
  final DateTime date;

  /// Целые сутки: осадки и ветер для строки «за предыдущий день».
  final WeatherPeriodSummary summary;

  /// Светлое время 06:00–18:00. `null` — часов нет.
  final WeatherPeriodSummary? day;

  /// Ночь 18:00–06:00 следующего дня. `null` — часов нет.
  final WeatherPeriodSummary? night;

  Map<String, dynamic> toJson() => {
    'dateMs': date.millisecondsSinceEpoch,
    'summary': summary.toJson(),
    if (day != null) 'day': day!.toJson(),
    if (night != null) 'night': night!.toJson(),
  };

  static WeatherDaySummary? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final dateMs = raw['dateMs'];
    if (dateMs is! num || !dateMs.isFinite) return null;
    final summary = WeatherPeriodSummary.tryFromJson(raw['summary']);
    if (summary == null) return null;
    return WeatherDaySummary(
      date: DateTime.fromMillisecondsSinceEpoch(dateMs.round(), isUtc: true),
      summary: summary,
      day: WeatherPeriodSummary.tryFromJson(raw['day']),
      night: WeatherPeriodSummary.tryFromJson(raw['night']),
    );
  }
}

/// Подробности погоды вокруг старта: дни до него и день/ночь старта.
///
/// Собирается из уже загруженного ответа провайдера: новых точек не нужно.
class WeatherOutlook {
  const WeatherOutlook({
    this.previousDays = const [],
    this.startDay,
    this.startNight,
  });

  final List<WeatherDaySummary> previousDays;
  final WeatherPeriodSummary? startDay;
  final WeatherPeriodSummary? startNight;

  bool get isEmpty =>
      previousDays.isEmpty && startDay == null && startNight == null;

  Map<String, dynamic> toJson() => {
    'previousDays': [for (final day in previousDays) day.toJson()],
    if (startDay != null) 'startDay': startDay!.toJson(),
    if (startNight != null) 'startNight': startNight!.toJson(),
  };

  static WeatherOutlook? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final previous = <WeatherDaySummary>[];
    final rawPrevious = raw['previousDays'];
    if (rawPrevious is List) {
      for (final item in rawPrevious) {
        final day = WeatherDaySummary.tryFromJson(item);
        if (day != null) previous.add(day);
      }
    }
    final outlook = WeatherOutlook(
      previousDays: previous,
      startDay: WeatherPeriodSummary.tryFromJson(raw['startDay']),
      startNight: WeatherPeriodSummary.tryFromJson(raw['startNight']),
    );
    return outlook.isEmpty ? null : outlook;
  }
}

double? _weatherDouble(dynamic value) =>
    value is num && value.isFinite ? value.toDouble() : null;

/// Погодный сэмпл, привязанный к точке трека.
class WeatherSample {
  const WeatherSample({
    required this.distanceM,
    required this.timeUtc,
    required this.lat,
    required this.lon,
    required this.elevationM,
    required this.tempC,
    required this.apparentC,
    required this.humidityPct,
    required this.precipMm,
    required this.rainMm,
    required this.et0Mm,
    required this.windKmh,
    required this.snowfallCm,
    required this.snowDepthM,
    required this.soilMoistureTop,
    required this.soilMoistureDeep,
    required this.soilMoistureEff,
    required this.freezingLevelM,
    required this.mode,
    this.windDirectionDeg,
    this.weatherCode,
    this.avgTemp5C = 0,
    this.frozenDays = 0,
    this.priorTmaxC = 0,
    this.priorPrecipMm = 0,
  });

  final double distanceM;
  final DateTime timeUtc;
  final double lat;
  final double lon;
  final double elevationM;
  final double tempC;
  final double apparentC;
  final double humidityPct;
  final double precipMm;
  final double rainMm;
  final double et0Mm;
  final double windKmh;
  final double snowfallCm;
  final double snowDepthM;
  final double soilMoistureTop;
  final double soilMoistureDeep;
  final double soilMoistureEff;
  final double? freezingLevelM;
  final WeatherMode mode;

  /// Направление ветра в градусах: откуда дует. `null` — источник не отдал.
  final double? windDirectionDeg;

  /// Код погоды WMO (Open-Meteo `weather_code`): облачность, дождь, снег,
  /// гроза. `null` — источник код не отдал (старый кэш, Visual Crossing,
  /// климатические нормы NASA POWER).
  final int? weatherCode;

  /// Средняя температура за 5 дней до сэмпла, °C (для зимней логики болот).
  final double avgTemp5C;

  /// Сколько из последних 7 дней имели среднюю температуру ≤ −10 °C.
  final int frozenDays;

  /// Максимум температуры за два дня до сэмпла, °C.
  ///
  /// Нужен для корки после оттепели. `0` — источник не отдал историю;
  /// в этом случае корка не учитывается.
  final double priorTmaxC;

  /// Сумма осадков за два дня до сэмпла, мм.
  final double priorPrecipMm;

  /// Копия с другим временем. Нужна обучающему туру: он показывает погоду на
  /// дату забега, не выполняя новый сетевой запрос.
  WeatherSample copyWith({DateTime? timeUtc}) {
    return WeatherSample(
      distanceM: distanceM,
      timeUtc: timeUtc ?? this.timeUtc,
      lat: lat,
      lon: lon,
      elevationM: elevationM,
      tempC: tempC,
      apparentC: apparentC,
      humidityPct: humidityPct,
      precipMm: precipMm,
      rainMm: rainMm,
      et0Mm: et0Mm,
      windKmh: windKmh,
      snowfallCm: snowfallCm,
      snowDepthM: snowDepthM,
      soilMoistureTop: soilMoistureTop,
      soilMoistureDeep: soilMoistureDeep,
      soilMoistureEff: soilMoistureEff,
      freezingLevelM: freezingLevelM,
      mode: mode,
      windDirectionDeg: windDirectionDeg,
      weatherCode: weatherCode,
      avgTemp5C: avgTemp5C,
      frozenDays: frozenDays,
      priorTmaxC: priorTmaxC,
      priorPrecipMm: priorPrecipMm,
    );
  }
}

/// Однородный участок покрытия.
class SurfaceRun {
  const SurfaceRun({
    required this.startM,
    required this.endM,
    required this.type,
    required this.wetness,
    required this.confidence,
    this.isBog = false,
    this.bogKind,
    this.bogFactor = 1.0,
    this.bogConfidence = 1.0,
    this.surfaceSource = 'default',
    this.urbanity = 0,
    this.roadClass = RoadClass.unpaved,
    this.isFord = false,
    this.isWater = false,
    this.factor = 1.0,
    this.surfaceFactor = 1.0,
    this.heatFactor = 1.0,
    this.snowFactor = 1.0,
    this.shoeFactor = 1.0,
    this.effectiveSnowDepthM = 0,
    this.tempC,
    this.freshSnowCm = 0,
    this.crustFactor = 1.0,
  });

  final double startM;
  final double endM;
  final SurfaceType type;
  final Wetness wetness;
  final double confidence;
  final bool isBog;
  final String? bogKind;
  final double bogFactor;

  /// Уверенность болотного признака: 1.0 — OSM, ниже — растровый fallback.
  final double bogConfidence;
  final String surfaceSource;

  /// 0..1: степень урбанизации для расчистки снега.
  final double urbanity;
  final RoadClass roadClass;
  final bool isFord;

  /// Точка лежит в воде (озеро/водохранилище). В зимнем расчёте такая
  /// поверхность превращается в [SurfaceType.lakeIce].
  final bool isWater;

  /// Итоговый множитель участка с учётом включённых галочек.
  final double factor;

  /// Вклад только покрытия и мокрости (без погоды и обуви). Нужен легенде
  /// карты высот, чтобы показать, сколько времени добавил тип покрытия.
  final double surfaceFactor;
  final double heatFactor;
  final double snowFactor;
  final double shoeFactor;

  /// Эффективная глубина снега участка после расчистки и укатки, м.
  /// Нужна калибровке снежной кривой.
  final double effectiveSnowDepthM;

  /// Температура воздуха на участке, °C. `null` — погоды не было.
  final double? tempC;

  /// Снегопад на участке, см.
  final double freshSnowCm;

  /// Множитель корки после оттепели на участке (1.00 — без корки).
  final double crustFactor;
}

/// Участок с известной степенью урбанизации.
class SettlementRun {
  const SettlementRun({
    required this.startM,
    required this.endM,
    required this.context,
    required this.urbanity,
    required this.confidence,
  });

  final double startM;
  final double endM;
  final SettlementContext context;

  /// 0..1: 0 — поле, 1 — плотная городская застройка.
  final double urbanity;
  final double confidence;
}

/// Оценка снега на участке.
class SnowEstimate {
  const SnowEstimate({
    required this.startM,
    required this.endM,
    required this.effectiveDepthM,
    required this.probabilities,
  });

  final double startM;
  final double endM;

  /// Глубина после расчистки и укатки.
  final double effectiveDepthM;

  /// Вероятности состояний, сумма = 1.
  final Map<SnowState, double> probabilities;
}

/// Брод.
class Ford {
  const Ford({required this.distanceM, required this.confirmed, this.widthM});

  final double distanceM;

  /// `true` — OSM `ford=yes`/`highway=ford`; `false` — возможный брод.
  final bool confirmed;
  final double? widthM;
}

/// Полный результат расчёта окружения. В таблицу сохраняются только
/// [settings], остальное пересчитывается при загрузке.
class EnvironmentData {
  const EnvironmentData({
    required this.settings,
    this.weather = const [],
    this.weatherSourceLabel,
    this.surface = const [],
    this.settlements = const [],
    this.snow = const [],
    this.fords = const [],
    this.surfaceCoverage = 0,
    this.rasterCoverage = 0,
    this.hasForecast = false,
    this.outlook,
    this.ice,
    this.updatedAt,
    this.warning,
  });

  /// Версия JSON-кэша окружения. Старые записи не читаются: это производные
  /// данные, их дешевле пересчитать, чем показывать без новых полей.
  static const int jsonSchemaVersion = 11;

  final EnvironmentSettings settings;
  final List<WeatherSample> weather;

  /// Оператор, который фактически отдал погоду для этой сводки. Может
  /// отличаться от [EnvironmentSettings.weatherSource], если выбранный
  /// источник не ответил и сработал резервный. `null` — старые или
  /// тестовые данные без сведений: показываем выбранный источник.
  final String? weatherSourceLabel;

  /// Подробности вокруг старта: дни до него и день/ночь старта.
  final WeatherOutlook? outlook;

  /// Оценка льда на водоёме, если трек пересекает воду.
  final IceEstimate? ice;
  final List<SurfaceRun> surface;
  final List<SettlementRun> settlements;
  final List<SnowEstimate> snow;
  final List<Ford> fords;

  /// Доля точек, для которых нашёлся путь OSM.
  final double surfaceCoverage;

  /// Доля точек, где тип покрытия уточнён растром (WorldCover).
  final double rasterCoverage;

  /// `false` — прогноза нет, погодную полосу не рисуем.
  final bool hasForecast;

  /// Когда данные были посчитаны (UTC). Используется строкой «обновлено …».
  final DateTime? updatedAt;
  final String? warning;

  /// Копия с новыми настройками и/или погодой. Остальные слои (покрытие,
  /// снег, броды) переиспользуются: для обучающего тура этого достаточно,
  /// сеть при демонстрации не нужна.
  EnvironmentData copyWith({
    EnvironmentSettings? settings,
    List<WeatherSample>? weather,
    String? weatherSourceLabel,
    List<SurfaceRun>? surface,
    double? surfaceCoverage,
    double? rasterCoverage,
    bool? hasForecast,
    WeatherOutlook? outlook,
    IceEstimate? ice,
    DateTime? updatedAt,
    String? warning,
    bool clearWarning = false,
  }) {
    return EnvironmentData(
      settings: settings ?? this.settings,
      weather: weather ?? this.weather,
      weatherSourceLabel: weatherSourceLabel ?? this.weatherSourceLabel,
      surface: surface ?? this.surface,
      settlements: settlements,
      snow: snow,
      fords: fords,
      surfaceCoverage: surfaceCoverage ?? this.surfaceCoverage,
      rasterCoverage: rasterCoverage ?? this.rasterCoverage,
      hasForecast: hasForecast ?? this.hasForecast,
      outlook: outlook ?? this.outlook,
      ice: ice ?? this.ice,
      updatedAt: updatedAt ?? this.updatedAt,
      warning: clearWarning ? null : (warning ?? this.warning),
    );
  }

  /// Участок покрытия, содержащий [distanceM], или ближайший.
  SurfaceRun? runAt(double distanceM) {
    if (surface.isEmpty) return null;
    for (final run in surface) {
      if (distanceM >= run.startM && distanceM <= run.endM) return run;
    }
    SurfaceRun? best;
    var bestDelta = double.infinity;
    for (final run in surface) {
      final delta = distanceM < run.startM
          ? run.startM - distanceM
          : distanceM - run.endM;
      if (delta < bestDelta) {
        best = run;
        bestDelta = delta;
      }
    }
    return best;
  }

  /// Итоговый множитель окружения на расстоянии [distanceM].
  ///
  /// За пределами покрытого трека возвращается 1.00: неполный (DNF) трек
  /// не экстраполируется на оставшуюся дистанцию.
  double factorAt(double distanceM) {
    if (surface.isEmpty) return 1.0;
    if (distanceM < surface.first.startM || distanceM > surface.last.endM) {
      return 1.0;
    }
    return runAt(distanceM)?.factor ?? 1.0;
  }

  /// Средний множитель на отрезке `[startM, endM]`, взвешенный по длине.
  /// Если отрезок не пересекается с покрытым треком — 1.00.
  double factorBetween(double startM, double endM) {
    if (surface.isEmpty || endM <= startM) return 1.0;
    var weighted = 0.0;
    var covered = 0.0;
    for (final run in surface) {
      final from = run.startM > startM ? run.startM : startM;
      final to = run.endM < endM ? run.endM : endM;
      if (to <= from) continue;
      weighted += run.factor * (to - from);
      covered += to - from;
    }
    if (covered <= 0) return 1.0;
    return weighted / covered;
  }

  /// Есть ли что сохранять в кэш окружения. Пустой результат (например,
  /// ошибка сети без единого ответа) кэшировать нельзя: иначе экран будет
  /// считать, что сеть уже отвечала. Растр тоже считается результатом:
  /// при недоступном OSM он может дать покрытие.
  bool get hasContent =>
      weather.isNotEmpty || surfaceCoverage > 0 || rasterCoverage > 0;

  /// JSON для кэша между переключениями дистанций и перезапусками.
  Map<String, dynamic> toJson() => {
    'schemaVersion': jsonSchemaVersion,
    'settings': settings.toJson(),
    'weather': [for (final sample in weather) _weatherToJson(sample)],
    if (weatherSourceLabel != null) 'weatherSourceLabel': weatherSourceLabel,
    'surface': [for (final run in surface) _runToJson(run)],
    'settlements': [
      for (final run in settlements)
        {
          'startM': run.startM,
          'endM': run.endM,
          'context': run.context.name,
          'urbanity': run.urbanity,
          'confidence': run.confidence,
        },
    ],
    'snow': [
      for (final estimate in snow)
        {
          'startM': estimate.startM,
          'endM': estimate.endM,
          'effectiveDepthM': estimate.effectiveDepthM,
          'probabilities': {
            for (final entry in estimate.probabilities.entries)
              entry.key.name: entry.value,
          },
        },
    ],
    'fords': [
      for (final ford in fords)
        {
          'distanceM': ford.distanceM,
          'confirmed': ford.confirmed,
          if (ford.widthM != null) 'widthM': ford.widthM,
        },
    ],
    'surfaceCoverage': surfaceCoverage,
    'rasterCoverage': rasterCoverage,
    'hasForecast': hasForecast,
    if (outlook != null) 'outlook': outlook!.toJson(),
    if (ice != null) 'ice': ice!.toJson(),
    if (updatedAt != null) 'updatedAtMs': updatedAt!.millisecondsSinceEpoch,
    if (warning != null) 'warning': warning,
  };

  /// Восстанавливает сохранённое окружение. Повреждённые записи не роняют
  /// экран: возвращается `null`, и данные будут пересчитаны из сети.
  static EnvironmentData? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final schema = raw['schemaVersion'];
    if (schema is! num || schema.round() < jsonSchemaVersion) return null;
    final rawSettings = raw['settings'];
    if (rawSettings is! Map) return null;

    final weather = <WeatherSample>[];
    final rawWeather = raw['weather'];
    if (rawWeather is List) {
      for (final item in rawWeather) {
        final sample = _weatherFromJson(item);
        if (sample != null) weather.add(sample);
      }
    }

    final surface = <SurfaceRun>[];
    final rawSurface = raw['surface'];
    if (rawSurface is List) {
      for (final item in rawSurface) {
        final run = _runFromJson(item);
        if (run != null) surface.add(run);
      }
    }

    final settlements = <SettlementRun>[];
    final rawSettlements = raw['settlements'];
    if (rawSettlements is List) {
      for (final item in rawSettlements) {
        final run = _settlementFromJson(item);
        if (run != null) settlements.add(run);
      }
    }

    final snow = <SnowEstimate>[];
    final rawSnow = raw['snow'];
    if (rawSnow is List) {
      for (final item in rawSnow) {
        final estimate = _snowFromJson(item);
        if (estimate != null) snow.add(estimate);
      }
    }

    final fords = <Ford>[];
    final rawFords = raw['fords'];
    if (rawFords is List) {
      for (final item in rawFords) {
        final ford = _fordFromJson(item);
        if (ford != null) fords.add(ford);
      }
    }

    return EnvironmentData(
      settings: EnvironmentSettings.tryFromJson(rawSettings),
      weather: weather,
      weatherSourceLabel: raw['weatherSourceLabel'] is String
          ? raw['weatherSourceLabel'] as String
          : null,
      surface: surface,
      settlements: settlements,
      snow: snow,
      fords: fords,
      surfaceCoverage: _readDouble(raw['surfaceCoverage']),
      rasterCoverage: _readDouble(raw['rasterCoverage']),
      hasForecast: raw['hasForecast'] == true,
      outlook: WeatherOutlook.tryFromJson(raw['outlook']),
      ice: IceEstimate.tryFromJson(raw['ice']),
      updatedAt: _readDateTime(raw['updatedAtMs']),
      warning: raw['warning'] is String ? raw['warning'] as String : null,
    );
  }

  static Map<String, dynamic> _weatherToJson(WeatherSample sample) => {
    'distanceM': sample.distanceM,
    'timeUtcMs': sample.timeUtc.millisecondsSinceEpoch,
    'lat': sample.lat,
    'lon': sample.lon,
    'elevationM': sample.elevationM,
    'tempC': sample.tempC,
    'apparentC': sample.apparentC,
    'humidityPct': sample.humidityPct,
    'precipMm': sample.precipMm,
    'rainMm': sample.rainMm,
    'et0Mm': sample.et0Mm,
    'windKmh': sample.windKmh,
    'snowfallCm': sample.snowfallCm,
    'snowDepthM': sample.snowDepthM,
    'soilMoistureTop': sample.soilMoistureTop,
    'soilMoistureDeep': sample.soilMoistureDeep,
    'soilMoistureEff': sample.soilMoistureEff,
    if (sample.freezingLevelM != null) 'freezingLevelM': sample.freezingLevelM,
    if (sample.windDirectionDeg != null) 'windDir': sample.windDirectionDeg,
    if (sample.weatherCode != null) 'weatherCode': sample.weatherCode,
    'mode': sample.mode.name,
    'avgTemp5C': sample.avgTemp5C,
    'frozenDays': sample.frozenDays,
    'priorTmaxC': sample.priorTmaxC,
    'priorPrecipMm': sample.priorPrecipMm,
  };

  static WeatherSample? _weatherFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final timeMs = raw['timeUtcMs'];
    final mode = _readEnum(WeatherMode.values, raw['mode']);
    if (timeMs is! num || !timeMs.isFinite || mode == null) return null;
    return WeatherSample(
      distanceM: _readDouble(raw['distanceM']),
      timeUtc: DateTime.fromMillisecondsSinceEpoch(timeMs.round(), isUtc: true),
      lat: _readDouble(raw['lat']),
      lon: _readDouble(raw['lon']),
      elevationM: _readDouble(raw['elevationM']),
      tempC: _readDouble(raw['tempC']),
      apparentC: _readDouble(raw['apparentC']),
      humidityPct: _readDouble(raw['humidityPct']),
      precipMm: _readDouble(raw['precipMm']),
      rainMm: _readDouble(raw['rainMm']),
      et0Mm: _readDouble(raw['et0Mm']),
      windKmh: _readDouble(raw['windKmh']),
      snowfallCm: _readDouble(raw['snowfallCm']),
      snowDepthM: _readDouble(raw['snowDepthM']),
      soilMoistureTop: _readDouble(raw['soilMoistureTop']),
      soilMoistureDeep: _readDouble(raw['soilMoistureDeep']),
      soilMoistureEff: _readDouble(raw['soilMoistureEff']),
      freezingLevelM: raw['freezingLevelM'] is num
          ? _readDouble(raw['freezingLevelM'])
          : null,
      mode: mode,
      windDirectionDeg: raw['windDir'] is num
          ? _readDouble(raw['windDir'])
          : null,
      weatherCode: raw['weatherCode'] is num
          ? _readInt(raw['weatherCode'])
          : null,
      avgTemp5C: _readDouble(raw['avgTemp5C']),
      frozenDays: _readInt(raw['frozenDays']),
      priorTmaxC: _readDouble(raw['priorTmaxC']),
      priorPrecipMm: _readDouble(raw['priorPrecipMm']),
    );
  }

  static Map<String, dynamic> _runToJson(SurfaceRun run) => {
    'startM': run.startM,
    'endM': run.endM,
    'type': run.type.name,
    'wetness': run.wetness.name,
    'confidence': run.confidence,
    'isBog': run.isBog,
    if (run.bogKind != null) 'bogKind': run.bogKind,
    'bogFactor': run.bogFactor,
    'bogConfidence': run.bogConfidence,
    'surfaceSource': run.surfaceSource,
    'urbanity': run.urbanity,
    'roadClass': run.roadClass.name,
    'isFord': run.isFord,
    'isWater': run.isWater,
    'factor': run.factor,
    'surfaceFactor': run.surfaceFactor,
    'heatFactor': run.heatFactor,
    'snowFactor': run.snowFactor,
    'shoeFactor': run.shoeFactor,
    if (run.effectiveSnowDepthM > 0)
      'effectiveSnowDepthM': run.effectiveSnowDepthM,
    if (run.tempC != null) 'tempC': run.tempC,
    if (run.freshSnowCm > 0) 'freshSnowCm': run.freshSnowCm,
    if (run.crustFactor != 1.0) 'crustFactor': run.crustFactor,
  };

  static SurfaceRun? _runFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final start = _readDouble(raw['startM'], double.nan);
    final end = _readDouble(raw['endM'], double.nan);
    if (!start.isFinite || !end.isFinite || end < start) return null;
    return SurfaceRun(
      startM: start,
      endM: end,
      type: _readEnum(SurfaceType.values, raw['type']) ?? SurfaceType.unknown,
      wetness: _readEnum(Wetness.values, raw['wetness']) ?? Wetness.dry,
      confidence: _readDouble(raw['confidence']),
      isBog: raw['isBog'] == true,
      bogKind: raw['bogKind'] is String ? raw['bogKind'] as String : null,
      bogFactor: _readDouble(raw['bogFactor'], 1),
      bogConfidence: _readDouble(raw['bogConfidence'], 1),
      surfaceSource: raw['surfaceSource'] is String
          ? raw['surfaceSource'] as String
          : 'default',
      urbanity: _readDouble(raw['urbanity']),
      roadClass:
          _readEnum(RoadClass.values, raw['roadClass']) ?? RoadClass.unpaved,
      isFord: raw['isFord'] == true,
      isWater: raw['isWater'] == true,
      factor: _readDouble(raw['factor'], 1),
      surfaceFactor: _readDouble(raw['surfaceFactor'], 1),
      heatFactor: _readDouble(raw['heatFactor'], 1),
      snowFactor: _readDouble(raw['snowFactor'], 1),
      shoeFactor: _readDouble(raw['shoeFactor'], 1),
      effectiveSnowDepthM: _readDouble(raw['effectiveSnowDepthM']),
      tempC: raw.containsKey('tempC') ? _readDouble(raw['tempC']) : null,
      freshSnowCm: _readDouble(raw['freshSnowCm']),
      crustFactor: _readDouble(raw['crustFactor'], 1),
    );
  }

  static SettlementRun? _settlementFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final start = _readDouble(raw['startM'], double.nan);
    final end = _readDouble(raw['endM'], double.nan);
    final context = _readEnum(SettlementContext.values, raw['context']);
    if (!start.isFinite || !end.isFinite || end < start || context == null) {
      return null;
    }
    return SettlementRun(
      startM: start,
      endM: end,
      context: context,
      urbanity: _readDouble(raw['urbanity']),
      confidence: _readDouble(raw['confidence']),
    );
  }

  static SnowEstimate? _snowFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final start = _readDouble(raw['startM'], double.nan);
    final end = _readDouble(raw['endM'], double.nan);
    if (!start.isFinite || !end.isFinite || end < start) return null;
    final probabilities = <SnowState, double>{};
    final rawProbabilities = raw['probabilities'];
    if (rawProbabilities is Map) {
      for (final entry in rawProbabilities.entries) {
        final state = _readEnum(SnowState.values, entry.key);
        if (state == null || entry.value is! num) continue;
        probabilities[state] = _readDouble(entry.value);
      }
    }
    if (probabilities.isEmpty) return null;
    return SnowEstimate(
      startM: start,
      endM: end,
      effectiveDepthM: _readDouble(raw['effectiveDepthM']),
      probabilities: probabilities,
    );
  }

  static Ford? _fordFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final distance = _readDouble(raw['distanceM'], double.nan);
    if (!distance.isFinite) return null;
    return Ford(
      distanceM: distance,
      confirmed: raw['confirmed'] == true,
      widthM: raw['widthM'] is num ? _readDouble(raw['widthM']) : null,
    );
  }

  static double _readDouble(dynamic value, [double fallback = 0]) =>
      value is num && value.isFinite ? value.toDouble() : fallback;

  static int _readInt(dynamic value, [int fallback = 0]) =>
      value is num && value.isFinite ? value.round() : fallback;

  static DateTime? _readDateTime(dynamic value) {
    if (value is! num || !value.isFinite) return null;
    return DateTime.fromMillisecondsSinceEpoch(value.round(), isUtc: true);
  }

  static T? _readEnum<T extends Enum>(List<T> values, dynamic raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}
