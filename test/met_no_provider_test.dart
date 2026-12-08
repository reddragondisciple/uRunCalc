import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/met_no_provider.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';

WeatherQuery _query(
  DateTime time, {
  double lat = 56.5,
  double lon = 40.2,
  double distanceM = 1234,
}) => WeatherQuery(
  point: WeatherSamplePoint(
    index: 0,
    distanceM: distanceM,
    lat: lat,
    lon: lon,
    elevationM: 180,
  ),
  timeUtc: time,
);

Map<String, dynamic> _entry(
  DateTime time, {
  double temp = 12,
  double apparent = 11,
  double humidity = 80,
  double windMs = 5,
  double windDirection = 90,
  double? oneHourPrecip,
  double? sixHourPrecip,
  String symbol = 'lightrain',
}) {
  return {
    'time': time.toUtc().toIso8601String(),
    'data': {
      'instant': {
        'details': {
          'air_temperature': temp,
          'apparent_air_temperature': apparent,
          'relative_humidity': humidity,
          'wind_speed': windMs,
          'wind_from_direction': windDirection,
        },
      },
      if (oneHourPrecip != null)
        'next_1_hours': {
          'summary': {'symbol_code': symbol},
          'details': {'precipitation_amount': oneHourPrecip},
        },
      if (sixHourPrecip != null)
        'next_6_hours': {
          'summary': {'symbol_code': symbol},
          'details': {'precipitation_amount': sixHourPrecip},
        },
    },
  };
}

http.Client _client(
  List<Map<String, dynamic>> entries, {
  void Function(http.Request request)? onRequest,
}) {
  return MockClient((request) async {
    onRequest?.call(request);
    return http.Response(
      jsonEncode({
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [40.2, 56.5, 180],
        },
        'properties': {
          'meta': {'updated_at': '2026-07-20T12:00:00Z'},
          'timeseries': entries,
        },
      }),
      200,
    );
  });
}

void main() {
  final profile = FactorProfile.defaults();

  test(
    'прогноз: координаты до 4 знаков, User-Agent и поля MET Norway',
    () async {
      http.Request? requested;
      final provider = MetNoProvider(
        client: _client([
          _entry(DateTime.utc(2026, 7, 24, 4), oneHourPrecip: 0.4),
        ], onRequest: (request) => requested = request),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      final result = await provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 24, 4, 7))],
        profile: profile,
      );

      expect(result.mode, WeatherMode.forecast);
      expect(result.hasWeatherBand, isTrue);
      expect(result.warning, isNull);
      final sample = result.samples.single;
      expect(sample.tempC, 12);
      expect(sample.apparentC, 11);
      expect(sample.humidityPct, 80);
      expect(sample.windKmh, 18);
      expect(sample.windDirectionDeg, 90);
      expect(sample.precipMm, 0.4);
      expect(sample.rainMm, 0.4);
      expect(sample.weatherCode, 61);
      expect(sample.timeUtc, DateTime.utc(2026, 7, 24, 4, 7));

      expect(requested, isNotNull);
      expect(requested!.url.host, 'api.met.no');
      expect(requested!.url.path, '/weatherapi/locationforecast/2.0/complete');
      expect(requested!.url.queryParameters['lat'], '56.5000');
      expect(requested!.url.queryParameters['lon'], '40.2000');
      expect(requested!.url.queryParameters['altitude'], '180');
      expect(requested!.headers['User-Agent'], contains('uRunCalc'));
    },
  );

  test('дальний шаг 6 часов пересчитывается в осадки за час', () async {
    final provider = MetNoProvider(
      client: _client([
        _entry(
          DateTime.utc(2026, 7, 28, 6),
          sixHourPrecip: 3,
          symbol: 'snow',
          temp: -5,
        ),
      ]),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [_query(DateTime.utc(2026, 7, 28, 7))],
      profile: profile,
    );

    final sample = result.samples.single;
    expect(sample.precipMm, closeTo(0.5, 0.001));
    expect(sample.rainMm, 0);
    expect(sample.weatherCode, 73);
  });

  test('одинаковые точки запрашиваются один раз', () async {
    var requests = 0;
    final provider = MetNoProvider(
      client: _client([
        _entry(DateTime.utc(2026, 7, 24, 4), oneHourPrecip: 0),
      ], onRequest: (_) => requests++),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [
        _query(DateTime.utc(2026, 7, 24, 4), distanceM: 100),
        _query(DateTime.utc(2026, 7, 24, 5), distanceM: 200),
      ],
      profile: profile,
    );

    expect(requests, 1);
    expect(result.samples, hasLength(2));
  });

  test('история и далёкий прогноз не поддерживаются', () async {
    final provider = MetNoProvider(
      client: _client([_entry(DateTime.utc(2026, 7, 24, 4), oneHourPrecip: 0)]),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    expect(
      () => provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 10, 4))],
        profile: profile,
      ),
      throwsA(isA<WeatherException>()),
    );
    expect(
      () => provider.fetch(
        queries: [_query(DateTime.utc(2026, 8, 10, 4))],
        profile: profile,
      ),
      throwsA(isA<WeatherException>()),
    );
  });
}
