import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/track_parse.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/weather_comparison.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';

class _FakeProvider implements WeatherProvider {
  _FakeProvider({this.sample, this.error});

  final WeatherSample? sample;
  final Object? error;

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    final failure = error;
    if (failure != null) throw failure;
    final value = sample;
    if (value == null) {
      return const WeatherFetchResult(
        samples: [],
        mode: WeatherMode.forecast,
        hasWeatherBand: false,
        warning: 'источник не ответил',
      );
    }
    return WeatherFetchResult(
      samples: [value],
      mode: value.mode,
      hasWeatherBand: true,
    );
  }
}

WeatherSample _sample({
  double tempC = 10,
  WeatherMode mode = WeatherMode.forecast,
}) {
  return WeatherSample(
    distanceM: 0,
    timeUtc: DateTime.utc(2026, 7, 26, 5),
    lat: 56,
    lon: 38,
    elevationM: 100,
    tempC: tempC,
    apparentC: tempC - 2,
    humidityPct: 70,
    precipMm: 1.5,
    rainMm: 1.5,
    et0Mm: 0,
    windKmh: 12,
    snowfallCm: 0,
    snowDepthM: 0,
    soilMoistureTop: 0.3,
    soilMoistureDeep: 0.3,
    soilMoistureEff: 0.3,
    freezingLevelM: 2500,
    mode: mode,
    windDirectionDeg: 270,
    weatherCode: 61,
  );
}

void main() {
  group('WeatherComparisonService', () {
    test('возвращает колонки в порядке источников', () async {
      final service = WeatherComparisonService(
        openMeteo: _FakeProvider(sample: _sample(tempC: 8)),
        visualCrossing: _FakeProvider(sample: _sample(tempC: 11)),
        metNorway: _FakeProvider(sample: _sample(tempC: 13)),
        meteoblue: _FakeProvider(sample: _sample(tempC: 14)),
      );

      final result = await service.compare(
        point: const WeatherSamplePoint(
          index: 0,
          distanceM: 0,
          lat: 56,
          lon: 38,
          elevationM: 100,
        ),
        timeUtc: DateTime.utc(2026, 7, 26, 5),
        profile: FactorProfile.defaults(),
      );

      expect(result.columns.map((column) => column.source), [
        WeatherSource.openMeteo,
        WeatherSource.visualCrossing,
        WeatherSource.metNorway,
        WeatherSource.meteoblue,
      ]);
      expect(result.hasAnyData, isTrue);
      expect(result.columns[0].sample!.tempC, 8);
      expect(result.columns[2].sample!.tempC, 13);
      expect(result.columns[3].sample!.tempC, 14);
    });

    test('ошибка одного источника не скрывает остальные', () async {
      final service = WeatherComparisonService(
        openMeteo: _FakeProvider(sample: _sample()),
        visualCrossing: _FakeProvider(
          error: const WeatherException('Visual Crossing: нет ключа'),
        ),
        metNorway: _FakeProvider(error: StateError('сеть недоступна')),
      );

      final result = await service.compare(
        point: const WeatherSamplePoint(
          index: 0,
          distanceM: 0,
          lat: 56,
          lon: 38,
          elevationM: 100,
        ),
        timeUtc: DateTime.utc(2026, 7, 26, 5),
        profile: FactorProfile.defaults(),
      );

      expect(result.columns[0].hasData, isTrue);
      expect(result.columns[1].hasData, isFalse);
      expect(result.columns[1].error, contains('нет ключа'));
      expect(result.columns[2].error, contains('сеть недоступна'));
    });

    test('пустой ответ провайдера превращается в причину', () async {
      final service = WeatherComparisonService(
        openMeteo: _FakeProvider(),
        visualCrossing: _FakeProvider(),
        metNorway: _FakeProvider(),
        meteoblue: _FakeProvider(),
      );

      final result = await service.compare(
        point: const WeatherSamplePoint(
          index: 0,
          distanceM: 0,
          lat: 56,
          lon: 38,
          elevationM: 100,
        ),
        timeUtc: DateTime.utc(2026, 7, 26, 5),
        profile: FactorProfile.defaults(),
      );

      expect(result.hasAnyData, isFalse);
      expect(result.columns.every((column) => column.error != null), isTrue);
    });

    test('неподключённый источник остаётся пустой колонкой', () async {
      final service = WeatherComparisonService(
        openMeteo: _FakeProvider(sample: _sample()),
      );

      final result = await service.compare(
        point: const WeatherSamplePoint(
          index: 0,
          distanceM: 0,
          lat: 56,
          lon: 38,
          elevationM: 100,
        ),
        timeUtc: DateTime.utc(2026, 7, 26, 5),
        profile: FactorProfile.defaults(),
      );

      expect(result.columns, hasLength(4));
      expect(result.columns[1].sample, isNull);
      expect(result.columns[2].sample, isNull);
      expect(result.columns[3].sample, isNull);
    });
  });

  group('точка погоды по треку', () {
    final parsed = parseTrackContent(
      content: File('test/fixtures/hill.gpx').readAsStringSync(),
    ).parsed!;

    test('старт совпадает с началом трека', () {
      final point = weatherPointAtDistance(parsed, 0);
      expect(point, isNotNull);
      expect(point!.lat, closeTo(parsed.track.lats.first, 1e-9));
      expect(point.lon, closeTo(parsed.track.lons.first, 1e-9));
      expect(point.distanceM, closeTo(parsed.startOffsetM, 1e-6));
    });

    test('километр выбирает точку на этом расстоянии', () {
      final target = parsed.distanceFromStartM(parsed.metrics.cumDist2d[2]);
      final point = weatherPointAtDistance(parsed, target);
      expect(point, isNotNull);
      expect(point!.distanceM, closeTo(target, 1));
    });

    test('километр за финишем прижимается к финишу', () {
      final point = weatherPointAtDistance(
        parsed,
        parsed.lengthKm * 1000 + 5000,
      );
      expect(point, isNotNull);
      expect(point!.distanceM, closeTo(parsed.lengthKm * 1000, 1));
    });

    test('координата карты притягивается к ближайшей точке трека', () {
      final snapped = nearestTrackLatLng(
        parsed,
        parsed.track.lats[2] + 0.0001,
        parsed.track.lons[2],
      );
      expect(snapped, isNotNull);
      expect(snapped!.lat, parsed.track.lats[2]);
      expect(snapped.lon, parsed.track.lons[2]);

      final point = weatherPointAtLatLng(
        parsed,
        parsed.track.lats[2],
        parsed.track.lons[2],
      );
      expect(point, isNotNull);
      expect(point!.lat, parsed.track.lats[2]);
    });
  });
}
