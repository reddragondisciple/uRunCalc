import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';
import 'package:ultra_run_calc/features/pace/weather_settings_store.dart';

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

String _date(DateTime time) {
  final utc = time.toUtc();
  return '${utc.year}-${utc.month.toString().padLeft(2, '0')}-'
      '${utc.day.toString().padLeft(2, '0')}';
}

Map<String, dynamic> _day(
  DateTime date, {
  double temp = 10,
  double precip = 0,
  double snowdepth = 0,
  List<Map<String, dynamic>>? hours,
}) {
  final utc = DateTime.utc(date.year, date.month, date.day);
  return {
    'datetime': _date(utc),
    'datetimeEpoch': utc.millisecondsSinceEpoch ~/ 1000,
    'temp': temp,
    'feelslike': temp - 1,
    'humidity': 70,
    'precip': precip,
    'snow': 0,
    'snowdepth': snowdepth,
    'windspeed': 10,
    'preciptype': null,
    'hours': ?hours,
  };
}

Map<String, dynamic> _hour(
  DateTime time, {
  double temp = 12,
  double precip = 0,
  double snowdepth = 0,
  List<String>? precipType,
}) {
  final utc = time.toUtc();
  return {
    'datetime': '${utc.hour.toString().padLeft(2, '0')}:00:00',
    'datetimeEpoch': utc.millisecondsSinceEpoch ~/ 1000,
    'temp': temp,
    'feelslike': temp - 1,
    'humidity': 80,
    'precip': precip,
    'snow': 0,
    'snowdepth': snowdepth,
    'windspeed': 5,
    'preciptype': precipType,
  };
}

List<Map<String, dynamic>> _forecastDays(DateTime arrival) {
  final first = DateTime.utc(
    arrival.year,
    arrival.month,
    arrival.day,
  ).subtract(const Duration(days: 4));
  return [
    _day(first, temp: -12),
    _day(first.add(const Duration(days: 1)), temp: 10, precip: 1),
    _day(first.add(const Duration(days: 2)), temp: 11, precip: 2),
    _day(first.add(const Duration(days: 3)), temp: 12, precip: 3),
    _day(
      arrival,
      temp: 15,
      snowdepth: 50,
      hours: [_hour(arrival, temp: 12, snowdepth: 50)],
    ),
  ];
}

