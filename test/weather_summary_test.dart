import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/elevation_chart_view.dart';
import 'package:ultra_run_calc/features/pace/weather_summary.dart';

WeatherSample _sample({
  required double temp,
  required double humidity,
  required double soil,
  double snow = 0,
  double precip = 0,
  WeatherMode mode = WeatherMode.historical,
}) {
  return WeatherSample(
    distanceM: 0,
    timeUtc: DateTime.utc(2026, 7, 24, 4),
    lat: 56,
    lon: 40,
    elevationM: 100,
    tempC: temp,
    apparentC: temp,
    humidityPct: humidity,
    precipMm: precip,
    rainMm: precip,
    et0Mm: 0,
    windKmh: 5,
    snowfallCm: 0,
    snowDepthM: snow,
    soilMoistureTop: soil,
    soilMoistureDeep: soil,
    soilMoistureEff: soil,
    freezingLevelM: 3000,
    mode: mode,
  );
}

void main() {
  test('сводка берёт минимум и максимум, осадки суммирует', () {
    final weather = WeatherSummary.fromSamples([
      _sample(temp: 12, humidity: 60, soil: 0.3, precip: 1),
      _sample(temp: 24, humidity: 90, soil: 0.5, precip: 2),
    ])!;

    expect(weather.tempMinC, 12);
    expect(weather.tempMaxC, 24);
    expect(weather.humidityMinPct, 60);
    expect(weather.humidityMaxPct, 90);
    expect(weather.soilMoistureMin, 0.3);
    expect(weather.soilMoistureMax, 0.5);
    expect(weather.precipMm, 3);
    expect(weather.hasPrecipRange, isTrue);
    expect(weatherSummaryText(weather), contains('осадки 1–2 мм (всего 3 мм)'));
    expect(weather.hasSnow, isFalse);
    expect(weather.isNormals, isFalse);
  });

  test('нулевой снег не считается данными', () {
    final weather = WeatherSummary.fromSamples([
      _sample(temp: 20, humidity: 50, soil: 0.2),
    ])!;
    expect(weather.hasSnow, isFalse);
    expect(weatherSummaryText(weather), isNot(contains('снег')));
  });

  test('снег показывается в сантиметрах, нормы подписаны явно', () {
    final weather = WeatherSummary.fromSamples([
      _sample(
        temp: -3,
        humidity: 80,
        soil: 0.4,
        snow: 0.02,
        mode: WeatherMode.normals,
      ),
      _sample(
        temp: 1,
        humidity: 90,
        soil: 0.5,
        snow: 0.06,
        mode: WeatherMode.normals,
      ),
    ])!;

    final text = weatherSummaryText(weather);
    expect(text, startsWith('Климатические нормы:'));
    expect(text, contains('температура -3…+1 °C'));
    expect(text, contains('снег 2–6 см'));
  });

  test('историческая погода без норм', () {
    final weather = WeatherSummary.fromSamples([
      _sample(temp: 18, humidity: 70, soil: 0.3),
    ])!;
    final text = weatherSummaryText(weather);
    expect(text, startsWith('Погода:'));
    expect(text, contains('влажность почвы 0.3–0.3'));
  });
}
