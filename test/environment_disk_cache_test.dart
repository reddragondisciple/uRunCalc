import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/gpx_track.dart';
import 'package:ultra_run_calc/features/gpx/parsed_track.dart';
import 'package:ultra_run_calc/features/gpx/track_metrics.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_disk_cache_io.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/environment_service.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/osm_provider.dart';
import 'package:ultra_run_calc/features/pace/raster_coverage.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';

ParsedTrack _track({int points = 10}) {
  final lats = Float64List(points);
  final lons = Float64List(points);
  final eles = Float64List(points);
  for (var i = 0; i < points; i++) {
    lats[i] = 56.0 + i * 0.001;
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

class _CountingOsm implements OsmProvider {
  int calls = 0;

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    calls++;
    return OsmData(
      features: [
        OsmFeature(
          id: 7,
          tags: const {'highway': 'path', 'surface': 'dirt'},
          geometry: [
            for (final point in points) OsmPoint(point.lat, point.lon),
          ],
        ),
      ],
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

class _CountingRaster implements RasterCoverageProvider {
  int calls = 0;

  @override
  Future<RasterCoverageResult> sample({
    required List<TrackSamplePoint> points,
  }) async {
    calls++;
    return RasterCoverageResult(
      candidates: List<RasterCandidate?>.filled(
        points.length,
        const RasterCandidate(
          type: SurfaceType.ground,
          weight: 0.4,
          source: 'worldcover',
        ),
      ),
      codes: List<int?>.filled(points.length, 30),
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

class _UnusedWeather implements WeatherProvider {
  const _UnusedWeather();

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    return const WeatherFetchResult(
      samples: [],
      mode: WeatherMode.historical,
      hasWeatherBand: false,
    );
  }
}

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('uruncalc_env_cache_test_');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('OSM переживает запись и чтение с диска', () async {
    final cache = FileEnvironmentDiskCache(root: temp);
    final data = OsmData(
      features: [
        OsmFeature(
          id: 1,
          tags: const {'highway': 'path', 'surface': 'dirt'},
          geometry: const [OsmPoint(56, 40), OsmPoint(56.01, 40.02)],
        ),
      ],
      places: const [
        OsmPlace(tags: {'place': 'village'}, lat: 56.005, lon: 40.01),
      ],
    );

    await cache.writeOsm('track|osm', data);
    final restored = await cache.readOsm('track|osm');

    expect(restored, isNotNull);
    expect(restored!.features.single.tags['surface'], 'dirt');
    expect(restored.features.single.geometry, hasLength(2));
    expect(restored.places.single.tags['place'], 'village');
    expect(await cache.readOsm('unknown'), isNull);
  });

  test('растровые коды и кандидаты переживают запись и чтение', () async {
    final cache = FileEnvironmentDiskCache(root: temp);
    const result = RasterCoverageResult(
      candidates: [
        RasterCandidate(
          type: SurfaceType.grass,
          weight: 0.4,
          source: 'worldcover',
          bogKind: 'worldCoverWetland',
          bogConfidence: 0.5,
        ),
        null,
      ],
      codes: [30, null],
    );

    await cache.writeRaster('track|worldcover@1', result);
    final restored = await cache.readRaster('track|worldcover@1');

    expect(restored, isNotNull);
    expect(restored!.candidates, hasLength(2));
    expect(restored.candidates[0]!.type, SurfaceType.grass);
    expect(restored.candidates[0]!.bogKind, 'worldCoverWetland');
    expect(restored.candidates[0]!.bogConfidence, closeTo(0.5, 1e-9));
    expect(restored.candidates[1], isNull);
    expect(restored.codes, [30, null]);
  });

  test('повреждённый файл не роняет чтение', () async {
    final cache = FileEnvironmentDiskCache(root: temp);
    await cache.writeOsm('track', const OsmData(features: []));
    final files = Directory('${temp.path}/osm').listSync().whereType<File>();
    expect(files, isNotEmpty);
    files.first.writeAsStringSync('не json');

    expect(await cache.readOsm('track'), isNull);
  });

  test('второй сервис берёт OSM и растр с диска, не ходя в сеть', () async {
    final profile = FactorProfile.defaults();
    final osm = _CountingOsm();
    final raster = _CountingRaster();
    final cache = FileEnvironmentDiskCache(root: temp);

    await EnvironmentService(
      osm: osm,
      weather: const _UnusedWeather(),
      raster: raster,
      diskCache: cache,
    ).compute(
      parsed: _track(),
      settings: const EnvironmentSettings(surfaceEnabled: true),
      profile: profile,
      flatPaceSecPerKm: 360,
    );
    expect(osm.calls, 1);
    expect(raster.calls, 1);

    final failingOsm = _FailingOsm();
    final failingRaster = _FailingRaster();
    final data =
        await EnvironmentService(
          osm: failingOsm,
          weather: const _UnusedWeather(),
          raster: failingRaster,
          diskCache: FileEnvironmentDiskCache(root: temp),
        ).compute(
          parsed: _track(),
          settings: const EnvironmentSettings(surfaceEnabled: true),
          profile: profile,
          flatPaceSecPerKm: 360,
        );

    expect(failingRaster.calls, 0);
    expect(data.surface, isNotEmpty);
    expect(data.surfaceCoverage, closeTo(1.0, 0.001));
    expect(data.warning, isNull);
  });
}
