/// Общие типы провайдеров погоды: запрос, результат, исключение и
/// интерполяция значений между точками.
library;

import 'dart:async';

import 'environment_data.dart';
import 'environment_sampling.dart';
import 'factor_profile.dart';

/// Горизонт прогноза Open-Meteo в днях. Дальше отдаём климатические нормы.
const int forecastHorizonDays = 16;

/// Горизонт прогноза Visual Crossing. У сервиса 15 дней модельного прогноза;
/// дальше доступен статистический прогноз.
const int visualCrossingForecastHorizonDays = 15;

/// Дата [date] дальше окна прогноза?
///
/// Сравниваются календарные дни, а не точное время: прогноз задаётся датой,
/// поэтому «через 16 дней и 20 часов» — это уже 17-е сутки без прогноза.
bool beyondForecastWindow(
  DateTime date, {
  DateTime? now,
  int horizonDays = forecastHorizonDays,
}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(date.year, date.month, date.day);
  return day.difference(today).inDays > horizonDays;
}

/// Куда складывать израсходованные записи API. Реализация живёт отдельно от
/// провайдера, чтобы чистый сетевой модуль не зависел от `SharedPreferences`.
abstract class WeatherQuotaSink {
  Future<void> add(int records);
}

/// Провайдер, который тарифицирует каждую точку и потому ограничивает их
/// число в одном запросе.
///
/// Нужен сервису окружения: погода запрашивается двумя пакетами (сразу после
/// трека и после OSM), но суммарно точек должно остаться не больше лимита.
abstract interface class WeatherPointLimit {
  /// Максимум точек в одном запросе; `null` — без ограничения.
  int? get pointLimit;
}

/// Запрос погоды для одной точки трека.
class WeatherQuery {
  const WeatherQuery({required this.point, required this.timeUtc});

  final WeatherSamplePoint point;
  final DateTime timeUtc;
}

/// Результат запроса погоды.
class WeatherFetchResult {
  const WeatherFetchResult({
    required this.samples,
    required this.mode,
    required this.hasWeatherBand,
    this.outlook,
    this.warning,
    this.sourceLabel,
  });

  final List<WeatherSample> samples;
  final WeatherMode mode;

  /// `false` — только нормы, погодную полосу не рисуем.
  final bool hasWeatherBand;

  /// Оператор, который фактически отдал данные: выбранный источник или
  /// резервный, если основной не ответил. `null` — провайдер не сообщил.
  final String? sourceLabel;

  /// Подробности вокруг старта из того же ответа. `null` — данных нет.
  final WeatherOutlook? outlook;
  final String? warning;
}

/// Контракт провайдера погоды.
abstract class WeatherProvider {
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  });
}

/// Open-Meteo: бесплатный для некоммерческого использования.

WeatherSample interpolatedWeatherSampleAt(
  List<WeatherSample> points,
  WeatherQuery query,
  double distance,
) {
  if (points.length == 1 || distance <= points.first.distanceM) {
    return copyWeatherSampleForQuery(points.first, query);
  }
  if (distance >= points.last.distanceM) {
    return copyWeatherSampleForQuery(points.last, query);
  }
  var lower = points.first;
  var upper = points.last;
  for (var i = 0; i < points.length - 1; i++) {
    if (distance >= points[i].distanceM &&
        distance <= points[i + 1].distanceM) {
      lower = points[i];
      upper = points[i + 1];
      break;
    }
  }
  final span = upper.distanceM - lower.distanceM;
  final t = span <= 0 ? 0.0 : (distance - lower.distanceM) / span;
  double lerp(double a, double b) => a + (b - a) * t;
  final freezingA = lower.freezingLevelM;
  final freezingB = upper.freezingLevelM;
  final freezing = freezingA == null || freezingB == null
      ? (t < 0.5 ? freezingA : freezingB)
      : lerp(freezingA, freezingB);

  return WeatherSample(
    distanceM: query.point.distanceM,
    timeUtc: query.timeUtc,
    lat: query.point.lat,
    lon: query.point.lon,
    elevationM: query.point.elevationM,
    tempC: lerp(lower.tempC, upper.tempC),
    apparentC: lerp(lower.apparentC, upper.apparentC),
    humidityPct: lerp(lower.humidityPct, upper.humidityPct),
    precipMm: lerp(lower.precipMm, upper.precipMm),
    rainMm: lerp(lower.rainMm, upper.rainMm),
    et0Mm: lerp(lower.et0Mm, upper.et0Mm),
    windKmh: lerp(lower.windKmh, upper.windKmh),
    snowfallCm: lerp(lower.snowfallCm, upper.snowfallCm),
    snowDepthM: lerp(lower.snowDepthM, upper.snowDepthM),
    soilMoistureTop: lerp(lower.soilMoistureTop, upper.soilMoistureTop),
    soilMoistureDeep: lerp(lower.soilMoistureDeep, upper.soilMoistureDeep),
    soilMoistureEff: lerp(lower.soilMoistureEff, upper.soilMoistureEff),
    freezingLevelM: freezing,
    mode: lower.mode,
    windDirectionDeg: t < 0.5 ? lower.windDirectionDeg : upper.windDirectionDeg,
    weatherCode: t < 0.5 ? lower.weatherCode : upper.weatherCode,
    avgTemp5C: lerp(lower.avgTemp5C, upper.avgTemp5C),
    frozenDays: lerp(
      lower.frozenDays.toDouble(),
      upper.frozenDays.toDouble(),
    ).round(),
  );
}

/// Копия сэмпла с координатами и временем запроса.
WeatherSample copyWeatherSampleForQuery(
  WeatherSample sample,
  WeatherQuery query,
) {
  return WeatherSample(
    distanceM: query.point.distanceM,
    timeUtc: query.timeUtc,
    lat: query.point.lat,
    lon: query.point.lon,
    elevationM: query.point.elevationM,
    tempC: sample.tempC,
    apparentC: sample.apparentC,
    humidityPct: sample.humidityPct,
    precipMm: sample.precipMm,
    rainMm: sample.rainMm,
    et0Mm: sample.et0Mm,
    windKmh: sample.windKmh,
    snowfallCm: sample.snowfallCm,
    snowDepthM: sample.snowDepthM,
    soilMoistureTop: sample.soilMoistureTop,
    soilMoistureDeep: sample.soilMoistureDeep,
    soilMoistureEff: sample.soilMoistureEff,
    freezingLevelM: sample.freezingLevelM,
    mode: sample.mode,
    windDirectionDeg: sample.windDirectionDeg,
    weatherCode: sample.weatherCode,
    avgTemp5C: sample.avgTemp5C,
    frozenDays: sample.frozenDays,
  );
}

/// Тип для читаемости `hourly` в разборе.
typedef HourlyMap = Map<dynamic, dynamic>;

class WeatherChunk {
  const WeatherChunk({required this.samples, this.outlook});

  final List<WeatherSample> samples;
  final WeatherOutlook? outlook;
}

/// Ошибка провайдера погоды.
class WeatherException implements Exception {
  const WeatherException(this.message);

  final String message;

  @override
  String toString() => message;
}
