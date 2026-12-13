import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/weather_provider.dart';
import 'package:ultra_run_calc/features/pace/weather_supplement_provider.dart';

WeatherQuery _query(DateTime time, {double distanceM = 1000}) => WeatherQuery(
  point: WeatherSamplePoint(
    index: 0,
    distanceM: distanceM,
    lat: 56.5,
    lon: 40.2,
    elevationM: 180,
  ),
  timeUtc: time,
);

WeatherSample _sample(
  WeatherQuery query, {
  double temp = 5,
  double soil = 0.3,
  double snow = 0,
  double et0 = 0,
  double avgTemp = 5,
  int frozen = 0,
  int? code,
}) => WeatherSample(
  distanceM: query.point.distanceM,
  timeUtc: query.timeUtc,
  lat: query.point.lat,
  lon: query.point.lon,
  elevationM: query.point.elevationM,
  tempC: temp,
  apparentC: temp - 1,
  humidityPct: 80,
  precipMm: 0.4,
  rainMm: 0.4,
  et0Mm: et0,
  windKmh: 18,
  snowfallCm: 0,
  snowDepthM: snow,
  soilMoistureTop: soil,
  soilMoistureDeep: soil,
  soilMoistureEff: soil,
  freezingLevelM: 3000,
  mode: WeatherMode.forecast,
  weatherCode: code,
  avgTemp5C: avgTemp,
  frozenDays: frozen,
);

class _FakeProvider implements WeatherProvider {
  _FakeProvider({this.samples, this.mode = WeatherMode.forecast, this.error});

  final List<WeatherSample> Function(List<WeatherQuery>)? samples;
  final WeatherMode mode;
  final Object? error;
  int calls = 0;

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    calls++;
    if (error != null) throw error!;
    return WeatherFetchResult(
      samples: samples?.call(queries) ?? [for (final q in queries) _sample(q)],
      mode: mode,
      hasWeatherBand: mode != WeatherMode.normals,
    );
  }
}

class _LimitedPrimary extends _FakeProvider implements WeatherPointLimit {
  @override
  int? get pointLimit => 7;
}

void main() {
  final profile = FactorProfile.defaults();

  test('сохраняет погоду yr.no, а снег и почву берёт из Open-Meteo', () async {
    final arrival = DateTime.utc(2026, 7, 24, 4, 7);
    final primary = _FakeProvider(
      samples: (queries) => [
        _sample(queries.single, temp: 5, soil: 0.2, snow: 0, code: 61),
      ],
    );
    final supplement = _FakeProvider(
      samples: (queries) => [
        _sample(
          queries.single,
          temp: 99,
          soil: 0.45,
          snow: 0.2,
          et0: 1.2,
          avgTemp: -3,
          frozen: 2,
          code: 71,
        ),
      ],
    );
    final provider = SupplementedWeatherProvider(
      primary: primary,
      supplement: supplement,
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [_query(arrival)],
      profile: profile,
    );

    final sample = result.samples.single;
    // Температура, осадки и ветер — от основного источника.
    expect(sample.tempC, 5);
    expect(sample.rainMm, 0.4);
    expect(sample.windKmh, 18);
    expect(sample.weatherCode, 61);
    // Снег, почва, ET0 и зимняя история — из Open-Meteo.
    expect(sample.snowDepthM, 0.2);
    expect(sample.soilMoistureTop, 0.45);
    expect(sample.soilMoistureEff, 0.45);
    expect(sample.et0Mm, 1.2);
    expect(sample.avgTemp5C, -3);
    expect(sample.frozenDays, 2);
    expect(result.warning, isNull);
    expect(result.sourceLabel, 'MET Norway (yr.no)');
    expect(primary.calls, 1);
    expect(supplement.calls, 1);
  });

  test('недоступный yr.no целиком заменяется Open-Meteo', () async {
    final arrival = DateTime.utc(2026, 7, 24, 4, 7);
    final provider = SupplementedWeatherProvider(
      primary: _FakeProvider(error: const WeatherException('нет сети')),
      supplement: _FakeProvider(
        samples: (queries) => [
          _sample(queries.single, temp: 8, soil: 0.4, snow: 0.1),
        ],
      ),
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [_query(arrival)],
      profile: profile,
    );

    expect(result.samples.single.tempC, 8);
    expect(result.samples.single.snowDepthM, 0.1);
    expect(result.warning, contains('MET Norway'));
    expect(result.warning, contains('Open-Meteo'));
    expect(result.sourceLabel, 'Open-Meteo');
  });

  test(
    'причина отказа основного источника попадает в предупреждение',
    () async {
      final arrival = DateTime.utc(2026, 7, 24, 4, 7);
      final provider = SupplementedWeatherProvider(
        primary: _FakeProvider(
          error: const WeatherException('прогноз только на 9 дней'),
        ),
        supplement: _FakeProvider(
          samples: (queries) => [_sample(queries.single, temp: 8)],
        ),
        now: () => DateTime.utc(2026, 7, 20, 12),
      );

      final result = await provider.fetch(
        queries: [_query(arrival)],
        profile: profile,
      );

      expect(result.warning, contains('прогноз только на 9 дней'));
      expect(result.warning, contains('использован Open-Meteo'));
    },
  );

  test('история запрашивается напрямую из Open-Meteo', () async {
    final past = DateTime.utc(2026, 7, 1, 4, 7);
    final primary = _FakeProvider();
    final supplement = _FakeProvider(
      samples: (queries) => [_sample(queries.single, temp: 18, soil: 0.35)],
      mode: WeatherMode.historical,
    );
    final provider = SupplementedWeatherProvider(
      primary: primary,
      supplement: supplement,
      now: () => DateTime.utc(2026, 7, 20, 12),
    );

    final result = await provider.fetch(
      queries: [_query(past)],
      profile: profile,
    );

    expect(primary.calls, 0);
    expect(supplement.calls, 1);
    expect(result.mode, WeatherMode.historical);
    expect(result.samples.single.tempC, 18);
    expect(result.warning, contains('историю'));
    expect(result.sourceLabel, 'Open-Meteo');
  });

  test('лимит точек берётся у основного источника', () {
    final provider = SupplementedWeatherProvider(
      primary: _LimitedPrimary(),
      supplement: _FakeProvider(),
    );

    expect(provider.pointLimit, 7);
  });
}
