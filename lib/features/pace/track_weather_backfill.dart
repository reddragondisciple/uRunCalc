/// Догрузка архивной погоды для сводок без окружения.
///
/// Старая сводка хранит классы покрытия, время старта, координаты и время,
/// но не GPX. Поэтому окружение считается по классам: множитель покрытия и
/// погода в точке старта на время трека. Геометрия недоступна, поэтому
/// урбанизация принимается нулевой, асфальтовые классы — как дорога, остальные
/// — как грунт вне населённых пунктов.
///
/// Без этого тренировки без погоды участвуют в личной модели ненормированными,
/// а погода цели умножается поверх них: прогноз завышается (см. бэктест K40).
library;

import 'dart:math' as math;

import 'calibration.dart';
import 'environment_data.dart';
import 'environment_factors.dart';
import 'environment_sampling.dart';
import 'factor_profile.dart';
import 'nasa_power_provider.dart';
import 'open_meteo_provider.dart';
import 'weather_core.dart';
import 'weather_fallback_provider.dart';

/// Шаг запроса погоды по времени трека, сек.
const double backfillSampleStepSec = 3600;

/// Провайдер истории: тот же порядок, что и у основного окружения.
WeatherProvider historicalWeatherProvider() {
  return FallbackWeatherProvider(
    primary: OpenMeteoProvider(),
    fallback: NasaPowerProvider(),
  );
}

/// Нужна ли сводке догрузка: есть классы покрытия, время и место старта, но
/// нет множителей окружения.
bool canBackfillWeather(CalibrationTrack track) {
  if (track.referenceOnly) return false;
  if (track.hasWeatherNormalization) return false;
  if (track.classes.isEmpty) return false;
  if (track.startLat == null || track.startLon == null) return false;
  final moving = track.movingSec;
  return moving != null && moving > 0;
}

/// Длительность трека для запроса погоды, сек: по таймированному темпу с
/// учётом пауз, иначе ходовое время.
double trackWindowSec(CalibrationTrack track) {
  final timed = track.timedPaceSecPerKm;
  if (timed != null && timed > 0 && track.totalKm > 0) {
    return timed * track.totalKm;
  }
  return track.movingSec ?? 0;
}

/// Моменты, в которые берётся погода: старт и затем каждый час окна.
List<DateTime> trackWeatherTimes(DateTime startUtc, double windowSec) {
  final start = startUtc.toUtc();
  final count = math.max(1, (windowSec / backfillSampleStepSec).ceil());
  return [
    for (var k = 0; k < count; k++)
      start.add(Duration(seconds: (k * backfillSampleStepSec).round())),
  ];
}

/// Множитель окружения по классам покрытия, усреднённый по погодным точкам
/// трека. Обувь не входит: её нормализует сам трек.
Map<SurfaceType, double> classEnvironmentFromWeather({
  required Iterable<SurfaceType> types,
  required List<WeatherSample> samples,
  required FactorProfile profile,
  bool groomed = false,
}) {
  if (samples.isEmpty) return const {};
  final result = <SurfaceType, double>{};
  for (final type in types) {
    var sum = 0.0;
    for (final sample in samples) {
      sum += _sampleFactor(type, sample, profile, groomed: groomed);
    }
    result[type] = sum / samples.length;
  }
  return result;
}

double _sampleFactor(
  SurfaceType type,
  WeatherSample sample,
  FactorProfile profile, {
  required bool groomed,
}) {
  final roadClass = _roadFor(type);
  return segmentFactor(
    surface: type,
    wetness: wetnessFromSoil(sample.soilMoistureEff, profile),
    isBog: false,
    bogFactorValue: 1,
    shoe: null,
    isFord: false,
    heatFactorValue: heatFactor(sample.apparentC, profile),
    snowFactorValue: snowFactor(
      snowDepthM: sample.snowDepthM,
      tempC: sample.tempC,
      freshSnowCm: sample.snowfallCm,
      urbanity: 0,
      roadClass: roadClass,
      groomed: groomed,
      profile: profile,
    ),
    snowDepthM: effectiveSnowDepth(
      snowDepthM: sample.snowDepthM,
      urbanity: 0,
      roadClass: roadClass,
      groomed: groomed,
      profile: profile,
    ),
    tempC: sample.tempC,
    prevAvgTempC: sample.avgTemp5C,
    profile: profile,
  );
}

RoadClass _roadFor(SurfaceType type) {
  return switch (type) {
    SurfaceType.asphalt ||
    SurfaceType.concrete ||
    SurfaceType.pavingStones => RoadClass.pavedLocal,
    _ => RoadClass.unpaved,
  };
}

/// Итог догрузки: обновлённый список треков в том же порядке.
class TrackWeatherBackfill {
  const TrackWeatherBackfill({
    required this.tracks,
    required this.updated,
    required this.failedIds,
  });

  final List<CalibrationTrack> tracks;

  /// Сколько сводок получили окружение.
  final int updated;

  /// Сводки, для которых погоду получить не удалось.
  final Set<String> failedIds;
}

/// Догружает архивную погоду для сводок без окружения.
///
/// [skipIds] — сводки, которые уже не удалось догрузить в этом сеансе: их не
/// запрашиваем снова, чтобы не долбить сеть при каждом прогнозе.
Future<TrackWeatherBackfill> backfillTrackWeather({
  required List<CalibrationTrack> tracks,
  required WeatherProvider provider,
  required FactorProfile profile,
  Set<String> skipIds = const {},
}) async {
  final result = <CalibrationTrack>[];
  final failed = <String>{};
  var updated = 0;
  for (final track in tracks) {
    if (!canBackfillWeather(track) || skipIds.contains(track.id)) {
      result.add(track);
      continue;
    }
    final done = await _backfillOne(track, provider, profile);
    if (done == null) {
      failed.add(track.id);
      result.add(track);
    } else {
      result.add(done);
      updated++;
    }
  }
  return TrackWeatherBackfill(
    tracks: result,
    updated: updated,
    failedIds: failed,
  );
}

Future<CalibrationTrack?> _backfillOne(
  CalibrationTrack track,
  WeatherProvider provider,
  FactorProfile profile,
) async {
  final point = WeatherSamplePoint(
    index: 0,
    distanceM: 0,
    lat: track.startLat!,
    lon: track.startLon!,
    elevationM: _elevationOf(track),
  );
  final times = trackWeatherTimes(track.createdAt, trackWindowSec(track));
  final queries = [
    for (final time in times) WeatherQuery(point: point, timeUtc: time),
  ];
  try {
    final fetched = await provider.fetch(queries: queries, profile: profile);
    if (fetched.mode == WeatherMode.normals || fetched.samples.isEmpty) {
      return null;
    }
    final factors = classEnvironmentFromWeather(
      types: track.classes.keys,
      samples: fetched.samples,
      profile: profile,
      groomed: track.scenario == CalibrationScenario.snow,
    );
    if (factors.isEmpty) return null;
    return track.withClassEnvironment(factors);
  } catch (_) {
    return null;
  }
}

double _elevationOf(CalibrationTrack track) {
  final low = track.minEleM;
  final high = track.maxEleM;
  if (low == null || high == null) return 0;
  return (low + high) / 2;
}
