import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/track_weather_backfill.dart';
import 'package:ultra_run_calc/features/pace/weather_core.dart';

WeatherSample _sample({
  double tempC = 10,
  double apparentC = 10,
  double snowDepthM = 0,
  double snowfallCm = 0,
  double soilEff = 0.2,
  DateTime? time,
}) {
  return WeatherSample(
    distanceM: 0,
    timeUtc: time ?? DateTime.utc(2025, 1, 1, 9),
    lat: 56,
    lon: 38,
    elevationM: 150,
    tempC: tempC,
    apparentC: apparentC,
    humidityPct: 80,
    precipMm: 0,
    rainMm: 0,
    et0Mm: 0,
    windKmh: 5,
    snowfallCm: snowfallCm,
    snowDepthM: snowDepthM,
    soilMoistureTop: soilEff,
    soilMoistureDeep: soilEff,
    soilMoistureEff: soilEff,
    freezingLevelM: null,
    mode: WeatherMode.historical,
  );
}

CalibrationTrack _track({
  String id = 'a',
  double? env,
  bool referenceOnly = false,
  double? startLat = 56,
  double? startLon = 38,
  double? movingSec = 9000,
  Map<SurfaceType, CalibrationAggregate>? classes,
}) {
  return CalibrationTrack(
    id: id,
    name: id,
    scenario: CalibrationScenario.dirtDry,
    totalKm: 30,
    movingKm: 30,
    ascentM: 300,
    flatPaceSecPerKm: 400,
    classifiedShare: 0,
    movingSec: movingSec,
    startLat: startLat,
    startLon: startLon,
    referenceOnly: referenceOnly,
    classes:
        classes ??
        {
          SurfaceType.dirt: CalibrationAggregate(
            distanceM: 30000,
            flatSec: 12000,
            environmentFactor: env,
          ),
        },
    createdAt: DateTime.utc(2025, 1, 1, 9),
  );
}

class _FakeWeather implements WeatherProvider {
  _FakeWeather(this.result, {this.error = false});

  final WeatherFetchResult result;
  final bool error;
  int calls = 0;

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    calls++;
    if (error) throw StateError('нет сети');
    return result;
  }
}

void main() {
  final profile = FactorProfile.defaults();

  test('запросы погоды идут от старта каждый час', () {
    final times = trackWeatherTimes(DateTime.utc(2025, 1, 1, 9), 3.5 * 3600);
    expect(times.length, 4);
    expect(times.first, DateTime.utc(2025, 1, 1, 9));
    expect(times.last, DateTime.utc(2025, 1, 1, 12));
    expect(trackWeatherTimes(DateTime.utc(2025, 1, 1), 0).length, 1);
  });

  test('догружаются только сводки с классами, местом и временем', () {
    expect(canBackfillWeather(_track()), isTrue);
    expect(canBackfillWeather(_track(env: 1.1)), isFalse);
    expect(canBackfillWeather(_track(referenceOnly: true)), isFalse);
    expect(canBackfillWeather(_track(startLat: null)), isFalse);
    expect(canBackfillWeather(_track(movingSec: null)), isFalse);
  });

  test('тёплая погода даёт множитель покрытия, холод со снегом выше', () {
    final warm = classEnvironmentFromWeather(
      types: [SurfaceType.asphalt, SurfaceType.dirt],
      samples: [_sample()],
      profile: profile,
    );
    expect(warm[SurfaceType.asphalt], closeTo(1.0, 1e-9));
    expect(warm[SurfaceType.dirt], closeTo(1.05, 1e-9));

    final cold = classEnvironmentFromWeather(
      types: [SurfaceType.dirt],
      samples: [_sample(tempC: -5, apparentC: -5, snowDepthM: 0.3)],
      profile: profile,
    );
    expect(cold[SurfaceType.dirt], greaterThan(1.05));
  });

  test('среднее по точкам трека, а не последняя точка', () {
    final calm = _sample();
    final snowy = _sample(tempC: -5, apparentC: -5, snowDepthM: 0.3);
    final both = classEnvironmentFromWeather(
      types: [SurfaceType.dirt],
      samples: [calm, snowy],
      profile: profile,
    )[SurfaceType.dirt]!;
    final onlyCalm = classEnvironmentFromWeather(
      types: [SurfaceType.dirt],
      samples: [calm],
      profile: profile,
    )[SurfaceType.dirt]!;
    final onlySnowy = classEnvironmentFromWeather(
      types: [SurfaceType.dirt],
      samples: [snowy],
      profile: profile,
    )[SurfaceType.dirt]!;
    expect(both, closeTo((onlyCalm + onlySnowy) / 2, 1e-9));
  });

  test('множитель ставится по классам и не трогает сырое время', () {
    final track = _track(
      classes: {
        SurfaceType.dirt: const CalibrationAggregate(
          distanceM: 20000,
          flatSec: 8000,
        ),
        SurfaceType.asphalt: const CalibrationAggregate(
          distanceM: 10000,
          flatSec: 3000,
        ),
      },
    );
    final updated = track.withClassEnvironment({SurfaceType.dirt: 1.2});
    expect(updated.classes[SurfaceType.dirt]!.environmentFactor, 1.2);
    expect(updated.classes[SurfaceType.asphalt]!.environmentFactor, isNull);
    expect(updated.classes[SurfaceType.dirt]!.flatSec, 8000);
    expect(updated.movingSec, track.movingSec);
    expect(updated.hasWeatherNormalization, isTrue);
  });

  test('догрузка ставит окружение и сохраняет порядок сводок', () async {
    final weather = _FakeWeather(
      WeatherFetchResult(
        samples: [_sample()],
        mode: WeatherMode.historical,
        hasWeatherBand: true,
      ),
    );
    final result = await backfillTrackWeather(
      tracks: [
        _track(id: 'first'),
        _track(id: 'done', env: 1.1),
      ],
      provider: weather,
      profile: profile,
    );
    expect(result.updated, 1);
    expect(result.failedIds, isEmpty);
    expect(result.tracks.map((t) => t.id), ['first', 'done']);
    expect(result.tracks.first.hasWeatherNormalization, isTrue);
    expect(weather.calls, 1);
  });

  test(
    'сбой сети оставляет сводку без окружения и запоминает неудачу',
    () async {
      final weather = _FakeWeather(
        WeatherFetchResult(
          samples: const [],
          mode: WeatherMode.historical,
          hasWeatherBand: false,
        ),
        error: true,
      );
      final result = await backfillTrackWeather(
        tracks: [_track(id: 'offline')],
        provider: weather,
        profile: profile,
      );
      expect(result.updated, 0);
      expect(result.failedIds, {'offline'});
      expect(result.tracks.single.hasWeatherNormalization, isFalse);

      final skipped = await backfillTrackWeather(
        tracks: [_track(id: 'offline')],
        provider: weather,
        profile: profile,
        skipIds: result.failedIds,
      );
      expect(skipped.failedIds, isEmpty);
      expect(weather.calls, 1);
    },
  );

  test('климатические нормы не считаются погодой трека', () async {
    final weather = _FakeWeather(
      WeatherFetchResult(
        samples: [_sample()],
        mode: WeatherMode.normals,
        hasWeatherBand: false,
      ),
    );
    final result = await backfillTrackWeather(
      tracks: [_track(id: 'norm')],
      provider: weather,
      profile: profile,
    );
    expect(result.updated, 0);
    expect(result.failedIds, {'norm'});
  });
}
