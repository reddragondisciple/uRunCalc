import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:proj4dart/proj4dart.dart';
import 'package:ultra_run_calc/features/pace/cog_tile_reader.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/raster_coverage.dart';

import 'support/range_http_client.dart';
import 'support/tiff_builder.dart';

const int _width = 8;
const int _height = 8;

List<int> _pixels() => <int>[
  for (var y = 0; y < _height; y++)
    for (var x = 0; x < _width; x++) y * 10 + x,
];

Uint8List _geographicTiff({int planarConfiguration = 1}) {
  return buildGrayTiff(
    width: _width,
    height: _height,
    pixels: _pixels(),
    pixelScale: <double>[0.01, 0.01, 0],
    tiepoint: <double>[0, 0, 0, 38.0, 56.0, 0],
    planarConfiguration: planarConfiguration,
  );
}

Uint8List _multiPageTiff() {
  return buildGrayTiffPages(<GrayTiffPage>[
    const GrayTiffPage(
      width: _width,
      height: _height,
      pixels: <int>[
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
        1,
      ],
      pixelScale: <double>[0.01, 0.01, 0],
      tiepoint: <double>[0, 0, 0, 38.0, 56.0, 0],
    ),
    const GrayTiffPage(
      width: 4,
      height: 4,
      pixels: <int>[2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2],
      pixelScale: <double>[0.02, 0.02, 0],
      tiepoint: <double>[0, 0, 0, 38.0, 56.0, 0],
    ),
  ]);
}

TrackSamplePoint _point(double lat, double lon, {int index = 0}) {
  return TrackSamplePoint(
    index: index,
    distanceM: index * 100.0,
    lat: lat,
    lon: lon,
    elevationM: 0,
  );
}

CogTileSpec _spec({CogGeoBounds? fallbackBounds}) {
  return CogTileSpec(
    uriForTile: (tile) => Uri.parse('https://example.test/$tile.tif'),
    targetGroundM: 100,
    fallbackBounds: fallbackBounds,
  );
}

