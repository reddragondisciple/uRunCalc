import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/osm_provider.dart';

void main() {
  test('водное отношение Overpass собирается в кольцо', () async {
    const points = [
      TrackSamplePoint(
        index: 0,
        distanceM: 0,
        lat: 56.005,
        lon: 40.005,
        elevationM: 150,
      ),
      TrackSamplePoint(
        index: 1,
        distanceM: 100,
        lat: 56.006,
        lon: 40.006,
        elevationM: 150,
      ),
    ];
    final body = jsonEncode({
      'elements': [
        {
          'type': 'relation',
          'id': 77,
          'tags': {'type': 'multipolygon', 'natural': 'water', 'water': 'lake'},
          'members': [
            {
              'type': 'way',
              'ref': 1,
              'role': 'outer',
              'geometry': [
                {'lat': 56.0, 'lon': 40.0},
                {'lat': 56.0, 'lon': 40.02},
              ],
            },
            {
              'type': 'way',
              'ref': 2,
              'role': 'outer',
              'geometry': [
                {'lat': 56.0, 'lon': 40.02},
                {'lat': 56.02, 'lon': 40.02},
              ],
            },
            {
              'type': 'way',
              'ref': 3,
              'role': 'outer',
              'geometry': [
                {'lat': 56.02, 'lon': 40.02},
                {'lat': 56.02, 'lon': 40.0},
              ],
            },
            {
              'type': 'way',
              'ref': 4,
              'role': 'outer',
              'geometry': [
                {'lat': 56.02, 'lon': 40.0},
                {'lat': 56.0, 'lon': 40.0},
              ],
            },
          ],
        },
      ],
    });
    final provider = OverpassOsmProvider(
      client: MockClient((_) async => http.Response(body, 200)),
    );

    final data = await provider.fetch(points: points);

    final water = data.features.where(
      (feature) => feature.tags['natural'] == 'water',
    );
    expect(water, hasLength(1));
    final ring = water.single.geometry;
    expect(ring, hasLength(5));
    expect(ring.first.lat, closeTo(ring.last.lat, 1e-12));

    final result = buildOsmSurfaceResult(
      points: points,
      data: data,
      profile: FactorProfile.defaults(),
    );
    expect(result.runs.first.isWater, isTrue);
  });

  test('default endpoints do not use country-only extracts', () {
    final provider = OverpassOsmProvider();
    expect(
      provider.endpoints,
      isNot(contains('https://overpass.osm.ch/api/interpreter')),
    );
  });

  test('empty Overpass result is reported instead of silent 0%', () async {
    final provider = OverpassOsmProvider(
      client: MockClient((_) async => http.Response('{"elements":[]}', 200)),
    );
    const points = [
      TrackSamplePoint(
        index: 0,
        distanceM: 0,
        lat: 56,
        lon: 40,
        elevationM: 150,
      ),
      TrackSamplePoint(
        index: 1,
        distanceM: 100,
        lat: 56.01,
        lon: 40,
        elevationM: 150,
      ),
    ];

    final data = await provider.fetch(points: points);
    expect(data.warning, contains('не вернул объектов'));
  });

  test('изогнутый трек запрашивается коридором из нескольких рамок', () async {
    String? query;
    final provider = OverpassOsmProvider(
      client: MockClient((request) async {
        query = Uri.splitQueryString(request.body)['data'];
        return http.Response('{"elements":[]}', 200);
      }),
    );
    final points = <TrackSamplePoint>[];
    for (var i = 0; i < 21; i++) {
      points.add(
        TrackSamplePoint(
          index: i,
          distanceM: i * 3000.0,
          lat: i <= 10 ? 56 + i * 0.03 : 56.3,
          lon: i <= 10 ? 40 : 40 + (i - 10) * 0.03,
          elevationM: 150,
        ),
      );
    }

    await provider.fetch(points: points);

    expect(query, isNotNull);
    expect('way["highway"]'.allMatches(query!).length, greaterThan(1));
  });

  test('прямой трек остаётся одним bbox без лишних веток', () async {
    String? query;
    final provider = OverpassOsmProvider(
      client: MockClient((request) async {
        query = Uri.splitQueryString(request.body)['data'];
        return http.Response('{"elements":[]}', 200);
      }),
    );
    final points = [
      for (var i = 0; i < 21; i++)
        TrackSamplePoint(
          index: i,
          distanceM: i * 3000.0,
          lat: 56 + i * 0.03,
          lon: 40,
          elevationM: 150,
        ),
    ];

    await provider.fetch(points: points);

    expect(query, isNotNull);
    expect('way["highway"]'.allMatches(query!).length, 1);
  });

  test('Overpass respects the total budget instead of hanging', () async {
    final provider = OverpassOsmProvider(
      client: MockClient((_) => Completer<http.Response>().future),
      endpoints: const ['https://a.invalid', 'https://b.invalid'],
      timeout: const Duration(milliseconds: 30),
      totalBudget: const Duration(milliseconds: 50),
    );
    const points = [
      TrackSamplePoint(
        index: 0,
        distanceM: 0,
        lat: 56,
        lon: 40,
        elevationM: 150,
      ),
      TrackSamplePoint(
        index: 1,
        distanceM: 100,
        lat: 56.01,
        lon: 40,
        elevationM: 150,
      ),
    ];

    final watch = Stopwatch()..start();
    await expectLater(
      provider.fetch(points: points),
      throwsA(isA<OsmException>()),
    );
    expect(watch.elapsedMilliseconds, lessThan(500));
  });

  group('Overpass: битое зеркало не обрывает цепочку', () {
    const points = [
      TrackSamplePoint(
        index: 0,
        distanceM: 0,
        lat: 56,
        lon: 40,
        elevationM: 150,
      ),
      TrackSamplePoint(
        index: 1,
        distanceM: 100,
        lat: 56.01,
        lon: 40,
        elevationM: 150,
      ),
    ];
    const okBody = '''
{"elements":[{"type":"node","id":1,"lat":56,"lon":40,
"tags":{"place":"town","name":"Testovo"}}]}
''';

    test('HTTP 200 с HTML-ошибкой переходит к следующему зеркалу', () async {
      var calls = 0;
      final provider = OverpassOsmProvider(
        client: MockClient((request) async {
          calls++;
          if (request.url.host == 'broken.invalid') {
            return http.Response('<html>runtime error</html>', 200);
          }
          return http.Response(okBody, 200);
        }),
        endpoints: const [
          'https://broken.invalid/api/interpreter',
          'https://ok.invalid/api/interpreter',
        ],
      );

      final data = await provider.fetch(points: points);

      expect(calls, 2);
      expect(data.places.single.tags['place'], 'town');
    });

    test('пустой elements переходит к следующему зеркалу', () async {
      var calls = 0;
      final provider = OverpassOsmProvider(
        client: MockClient((request) async {
          calls++;
          if (request.url.host == 'empty.invalid') {
            return http.Response('{"elements":[]}', 200);
          }
          return http.Response(okBody, 200);
        }),
        endpoints: const [
          'https://empty.invalid/api/interpreter',
          'https://ok.invalid/api/interpreter',
        ],
      );

      final data = await provider.fetch(points: points);

      expect(calls, 2);
      expect(data.places, hasLength(1));
    });

    test('remark с ошибкой в JSON переходит к следующему зеркалу', () async {
      var calls = 0;
      final provider = OverpassOsmProvider(
        client: MockClient((request) async {
          calls++;
          if (request.url.host == 'remark.invalid') {
            return http.Response(
              '{"remark":"runtime error: database missing","elements":[]}',
              200,
            );
          }
          return http.Response(okBody, 200);
        }),
        endpoints: const [
          'https://remark.invalid/api/interpreter',
          'https://ok.invalid/api/interpreter',
        ],
      );

      final data = await provider.fetch(points: points);

      expect(calls, 2);
      expect(data.places, hasLength(1));
    });

    test(
      'все зеркала с HTML дают OsmException, а не FormatException',
      () async {
        final provider = OverpassOsmProvider(
          client: MockClient(
            (_) async => http.Response('<html>nope</html>', 200),
          ),
          endpoints: const [
            'https://a.invalid/api/interpreter',
            'https://b.invalid/api/interpreter',
          ],
        );

        await expectLater(
          provider.fetch(points: points),
          throwsA(
            isA<OsmException>().having(
              (e) => e.message,
              'message',
              contains('не JSON'),
            ),
          ),
        );
      },
    );
  });
}
