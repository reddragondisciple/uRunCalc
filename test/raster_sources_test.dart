import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/gpx_track.dart';
import 'package:ultra_run_calc/features/gpx/parsed_track.dart';
import 'package:ultra_run_calc/features/gpx/track_metrics.dart';
import 'package:ultra_run_calc/features/pace/copernicus_lc100_provider.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/environment_service.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/io_lulc_provider.dart';
import 'package:ultra_run_calc/features/pace/io_lulc_tile.dart';
import 'package:ultra_run_calc/features/pace/jrc_water_provider.dart';
import 'package:ultra_run_calc/features/pace/jrc_water_tile.dart';
import 'package:ultra_run_calc/features/pace/osm_provider.dart';
import 'package:ultra_run_calc/features/pace/raster_comparison.dart';
import 'package:ultra_run_calc/features/pace/raster_coverage.dart';
import 'package:ultra_run_calc/features/pace/raster_sources.dart';

TrackSamplePoint _point(double lat, double lon, {int index = 0}) {
  return TrackSamplePoint(
    index: index,
    distanceM: index * 100.0,
    lat: lat,
    lon: lon,
    elevationM: 150,
  );
}

class _FakeIoLulcReader implements IoLulcTileReader {
  _FakeIoLulcReader(this.handler);

  final Future<List<int?>> Function(String tile, List<TrackSamplePoint> points)
  handler;
  final List<String> calls = [];

  @override
  Future<List<int?>> readTile({
    required String tile,
    required List<TrackSamplePoint> points,
  }) {
    calls.add(tile);
    return handler(tile, points);
  }
}

class _FakeCopernicusReader implements CopernicusLc100TileReader {
  _FakeCopernicusReader(this.codes);

  final List<int?> codes;
  int calls = 0;

  @override
  Future<List<int?>> readTile({required List<TrackSamplePoint> points}) async {
    calls++;
    return codes;
  }
}

class _FakeJrcReader implements JrcWaterTileReader {
  _FakeJrcReader(this.handler);

  final Future<List<int?>> Function(
    String tile,
    JrcWaterLayer layer,
    List<TrackSamplePoint> points,
  )
  handler;
  final List<String> calls = [];

  @override
  Future<List<int?>> readTile({
    required String tile,
    required JrcWaterLayer layer,
    required List<TrackSamplePoint> points,
  }) {
    calls.add('${layer.name}:$tile');
    return handler(tile, layer, points);
  }
}

class _FakeRaster implements RasterCoverageProvider {
  _FakeRaster(this.result);

  final RasterCoverageResult result;
  int calls = 0;

  @override
  Future<RasterCoverageResult> sample({
    required List<TrackSamplePoint> points,
  }) async {
    calls++;
    return result;
  }
}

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

