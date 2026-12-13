import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/meteoblue_provider.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';
import 'package:ultra_run_calc/features/pace/weather_settings_store.dart';

WeatherQuery _query(
  DateTime time, {
  double distanceM = 1234,
  double lat = 56.5,
  double lon = 40.2,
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

Map<String, dynamic> _payload({
  List<DateTime>? times,
  List<double>? temperatures,
  List<double>? apparent,
  List<double>? humidity,
  List<double>? precipitation,
  List<double>? snowFraction,
  List<double>? wind,
  List<double>? windDirection,
  List<int>? pictocode,
}) {
  final timeList = times ?? [DateTime.utc(2026, 7, 24, 4)];
  final count = timeList.length;
  return {
    'metadata': {'modelrun_utc': '2026-07-20T12:00+00:00'},
    'units': {'temperature': 'C', 'windspeed': 'kmh'},
    'data_1h': {
      'time': [for (final time in timeList) time.toIso8601String()],
      'temperature': temperatures ?? List.filled(count, 12.0),
      'felttemperature': apparent ?? List.filled(count, 10.0),
      'relativehumidity': humidity ?? List.filled(count, 80.0),
      'precipitation': precipitation ?? List.filled(count, 0.4),
      'snowfraction': snowFraction ?? List.filled(count, 0.0),
      'windspeed': wind ?? List.filled(count, 18.0),
      'winddirection': windDirection ?? List.filled(count, 90.0),
      'pictocode': pictocode ?? List.filled(count, 8),
    },
  };
}

http.Client _client(
  Map<String, dynamic> payload, {
  void Function(http.Request request)? onRequest,
  int status = 200,
  Map<String, String> headers = const {'mb-credits-accounted': '8000'},
}) {
  return MockClient((request) async {
    onRequest?.call(request);
    return http.Response(jsonEncode(payload), status, headers: headers);
  });
}

void main() {
  final profile = FactorProfile.defaults();

  test('прогноз: параметры запроса и поля meteoblue', () async {
    http.Request? requested;
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => 'secret',
      client: _client(
        _payload(
          temperatures: [12],
          apparent: [10],
          humidity: [80],
          precipitation: [0.4],
          wind: [18],
          windDirection: [90],
          pictocode: [8],
        ),
        onRequest: (request) => requested = request,
      ),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [_query(DateTime.utc(2026, 7, 24, 4, 7))],
      profile: profile,
    );

    expect(result.mode, WeatherMode.forecast);
    expect(result.hasWeatherBand, isTrue);
    final sample = result.samples.single;
    expect(sample.tempC, 12);
    expect(sample.apparentC, 10);
    expect(sample.humidityPct, 80);
    expect(sample.precipMm, 0.4);
    expect(sample.rainMm, 0.4);
    expect(sample.windKmh, 18);
    expect(sample.windDirectionDeg, 90);
    expect(sample.weatherCode, 63);

    expect(requested, isNotNull);
    expect(requested!.url.host, 'my.meteoblue.com');
    expect(requested!.url.path, '/packages/basic-1h');
    expect(requested!.url.queryParameters['apikey'], 'secret');
    expect(requested!.url.queryParameters['lat'], '56.50000');
    expect(requested!.url.queryParameters['lon'], '40.20000');
    expect(requested!.url.queryParameters['asl'], '180');
    expect(requested!.url.queryParameters['tz'], 'UTC');
    expect(requested!.url.queryParameters['timeformat'], 'iso8601');
    expect(requested!.url.queryParameters['forecastDays'], '5');
    expect(requested!.url.queryParameters['windSpeedUnit'], 'km/h');
  });

  test('снег и дождь делятся по snowfraction', () async {
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => 'secret',
      client: _client(
        _payload(temperatures: [-5], precipitation: [2], snowFraction: [0.5]),
      ),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [_query(DateTime.utc(2026, 7, 24, 4))],
      profile: profile,
    );

    final sample = result.samples.single;
    expect(sample.snowfallCm, closeTo(0.7, 0.001));
    expect(sample.rainMm, 0);
  });

  test('одинаковые точки запрашиваются один раз', () async {
    var requests = 0;
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => 'secret',
      client: _client(
        _payload(
          times: [DateTime.utc(2026, 7, 24, 4), DateTime.utc(2026, 7, 24, 5)],
        ),
        onRequest: (_) => requests++,
      ),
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

  test('прореживает точки и интерполирует остальные', () async {
    var requests = 0;
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => 'secret',
      maxPoints: 3,
      client: _client(_payload(), onRequest: (_) => requests++),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [
        for (var km = 0; km <= 100; km += 25)
          _query(
            DateTime.utc(2026, 7, 24, 4),
            distanceM: km * 1000.0,
            lat: 56.5 + km * 0.001,
          ),
      ],
      profile: profile,
    );

    expect(requests, 3);
    expect(result.samples, hasLength(5));
    expect(result.samples.map((sample) => sample.distanceM), [
      0,
      25000,
      50000,
      75000,
      100000,
    ]);
  });

  test('история и прогноз дальше семи дней не поддерживаются', () async {
    var requests = 0;
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => 'secret',
      client: _client(_payload(), onRequest: (_) => requests++),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    await expectLater(
      provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 10, 4))],
        profile: profile,
      ),
      throwsA(isA<WeatherException>()),
    );
    await expectLater(
      provider.fetch(
        queries: [_query(DateTime.utc(2026, 8, 10, 4))],
        profile: profile,
      ),
      throwsA(isA<WeatherException>()),
    );
    expect(requests, 0);
  });

  test('седьмые сутки просят без урезания forecastDays', () async {
    http.Request? requested;
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => 'secret',
      client: _client(
        _payload(times: [DateTime.utc(2026, 7, 27, 4)]),
        onRequest: (request) => requested = request,
      ),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [_query(DateTime.utc(2026, 7, 27, 4))],
      profile: profile,
    );

    // API сам обрежет ответ, если восьмых суток у него нет.
    expect(requested!.url.queryParameters['forecastDays'], '8');
    expect(result.samples.single.tempC, 12);
  });

  test('восьмые сутки не запрашиваются', () async {
    var requests = 0;
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => 'secret',
      client: _client(_payload(), onRequest: (_) => requests++),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    await expectLater(
      provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 28, 4))],
        profile: profile,
      ),
      throwsA(
        isA<WeatherException>().having(
          (error) => error.message,
          'message',
          contains('7 дней'),
        ),
      ),
    );
    expect(requests, 0);
  });

  test('короткий ответ объясняет, что дата вне семи суток', () async {
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => 'secret',
      client: _client(_payload(times: [DateTime.utc(2026, 7, 26, 23)])),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    await expectLater(
      provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 27, 4))],
        profile: profile,
      ),
      throwsA(
        isA<WeatherException>().having(
          (error) => error.message,
          'message',
          contains('7 дней'),
        ),
      ),
    );
  });

  test('без ключа запрос не выполняется', () async {
    var requests = 0;
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => null,
      client: _client(_payload(), onRequest: (_) => requests++),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    await expectLater(
      provider.fetch(
        queries: [_query(DateTime.utc(2026, 7, 24, 4))],
        profile: profile,
      ),
      throwsA(isA<WeatherException>()),
    );
    expect(requests, 0);
  });

  test('ошибка ключа объясняется понятным текстом', () async {
    final provider = MeteoblueProvider(
      apiKeyProvider: () async => 'bad',
      client: _client({}, status: 401),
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
          contains('неверный API-ключ'),
        ),
      ),
    );
  });

  group('MeteoblueQuotaStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
    });

    test('накапливает кредиты и сбрасывается в новом году', () async {
      var now = DateTime.utc(2026, 7, 20, 12);
      final store = MeteoblueQuotaStore(now: () => now);

      await store.add(8000);
      await store.add(4000);
      var quota = await store.read();
      expect(quota.used, 12000);
      expect(quota.limit, 10000000);
      expect(quota.remaining, 10000000 - 12000);

      now = DateTime.utc(2027, 1, 1, 0, 1);
      quota = await store.read();
      expect(quota.used, 0);
    });

    test('ключ meteoblue хранится отдельно от Visual Crossing', () async {
      final visualCrossing = WeatherApiKeyStore();
      final meteoblue = WeatherApiKeyStore(
        storageKey: WeatherApiKeyStore.meteoblueStorageKey,
      );

      await visualCrossing.save('vc');
      await meteoblue.save('mb');

      expect(await visualCrossing.read(), 'vc');
      expect(await meteoblue.read(), 'mb');
    });
  });
}
