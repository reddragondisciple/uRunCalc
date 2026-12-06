/// Крайние значения погоды за время трека.
///
/// Сырые почасовые сэмплы не храним: после импорта достаточно минимумов и
/// максимумов, суммы осадков и режима (история или климатические нормы).
library;

import 'dart:math' as math;

import 'environment_data.dart';

/// Погода трека в компактном виде.
class WeatherSummary {
  const WeatherSummary({
    required this.mode,
    this.tempMinC,
    this.tempMaxC,
    this.apparentMinC,
    this.apparentMaxC,
    this.precipMm,
    this.precipMinMm,
    this.precipMaxMm,
    this.humidityMinPct,
    this.humidityMaxPct,
    this.soilMoistureMin,
    this.soilMoistureMax,
    this.snowDepthMinM,
    this.snowDepthMaxM,
    this.windMaxKmh,
    this.windDirectionDeg,
  });

  /// Откуда данные: история, прогноз или климатические нормы.
  final WeatherMode mode;

  final double? tempMinC;
  final double? tempMaxC;
  final double? apparentMinC;
  final double? apparentMaxC;

  /// Сумма осадков за трек, мм.
  final double? precipMm;

  /// Осадки в самом сухом и самом влажном сэмпле, мм.
  final double? precipMinMm;
  final double? precipMaxMm;

  final double? humidityMinPct;
  final double? humidityMaxPct;

  /// Влажность верхнего слоя почвы, доля 0..1.
  final double? soilMoistureMin;
  final double? soilMoistureMax;

  /// Глубина снега, м.
  final double? snowDepthMinM;
  final double? snowDepthMaxM;

  /// Максимальная скорость ветра, км/ч.
  final double? windMaxKmh;

  /// Направление ветра в самом ветреном сэмпле, градусы.
  final double? windDirectionDeg;

  bool get isNormals => mode == WeatherMode.normals;

  bool get hasTemperature => tempMinC != null && tempMaxC != null;

  bool get hasApparent => apparentMinC != null && apparentMaxC != null;

  bool get hasWind => windMaxKmh != null;

  bool get hasPrecipitation => precipMm != null;

  bool get hasPrecipRange =>
      precipMinMm != null && precipMaxMm != null && precipMaxMm! > precipMinMm!;

  bool get hasHumidity =>
      humidityMinPct != null && humidityMaxPct != null && humidityMaxPct! > 0;

  bool get hasSoilMoisture =>
      soilMoistureMin != null &&
      soilMoistureMax != null &&
      soilMoistureMax! > 0;

  /// Снег показываем, только если он реально был: нулевую глубину на летнем
  /// треке считать данными нельзя.
  bool get hasSnow =>
      snowDepthMinM != null && snowDepthMaxM != null && snowDepthMaxM! > 0.005;