void main() {
  test('source ids round-trip and keep WorldCover as default', () {
    for (final source in SurfaceRasterSource.values) {
      expect(surfaceRasterSourceFromId(source.id), source);
    }
    expect(surfaceRasterSourceFromId('unknown'), defaultSurfaceRasterSource);
    expect(surfaceRasterSourceFromId(null), defaultSurfaceRasterSource);
    expect(
      surfaceRasterFingerprint(SurfaceRasterSource.ioLulc2021),
      'io-lulc-2021@1',
    );
  });

  test('distance settings store the raster source', () {
    const settings = EnvironmentSettings(
      surfaceEnabled: true,
      surfaceRaster: SurfaceRasterSource.ioLulc2021,
    );
    final restored = EnvironmentSettings.tryFromJson(settings.toJson());
    expect(restored.surfaceRaster, SurfaceRasterSource.ioLulc2021);
    expect(restored, settings);

    final legacy = EnvironmentSettings.tryFromJson(const {
      'surfaceEnabled': true,
    });
    expect(legacy.surfaceRaster, defaultSurfaceRasterSource);
  });

  test('IO LULC tile names use UTM zone and MGRS band', () {
    expect(ioLulcTileName(56.4, 40.4), '37V_2021.tif');
    expect(ioLulcTileName(0.0, 0.0), '31N_2021.tif');
    expect(ioLulcTileName(-33.9, 151.2), '56H_2021.tif');
    expect(ioLulcTileName(60.0, 5.0), '32V_2021.tif');
    expect(ioLulcTileName(78.0, 15.0), '33X_2021.tif');
    expect(ioLulcTileName(85.0, 40.0), isNull);
  });

  test('JRC water tiles floor coordinates to 10 degrees', () {
    expect(jrcWaterTileName(56.4, 40.4), '40E_60Nv1_3_2020');
    expect(jrcWaterTileName(-1.2, -1.2), '10W_0Nv1_3_2020');
    expect(jrcWaterTileName(0.0, 0.0), '0E_0Nv1_3_2020');
    expect(jrcWaterTileName(89.9, 179.9), '170E_90Nv1_3_2020');
    expect(jrcWaterTileName(90.0, 0.0), isNull);
  });

  test('IO LULC classes map to surface types', () {
    final water = IoLulcClass.fromCode(1)!.toCandidate()!;
    expect(water.isWater, isTrue);
    expect(water.type, SurfaceType.unknown);
    expect(IoLulcClass.fromCode(10)!.toCandidate(), isNull);
    expect(IoLulcClass.fromCode(999), isNull);

    final trees = IoLulcClass.fromCode(2)!.toCandidate()!;
    expect(trees.type, SurfaceType.ground);
    expect(trees.weight, closeTo(ioLulcWeight, 0.001));
    expect(trees.source, 'io-lulc-2021');

    final flooded = IoLulcClass.fromCode(4)!.toCandidate()!;
    expect(flooded.type, SurfaceType.grass);
    expect(flooded.bogKind, 'ioLulcFlooded');
    expect(flooded.bogConfidence, closeTo(0.5, 0.001));

    expect(IoLulcClass.fromCode(5)!.toCandidate()!.type, SurfaceType.dirt);
    expect(
      IoLulcClass.fromCode(7)!.toCandidate()!.type,
      SurfaceType.pavingStones,
    );
  });

  test(
    'IO LULC provider groups points, caches and exposes raw codes',
    () async {
      final reader = _FakeIoLulcReader((tile, points) async {
        if (tile == '37V_2021.tif') return [2, 1, 10];
        return [11];
      });
      final provider = IoLulcProvider(reader: reader);
      final points = [
        _point(56.0, 40.0, index: 0),
        _point(56.1, 40.1, index: 1),
        _point(56.2, 40.2, index: 2),
      ];

      final result = await provider.sample(points: points);
      expect(reader.calls, ['37V_2021.tif']);
      expect(result.candidates[0]!.type, SurfaceType.ground);
      expect(result.candidates[1]!.isWater, isTrue);
      expect(result.candidates[2], isNull);
      expect(result.codes, [2, 1, 10]);

      final again = await provider.sample(points: points);
      expect(reader.calls, ['37V_2021.tif']);
      expect(again.codes, [2, 1, 10]);
    },
  );

  test('IO LULC missing tile is not a warning', () async {
    final reader = _FakeIoLulcReader(
      (tile, points) async => throw RasterTileMissingException(tile),
    );
    final provider = IoLulcProvider(reader: reader);
    final result = await provider.sample(points: [_point(0, 0)]);
    expect(result.warning, isNull);
    expect(result.candidates.single, isNull);
  });

  test('JRC water reads occurrence and seasonality', () async {
    final reader = _FakeJrcReader((tile, layer, points) async {
      return layer == JrcWaterLayer.occurrence ? [95, 20] : [12, 3];
    });
    final provider = JrcWaterProvider(reader: reader);
    final points = [_point(56.0, 40.0, index: 0), _point(56.1, 40.1)];

    final result = await provider.sample(points: points);
    expect(reader.calls, [
      'occurrence:40E_60Nv1_3_2020',
      'seasonality:40E_60Nv1_3_2020',
    ]);
    expect(result.samples[0]!.isPermanent, isTrue);
    expect(result.samples[0]!.isSeasonal, isFalse);
    expect(result.samples[1]!.hasWater, isTrue);
    expect(result.samples[1]!.isPermanent, isFalse);
    expect(result.samples[1]!.isSeasonal, isTrue);
  });

  test('comparison stats use segment lengths and code meanings', () {
    final points = [
      for (var i = 0; i < 5; i++) _point(56 + i * 0.001, 40, index: i),
    ];
    final result = RasterCoverageResult(
      candidates: [
        const RasterCandidate(
          type: SurfaceType.grass,
          weight: 0.4,
          source: 'io-lulc-2021',
        ),
        null,
        null,
        const RasterCandidate(
          type: SurfaceType.dirt,
          weight: 0.4,
          source: 'io-lulc-2021',
        ),
        const RasterCandidate(
          type: SurfaceType.dirt,
          weight: 0.4,
          source: 'io-lulc-2021',
        ),
      ],
      codes: [2, 1, 10, 5, 5],
    );

    final stats = computeRasterStats(
      source: SurfaceRasterSource.ioLulc2021,
      points: points,
      result: result,
    );

    expect(stats.coverage, closeTo(0.5, 0.01));
    expect(stats.waterShare, closeTo(0.25, 0.01));
    expect(stats.noDataShare, closeTo(0.25, 0.01));
    expect(stats.shares[SurfaceType.grass], closeTo(0.25, 0.01));
    expect(stats.shares[SurfaceType.dirt], closeTo(0.25, 0.01));
  });

  test('disagreements merge contiguous differing segments', () {
    final points = [
      for (var i = 0; i < 4; i++) _point(56 + i * 0.001, 40, index: i),
    ];
    RasterCandidate candidate(SurfaceType type) =>
        RasterCandidate(type: type, weight: 0.4, source: 'x');
    final left = RasterCoverageResult(
      candidates: [
        candidate(SurfaceType.grass),
        candidate(SurfaceType.grass),
        candidate(SurfaceType.dirt),
        candidate(SurfaceType.dirt),
      ],
    );
    final right = RasterCoverageResult(
      candidates: [
        candidate(SurfaceType.dirt),
        candidate(SurfaceType.dirt),
        candidate(SurfaceType.dirt),
        candidate(SurfaceType.dirt),
      ],
    );

    final runs = findDisagreements(
      points: points,
      leftSource: SurfaceRasterSource.worldCover2021,
      left: left,
      rightSource: SurfaceRasterSource.ioLulc2021,
      right: right,
    );

    expect(runs, hasLength(1));
    expect(runs.single.left, SurfaceType.grass);
    expect(runs.single.right, SurfaceType.dirt);
    expect(runs.single.lengthM, greaterThan(0));
  });

  test('water stats build crossings and mark short ones as possible fords', () {
    final points = [
      for (var i = 0; i < 6; i++) _point(56 + i * 0.001, 40, index: i),
    ];
    final result = JrcWaterResult(
      samples: [
        const JrcWaterSample(occurrence: 95, seasonality: 12),
        const JrcWaterSample(occurrence: 0, seasonality: 0),
        const JrcWaterSample(occurrence: 0, seasonality: 0),
        const JrcWaterSample(occurrence: 30, seasonality: 4),
        const JrcWaterSample(occurrence: 0, seasonality: 0),
        const JrcWaterSample(occurrence: 0, seasonality: 0),
      ],
    );

    final stats = computeWaterStats(points: points, result: result);
    expect(stats.crossings, hasLength(2));
    expect(stats.crossings.first.possibleFord, isTrue);
    expect(stats.crossings.first.maxOccurrence, 95);
    expect(stats.crossings.last.maxSeasonality, 4);
    expect(stats.permanentShare, greaterThan(0));
    expect(stats.seasonalShare, greaterThan(0));
  });

  test('service comparison samples both rasters and water once', () async {
    final worldCover = _FakeRaster(
      RasterCoverageResult(
        candidates: List<RasterCandidate?>.filled(
          10,
          const RasterCandidate(
            type: SurfaceType.grass,
            weight: 0.4,
            source: 'worldcover',
          ),
        ),
      ),
    );
    final ioLulc = _FakeRaster(
      RasterCoverageResult(
        candidates: List<RasterCandidate?>.filled(
          10,
          const RasterCandidate(
            type: SurfaceType.dirt,
            weight: 0.4,
            source: 'io-lulc-2021',
          ),
        ),
      ),
    );
    final water = JrcWaterProvider(
      reader: _FakeJrcReader((tile, layer, points) async {
        return layer == JrcWaterLayer.occurrence
            ? List<int?>.filled(points.length, 0)
            : List<int?>.filled(points.length, 0);
      }),
    );
    final service = EnvironmentService(
      osm: const _TrackOsm(),
      rasterProviders: {
        SurfaceRasterSource.worldCover2021: worldCover,
        SurfaceRasterSource.ioLulc2021: ioLulc,
      },
      water: water,
    );

    final result = await service.compareSources(
      parsed: _track(),
      settings: const EnvironmentSettings(
        surfaceEnabled: true,
        surfaceRaster: SurfaceRasterSource.ioLulc2021,
      ),
      profile: FactorProfile.defaults(),
    );

    expect(worldCover.calls, 1);
    expect(ioLulc.calls, 1);
    expect(result.sources, hasLength(2));
    expect(result.totalM, greaterThan(0));
    expect(result.water, isNotNull);
    expect(result.water!.waterShare, 0);
    expect(result.disagreements, isNotEmpty);
  });

  test('Copernicus classes map to surface types', () {
    expect(copernicusLc100Candidate(50)!.type, SurfaceType.pavingStones);
    expect(copernicusLc100Candidate(40)!.type, SurfaceType.dirt);
    final forest = copernicusLc100Candidate(115)!;
    expect(forest.type, SurfaceType.ground);
    expect(forest.weight, closeTo(copernicusLc100Weight, 0.001));
    final wetland = copernicusLc100Candidate(90)!;
    expect(wetland.type, SurfaceType.grass);
    expect(wetland.bogKind, 'copernicusWetland');
    expect(wetland.bogConfidence, closeTo(0.5, 0.001));
    for (final code in [80, 200]) {
      final water = copernicusLc100Candidate(code)!;
      expect(water.isWater, isTrue);
      expect(water.type, SurfaceType.unknown);
    }
    for (final code in [0, 255, null, 999]) {
      expect(copernicusLc100Candidate(code), isNull);
    }
  });

  test('Copernicus provider caches points and exposes raw codes', () async {
    final reader = _FakeCopernicusReader([50, 90, 1, null]);
    final provider = CopernicusLc100Provider(reader: reader);
    final points = [
      for (var i = 0; i < 4; i++) _point(56 + i * 0.001, 40, index: i),
    ];

    final first = await provider.sample(points: points);
    final second = await provider.sample(points: points);

    expect(reader.calls, 1);
    expect(first.codes, [50, 90, 1, null]);
    expect(first.candidates[0]!.type, SurfaceType.pavingStones);
    expect(first.candidates[1]!.bogKind, 'copernicusWetland');
    expect(first.candidates[2], isNull);
    expect(second.codes, first.codes);
  });

  test('Copernicus is opt-in for comparison', () async {
    expect(defaultComparisonSources, [
      SurfaceRasterSource.worldCover2021,
      SurfaceRasterSource.ioLulc2021,
    ]);
    expect(
      surfaceRasterSourceFromId('copernicus-lc100-2019'),
      SurfaceRasterSource.copernicusLc1002019,
    );
    expect(
      surfaceRasterFingerprint(SurfaceRasterSource.copernicusLc1002019),
      'copernicus-lc100-2019@1',
    );

    final copernicus = _FakeRaster(
      RasterCoverageResult(
        candidates: List<RasterCandidate?>.filled(10, null),
        codes: List<int?>.filled(10, 30),
      ),
    );
    final service = EnvironmentService(
      osm: const _TrackOsm(),
      rasterProviders: {SurfaceRasterSource.copernicusLc1002019: copernicus},
    );
    await service.compareSources(
      parsed: _track(),
      settings: const EnvironmentSettings(surfaceEnabled: true),
      profile: FactorProfile.defaults(),
    );
    expect(copernicus.calls, 0);

    await service.compareSources(
      parsed: _track(),
      settings: const EnvironmentSettings(
        surfaceEnabled: true,
        surfaceRaster: SurfaceRasterSource.copernicusLc1002019,
      ),
      profile: FactorProfile.defaults(),
      sources: const [
        SurfaceRasterSource.worldCover2021,
        SurfaceRasterSource.copernicusLc1002019,
      ],
    );
    expect(copernicus.calls, 1);
  });
}
