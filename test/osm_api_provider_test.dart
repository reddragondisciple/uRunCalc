import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/osm_provider.dart';

List<TrackSamplePoint> _points({int count = 3}) => [
  for (var i = 0; i < count; i++)
    TrackSamplePoint(
      index: i,
      distanceM: i * 100.0,
      lat: 56.43 + i * 0.001,
      lon: 40.42 + i * 0.001,
      elevationM: 120,
    ),
];

/// Две точки на расстоянии ~0,1°: одна рамка заметно больше городской.
List<TrackSamplePoint> _widePoints() => const [
  TrackSamplePoint(
    index: 0,
    distanceM: 0,
    lat: 56.40,
    lon: 40.40,
    elevationM: 120,
  ),
  TrackSamplePoint(
    index: 1,
    distanceM: 12000,
    lat: 56.50,
    lon: 40.50,
    elevationM: 120,
  ),
];

/// Г-образный трек: коридор даёт несколько рамок.
List<TrackSamplePoint> _bentPoints() => [
  for (var i = 0; i < 21; i++)
    TrackSamplePoint(
      index: i,
      distanceM: i * 3000.0,
      lat: i <= 10 ? 56 + i * 0.03 : 56.3,
      lon: i <= 10 ? 40 : 40 + (i - 10) * 0.03,
      elevationM: 120,
    ),
];

String _placeXml({String name = 'Testovo'}) =>
    '''
<?xml version="1.0" encoding="UTF-8"?>
<osm version="0.6">
  <node id="10" lat="56.4305" lon="40.4205">
    <tag k="place" v="village"/>
    <tag k="name" v="$name"/>
  </node>
</osm>
''';

double _areaOf(Uri uri) {
  final parts = uri.queryParameters['bbox']!
      .split(',')
      .map(double.parse)
      .toList();
  return (parts[2] - parts[0]) * (parts[3] - parts[1]);
}

String _mapXml() => '''
<?xml version="1.0" encoding="UTF-8"?>
<osm version="0.6" generator="openstreetmap-cgimap">
  <node id="1" lat="56.4300" lon="40.4200"/>
  <node id="2" lat="56.4310" lon="40.4210"/>
  <node id="3" lat="56.4320" lon="40.4220"/>
  <node id="10" lat="56.4305" lon="40.4205">
    <tag k="place" v="village"/>
    <tag k="name" v="Тестово"/>
  </node>
  <way id="100">
    <nd ref="1"/>
    <nd ref="2"/>
    <nd ref="3"/>
    <tag k="highway" v="track"/>
    <tag k="surface" v="dirt"/>
  </way>
  <way id="101">
    <nd ref="1"/>
    <nd ref="2"/>
    <tag k="natural" v="wetland"/>
    <tag k="wetland" v="bog"/>
  </way>
  <way id="102">
    <nd ref="1"/>
    <nd ref="2"/>
    <tag k="building" v="yes"/>
    <tag k="addr:street" v="Testovaya"/>
  </way>
</osm>
''';

/// Карта, где озеро описано отношением, а в рамку попали только два
/// его пути из четырёх.
String _mapWithWaterRelationXml() => '''
<?xml version="1.0" encoding="UTF-8"?>
<osm version="0.6" generator="openstreetmap-cgimap">
  <node id="1" lat="56.4300" lon="40.4200"/>
  <node id="2" lat="56.4310" lon="40.4210"/>
  <node id="3" lat="56.4320" lon="40.4220"/>
  <way id="100">
    <nd ref="1"/>
    <nd ref="2"/>
    <nd ref="3"/>
    <tag k="highway" v="track"/>
  </way>
  <way id="200">
    <nd ref="20"/>
    <nd ref="21"/>
  </way>
  <way id="201">
    <nd ref="21"/>
    <nd ref="22"/>
  </way>
  <relation id="900">
    <member type="way" ref="200" role="outer"/>
    <member type="way" ref="201" role="outer"/>
    <member type="way" ref="202" role="outer"/>
    <member type="way" ref="203" role="outer"/>
    <tag k="type" v="multipolygon"/>
    <tag k="natural" v="water"/>
    <tag k="water" v="lake"/>
  </relation>
</osm>
''';

/// Полный ответ `/relation/900/full`: все узлы и пути кольца.
String _waterRelationXml() => '''
<?xml version="1.0" encoding="UTF-8"?>
<osm version="0.6" generator="openstreetmap-cgimap">
  <node id="20" lat="56.4200" lon="40.4100"/>
  <node id="21" lat="56.4200" lon="40.4300"/>
  <node id="22" lat="56.4400" lon="40.4300"/>
  <node id="23" lat="56.4400" lon="40.4100"/>
  <way id="200">
    <nd ref="20"/>
    <nd ref="21"/>
  </way>
  <way id="201">
    <nd ref="21"/>
    <nd ref="22"/>
  </way>
  <way id="202">
    <nd ref="22"/>
    <nd ref="23"/>
  </way>
  <way id="203">
    <nd ref="23"/>
    <nd ref="20"/>
  </way>
  <relation id="900">
    <member type="way" ref="200" role="outer"/>
    <member type="way" ref="201" role="outer"/>
    <member type="way" ref="202" role="outer"/>
    <member type="way" ref="203" role="outer"/>
    <tag k="type" v="multipolygon"/>
    <tag k="natural" v="water"/>
    <tag k="water" v="lake"/>
  </relation>
</osm>
''';