  bool get isEmpty =>
      !hasTemperature &&
      !hasPrecipitation &&
      !hasHumidity &&
      !hasSoilMoisture &&
      !hasSnow;

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    if (tempMinC != null) 'tempMin': tempMinC,
    if (tempMaxC != null) 'tempMax': tempMaxC,
    if (apparentMinC != null) 'apparentMin': apparentMinC,
    if (apparentMaxC != null) 'apparentMax': apparentMaxC,
    if (precipMm != null) 'precip': precipMm,
    if (precipMinMm != null) 'precipMin': precipMinMm,
    if (precipMaxMm != null) 'precipMax': precipMaxMm,
    if (humidityMinPct != null) 'humidityMin': humidityMinPct,
    if (humidityMaxPct != null) 'humidityMax': humidityMaxPct,
    if (soilMoistureMin != null) 'soilMin': soilMoistureMin,
    if (soilMoistureMax != null) 'soilMax': soilMoistureMax,
    if (snowDepthMinM != null) 'snowMin': snowDepthMinM,
    if (snowDepthMaxM != null) 'snowMax': snowDepthMaxM,
    if (windMaxKmh != null) 'windMax': windMaxKmh,
    if (windDirectionDeg != null) 'windDir': windDirectionDeg,
  };

  static WeatherSummary? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final mode = _mode(raw['mode']);
    if (mode == null) return null;
    final weather = WeatherSummary(
      mode: mode,
      tempMinC: _double(raw['tempMin']),
      tempMaxC: _double(raw['tempMax']),
      apparentMinC: _double(raw['apparentMin']),
      apparentMaxC: _double(raw['apparentMax']),
      precipMm: _double(raw['precip']),
      precipMinMm: _double(raw['precipMin']),
      precipMaxMm: _double(raw['precipMax']),
      humidityMinPct: _double(raw['humidityMin']),
      humidityMaxPct: _double(raw['humidityMax']),
      soilMoistureMin: _double(raw['soilMin']),
      soilMoistureMax: _double(raw['soilMax']),
      snowDepthMinM: _double(raw['snowMin']),
      snowDepthMaxM: _double(raw['snowMax']),
      windMaxKmh: _double(raw['windMax']),
      windDirectionDeg: _double(raw['windDir']),
    );
    return weather.isEmpty ? null : weather;
  }

  /// Собирает сводку из сэмплов. `null` — сэмплов нет.
  static WeatherSummary? fromSamples(List<WeatherSample> samples) {
    if (samples.isEmpty) return null;

    double? minOf(double Function(WeatherSample) read) {
      double? result;
      for (final sample in samples) {
        final value = read(sample);
        if (!value.isFinite) continue;
        result = result == null ? value : (value < result ? value : result);
      }
      return result;
    }

    double? maxOf(double Function(WeatherSample) read) {
      double? result;
      for (final sample in samples) {
        final value = read(sample);
        if (!value.isFinite) continue;
        result = result == null ? value : (value > result ? value : result);
      }
      return result;
    }

    var precip = 0.0;
    var hasPrecip = false;
    for (final sample in samples) {
      if (!sample.precipMm.isFinite) continue;
      precip += sample.precipMm;
      hasPrecip = true;
    }

    double? windMax;
    double? windDirection;
    for (final sample in samples) {
      if (!sample.windKmh.isFinite) continue;
      if (windMax == null || sample.windKmh > windMax) {
        windMax = sample.windKmh;
        windDirection = sample.windDirectionDeg;
      }
    }

    final weather = WeatherSummary(
      mode: samples.any((sample) => sample.mode == WeatherMode.normals)
          ? WeatherMode.normals
          : samples.first.mode,
      tempMinC: minOf((sample) => sample.tempC),
      tempMaxC: maxOf((sample) => sample.tempC),
      apparentMinC: minOf((sample) => sample.apparentC),
      apparentMaxC: maxOf((sample) => sample.apparentC),
      precipMm: hasPrecip ? precip : null,
      precipMinMm: minOf((sample) => sample.precipMm),
      precipMaxMm: maxOf((sample) => sample.precipMm),
      humidityMinPct: minOf((sample) => sample.humidityPct),
      humidityMaxPct: maxOf((sample) => sample.humidityPct),
      soilMoistureMin: minOf((sample) => sample.soilMoistureTop),
      soilMoistureMax: maxOf((sample) => sample.soilMoistureTop),
      snowDepthMinM: minOf((sample) => sample.snowDepthM),
      snowDepthMaxM: maxOf((sample) => sample.snowDepthM),
      windMaxKmh: windMax,
      windDirectionDeg: windDirection,
    );
    return weather.isEmpty ? null : weather;
  }

  static WeatherMode? _mode(dynamic raw) {
    if (raw is! String) return null;
    for (final mode in WeatherMode.values) {
      if (mode.name == raw) return mode;
    }
    return null;
  }

  static double? _double(dynamic value) {
    if (value is! num || !value.isFinite) return null;
    return value.toDouble();
  }
}

/// Показание погоды в произвольной точке трека.
///
/// Используется там, где нет отдельного сэмпла: карта, сегмент профиля.
class WeatherReading {
  const WeatherReading({
    required this.distanceM,
    required this.timeUtc,
    required this.tempC,
    required this.apparentC,
    required this.humidityPct,
    required this.precipMm,
    required this.windKmh,
    this.windDirectionDeg,
    this.soilMoistureEff,
    this.snowDepthM,
  });

