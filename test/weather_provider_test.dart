import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';

WeatherQuery _query(DateTime time) => WeatherQuery(
  point: const WeatherSamplePoint(
    index: 0,
    distanceM: 1234,
    lat: 56.5,
    lon: 40.2,
    elevationM: 180,
  ),
  timeUtc: time,
);

/// Ответ Open-Meteo с одной точкой и одним часом.
http.Client _mockClient(
  void Function(Uri uri)? onRequest, {
  String time = '2026-07-24T04:00',
  String soilTop = 'soil_moisture_0_to_7cm',
  String soilDeep = 'soil_moisture_7_to_28cm',
}) {
  return MockClient((request) async {
    onRequest?.call(request.url);
    final item = {
      'hourly': {
        'time': [time],
        'temperature_2m': [12.0],
        'apparent_temperature': [11.0],
        'relative_humidity_2m': [80.0],
        'precipitation': [0.0],
        'rain': [0.0],
        'snowfall': [0.0],
        'wind_speed_10m': [5.0],
        'wind_direction_10m': [90.0],
        'snow_depth': [0.0],
        soilTop: [0.3],
        soilDeep: [0.3],
        'et0_fao_evapotranspiration': [0.0],
        'freezing_level_height': [3000.0],
      },
    };
    return http.Response(jsonEncode([item]), 200);
  });
}

