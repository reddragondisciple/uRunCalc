import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/gpx/dem_elevation.dart';
import 'package:ultra_run_calc/features/gpx/gpx_parser.dart';
import 'package:ultra_run_calc/features/gpx/gpx_track.dart';
import 'package:ultra_run_calc/features/gpx/parsed_track.dart';
import 'package:ultra_run_calc/features/gpx/track_metrics.dart';

ParsedTrack _parsedNoEle() {
  final track = parseGpx(File('test/fixtures/no_ele.gpx').readAsStringSync());
  return ParsedTrack(
    track: track,
    metrics: computeTrackMetrics(track),
    candidates: const [],
    totalAscentM: 0,
    totalDescentM: 0,
  );
}

void main() {
  group('sampleDemPoints', () {
    test('берёт старт и финиш и укладывается в лимит', () {
      final parsed = _parsedNoEle();
      final samples = sampleDemPoints(parsed, maxPoints: 10, stepM: 100);
      expect(samples.length, lessThanOrEqualTo(10));
      expect(samples.first.distanceM, closeTo(0, 0.01));
      expect(
        samples.last.distanceM,
        closeTo(parsed.metrics.cumDist2d.last, 0.01),
      );
    });

    test('пустой трек не даёт опорных точек', () {
      final parsed = _parsedNoEle();
      expect(sampleDemPoints(parsed, maxPoints: 1), isEmpty);
    });
  });

  group('interpolateDemElevations', () {
    test('линейно интерполирует по дистанции', () {
      const samples = [
        DemSamplePoint(distanceM: 0, lat: 0, lon: 0),
        DemSamplePoint(distanceM: 1000, lat: 0, lon: 0),
        DemSamplePoint(distanceM: 2000, lat: 0, lon: 0),
      ];
      final heights = interpolateDemElevations(
        samples: samples,
        elevations: const [100, 200, 100],
        targetDistances: const [0, 500, 1500, 2000],
      );
      expect(heights, [100, 150, 150, 100]);
    });

    test('несовпадение длин — ошибка', () {
      expect(
        () => interpolateDemElevations(
          samples: const [DemSamplePoint(distanceM: 0, lat: 0, lon: 0)],
          elevations: const [],
          targetDistances: const [0],
        ),
        throwsA(isA<ElevationLookupException>()),
      );
    });
  });

  group('ElevationLookup', () {
    test('разбивает запрос на пачки по 100 точек', () async {
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        final count = request.url.queryParameters['latitude']!
            .split(',')
            .length;
        return http.Response(
          jsonEncode({
            'elevation': [for (var i = 0; i < count; i++) 100.0 + i],
          }),
          200,
        );
      });
      final lookup = ElevationLookup(client: client);
      final points = [
        for (var i = 0; i < 101; i++)
          DemSamplePoint(distanceM: i * 100.0, lat: 56.0, lon: 38.0),
      ];

      final heights = await lookup.lookup(points);

      expect(requests, 2);
      expect(heights.length, 101);
      expect(heights.first, 100);
      expect(heights.last, 100);
    });

    test('ошибка сети объясняется понятным текстом', () async {
      final lookup = ElevationLookup(
        client: MockClient((_) async => http.Response('nope', 500)),
      );
      await expectLater(
        lookup.lookup(const [DemSamplePoint(distanceM: 0, lat: 1, lon: 2)]),
        throwsA(isA<ElevationLookupException>()),
      );
    });
  });

  group('gpxWithElevations', () {
    test('добавляет ele и трек начинает видеть высоты', () {
      final source = File('test/fixtures/no_ele.gpx').readAsStringSync();
      final rewritten = gpxWithElevations(source, const [110.4, 120.6]);
      final track = parseGpx(rewritten);
      expect(track.hasElevation, isTrue);
      expect(track.eles[0], closeTo(110.4, 0.01));
      expect(track.eles[1], closeTo(120.6, 0.01));
      expect(rewritten, contains('<ele>110.4</ele>'));
    });

    test('несовпадение числа высот — ошибка', () {
      final source = File('test/fixtures/no_ele.gpx').readAsStringSync();
      expect(
        () => gpxWithElevations(source, const [100]),
        throwsA(isA<GpxFormatException>()),
      );
    });
  });
}
