import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/worldcover_provider.dart';

import 'support/range_http_client.dart';
import 'support/tiff_builder.dart';

Uint8List _worldCoverTiff({List<int>? pixels, bool withGeo = true}) {
  return buildGrayTiff(
    width: 4,
    height: 4,
    pixels: pixels ?? <int>[30, 80, 90, 50, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    pixelScale: withGeo ? <double>[0.01, 0.01, 0] : null,
    tiepoint: withGeo ? <double>[0, 0, 0, 39.0, 57.0, 0] : null,
  );
}

TrackSamplePoint _point(double lat, double lon, {int index = 0}) {
  return TrackSamplePoint(
    index: index,
    distanceM: index.toDouble(),
    lat: lat,
    lon: lon,
    elevationM: 0,
  );
}

void main() {
  test('reader returns raw WorldCover codes', () async {
    final server = RangeServer(_worldCoverTiff());
    final reader = CogWorldCoverTileReader(client: server.client);

    final codes = await reader.readTile(
      tile: 'N54E039',
      points: <TrackSamplePoint>[
        _point(56.995, 39.005, index: 0),
        _point(56.995, 39.015, index: 1),
      ],
    );

    expect(codes, <int?>[30, 80]);
  });

  test('reader is empty without points and makes no requests', () async {
    final server = RangeServer(Uint8List(0));
    final reader = CogWorldCoverTileReader(client: server.client);

    expect(await reader.readTile(tile: 'N54E039', points: const []), isEmpty);
    expect(server.requests, isEmpty);
  });

  test('provider maps codes and marks water', () async {
    final server = RangeServer(_worldCoverTiff());
    final provider = WorldCoverProvider(
      reader: CogWorldCoverTileReader(client: server.client),
    );

    final result = await provider.sample(
      points: <TrackSamplePoint>[
        _point(56.995, 39.005, index: 0),
        _point(56.995, 39.015, index: 1),
        _point(56.995, 39.025, index: 2),
        _point(56.995, 39.035, index: 3),
      ],
    );

    expect(result.warning, isNull);
    expect(result.candidates[0]?.type, SurfaceType.grass);
    expect(result.candidates[1]?.isWater, isTrue);
    expect(result.candidates[2]?.type, SurfaceType.grass);
    expect(result.candidates[2]?.bogKind, 'worldCoverWetland');
    expect(result.candidates[3]?.type, SurfaceType.pavingStones);
    expect(result.codes, <int?>[30, 80, 90, 50]);
  });

  test('reader uses 3-degree fallback bounds without GeoTIFF tags', () async {
    final server = RangeServer(_worldCoverTiff(withGeo: false));
    final reader = CogWorldCoverTileReader(client: server.client);

    final codes = await reader.readTile(
      tile: 'N54E039',
      points: <TrackSamplePoint>[_point(56.5, 40.5)],
    );

    // 40.5° — это 1.5° от западной границы 39°: x = 1.5 / 3 * 4 = 2.
    // 56.5° — это 0.5° южнее 57°: y = 0.5 / 3 * 4 ≈ 0.67 → 0.
    expect(codes, <int?>[90]);
  });

  test('missing tile is a warning, not a crash', () async {
    final server = RangeServer(_worldCoverTiff(), status: 404);
    final provider = WorldCoverProvider(
      reader: CogWorldCoverTileReader(client: server.client),
    );

    final result = await provider.sample(
      points: <TrackSamplePoint>[_point(56.995, 39.005)],
    );

    expect(result.candidates.single, isNull);
    expect(result.warning, contains('WorldCover'));
  });
}