void main() {
  final profile = FactorProfile.defaults();

  test('прогноз: один запрос, час прибытия и предыстория', () async {
    Uri? requested;
    final costs = <int>[];
    final arrival = DateTime.utc(2026, 7, 24, 4, 7);
    final provider = VisualCrossingProvider(
      apiKeyProvider: () async => 'test-key',
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(
          jsonEncode({'queryCost': 1, 'days': _forecastDays(arrival)}),
          200,
        );
      }),
      now: () => DateTime.utc(2026, 7, 20, 12),
      quotaSink: _QuotaSink(costs),
    );

    final result = await provider.fetch(
      queries: [_query(arrival)],
      profile: profile,
    );

    expect(result.mode, WeatherMode.forecast);
    expect(result.hasWeatherBand, isTrue);
    expect(result.samples, hasLength(1));
    final sample = result.samples.single;
    expect(sample.tempC, 12);
    expect(sample.apparentC, 11);
    expect(sample.humidityPct, 80);
    expect(sample.windKmh, 5);
    expect(sample.snowDepthM, 0.5);
    // Предыдущие дни: 12, 11, 10, −12.
    expect(sample.avgTemp5C, closeTo(5.25, 0.001));
    // Осадки за 72 ч: 3 + 2 + 1 = 6 мм.
    expect(sample.soilMoistureEff, 0.28);
    expect(sample.frozenDays, 1);
    expect(costs, [1]);
    // Подробная сводка использует тот же ответ: дни до старта.
    expect(result.outlook, isNotNull);
    expect(result.outlook!.previousDays, hasLength(4));

    expect(requested!.path, contains('/timeline/56.50000,40.20000'));
    expect(requested!.path, contains('/2026-07-20/2026-07-24'));
    expect(requested!.queryParameters['include'], 'days,hours');
    expect(requested!.queryParameters['timezone'], 'Z');
    expect(requested!.queryParameters['unitGroup'], 'metric');
  });

  test('история: суточная предыстория плюс ровно один час', () async {
    final requests = <Uri>[];
    final costs = <int>[];
    final arrival = DateTime.utc(2026, 7, 17, 4, 7);
    final provider = VisualCrossingProvider(
      apiKeyProvider: () async => 'test-key',
      client: MockClient((request) async {
        requests.add(request.url);
        final options = request.url.queryParameters['options'];
        if (options == 'useexacttimeinterval') {
          return http.Response(
            jsonEncode({
              'queryCost': 1,
              'days': [
                _day(
                  arrival,
                  temp: 18,
                  hours: [
                    _hour(
                      DateTime.utc(2026, 7, 17, 4),
                      temp: 9,
                      precip: 2,
                      precipType: ['rain'],
                    ),
                  ],
                ),
              ],
            }),
            200,
          );
        }
        final days = [
          for (var i = 0; i < 8; i++)
            _day(
              DateTime.utc(2026, 7, 10 + i),
              temp: i == 0 ? -12.0 : 10.0 + i,
              precip: i.toDouble(),
            ),
        ];
        return http.Response(jsonEncode({'queryCost': 8, 'days': days}), 200);
      }),
      now: () => DateTime.utc(2026, 7, 20, 12),
      quotaSink: _QuotaSink(costs),
    );

    final result = await provider.fetch(
      queries: [_query(arrival)],
      profile: profile,
    );

    expect(result.mode, WeatherMode.historical);
    expect(result.samples, hasLength(1));
    final sample = result.samples.single;
    expect(sample.tempC, 9);
    expect(sample.rainMm, 2);
    expect(sample.avgTemp5C, closeTo(14, 0.001));
    expect(sample.frozenDays, 1);
    expect(costs, [8, 1]);
    expect(requests, hasLength(2));
    expect(requests.first.queryParameters['include'], 'days');
    expect(requests.last.queryParameters['options'], 'useexacttimeinterval');
    expect(requests.last.queryParameters['include'], 'hours');
  });

  test('история без часа прибытия использует суточные данные', () async {
    final arrival = DateTime.utc(2026, 7, 17, 4, 7);
    final provider = VisualCrossingProvider(
      apiKeyProvider: () async => 'test-key',
      client: MockClient((request) async {
        if (request.url.queryParameters['options'] == 'useexacttimeinterval') {
          return http.Response('boom', 500);
        }
        return http.Response(
          jsonEncode({
            'queryCost': 8,
            'days': [
              for (var i = 0; i < 8; i++)
                _day(DateTime.utc(2026, 7, 10 + i), temp: i == 7 ? 18 : 10),
            ],
          }),
          200,
        );
      }),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [_query(arrival)],
      profile: profile,
    );

    expect(result.samples, hasLength(1));
    expect(result.samples.single.tempC, 18);
    expect(result.warning, contains('суточным'));
  });

  test('нормы: статистический прогноз и без погодной полосы', () async {
    final requests = <Uri>[];
    final provider = VisualCrossingProvider(
      apiKeyProvider: () async => 'test-key',
      client: MockClient((request) async {
        requests.add(request.url);
        if (request.url.queryParameters['options'] == 'useexacttimeinterval') {
          return http.Response(
            jsonEncode({
              'queryCost': 1,
              'days': [
                _day(
                  DateTime.utc(2026, 9, 15),
                  hours: [_hour(DateTime.utc(2026, 9, 15, 4), temp: 7)],
                ),
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'queryCost': 8,
            'days': [
              for (var i = 0; i < 8; i++)
                _day(DateTime.utc(2026, 9, 8 + i), temp: 8),
            ],
          }),
          200,
        );
      }),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [_query(DateTime.utc(2026, 9, 15, 4, 30))],
      profile: profile,
    );

    expect(result.mode, WeatherMode.normals);
    expect(result.hasWeatherBand, isFalse);
    expect(result.samples.single.tempC, 7);
    expect(requests.first.queryParameters['include'], 'days,statsfcst');
    expect(requests.last.queryParameters['include'], 'hours,statsfcst');
  });

  test('прореживает точки и интерполирует пропуски', () async {
    final arrival = DateTime.utc(2026, 7, 24, 4);
    final queries = [
      for (var i = 0; i < 50; i++)
        _query(arrival, distanceM: i * 1000, lat: 56 + i * 0.01),
    ];
    Uri? requested;
    final provider = VisualCrossingProvider(
      apiKeyProvider: () async => 'test-key',
      client: MockClient((request) async {
        requested = request.url;
        final locations = request.url.queryParameters['locations']!.split('|');
        return http.Response(
          jsonEncode({
            'queryCost': locations.length,
            'locations': [
              for (final _ in locations) {'days': _forecastDays(arrival)},
            ],
          }),
          200,
        );
      }),
      now: () => DateTime.utc(2026, 7, 20, 12),
      maxPoints: 10,
    );

    final result = await provider.fetch(queries: queries, profile: profile);

    expect(result.samples, hasLength(50));
    expect(result.samples.first.distanceM, 0);
    expect(result.samples.last.distanceM, 49000);
    expect(requested!.queryParameters['locations']!.split('|'), hasLength(10));
    // Температура между опорными точками меняется плавно.
    expect(result.samples[25].tempC, 12);
  });

  test('неверный ключ даёт понятную ошибку', () async {
    final provider = VisualCrossingProvider(
      apiKeyProvider: () async => 'bad-key',
      client: MockClient((request) async => http.Response('Unauthorized', 401)),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    await expectLater(
      provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 24, 4))],
        profile: profile,
      ),
      throwsA(
        isA<WeatherException>().having(
          (error) => error.message,
          'message',
          contains('ключ'),
        ),
      ),
    );
  });

  test('проверка ключа расходует одну запись', () async {
    final costs = <int>[];
    final provider = VisualCrossingProvider(
      apiKeyProvider: () async => 'test-key',
      client: MockClient(
        (request) async => http.Response(
          jsonEncode({'queryCost': 1, 'currentConditions': {}}),
          200,
        ),
      ),
      quotaSink: _QuotaSink(costs),
    );

    final cost = await provider.validateKey(lat: 56.5, lon: 40.2);

    expect(cost, 1);
    expect(costs, [1]);
  });

  test('без ключа запрос не уходит в сеть', () async {
    var called = false;
    final provider = VisualCrossingProvider(
      apiKeyProvider: () async => null,
      client: MockClient((request) async {
        called = true;
        return http.Response('{}', 200);
      }),
    );

    await expectLater(
      provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 24, 4))],
        profile: profile,
      ),
      throwsA(isA<WeatherException>()),
    );
    expect(called, isFalse);
  });

  group('WeatherQuotaStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
    });

    test('накапливает записи и сбрасывается на следующий день', () async {
      var now = DateTime.utc(2026, 7, 20, 12);
      final store = WeatherQuotaStore(now: () => now);

      await store.add(30);
      await store.add(12);
      var quota = await store.read();
      expect(quota.used, 42);
      expect(quota.limit, 1000);
      expect(quota.remaining, 958);

      now = DateTime.utc(2026, 7, 21, 0, 1);
      quota = await store.read();
      expect(quota.used, 0);
    });

    test('ключ сохраняется отдельно и удаляется', () async {
      final store = WeatherApiKeyStore();
      expect(await store.read(), isNull);

      await store.save('  secret  ');
      expect(await store.read(), 'secret');

      await store.clear();
      expect(await store.read(), isNull);
    });
  });
}

class _QuotaSink implements WeatherQuotaSink {
  _QuotaSink(this.costs);

  final List<int> costs;

  @override
  Future<void> add(int records) async => costs.add(records);
}