void main() {
  group('beyondForecastWindow', () {
    final now = DateTime(2026, 7, 20, 23, 59);

    test('today and the 16th day are still a forecast', () {
      expect(beyondForecastWindow(DateTime(2026, 7, 20), now: now), isFalse);
      expect(beyondForecastWindow(DateTime(2026, 8, 5), now: now), isFalse);
      expect(
        beyondForecastWindow(DateTime(2026, 8, 5, 23, 59), now: now),
        isFalse,
      );
    });

    test('the 17th day is beyond the forecast', () {
      expect(beyondForecastWindow(DateTime(2026, 8, 6), now: now), isTrue);
    });

    test('past dates are never beyond the forecast', () {
      expect(beyondForecastWindow(DateTime(2026, 7, 1), now: now), isFalse);
    });
  });

  group('OpenMeteoProvider', () {
    final profile = FactorProfile.defaults();

    test('a near start uses the forecast host', () async {
      Uri? requested;
      final provider = OpenMeteoProvider(
        client: _mockClient((uri) => requested = uri),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      final result = await provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 24, 4, 7))],
        profile: profile,
      );

      expect(result.mode, WeatherMode.forecast);
      expect(result.hasWeatherBand, isTrue);
      expect(result.samples, hasLength(1));
      expect(result.samples.first.distanceM, 1234);
      expect(result.samples.first.tempC, 12);
      expect(result.samples.first.windDirectionDeg, 90);
      expect(requested!.host, 'api.open-meteo.com');
      expect(requested!.path, '/v1/forecast');
      expect(requested!.queryParameters['start_date'], '2026-07-19');
      expect(requested!.queryParameters['end_date'], '2026-07-26');
      // Прогноз понимает слои 0–10/10–40 см; имена ERA5-Land — только архив.
      final hourly = requested!.queryParameters['hourly']!;
      expect(hourly, contains('soil_moisture_0_to_10cm'));
      expect(hourly, contains('soil_moisture_10_to_40cm'));
      expect(hourly, isNot(contains('soil_moisture_0_to_7cm')));
    });

    test('the parse falls back to the forecast soil layers', () async {
      final provider = OpenMeteoProvider(
        client: _mockClient(
          null,
          soilTop: 'soil_moisture_0_to_10cm',
          soilDeep: 'soil_moisture_10_to_40cm',
        ),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      final result = await provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 24, 4, 7))],
        profile: profile,
      );

      expect(result.samples.single.soilMoistureTop, 0.3);
      expect(result.samples.single.soilMoistureDeep, 0.3);
    });

    test('the end date is clamped to the forecast horizon', () async {
      Uri? requested;
      final provider = OpenMeteoProvider(
        client: _mockClient((uri) => requested = uri),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      await provider.fetch(
        queries: [_query(DateTime.utc(2026, 8, 5, 23))],
        profile: profile,
      );

      // «Сегодня + 1» после последнего сэмпла вышло бы за окно прогноза.
      expect(requested!.queryParameters['end_date'], '2026-08-04');
    });

    test('the 16th day still uses the forecast host', () async {
      Uri? requested;
      final provider = OpenMeteoProvider(
        client: _mockClient((uri) => requested = uri),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      final result = await provider.fetch(
        queries: [_query(DateTime.utc(2026, 8, 5, 23))],
        profile: profile,
      );

      expect(result.mode, WeatherMode.forecast);
      expect(requested!.path, '/v1/forecast');
    });

    test('a far start shifts one year back and hides the band', () async {
      Uri? requested;
      final provider = OpenMeteoProvider(
        client: _mockClient((uri) => requested = uri, time: '2025-08-20T04:00'),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      final result = await provider.fetch(
        queries: [_query(DateTime.utc(2026, 8, 20, 4))],
        profile: profile,
      );

      expect(result.mode, WeatherMode.normals);
      expect(result.hasWeatherBand, isFalse);
      expect(result.warning, contains('нормы'));
      expect(requested!.path, '/v1/archive');
      expect(requested!.queryParameters['start_date'], '2025-08-15');
      expect(requested!.queryParameters['end_date'], '2025-08-22');
      final hourly = requested!.queryParameters['hourly']!;
      expect(hourly, contains('soil_moisture_0_to_7cm'));
      expect(hourly, contains('soil_moisture_7_to_28cm'));
      expect(hourly, isNot(contains('soil_moisture_0_to_10cm')));
      // Нормы относятся к запрошенной дате, а не к прошлогодней.
      expect(result.samples.first.timeUtc, DateTime.utc(2026, 8, 20, 4));
    });

    test('a past start uses the archive and keeps the band', () async {
      Uri? requested;
      final provider = OpenMeteoProvider(
        client: _mockClient((uri) => requested = uri, time: '2026-07-10T04:00'),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      final result = await provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 10, 4))],
        profile: profile,
      );

      expect(result.mode, WeatherMode.historical);
      expect(result.hasWeatherBand, isTrue);
      expect(requested!.path, '/v1/archive');
      expect(requested!.queryParameters['start_date'], '2026-07-05');
    });

    test(
      'a hanging request times out instead of blocking the screen',
      () async {
        final provider = OpenMeteoProvider(
          client: MockClient((_) => Completer<http.Response>().future),
          now: () => DateTime.utc(2026, 7, 20, 12),
          timeout: const Duration(milliseconds: 20),
          totalBudget: const Duration(seconds: 1),
        );

        await expectLater(
          provider.fetch(
            queries: [_query(DateTime.utc(2026, 7, 24, 4))],
            profile: profile,
          ),
          throwsA(isA<TimeoutException>()),
        );
      },
    );

    test('a 400 on the soil layers retries without them', () async {
      final requested = <Uri>[];
      final provider = OpenMeteoProvider(
        client: MockClient((request) async {
          requested.add(request.url);
          if (requested.length == 1) {
            return http.Response(
              jsonEncode({
                'error': true,
                'reason': 'Cannot initialize WeatherVariable soil_moisture',
              }),
              400,
            );
          }
          final item = {
            'hourly': {
              'time': ['2026-07-24T04:00'],
              'temperature_2m': [12.0],
              'apparent_temperature': [11.0],
              'relative_humidity_2m': [80.0],
              'precipitation': [0.0],
              'rain': [0.0],
              'snowfall': [0.0],
              'wind_speed_10m': [5.0],
              'snow_depth': [0.0],
              'et0_fao_evapotranspiration': [0.0],
              'freezing_level_height': [3000.0],
            },
          };
          return http.Response(jsonEncode([item]), 200);
        }),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      final result = await provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 24, 4, 7))],
        profile: profile,
      );

      expect(result.samples, hasLength(1));
      expect(requested, hasLength(2));
      expect(
        requested.last.queryParameters['hourly'],
        isNot(contains('soil_moisture')),
      );
      // Без слоёв почвы влажность считается по осадкам.
      expect(result.samples.single.soilMoistureEff, isNotNull);
    });

    test('a non-200 response throws WeatherException', () async {
      final provider = OpenMeteoProvider(
        client: MockClient((_) async => http.Response('nope', 500)),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      expect(
        () => provider.fetch(
          queries: [_query(DateTime.utc(2026, 7, 24, 4))],
          profile: profile,
        ),
        throwsA(isA<WeatherException>()),
      );
    });

    test('the JSON reason is included in the error', () async {
      const reason =
          'Cannot initialize WeatherVariable from invalid String value '
          'soil_moisture_0_to_7cm for key hourly';
      final provider = OpenMeteoProvider(
        client: MockClient(
          (_) async =>
              http.Response(jsonEncode({'error': true, 'reason': reason}), 400),
        ),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      await expectLater(
        provider.fetch(
          queries: [_query(DateTime.utc(2026, 7, 24, 4))],
          profile: profile,
        ),
        throwsA(
          isA<WeatherException>().having(
            (error) => error.toString(),
            'message',
            contains(reason),
          ),
        ),
      );
    });

    test('подробная сводка собирается из того же часового ряда', () async {
      var requests = 0;
      final times = <String>[];
      final temps = <double>[];
      final apparent = <double>[];
      final precip = <double>[];
      final wind = <double>[];
      for (var day = 19; day <= 25; day++) {
        for (var hour = 0; hour < 24; hour++) {
          times.add(
            '2026-07-${day.toString().padLeft(2, '0')}T'
            '${hour.toString().padLeft(2, '0')}:00',
          );
          temps.add(hour.toDouble());
          apparent.add(hour.toDouble() - 1);
          precip.add(hour == 12 ? 2.0 : 0.0);
          wind.add(hour.toDouble());
        }
      }
      final provider = OpenMeteoProvider(
        client: MockClient((_) async {
          requests++;
          return http.Response(
            jsonEncode([
              {
                'hourly': {
                  'time': times,
                  'temperature_2m': temps,
                  'apparent_temperature': apparent,
                  'relative_humidity_2m': [
                    for (var i = 0; i < times.length; i++) 80.0,
                  ],
                  'precipitation': precip,
                  'rain': precip,
                  'snowfall': [for (var i = 0; i < times.length; i++) 0.0],
                  'wind_speed_10m': wind,
                  'snow_depth': [for (var i = 0; i < times.length; i++) 0.0],
                  'et0_fao_evapotranspiration': [
                    for (var i = 0; i < times.length; i++) 0.0,
                  ],
                  'freezing_level_height': [
                    for (var i = 0; i < times.length; i++) 3000.0,
                  ],
                },
              },
            ]),
            200,
          );
        }),
        now: () => DateTime.utc(2026, 7, 20, 12),
        toLocal: (utc) => utc,
      );

      final result = await provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 24, 4, 7))],
        profile: profile,
      );

      expect(requests, 1);
      expect(result.outlook, isNotNull);
      expect(result.outlook!.previousDays, hasLength(4));
      expect(
        result.outlook!.previousDays.first.date,
        DateTime.utc(2026, 7, 20),
      );
      expect(result.outlook!.startDay!.tempMinC, 6);
      expect(result.outlook!.startDay!.tempMaxC, 17);
      expect(result.outlook!.startNight!.tempMinC, 0);
      expect(result.outlook!.startNight!.tempMaxC, 23);
    });
  });
}
