import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/gpx_track.dart';
import 'package:ultra_run_calc/features/gpx/parsed_track.dart';
import 'package:ultra_run_calc/features/gpx/track_metrics.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/environment_service.dart';
import 'package:ultra_run_calc/features/pace/ice_estimate.dart';
import 'package:ultra_run_calc/features/pace/ice_provider.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/osm_provider.dart';
import 'package:ultra_run_calc/features/pace/raster_coverage.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';

ParsedTrack _track({int points = 10, double step = 0.001}) {
  final lats = Float64List(points);
  final lons = Float64List(points);
  final eles = Float64List(points);
  for (var i = 0; i < points; i++) {
    lats[i] = 56.0 + i * step;
    lons[i] = 40.0;
    eles[i] = 150 + i.toDouble();
  }
  final track = GpxTrack(
    lats: lats,
    lons: lons,
    eles: eles,
    segmentStarts: const [0],
    waypoints: const [],
    droppedPoints: 0,
  );
  final metrics = computeTrackMetrics(track);
  final whole = computeSegments(metrics, [0, metrics.totalDistance2d]).single;
  return ParsedTrack(
    track: track,
    metrics: metrics,
    candidates: const [],
    totalAscentM: whole.ascentM,
    totalDescentM: whole.descentM,
  );
}

/// OSM, который рисует грунтовую тропу прямо по точкам трека.
class _TrackOsm implements OsmProvider {
  const _TrackOsm();

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    return OsmData(
      features: [
        OsmFeature(
          id: 1,
          tags: const {'highway': 'path', 'surface': 'dirt'},
          geometry: [
            for (final point in points) OsmPoint(point.lat, point.lon),
          ],
        ),
      ],
    );
  }
}

class _GrassOsm implements OsmProvider {
  const _GrassOsm();

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    return OsmData(
      features: [
        OsmFeature(
          id: 3,
          tags: const {'highway': 'path', 'surface': 'grass'},
          geometry: [
            for (final point in points) OsmPoint(point.lat, point.lon),
          ],
        ),
      ],
    );
  }
}

class _WaterOsm implements OsmProvider {
  const _WaterOsm();

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    final lats = points.map((point) => point.lat);
    final lons = points.map((point) => point.lon);
    final minLat = lats.reduce((a, b) => a < b ? a : b) - 0.001;
    final maxLat = lats.reduce((a, b) => a > b ? a : b) + 0.001;
    final minLon = lons.reduce((a, b) => a < b ? a : b) - 0.001;
    final maxLon = lons.reduce((a, b) => a > b ? a : b) + 0.001;
    return OsmData(
      features: [
        OsmFeature(
          id: 2,
          tags: const {'natural': 'water'},
          geometry: [
            OsmPoint(minLat, minLon),
            OsmPoint(minLat, maxLon),
            OsmPoint(maxLat, maxLon),
            OsmPoint(maxLat, minLon),
            OsmPoint(minLat, minLon),
          ],
        ),
      ],
    );
  }
}

class _FakeIce implements IceEstimateProvider {
  double? lat;
  double? lon;

  @override
  Future<IceEstimate?> estimate({
    required double lat,
    required double lon,
    required DateTime startLocal,
  }) async {
    this.lat = lat;
    this.lon = lon;
    return IceEstimate(
      lat: lat,
      lon: lon,
      startDate: startLocal,
      freezeDate: DateTime(2026, 11, 10),
      fdd: 300,
      thicknessCm: 17.8,
      thicknessMinCm: 13.4,
      thicknessMaxCm: 22.3,
      snowCm: 53,
      source: 'test',
    );
  }
}

class _FailingOsm implements OsmProvider {
  const _FailingOsm();

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    throw const OsmException('нет сети');
  }
}

class _CountingFailingOsm implements OsmProvider {
  int calls = 0;

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    calls++;
    throw const OsmException('нет сети');
  }
}

class _FakeWeather implements WeatherProvider {
  const _FakeWeather({
    this.samples = const [],
    this.mode = WeatherMode.historical,
    this.hasWeatherBand = true,
  });

  final List<WeatherSample> samples;
  final WeatherMode mode;
  final bool hasWeatherBand;

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    return WeatherFetchResult(
      samples: samples,
      mode: mode,
      hasWeatherBand: hasWeatherBand,
    );
  }
}