class _FakeOsm implements OsmProvider {
  _FakeOsm({this.data, this.error});

  final OsmData? data;
  final Object? error;
  int calls = 0;

  @override
  Future<OsmData> fetch({required List<TrackSamplePoint> points}) async {
    calls++;
    if (error != null) throw error!;
    return data ?? const OsmData();
  }
}

void main() {
  group('OsmApiProvider', () {
    test('разбирает узлы, пути и place из XML', () async {
      final provider = OsmApiProvider(
        client: MockClient((request) async {
          return http.Response(
            _mapXml(),
            200,
            headers: const {'content-type': 'application/xml; charset=utf-8'},
          );
        }),
      );

      final data = await provider.fetch(points: _points());

      expect(data.features, hasLength(2));
      expect(data.features.any((f) => f.id == 102), isFalse);
      final road = data.features.firstWhere((f) => f.id == 100);
      expect(road.tags['surface'], 'dirt');
      expect(road.geometry, hasLength(3));
      expect(road.geometry.first.lat, closeTo(56.43, 1e-9));
      expect(road.geometry.last.lon, closeTo(40.422, 1e-9));
      expect(data.places.single.tags['place'], 'village');
      expect(data.warning, isNull);
    });

    test('скачок координат не растягивает bbox на весь город', () async {
      final bboxes = <List<double>>[];
      final provider = OsmApiProvider(
        client: MockClient((request) async {
          bboxes.add(
            request.url.queryParameters['bbox']!
                .split(',')
                .map(double.parse)
                .toList(),
          );
          return http.Response(_placeXml(), 200);
        }),
      );

      await provider.fetch(
        points: const [
          TrackSamplePoint(
            index: 0,
            distanceM: 0,
            lat: 56.40,
            lon: 40.40,
            elevationM: 100,
          ),
          TrackSamplePoint(
            index: 1,
            distanceM: 100,
            lat: 56.401,
            lon: 40.401,
            elevationM: 100,
          ),
          TrackSamplePoint(
            index: 2,
            distanceM: 13000,
            lat: 56.50,
            lon: 40.50,
            elevationM: 100,
          ),
          TrackSamplePoint(
            index: 3,
            distanceM: 13100,
            lat: 56.501,
            lon: 40.501,
            elevationM: 100,
          ),
        ],
      );

      expect(bboxes, isNotEmpty);
      for (final bbox in bboxes) {
        final minLat = bbox[1];
        final maxLat = bbox[3];
        expect(
          minLat < 56.45 && maxLat > 56.45,
          isFalse,
          reason: 'рамка $bbox накрыла обе части маршрута',
        );
      }
    });

    test('bbox для OSM API идёт в порядке lon,lat', () async {
      late Uri requested;
      final provider = OsmApiProvider(
        client: MockClient((request) async {
          requested = request.url;
          return http.Response(
            _mapXml(),
            200,
            headers: const {'content-type': 'application/xml; charset=utf-8'},
          );
        }),
      );

      await provider.fetch(points: _points());

      final bbox = requested.queryParameters['bbox']!;
      final parts = bbox.split(',').map(double.parse).toList();
      expect(parts, hasLength(4));
      // left/bottom/right/top: сначала долгота, потом широта.
      expect(parts[0], lessThan(parts[2]));
      expect(parts[1], lessThan(parts[3]));
      expect(parts[0], closeTo(40.40, 0.001));
      expect(parts[1], closeTo(56.41, 0.001));
    });

    test('слишком большая область дробится, а не отклоняется', () async {
      final areas = <double>[];
      final provider = OsmApiProvider(
        client: MockClient((request) async {
          areas.add(_areaOf(request.url));
          return http.Response(_placeXml(), 200);
        }),
        maxAreaDeg2: 0.0005,
      );

      final data = await provider.fetch(points: _widePoints());

      expect(data.places, hasLength(1));
      expect(areas, isNotEmpty);
      expect(areas.every((area) => area <= 0.0005), isTrue);
      // 0,12 × 0,12 после запаса: минимум два уровня деления.
      expect(areas.length, greaterThan(1));
    });

    test('лимит узлов: рамка дробится и данные собираются', () async {
      var calls = 0;
      final provider = OsmApiProvider(
        client: MockClient((request) async {
          calls++;
          // Городская рамка «не влезает» в лимит, её четверти — влезают.
          if (_areaOf(request.url) > 0.002) {
            return http.Response(
              'You requested too many nodes (limit is 50000).',
              400,
            );
          }
          return http.Response(_placeXml(), 200);
        }),
      );

      final data = await provider.fetch(points: _widePoints());

      expect(calls, greaterThan(1));
      expect(data.places, hasLength(1));
    });

    test('одна упавшая рамка не отменяет остальные', () async {
      var calls = 0;
      final provider = OsmApiProvider(
        client: MockClient((request) async {
          calls++;
          if (calls == 1) return http.Response('nope', 500);
          return http.Response(_placeXml(), 200);
        }),
      );

      final data = await provider.fetch(points: _bentPoints());

      expect(calls, greaterThan(1));
      expect(data.places, isNotEmpty);
      expect(data.warning, isNotNull);
    });

    test('не 200 — OsmException', () async {
      final provider = OsmApiProvider(
        client: MockClient((_) async => http.Response('nope', 400)),
      );

      await expectLater(
        provider.fetch(points: _points()),
        throwsA(isA<OsmException>()),
      );
    });

    test('пустая карта даёт предупреждение', () async {
      final provider = OsmApiProvider(
        client: MockClient(
          (_) async => http.Response('<osm version="0.6"></osm>', 200),
        ),
      );

      final data = await provider.fetch(points: _points());
      expect(data.warning, contains('не вернул объектов'));
    });

    test('водное отношение догружается целиком и даёт кольцо', () async {
      final paths = <String>[];
      final provider = OsmApiProvider(
        client: MockClient((request) async {
          paths.add(request.url.path);
          if (request.url.path.contains('/relation/900/full')) {
            return http.Response(_waterRelationXml(), 200);
          }
          return http.Response(_mapWithWaterRelationXml(), 200);
        }),
      );

      final data = await provider.fetch(points: _points());

      expect(paths.any((path) => path.endsWith('/relation/900/full')), isTrue);
      final water = data.features.where(
        (feature) => feature.tags['natural'] == 'water',
      );
      expect(water, hasLength(1));
      final ring = water.single.geometry;
      expect(ring, hasLength(5));
      expect(ring.first.lat, closeTo(ring.last.lat, 1e-12));
      expect(ring.first.lon, closeTo(ring.last.lon, 1e-12));
    });
  });

  group('FallbackOsmProvider', () {
    test('использует резерв, когда Overpass упал', () async {
      final primary = _FakeOsm(error: const OsmException('нет сети'));
      final fallback = _FakeOsm(
        data: const OsmData(
          features: [
            OsmFeature(
              id: 1,
              tags: {'highway': 'path'},
              geometry: [OsmPoint(56.43, 40.42), OsmPoint(56.44, 40.43)],
            ),
          ],
        ),
      );
      final provider = FallbackOsmProvider(
        primary: primary,
        fallback: fallback,
      );

      final data = await provider.fetch(points: _points());
      expect(primary.calls, 1);
      expect(fallback.calls, 1);
      expect(data.features, hasLength(1));
    });

    test('использует резерв, когда Overpass вернул пусто', () async {
      final primary = _FakeOsm(
        data: const OsmData(warning: 'OSM не вернул объектов'),
      );
      final fallback = _FakeOsm(
        data: const OsmData(
          places: [
            OsmPlace(tags: {'place': 'town'}, lat: 56.43, lon: 40.42),
          ],
        ),
      );
      final provider = FallbackOsmProvider(
        primary: primary,
        fallback: fallback,
      );

      final data = await provider.fetch(points: _points());
      expect(fallback.calls, 1);
      expect(data.places, hasLength(1));
    });

    test('основной ответил — резерв не вызывается', () async {
      final primary = _FakeOsm(
        data: const OsmData(
          features: [
            OsmFeature(
              id: 1,
              tags: {'highway': 'path'},
              geometry: [OsmPoint(56.43, 40.42), OsmPoint(56.44, 40.43)],
            ),
          ],
        ),
      );
      final fallback = _FakeOsm(error: const OsmException('не должен'));
      final provider = FallbackOsmProvider(
        primary: primary,
        fallback: fallback,
      );

      final data = await provider.fetch(points: _points());
      expect(fallback.calls, 0);
      expect(data.features, hasLength(1));
    });

    test('оба пусты — остаётся предупреждение основного', () async {
      final primary = _FakeOsm(data: const OsmData(warning: 'Overpass пуст'));
      final fallback = _FakeOsm(data: const OsmData(warning: 'OSM API пуст'));
      final provider = FallbackOsmProvider(
        primary: primary,
        fallback: fallback,
      );

      final data = await provider.fetch(points: _points());
      expect(data.warning, 'Overpass пуст');
    });

    test('оба упали — OsmException с обеими причинами', () async {
      final primary = _FakeOsm(error: const OsmException('таймаут'));
      final fallback = _FakeOsm(error: const OsmException('HTTP 400'));
      final provider = FallbackOsmProvider(
        primary: primary,
        fallback: fallback,
      );

      await expectLater(
        provider.fetch(points: _points()),
        throwsA(
          isA<OsmException>().having(
            (e) => e.message,
            'message',
            allOf(contains('таймаут'), contains('HTTP 400')),
          ),
        ),
      );
    });
  });
}
