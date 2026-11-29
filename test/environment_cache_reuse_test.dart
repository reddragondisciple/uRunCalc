import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/gpx_track.dart';
import 'package:ultra_run_calc/features/gpx/parsed_track.dart';
import 'package:ultra_run_calc/features/gpx/track_metrics.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/environment_service.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/jrc_water_provider.dart';
import 'package:ultra_run_calc/features/pace/osm_provider.dart';
import 'package:ultra_run_calc/features/pace/raster_coverage.dart';
import 'package:ultra_run_calc/features/pace/raster_sources.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';

ParsedTrack _track() {
  const points = 10;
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
          id: 1,
          tags: const {'highway': 'path', 'surface': 'dirt'},
          geometry: [for (final p in points) OsmPoint(p.lat, p.lon)],
        ),
      ],
    );
  }
}

class _CountingWeather implements WeatherProvider {
  int calls = 0;

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    calls++;
    return const WeatherFetchResult(
      samples: [],
      mode: WeatherMode.historical,
      hasWeatherBand: false,
    );
  }
}

/// Считает обращения к растру и, как настоящий провайдер, кэширует точки.
class _CountingRaster implements RasterCoverageProvider {
  _CountingRaster(this.type);

  final SurfaceType type;
  int calls = 0;
  final Set<String> seen = {};

  @override
  Future<RasterCoverageResult> sample({
    required List<TrackSamplePoint> points,
  }) async {
    final unknown = points.where((p) => !seen.contains(_key(p))).toList();
    if (unknown.isNotEmpty) {
      calls++;
      for (final point in unknown) {
        seen.add(_key(point));
      }
    }
    return RasterCoverageResult(
      candidates: [
        for (final _ in points)
          RasterCandidate(type: type, weight: 0.4, source: 'test'),
      ],
    );
  }

  static String _key(TrackSamplePoint p) =>
      '${p.lat.toStringAsFixed(4)},${p.lon.toStringAsFixed(4)}';
}

class _CountingJrcReader implements JrcWaterTileReader {
  int calls = 0;
  final Set<String> seen = {};

  @override
  Future<List<int?>> readTile({
    required String tile,
    required JrcWaterLayer layer,
    required List<TrackSamplePoint> points,
  }) async {
    final key = '$layer:$tile:${points.length}';
    if (seen.add(key)) calls++;
    return List<int?>.filled(points.length, 0);
  }
}

Future<void> _compute(
  EnvironmentService service,
  EnvironmentSettings settings,
) {
  return service.compute(
    parsed: _track(),
    settings: settings,
    profile: FactorProfile.defaults(),
    flatPaceSecPerKm: 360,
  );
}

void main() {
  test('shoes change reuses OSM, weather and raster', () async {
    final osm = _CountingOsm();
    final weather = _CountingWeather();
    final raster = _CountingRaster(SurfaceType.grass);
    final service = EnvironmentService(
      osm: osm,
      weather: weather,
      raster: raster,
    );
    final base = EnvironmentSettings(
      surfaceEnabled: true,
      weatherEnabled: true,
      shoesEnabled: true,
      shoe: ShoeKind.trail,
      startUtc: DateTime.utc(2026, 7, 24, 6),
    );

    await _compute(service, base);
    await _compute(service, base.copyWith(shoe: ShoeKind.road));

    expect(osm.calls, 1);
    expect(weather.calls, 1);
    expect(raster.calls, 1);
  });

  test('switching raster source back reuses the previous result', () async {
    final osm = _CountingOsm();
    final weather = _CountingWeather();
    final worldCover = _CountingRaster(SurfaceType.grass);
    final ioLulc = _CountingRaster(SurfaceType.dirt);
    final service = EnvironmentService(
      osm: osm,
      weather: weather,
      rasterProviders: {
        SurfaceRasterSource.worldCover2021: worldCover,
        SurfaceRasterSource.ioLulc2021: ioLulc,
      },
    );
    const worldSettings = EnvironmentSettings(
      surfaceEnabled: true,
      surfaceRaster: SurfaceRasterSource.worldCover2021,
    );
    const ioSettings = EnvironmentSettings(
      surfaceEnabled: true,
      surfaceRaster: SurfaceRasterSource.ioLulc2021,
    );

    await _compute(service, worldSettings);
    await _compute(service, ioSettings);
    await _compute(service, worldSettings);

    expect(osm.calls, 1);
    expect(worldCover.calls, 1);
    expect(ioLulc.calls, 1);
  });

  test('comparison reuses already fetched OSM, rasters and water', () async {
    final osm = _CountingOsm();
    final weather = _CountingWeather();
    final worldCover = _CountingRaster(SurfaceType.grass);
    final ioLulc = _CountingRaster(SurfaceType.dirt);
    final jrc = _CountingJrcReader();
    final service = EnvironmentService(
      osm: osm,
      weather: weather,
      rasterProviders: {
        SurfaceRasterSource.worldCover2021: worldCover,
        SurfaceRasterSource.ioLulc2021: ioLulc,
      },
      water: JrcWaterProvider(reader: jrc),
    );

    await _compute(service, const EnvironmentSettings(surfaceEnabled: true));
    final parsed = _track();
    const settings = EnvironmentSettings(surfaceEnabled: true);
    final profile = FactorProfile.defaults();
    await service.compareSources(
      parsed: parsed,
      settings: settings,
      profile: profile,
    );
    await service.compareSources(
      parsed: parsed,
      settings: settings,
      profile: profile,
    );

    expect(osm.calls, 1);
    expect(worldCover.calls, 1);
    expect(ioLulc.calls, 1);
    expect(jrc.calls, 2); // occurrence и seasonality, оба слоя — один раз
  });
}