/// Считает сетевые запросы погоды: ключ округляется до часа.
class _CountingWeather implements WeatherProvider {
  int calls = 0;

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    calls++;
    return WeatherFetchResult(
      samples: [_sample()],
      mode: WeatherMode.historical,
      hasWeatherBand: true,
    );
  }
}

/// OSM, который ждёт внешнего сигнала: проверяем, что погода не ждёт его.
class _GatedOsm implements OsmProvider {
  _GatedOsm(this.gate);

  final Future<void> gate;
  int calls = 0;

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    calls++;
    await gate;
    return const OsmData();
  }
}

/// Два участка покрытия: границы дают дополнительные точки погоды.
class _SplitOsm implements OsmProvider {
  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    final mid = points.length ~/ 2;
    return OsmData(
      features: [
        OsmFeature(
          id: 1,
          tags: const {'highway': 'path', 'surface': 'dirt'},
          geometry: [
            for (final point in points.take(mid + 1))
              OsmPoint(point.lat, point.lon),
          ],
        ),
        OsmFeature(
          id: 2,
          tags: const {'highway': 'path', 'surface': 'asphalt'},
          geometry: [
            for (final point in points.skip(mid))
              OsmPoint(point.lat, point.lon),
          ],
        ),
      ],
    );
  }
}

/// Запоминает пакеты запросов и отвечает по одному сэмплу на запрос.
class _QueryWeather implements WeatherProvider {
  final List<List<WeatherQuery>> calls = [];

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    calls.add(queries);
    return WeatherFetchResult(
      samples: [for (final _ in queries) _sample()],
      mode: WeatherMode.historical,
      hasWeatherBand: true,
    );
  }
}

/// Как Visual Crossing: тарифицирует точки и режет пакет до лимита.
class _CappedWeather implements WeatherProvider, WeatherPointLimit {
  _CappedWeather(this.pointLimit);

  @override
  final int? pointLimit;
  final List<List<WeatherQuery>> calls = [];

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    final limit = pointLimit;
    final limited = limit == null || queries.length <= limit
        ? queries
        : queries.take(limit).toList();
    calls.add(limited);
    return WeatherFetchResult(
      samples: [for (final _ in limited) _sample()],
      mode: WeatherMode.historical,
      hasWeatherBand: true,
    );
  }
}

class _FailingWeather implements WeatherProvider {
  const _FailingWeather();

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    throw const WeatherException('нет сети');
  }
}

/// Считает вызовы Overpass: кэш должен схлопнуть повторный расчёт.
class _CountingOsm implements OsmProvider {
  int calls = 0;

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    calls++;
    return OsmData(
      features: [
        OsmFeature(
          id: 1,
          tags: const {'highway': 'path', 'surface': 'dirt'},
          geometry: [
            for (final point in points) OsmPoint(point.lat, point.lon),
          ],
        ),
      ],
    );
  }
}

/// Путь без `surface`: растр может его уточнить.
class _BarePathOsm implements OsmProvider {
  const _BarePathOsm();

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    return OsmData(
      features: [
        OsmFeature(
          id: 1,
          tags: const {'highway': 'path'},
          geometry: [
            for (final point in points) OsmPoint(point.lat, point.lon),
          ],
        ),
      ],
    );
  }
}

class _FakeRaster implements RasterCoverageProvider {
  _FakeRaster(this.candidate, {this.warning});

  final RasterCandidate? candidate;
  final String? warning;
  int calls = 0;

  @override
  Future<RasterCoverageResult> sample({
    required List<TrackSamplePoint> points,
  }) async {
    calls++;
    return RasterCoverageResult(
      candidates: List<RasterCandidate?>.filled(points.length, candidate),
      warning: warning,
    );
  }
}

class _FailingRaster implements RasterCoverageProvider {
  int calls = 0;

  @override
  Future<RasterCoverageResult> sample({
    required List<TrackSamplePoint> points,
  }) async {
    calls++;
    throw const RasterCoverageException('нет сети');
  }
}

/// Запоминает запросы погоды, чтобы проверить времена прибытия.
class _RecordingWeather implements WeatherProvider {
  _RecordingWeather(this.samples);

  final List<WeatherSample> samples;
  List<WeatherQuery> queries = const [];

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    this.queries = queries;
    return WeatherFetchResult(
      samples: samples,
      mode: WeatherMode.historical,
      hasWeatherBand: true,
    );
  }
}