  final double distanceM;
  final DateTime? timeUtc;
  final double tempC;
  final double apparentC;
  final double humidityPct;
  final double precipMm;
  final double windKmh;
  final double? windDirectionDeg;
  final double? soilMoistureEff;
  final double? snowDepthM;
}

/// Погода на расстоянии [distanceM] по соседним сэмплам.
///
/// За пределами массива возвращается крайний сэмпл: для карты и сегмента
/// лучше показать ближайшую погоду, чем ничего. `null` — сэмплов нет.
WeatherReading? weatherAtDistance(
  List<WeatherSample> samples,
  double distanceM,
) {
  if (samples.isEmpty) return null;
  final sorted = [...samples]
    ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
  if (sorted.length == 1 || distanceM <= sorted.first.distanceM) {
    return _readingOf(sorted.first);
  }
  if (distanceM >= sorted.last.distanceM) {
    return _readingOf(sorted.last);
  }

  var lower = sorted.first;
  var upper = sorted.last;
  for (var i = 0; i < sorted.length - 1; i++) {
    if (distanceM >= sorted[i].distanceM &&
        distanceM <= sorted[i + 1].distanceM) {
      lower = sorted[i];
      upper = sorted[i + 1];
      break;
    }
  }
  final span = upper.distanceM - lower.distanceM;
  final t = span <= 0 ? 0.0 : (distanceM - lower.distanceM) / span;
  double lerp(double a, double b) => a + (b - a) * t;
  final startMs = lower.timeUtc.millisecondsSinceEpoch;
  final endMs = upper.timeUtc.millisecondsSinceEpoch;
  return WeatherReading(
    distanceM: distanceM,
    timeUtc: DateTime.fromMillisecondsSinceEpoch(
      (startMs + (endMs - startMs) * t).round(),
      isUtc: true,
    ),
    tempC: lerp(lower.tempC, upper.tempC),
    apparentC: lerp(lower.apparentC, upper.apparentC),
    humidityPct: lerp(lower.humidityPct, upper.humidityPct),
    precipMm: lerp(lower.precipMm, upper.precipMm),
    windKmh: lerp(lower.windKmh, upper.windKmh),
    windDirectionDeg: t < 0.5 ? lower.windDirectionDeg : upper.windDirectionDeg,
    soilMoistureEff: _lerpNullable(
      lower.soilMoistureEff,
      upper.soilMoistureEff,
      t,
    ),
    snowDepthM: _lerpNullable(lower.snowDepthM, upper.snowDepthM, t),
  );
}

double? _lerpNullable(double? a, double? b, double t) {
  if (a == null) return b;
  if (b == null) return a;
  return a + (b - a) * t;
}

WeatherReading _readingOf(WeatherSample sample) => WeatherReading(
  distanceM: sample.distanceM,
  timeUtc: sample.timeUtc,
  tempC: sample.tempC,
  apparentC: sample.apparentC,
  humidityPct: sample.humidityPct,
  precipMm: sample.precipMm,
  windKmh: sample.windKmh,
  windDirectionDeg: sample.windDirectionDeg,
  soilMoistureEff: sample.soilMoistureEff,
  snowDepthM: sample.snowDepthM,
);