void main() {
  test('empty points do not touch the network', () async {
    final server = RangeServer(Uint8List(0));
    final reader = CogTileReader(client: server.client);

    final result = await reader.readTile(
      spec: _spec(),
      tile: 'N00E000',
      points: const [],
    );

    expect(result, isEmpty);
    expect(server.requests, isEmpty);
  });

  test('samples a point through the geographic tiepoint', () async {
    final server = RangeServer(_geographicTiff());
    final reader = CogTileReader(client: server.client);

    final result = await reader.readTile(
      spec: _spec(),
      tile: 'N54E036',
      points: [_point(55.985, 38.035)],
    );

    expect(result, [13]);
    expect(server.requests, isNotEmpty);
  });

  test('maps several points and clamps points outside the tile', () async {
    final server = RangeServer(_geographicTiff());
    final reader = CogTileReader(client: server.client);

    final result = await reader.readTile(
      spec: _spec(),
      tile: 'N54E036',
      points: [
        _point(56.0, 38.0, index: 0),
        _point(55.985, 38.025, index: 1),
        _point(55.0, 45.0, index: 2),
      ],
    );

    expect(result, [0, 12, 77]);
  });

  test('uses fallback bounds when the file has no GeoTIFF tags', () async {
    final server = RangeServer(
      buildGrayTiff(width: _width, height: _height, pixels: _pixels()),
    );
    final reader = CogTileReader(client: server.client);

    final result = await reader.readTile(
      spec: _spec(
        fallbackBounds: const CogGeoBounds(
          west: 38.0,
          south: 55.9,
          east: 38.1,
          north: 56.0,
        ),
      ),
      tile: 'fallback',
      points: [_point(55.985, 38.035)],
    );

    expect(result, [12]);
  });

  test('throws without a georeference', () async {
    final server = RangeServer(
      buildGrayTiff(width: _width, height: _height, pixels: _pixels()),
    );
    final reader = CogTileReader(client: server.client);

    expect(
      () => reader.readTile(
        spec: _spec(),
        tile: 'no-geo',
        points: [_point(56.0, 38.0)],
      ),
      throwsA(isA<RasterCoverageException>()),
    );
  });

  test('404 is reported as a missing tile', () async {
    final server = RangeServer(_geographicTiff(), status: 404);
    final reader = CogTileReader(client: server.client);

    expect(
      () => reader.readTile(
        spec: _spec(),
        tile: 'missing',
        points: [_point(56.0, 38.0)],
      ),
      throwsA(isA<RasterTileMissingException>()),
    );
  });

  test('a Range response other than 206 is an error', () async {
    final server = RangeServer(_geographicTiff(), rangeStatus: 200);
    final reader = CogTileReader(client: server.client);

    expect(
      () => reader.readTile(
        spec: _spec(),
        tile: 'bad-range',
        points: [_point(56.0, 38.0)],
      ),
      throwsA(isA<RasterCoverageException>()),
    );
  });

  test('probes the size when HEAD has no content-length', () async {
    final server = RangeServer(_geographicTiff(), contentLength: false);
    final reader = CogTileReader(client: server.client);

    final result = await reader.readTile(
      spec: _spec(),
      tile: 'probe',
      points: [_point(56.0, 38.0)],
    );

    expect(result, [0]);
  });

  test('patches PlanarConfiguration=2 for a single-channel COG', () async {
    final server = RangeServer(_geographicTiff(planarConfiguration: 2));
    final reader = CogTileReader(client: server.client);

    final result = await reader.readTile(
      spec: _spec(),
      tile: 'planar',
      points: [_point(56.0, 38.0)],
    );

    expect(result, [0]);
  });

  test('selects an overview when the target resolution is coarser', () async {
    final server = RangeServer(_multiPageTiff());
    final reader = CogTileReader(client: server.client);

    final overviewResult = await reader.readTile(
      spec: CogTileSpec(
        uriForTile: (tile) => Uri.parse('https://example.test/$tile.tif'),
        targetGroundM: 1000,
      ),
      tile: 'overview',
      points: [_point(56.0, 38.0)],
    );
    expect(overviewResult, [2]);

    final fullResult = await reader.readTile(
      spec: CogTileSpec(
        uriForTile: (tile) => Uri.parse('https://example.test/$tile.tif'),
        targetGroundM: 300,
      ),
      tile: 'full',
      points: [_point(56.0, 38.0)],
    );
    expect(fullResult, [1]);
  });

  test('falls back to the smallest overview when all are too coarse', () async {
    final server = RangeServer(_multiPageTiff());
    final reader = CogTileReader(client: server.client);

    final result = await reader.readTile(
      spec: CogTileSpec(
        uriForTile: (tile) => Uri.parse('https://example.test/$tile.tif'),
        targetGroundM: 5000,
      ),
      tile: 'smallest',
      points: [_point(56.0, 38.0)],
    );

    expect(result, [2]);
  });

  test('supports the south UTM hemisphere', () async {
    final wgs84 = Projection.get('EPSG:4326')!;
    final utm = Projection.parse(
      '+proj=utm +zone=37 +datum=WGS84 +units=m +no_defs +south',
    );
    final center = wgs84.transform(utm, Point(x: 39.0, y: -56.0));
    final server = RangeServer(
      buildGrayTiff(
        width: _width,
        height: _height,
        pixels: _pixels(),
        pixelScale: <double>[10, 10, 0],
        tiepoint: <double>[0, 0, 0, center.x, center.y, 0],
        geoKeyDirectory: <int>[1, 1, 0, 1, 3072, 0, 1, 32737],
      ),
    );
    final reader = CogTileReader(client: server.client);

    final result = await reader.readTile(
      spec: _spec(),
      tile: 'utm-south',
      points: [_point(-56.0, 39.0)],
    );

    expect(result, [0]);
  });

  test('rejects an unsupported projected CRS', () async {
    final server = RangeServer(
      buildGrayTiff(
        width: _width,
        height: _height,
        pixels: _pixels(),
        pixelScale: <double>[10, 10, 0],
        tiepoint: <double>[0, 0, 0, 0, 0, 0],
        geoKeyDirectory: <int>[1, 1, 0, 1, 3072, 0, 1, 9999],
      ),
    );
    final reader = CogTileReader(client: server.client);

    expect(
      () => reader.readTile(
        spec: _spec(),
        tile: 'unsupported',
        points: [_point(56.0, 39.0)],
      ),
      throwsA(isA<RasterCoverageException>()),
    );
  });

  test('404 on the size probe is a missing tile', () async {
    final server = RangeServer(
      _geographicTiff(),
      contentLength: false,
      probeStatus: 404,
    );
    final reader = CogTileReader(client: server.client);

    expect(
      () => reader.readTile(
        spec: _spec(),
        tile: 'probe-missing',
        points: [_point(56.0, 38.0)],
      ),
      throwsA(isA<RasterTileMissingException>()),
    );
  });

  test('reprojects WGS84 through UTM GeoKeys', () async {
    final wgs84 = Projection.get('EPSG:4326')!;
    final utm = Projection.parse(
      '+proj=utm +zone=37 +datum=WGS84 +units=m +no_defs',
    );
    final center = wgs84.transform(utm, Point(x: 39.0, y: 56.0));
    final server = RangeServer(
      buildGrayTiff(
        width: _width,
        height: _height,
        pixels: _pixels(),
        pixelScale: <double>[10, 10, 0],
        tiepoint: <double>[0, 0, 0, center.x, center.y, 0],
        geoKeyDirectory: <int>[1, 1, 0, 1, 3072, 0, 1, 32637],
      ),
    );
    final reader = CogTileReader(client: server.client);

    final result = await reader.readTile(
      spec: _spec(),
      tile: 'utm',
      points: [_point(56.0, 39.0)],
    );

    expect(result, [0]);
  });
}
