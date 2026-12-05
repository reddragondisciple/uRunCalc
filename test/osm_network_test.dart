import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/osm_provider.dart';

void main() {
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
}