WeatherSample _sample({
  double temp = 15,
  double apparent = 15,
  double soil = 0.45,
  double snowDepth = 0,
  double snowfall = 0,
  double priorTmax = 0,
  double priorPrecip = 0,
  double avgTemp = 0,
  WeatherMode mode = WeatherMode.historical,
}) {
  return WeatherSample(
    distanceM: 0,
    timeUtc: DateTime.utc(2026, 7, 24, 4, 7),
    lat: 56,
    lon: 40,
    elevationM: 150,
    tempC: temp,
    apparentC: apparent,
    humidityPct: 70,
    precipMm: 0,
    rainMm: 0,
    et0Mm: 0,
    windKmh: 5,
    snowfallCm: snowfall,
    snowDepthM: snowDepth,
    priorTmaxC: priorTmax,
    priorPrecipMm: priorPrecip,
    soilMoistureTop: soil,
    soilMoistureDeep: soil,
    soilMoistureEff: soil,
    freezingLevelM: 3000,
    avgTemp5C: avgTemp,
    mode: mode,
  );
}

void main() {
  final profile = FactorProfile.defaults();

  test('surface only: dirt is 1.06, no weather band', () async {
    final data =
        await EnvironmentService(
          osm: const _TrackOsm(),
          weather: const _FakeWeather(),
        ).compute(
          parsed: _track(),
          settings: const EnvironmentSettings(surfaceEnabled: true),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(data.surface, isNotEmpty);
    expect(data.surface.every((run) => run.type == SurfaceType.dirt), isTrue);
    expect(data.surface.first.factor, closeTo(1.06, 0.001));
    expect(data.surface.first.wetness, Wetness.dry);
    expect(data.hasForecast, isFalse);
    expect(data.surfaceCoverage, closeTo(1.0, 0.001));
  });

  test('saturated dirt becomes mud and adds the road shoe factor', () async {
    final data =
        await EnvironmentService(
          osm: const _TrackOsm(),
          weather: _FakeWeather(samples: [_sample(soil: 0.45)]),
        ).compute(
          parsed: _track(),
          settings: EnvironmentSettings(
            surfaceEnabled: true,
            weatherEnabled: true,
            shoesEnabled: true,
            shoe: ShoeKind.road,
            startUtc: DateTime.utc(2026, 7, 24, 4, 7),
          ),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    final run = data.surface.first;
    expect(run.wetness, Wetness.saturated);
    expect(run.type, SurfaceType.mud);
    expect(run.shoeFactor, closeTo(1.23, 0.001));
    // 1.23 × 1.23 × тепло 1.01: влажность уже внутри типа mud.
    expect(run.factor, closeTo(1.23 * 1.23 * 1.01, 0.001));
  });

  test(
    'winter 25 cm snow hides wetness but keeps base dirt and shoes',
    () async {
      final data =
          await EnvironmentService(
            osm: const _TrackOsm(),
            weather: _FakeWeather(
              samples: [
                _sample(
                  temp: -8,
                  apparent: -8,
                  soil: 0.45,
                  snowDepth: 0.25,
                  avgTemp: -8,
                ),
              ],
            ),
          ).compute(
            parsed: _track(),
            settings: EnvironmentSettings(
              surfaceEnabled: true,
              weatherEnabled: true,
              shoesEnabled: true,
              shoe: ShoeKind.road,
              startUtc: DateTime.utc(2026, 2, 3, 9),
            ),
            profile: profile,
            flatPaceSecPerKm: 360,
          );

      final run = data.surface.first;
      expect(run.type, SurfaceType.dirt);
      expect(run.wetness, Wetness.saturated);
      // Влажность и грязь исключены, но базовый фактор грунта 1.06 остаётся.
      expect(run.surfaceFactor, closeTo(1.06, 0.001));
      // 1 + 0.21 × 0.25 × 2.00 = 1.105.
      expect(run.snowFactor, closeTo(1.105, 0.001));
      // Дорожные на глубоком снегу: 1.15, а не выигрыш сухого грунта.
      expect(run.shoeFactor, closeTo(1.15, 0.001));
      expect(run.factor, closeTo(1.06 * 1.105 * 1.15, 0.001));
    },
  );

  test('positive temperature with 25 cm snow is slush, not mud', () async {
    final data =
        await EnvironmentService(
          osm: const _TrackOsm(),
          weather: _FakeWeather(
            samples: [
              _sample(
                temp: 2,
                apparent: 2,
                soil: 0.45,
                snowDepth: 0.25,
                avgTemp: -8,
              ),
            ],
          ),
        ).compute(
          parsed: _track(),
          settings: EnvironmentSettings(
            surfaceEnabled: true,
            weatherEnabled: true,
            startUtc: DateTime.utc(2026, 2, 3, 9),
          ),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    final run = data.surface.first;
    expect(run.type, SurfaceType.dirt);
    expect(run.surfaceFactor, closeTo(1.06, 0.001));
    // 0.25 м — слякоть: 1.15 + 0.10 × (0.25 − 0.10) / 0.30 = 1.20.
    expect(run.snowFactor, closeTo(1.20, 0.001));
    expect(run.factor, closeTo(1.06 * 1.20, 0.001));
  });

  test('grass is excluded under snow deeper than 10 cm', () async {
    Future<SurfaceRun> runFor(double snowDepth) async {
      final data =
          await EnvironmentService(
            osm: const _GrassOsm(),
            weather: _FakeWeather(
              samples: [
                _sample(
                  temp: -8,
                  apparent: -8,
                  soil: 0.45,
                  snowDepth: snowDepth,
                  avgTemp: -8,
                ),
              ],
            ),
          ).compute(
            parsed: _track(),
            settings: EnvironmentSettings(
              surfaceEnabled: true,
              weatherEnabled: true,
              startUtc: DateTime.utc(2026, 2, 3, 9),
            ),
            profile: profile,
            flatPaceSecPerKm: 360,
          );
      return data.surface.first;
    }

    // Ровно 10 см — трава ещё учитывается; влажность уже исключена.
    final atLimit = await runFor(0.10);
    expect(atLimit.type, SurfaceType.grass);
    expect(atLimit.surfaceFactor, closeTo(1.06, 0.001));
    final deeper = await runFor(0.11);
    expect(deeper.type, SurfaceType.grass);
    expect(deeper.surfaceFactor, closeTo(1.0, 0.001));
  });

  test(
    'starts without wetness if snow excludes it but not if below threshold',
    () async {
      Future<SurfaceRun> runFor(double snowDepth) async {
        final data =
            await EnvironmentService(
              osm: const _TrackOsm(),
              weather: _FakeWeather(
                samples: [
                  _sample(
                    temp: 2,
                    apparent: 2,
                    soil: 0.45,
                    snowDepth: snowDepth,
                    avgTemp: 2,
                  ),
                ],
              ),
            ).compute(
              parsed: _track(),
              settings: EnvironmentSettings(
                surfaceEnabled: true,
                weatherEnabled: true,
                startUtc: DateTime.utc(2026, 2, 3, 9),
              ),
              profile: profile,
              flatPaceSecPerKm: 360,
            );
        return data.surface.first;
      }

      // Плюс в день гонки: влажность исключается только от 10 см.
      final shallow = await runFor(0.05);
      expect(shallow.type, SurfaceType.mud);
      expect(shallow.surfaceFactor, closeTo(1.23, 0.001));
      final deep = await runFor(0.10);
      expect(deep.type, SurfaceType.dirt);
      expect(deep.surfaceFactor, closeTo(1.06, 0.001));
    },
  );

  test('shallow warm snow still uses the OSM surface and mud', () async {
    final data =
        await EnvironmentService(
          osm: const _TrackOsm(),
          weather: _FakeWeather(
            samples: [
              _sample(temp: 2, apparent: 2, soil: 0.45, snowDepth: 0.01),
            ],
          ),
        ).compute(
          parsed: _track(),
          settings: EnvironmentSettings(
            surfaceEnabled: true,
            weatherEnabled: true,
            startUtc: DateTime.utc(2026, 2, 3, 9),
          ),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    final run = data.surface.first;
    expect(run.type, SurfaceType.mud);
    expect(run.snowFactor, 1.0);
    expect(run.factor, closeTo(1.23, 0.001));
  });

  test('heat uses apparent temperature', () async {
    final hot =
        await EnvironmentService(
          osm: const _TrackOsm(),
          weather: _FakeWeather(samples: [_sample(apparent: 35)]),
        ).compute(
          parsed: _track(),
          settings: EnvironmentSettings(
            weatherEnabled: true,
            startUtc: DateTime.utc(2026, 7, 24, 4, 7),
          ),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(hot.surface.first.heatFactor, closeTo(1.20, 0.001));
    expect(hot.hasForecast, isTrue);
  });

  test('winter water becomes lake ice, summer water stays dirt', () async {
    Future<SurfaceType> typeAt(double temp, DateTime start) async {
      final data =
          await EnvironmentService(
            osm: const _WaterOsm(),
            weather: _FakeWeather(
              samples: [_sample(temp: temp, snowDepth: 0.2)],
            ),
          ).compute(
            parsed: _track(),
            settings: EnvironmentSettings(
              surfaceEnabled: true,
              weatherEnabled: true,
              startUtc: start,
            ),
            profile: profile,
            flatPaceSecPerKm: 360,
          );
      return data.surface.first.type;
    }

    expect(
      await typeAt(-5, DateTime.utc(2026, 12, 20, 4, 7)),
      SurfaceType.lakeIce,
    );
    expect(
      await typeAt(5, DateTime.utc(2026, 7, 24, 4, 7)),
      isNot(SurfaceType.lakeIce),
    );
    // Оттепель в декабре не превращает лёд в грунт.
    expect(
      await typeAt(2, DateTime.utc(2026, 12, 20, 4, 7)),
      SurfaceType.lakeIce,
    );
  });

  test('water track gets an ice estimate, land track does not', () async {
    Future<EnvironmentData> dataFor(OsmProvider osm) {
      final ice = _FakeIce();
      return EnvironmentService(
        osm: osm,
        weather: _FakeWeather(samples: [_sample(temp: -5, snowDepth: 0.53)]),
        ice: ice,
      ).compute(
        parsed: _track(),
        settings: EnvironmentSettings(
          surfaceEnabled: true,
          weatherEnabled: true,
          startUtc: DateTime.utc(2026, 12, 20, 4, 7),
        ),
        profile: profile,
        flatPaceSecPerKm: 360,
      );
    }

    final water = await dataFor(const _WaterOsm());
    expect(water.ice, isNotNull);
    expect(water.ice!.snowCm, 53);
    expect(water.ice!.hasIce, isTrue);

    final land = await dataFor(const _TrackOsm());
    expect(land.ice, isNull);
  });

  test('летом вода не получает оценку льда', () async {
    final ice = _FakeIce();
    final data =
        await EnvironmentService(
          osm: const _WaterOsm(),
          weather: _FakeWeather(samples: [_sample(temp: 12, snowDepth: 0)]),
          ice: ice,
        ).compute(
          parsed: _track(),
          settings: EnvironmentSettings(
            surfaceEnabled: true,
            weatherEnabled: true,
            startUtc: DateTime.utc(2026, 7, 24, 4, 7),
          ),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(data.ice, isNull);
    expect(ice.lat, isNull);
  });

  test('crust uses thaw and rain from the two days before the start', () async {
    Future<double> factorFor({
      required double priorTmax,
      required double priorPrecip,
    }) async {
      final data =
          await EnvironmentService(
            osm: const _TrackOsm(),
            weather: _FakeWeather(
              samples: [
                _sample(
                  temp: -11.6,
                  snowDepth: 0.63,
                  priorTmax: priorTmax,
                  priorPrecip: priorPrecip,
                ),
              ],
            ),
          ).compute(
            parsed: _track(),
            settings: EnvironmentSettings(
              weatherEnabled: true,
              startUtc: DateTime.utc(2026, 7, 24, 4, 7),
            ),
            profile: profile,
            flatPaceSecPerKm: 360,
          );
      return data.surface.first.snowFactor;
    }

    final dryCold = await factorFor(priorTmax: -6, priorPrecip: 0);
    final crust = await factorFor(priorTmax: 0.6, priorPrecip: 9.8);
    expect(crust / dryCold, closeTo(1.30, 0.01));
  });

  test('normals hide the weather band', () async {
    final data =
        await EnvironmentService(
          osm: const _TrackOsm(),
          weather: _FakeWeather(
            samples: [_sample(mode: WeatherMode.normals)],
            mode: WeatherMode.normals,
            hasWeatherBand: false,
          ),
        ).compute(
          parsed: _track(),
          settings: EnvironmentSettings(
            weatherEnabled: true,
            startUtc: DateTime.utc(2030, 7, 24, 4, 7),
          ),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(data.hasForecast, isFalse);
  });

  test('OSM failure falls back to dirt without throwing', () async {
    final data =
        await EnvironmentService(
          osm: const _FailingOsm(),
          weather: const _FakeWeather(),
        ).compute(
          parsed: _track(),
          settings: const EnvironmentSettings(surfaceEnabled: true),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(data.surface, isNotEmpty);
    expect(data.surface.every((run) => run.type == SurfaceType.dirt), isTrue);
    expect(data.surfaceCoverage, 0);
    expect(data.warning, contains('OSM'));
    expect(data.warning, contains('нет сети'));
  });

  test('weather failure keeps the surface factor and warns', () async {
    final data =
        await EnvironmentService(
          osm: const _TrackOsm(),
          weather: const _FailingWeather(),
        ).compute(
          parsed: _track(),
          settings: EnvironmentSettings(
            surfaceEnabled: true,
            weatherEnabled: true,
            startUtc: DateTime.utc(2026, 7, 24, 4, 7),
          ),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(data.surface.first.factor, closeTo(1.06, 0.001));
    expect(data.hasForecast, isFalse);
    expect(data.warning, contains('Погода'));
  });

  test('weather without a start time is skipped with a warning', () async {
    final data =
        await EnvironmentService(
          osm: const _TrackOsm(),
          weather: _FakeWeather(samples: [_sample()]),
        ).compute(
          parsed: _track(),
          settings: const EnvironmentSettings(weatherEnabled: true),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(data.weather, isEmpty);
    expect(data.hasForecast, isFalse);
    expect(data.warning, contains('время старта'));
  });

  test('factorBetween weights runs by length', () async {
    final data =
        await EnvironmentService(
          osm: const _TrackOsm(),
          weather: _FakeWeather(samples: [_sample(soil: 0.45)]),
        ).compute(
          parsed: _track(),
          settings: const EnvironmentSettings(surfaceEnabled: true),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    final total = data.surface.last.endM;
    expect(
      data.factorBetween(0, total),
      closeTo(data.surface.first.factor, 0.001),
    );
    expect(data.factorAt(total / 2), closeTo(data.surface.first.factor, 0.001));
  });

  test('movingSecAt sets the weather time for each sample point', () async {
    final start = DateTime.utc(2026, 7, 24, 4, 7);
    final weather = _RecordingWeather([_sample()]);
    await EnvironmentService(osm: const _TrackOsm(), weather: weather).compute(
      parsed: _track(),
      settings: EnvironmentSettings(weatherEnabled: true, startUtc: start),
      profile: profile,
      flatPaceSecPerKm: 360,
      movingSecAt: (distanceM) => 100 + distanceM / 10,
    );

    expect(weather.queries, isNotEmpty);
    for (final query in weather.queries) {
      expect(
        query.timeUtc,
        start.add(
          Duration(seconds: (100 + query.point.distanceM / 10).round()),
        ),
      );
    }
  });

  test('weather key rounds arrival time to the hour', () async {
    final weather = _CountingWeather();
    final service = EnvironmentService(
      osm: const _TrackOsm(),
      weather: weather,
    );
    final parsed = _track();

    Future<void> computeAt(DateTime start) => service.compute(
      parsed: parsed,
      settings: EnvironmentSettings(weatherEnabled: true, startUtc: start),
      profile: profile,
      flatPaceSecPerKm: 360,
    );

    await computeAt(DateTime.utc(2026, 7, 24, 5, 0));
    // План уточняется и сдвигает время прибытия на минуты: кэш должен
    // переиспользовать те же почасовые данные.
    await computeAt(DateTime.utc(2026, 7, 24, 5, 20));
    expect(weather.calls, 1);

    await computeAt(DateTime.utc(2026, 7, 24, 6, 5));
    expect(weather.calls, 2);
  });

  test('weather source selects the matching provider and cache key', () async {
    final openMeteo = _CountingWeather();
    final visualCrossing = _CountingWeather();
    final metNorway = _CountingWeather();
    final meteoblue = _CountingWeather();
    final service = EnvironmentService(
      osm: const _TrackOsm(),
      weather: openMeteo,
      visualCrossing: visualCrossing,
      metNorway: metNorway,
      meteoblue: meteoblue,
    );
    final parsed = _track();
    final start = DateTime.utc(2026, 7, 24, 5);

    Future<void> computeWith(WeatherSource source) => service.compute(
      parsed: parsed,
      settings: EnvironmentSettings(
        weatherEnabled: true,
        startUtc: start,
        weatherSource: source,
      ),
      profile: profile,
      flatPaceSecPerKm: 360,
    );

    await computeWith(WeatherSource.openMeteo);
    expect(openMeteo.calls, 1);
    expect(visualCrossing.calls, 0);
    expect(metNorway.calls, 0);
    expect(meteoblue.calls, 0);

    await computeWith(WeatherSource.visualCrossing);
    expect(openMeteo.calls, 1);
    expect(visualCrossing.calls, 1);
    expect(metNorway.calls, 0);
    expect(meteoblue.calls, 0);

    await computeWith(WeatherSource.metNorway);
    expect(metNorway.calls, 1);
    expect(meteoblue.calls, 0);

    await computeWith(WeatherSource.meteoblue);
    expect(meteoblue.calls, 1);

    // Повторный расчёт того же источника берёт кэш.
    await computeWith(WeatherSource.metNorway);
    expect(metNorway.calls, 1);
    await computeWith(WeatherSource.meteoblue);
    expect(meteoblue.calls, 1);
  });

  test('OSM is fetched once and reused for the same track', () async {
    final osm = _CountingOsm();
    final service = EnvironmentService(osm: osm, weather: const _FakeWeather());
    final parsed = _track();

    await service.compute(
      parsed: parsed,
      settings: const EnvironmentSettings(surfaceEnabled: true),
      profile: profile,
      flatPaceSecPerKm: 360,
    );
    await service.compute(
      parsed: parsed,
      settings: const EnvironmentSettings(surfaceEnabled: true),
      profile: profile,
      flatPaceSecPerKm: 360,
    );

    expect(osm.calls, 1);
  });

  test('raster refines a bare path and propagates raster coverage', () async {
    final raster = _FakeRaster(
      const RasterCandidate(
        type: SurfaceType.ground,
        weight: 0.40,
        source: 'worldcover',
      ),
    );

    final data =
        await EnvironmentService(
          osm: const _BarePathOsm(),
          weather: const _FakeWeather(),
          raster: raster,
        ).compute(
          parsed: _track(),
          settings: const EnvironmentSettings(surfaceEnabled: true),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(raster.calls, 1);
    expect(data.surface.every((run) => run.type == SurfaceType.ground), isTrue);
    expect(data.surface.first.factor, closeTo(1.04, 0.001));
    expect(data.surfaceCoverage, closeTo(1.0, 0.001));
    expect(data.rasterCoverage, closeTo(1.0, 0.001));
  });

  test('raster wetland factor is scaled by confidence', () async {
    final raster = _FakeRaster(
      const RasterCandidate(
        type: SurfaceType.grass,
        weight: 0.40,
        source: 'worldcover',
        bogKind: 'worldCoverWetland',
        bogConfidence: 0.5,
      ),
    );

    final data =
        await EnvironmentService(
          osm: const _BarePathOsm(),
          weather: const _FakeWeather(),
          raster: raster,
        ).compute(
          parsed: _track(),
          settings: const EnvironmentSettings(surfaceEnabled: true),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    final run = data.surface.first;
    expect(run.isBog, isTrue);
    expect(run.bogConfidence, closeTo(0.5, 0.001));
    // 1.20 при уверенности 0.5 тянется к 1.00: получаем 1.10.
    expect(run.bogFactor, closeTo(1.10, 0.001));
    // grass 1.06 × bog 1.10.
    expect(run.factor, closeTo(1.166, 0.001));
  });

  test('raster failure keeps OSM surface and warns', () async {
    final raster = _FailingRaster();

    final data =
        await EnvironmentService(
          osm: const _BarePathOsm(),
          weather: const _FakeWeather(),
          raster: raster,
        ).compute(
          parsed: _track(),
          settings: const EnvironmentSettings(surfaceEnabled: true),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(data.surface.first.type, SurfaceType.dirt);
    expect(data.surface.first.factor, closeTo(1.06, 0.001));
    expect(data.rasterCoverage, 0);
    expect(data.warning, contains('Растр'));
  });

  test('raster is not requested when only weather is enabled', () async {
    final raster = _FakeRaster(
      const RasterCandidate(
        type: SurfaceType.ground,
        weight: 0.40,
        source: 'worldcover',
      ),
    );

    await EnvironmentService(
      osm: const _TrackOsm(),
      weather: _FakeWeather(samples: [_sample()]),
      raster: raster,
    ).compute(
      parsed: _track(),
      settings: EnvironmentSettings(
        weatherEnabled: true,
        startUtc: DateTime.utc(2026, 7, 24, 4, 7),
      ),
      profile: profile,
      flatPaceSecPerKm: 360,
    );

    expect(raster.calls, 0);
  });

  test('raster result is cached together with OSM', () async {
    final raster = _FakeRaster(
      const RasterCandidate(
        type: SurfaceType.ground,
        weight: 0.40,
        source: 'worldcover',
      ),
    );
    final service = EnvironmentService(
      osm: const _BarePathOsm(),
      weather: const _FakeWeather(),
      raster: raster,
    );
    final parsed = _track();

    for (var i = 0; i < 2; i++) {
      await service.compute(
        parsed: parsed,
        settings: const EnvironmentSettings(surfaceEnabled: true),
        profile: profile,
        flatPaceSecPerKm: 360,
      );
    }

    expect(raster.calls, 1);
  });

  test('retryFailed false reuses known network failures', () async {
    final osm = _CountingFailingOsm();
    final raster = _FailingRaster();
    final service = EnvironmentService(
      osm: osm,
      weather: const _FakeWeather(),
      raster: raster,
    );
    final parsed = _track();

    for (var i = 0; i < 2; i++) {
      await service.compute(
        parsed: parsed,
        settings: const EnvironmentSettings(surfaceEnabled: true),
        profile: profile,
        flatPaceSecPerKm: 360,
        retryFailed: i == 0,
      );
    }

    expect(osm.calls, 1);
    expect(raster.calls, 1);
  });

  test('a raster warning is not cached and the next call retries', () async {
    final raster = _FakeRaster(
      const RasterCandidate(
        type: SurfaceType.ground,
        weight: 0.40,
        source: 'worldcover',
      ),
      warning: 'WorldCover недоступен',
    );
    final service = EnvironmentService(
      osm: const _BarePathOsm(),
      weather: const _FakeWeather(),
      raster: raster,
    );
    final parsed = _track();

    for (var i = 0; i < 2; i++) {
      await service.compute(
        parsed: parsed,
        settings: const EnvironmentSettings(surfaceEnabled: true),
        profile: profile,
        flatPaceSecPerKm: 360,
      );
    }

    expect(raster.calls, 2);
  });

  test('погода стартует, не дожидаясь OSM', () async {
    final gate = Completer<void>();
    final osm = _GatedOsm(gate.future);
    final weather = _QueryWeather();
    final service = EnvironmentService(osm: osm, weather: weather);

    final future = service.compute(
      parsed: _track(),
      settings: EnvironmentSettings(
        weatherEnabled: true,
        startUtc: DateTime.utc(2026, 7, 24, 4, 7),
      ),
      profile: profile,
      flatPaceSecPerKm: 360,
    );

    // OSM ещё ждёт, а пакет погоды уже отправлен.
    await Future<void>.delayed(Duration.zero);
    expect(osm.calls, 1);
    expect(weather.calls, hasLength(1));

    gate.complete();
    final data = await future;
    expect(data.weather, isNotEmpty);
  });

  test('дополнительные точки у покрытия идут вторым пакетом', () async {
    final weather = _QueryWeather();
    final service = EnvironmentService(osm: _SplitOsm(), weather: weather);

    final data = await service.compute(
      parsed: _track(points: 40, step: 0.025),
      settings: EnvironmentSettings(
        weatherEnabled: true,
        startUtc: DateTime.utc(2026, 7, 24, 4, 7),
      ),
      profile: profile,
      flatPaceSecPerKm: 360,
    );

    expect(weather.calls, hasLength(2));
    final first = {
      for (final query in weather.calls.first) query.point.distanceM,
    };
    final second = {
      for (final query in weather.calls.last) query.point.distanceM,
    };
    expect(first.intersection(second), isEmpty);
    expect(data.weather, hasLength(first.length + second.length));
  });

  test('второй пакет не превышает лимит тарифицируемых точек', () async {
    final parsed = _track(points: 40, step: 0.025);
    final baseCount = selectWeatherPoints(parsed).length;
    final weather = _CappedWeather(baseCount + 1);
    final service = EnvironmentService(osm: _SplitOsm(), weather: weather);

    await service.compute(
      parsed: parsed,
      settings: EnvironmentSettings(
        weatherEnabled: true,
        startUtc: DateTime.utc(2026, 7, 24, 4, 7),
      ),
      profile: profile,
      flatPaceSecPerKm: 360,
    );

    expect(weather.calls, hasLength(2));
    expect(weather.calls.first, hasLength(baseCount));
    // Свободного места хватило ровно на одну дополнительную точку.
    expect(weather.calls.last, hasLength(1));
  });
}