/// Собирает подробную сводку вокруг старта из уже загруженного часового ряда.
///
/// [timesUtc] и остальные массивы выровнены по индексу. Новых запросов нет:
/// провайдер передаёт сюда тот же ответ, из которого взяты сэмплы.
WeatherOutlook? buildWeatherOutlook({
  required DateTime startUtc,
  required List<DateTime> timesUtc,
  required List<num?> temperatures,
  required List<num?> apparentTemperatures,
  List<num?> humidityPct = const [],
  required List<num?> precipitationMm,
  required List<num?> windKmh,
  List<num?> windDirectionDeg = const [],
  List<num?> soilMoistureEff = const [],
  List<num?> snowDepthM = const [],
  DateTime Function(DateTime utc)? toLocal,
  int previousDayCount = 4,
}) {
  if (timesUtc.isEmpty || previousDayCount <= 0) return null;
  final localize = toLocal ?? (DateTime utc) => utc.toLocal();
  final startLocal = localize(startUtc);
  final startDate = DateTime.utc(
    startLocal.year,
    startLocal.month,
    startLocal.day,
  );

  final hours = <_OutlookHour>[];
  for (var i = 0; i < timesUtc.length; i++) {
    final local = localize(timesUtc[i]);
    hours.add(
      _OutlookHour(
        local: local,
        temp: i < temperatures.length ? _finite(temperatures[i]) : null,
        apparent: i < apparentTemperatures.length
            ? _finite(apparentTemperatures[i])
            : null,
        humidity: i < humidityPct.length ? _finite(humidityPct[i]) : null,
        precip: i < precipitationMm.length ? _finite(precipitationMm[i]) : null,
        wind: i < windKmh.length ? _finite(windKmh[i]) : null,
        windDirection: i < windDirectionDeg.length
            ? _finite(windDirectionDeg[i])
            : null,
        soil: i < soilMoistureEff.length ? _finite(soilMoistureEff[i]) : null,
        snow: i < snowDepthM.length ? _finite(snowDepthM[i]) : null,
      ),
    );
  }

  bool sameDate(DateTime local, DateTime date) =>
      local.year == date.year &&
      local.month == date.month &&
      local.day == date.day;

  final previousDays = <WeatherDaySummary>[];
  for (var offset = previousDayCount; offset >= 1; offset--) {
    final date = startDate.subtract(Duration(days: offset));
    final following = date.add(const Duration(days: 1));
    final wholeHours = hours.where((hour) => sameDate(hour.local, date));
    // Неполные сутки не выдаём за полную сводку.
    if (wholeHours.length < 18) continue;
    final summary = _periodSummary(wholeHours, precipitationSum: true);
    if (summary == null) continue;
    final dayHours = wholeHours.where(
      (hour) => hour.local.hour >= 6 && hour.local.hour < 18,
    );
    final nightHours = hours.where(
      (hour) =>
          (sameDate(hour.local, date) && hour.local.hour >= 18) ||
          (sameDate(hour.local, following) && hour.local.hour < 6),
    );
    previousDays.add(
      WeatherDaySummary(
        date: date,
        summary: summary,
        day: dayHours.length >= 6
            ? _periodSummary(dayHours, precipitationSum: true)
            : null,
        night: nightHours.length >= 6
            ? _periodSummary(nightHours, precipitationSum: true)
            : null,
      ),
    );
  }

  final nextDate = startDate.add(const Duration(days: 1));
  final dayHours = hours.where(
    (hour) =>
        sameDate(hour.local, startDate) &&
        hour.local.hour >= 6 &&
        hour.local.hour < 18,
  );
  final nightHours = hours.where(
    (hour) =>
        (sameDate(hour.local, startDate) && hour.local.hour >= 18) ||
        (sameDate(hour.local, nextDate) && hour.local.hour < 6),
  );
  final startDay = dayHours.length >= 6
      ? _periodSummary(dayHours, precipitationSum: true)
      : null;
  final startNight = nightHours.length >= 6
      ? _periodSummary(nightHours, precipitationSum: true)
      : null;

  final outlook = WeatherOutlook(
    previousDays: previousDays,
    startDay: startDay,
    startNight: startNight,
  );
  return outlook.isEmpty ? null : outlook;
}

/// Период дня или ночи, собранный по плановым сэмплам гонки.
class WeatherSamplePeriod {
  const WeatherSamplePeriod({
    required this.date,
    required this.isDay,
    required this.summary,
  });

  final DateTime date;
  final bool isDay;
  final WeatherPeriodSummary summary;
}

/// День/ночь по плановым сэмплам. Сумму осадков не считаем: сэмплы редкие,
/// поэтому показываем максимум в отдельном часе.
List<WeatherSamplePeriod> sampleWeatherPeriods(
  List<WeatherSample> samples, {
  DateTime Function(DateTime utc)? toLocal,
  DateTime? excludeDate,
}) {
  if (samples.isEmpty) return const [];
  final localize = toLocal ?? (DateTime utc) => utc.toLocal();
  final groups = <String, List<_OutlookHour>>{};
  final dates = <String, DateTime>{};

  for (final sample in samples) {
    final local = localize(sample.timeUtc);
    final date = DateTime.utc(local.year, local.month, local.day);
    if (excludeDate != null &&
        date.year == excludeDate.year &&
        date.month == excludeDate.month &&
        date.day == excludeDate.day) {
      continue;
    }
    final isDay = local.hour >= 6 && local.hour < 18;
    final key = '${date.year}-${date.month}-${date.day}:${isDay ? 'd' : 'n'}';
    dates[key] = date;
    groups
        .putIfAbsent(key, () => <_OutlookHour>[])
        .add(
          _OutlookHour(
            local: local,
            temp: sample.tempC,
            apparent: sample.apparentC,
            humidity: sample.humidityPct,
            precip: sample.precipMm,
            wind: sample.windKmh,
            windDirection: sample.windDirectionDeg,
            soil: sample.soilMoistureEff,
            snow: sample.snowDepthM,
          ),
        );
  }

  final result = <WeatherSamplePeriod>[];
  for (final entry in groups.entries) {
    final summary = _periodSummary(entry.value, precipitationSum: false);
    if (summary == null) continue;
    final isDay = entry.key.endsWith(':d');
    result.add(
      WeatherSamplePeriod(
        date: dates[entry.key]!,
        isDay: isDay,
        summary: summary,
      ),
    );
  }
  result.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    if (byDate != 0) return byDate;
    return a.isDay == b.isDay ? 0 : (a.isDay ? -1 : 1);
  });
  return result;
}

WeatherPeriodSummary? _periodSummary(
  Iterable<_OutlookHour> hours, {
  required bool precipitationSum,
}) {
  final temps = <double>[];
  final apparent = <double>[];
  final humidity = <double>[];
  final precip = <double>[];
  final winds = <double>[];
  final soils = <double>[];
  final snows = <double>[];
  double? maxWind;
  double? windDirection;
  for (final hour in hours) {
    if (hour.temp != null) temps.add(hour.temp!);
    if (hour.apparent != null) apparent.add(hour.apparent!);
    if (hour.humidity != null) humidity.add(hour.humidity!);
    if (hour.precip != null) precip.add(hour.precip!);
    if (hour.wind != null) {
      winds.add(hour.wind!);
      if (maxWind == null || hour.wind! > maxWind) {
        maxWind = hour.wind;
        windDirection = hour.windDirection;
      }
    }
    if (hour.soil != null) soils.add(hour.soil!);
    if (hour.snow != null) snows.add(hour.snow!);
  }
  if (temps.isEmpty) return null;
  final precipSum = precip.isEmpty
      ? null
      : (precipitationSum
            ? precip.fold<double>(0.0, (sum, value) => sum + value)
            : null);
  final precipMax = precip.isEmpty ? null : precip.reduce(math.max);
  final soilAverage = soils.isEmpty
      ? null
      : soils.fold<double>(0.0, (sum, value) => sum + value) / soils.length;
  return WeatherPeriodSummary(
    tempMinC: temps.reduce(math.min),
    tempMaxC: temps.reduce(math.max),
    apparentMinC: apparent.isEmpty ? null : apparent.reduce(math.min),
    apparentMaxC: apparent.isEmpty ? null : apparent.reduce(math.max),
    humidityMinPct: humidity.isEmpty ? null : humidity.reduce(math.min),
    humidityMaxPct: humidity.isEmpty ? null : humidity.reduce(math.max),
    precipMm: precipSum,
    precipMaxMm: precipMax,
    windMaxKmh: maxWind,
    windDirectionDeg: windDirection,
    soilMoistureEff: soilAverage,
    snowDepthM: snows.isEmpty ? null : snows.reduce(math.max),
  );
}

double? _finite(num? value) =>
    value != null && value.isFinite ? value.toDouble() : null;

class _OutlookHour {
  const _OutlookHour({
    required this.local,
    required this.temp,
    required this.apparent,
    required this.humidity,
    required this.precip,
    required this.wind,
    required this.windDirection,
    required this.soil,
    required this.snow,
  });

  final DateTime local;
  final double? temp;
  final double? apparent;
  final double? humidity;
  final double? precip;
  final double? wind;
  final double? windDirection;
  final double? soil;
  final double? snow;
}
