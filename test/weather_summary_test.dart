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

  test('подробная сводка: четыре дня до старта и день/ночь старта', () {
    final times = <DateTime>[];
    final temps = <num?>[];
    final apparent = <num?>[];
    final humidity = <num?>[];
    final precip = <num?>[];
    final wind = <num?>[];
    final windDirection = <num?>[];
    final soil = <num?>[];
    final snow = <num?>[];
    // 19–25 июля: почасовой ряд. Старт — 24 июля в 04:00.
    for (var day = 19; day <= 25; day++) {
      for (var hour = 0; hour < 24; hour++) {
        times.add(DateTime.utc(2026, 7, day, hour));
        temps.add(hour.toDouble());
        apparent.add(hour.toDouble() - 1);
        humidity.add(50.0 + hour);
        precip.add(hour == 12 ? 2.0 : 0.0);
        wind.add(hour.toDouble());
        windDirection.add(45.0);
        soil.add(0.3);
        snow.add(day == 24 ? 0.05 : 0.0);
      }
    }

    final outlook = buildWeatherOutlook(
      startUtc: DateTime.utc(2026, 7, 24, 4),
      timesUtc: times,
      temperatures: temps,
      apparentTemperatures: apparent,
      humidityPct: humidity,
      precipitationMm: precip,
      windKmh: wind,
      windDirectionDeg: windDirection,
      soilMoistureEff: soil,
      snowDepthM: snow,
      toLocal: (utc) => utc,
    )!;

    expect(outlook.previousDays, hasLength(4));
    expect(outlook.previousDays.first.date, DateTime.utc(2026, 7, 20));
    expect(outlook.previousDays.last.date, DateTime.utc(2026, 7, 23));
    expect(outlook.previousDays.first.summary.tempMinC, 0);
    expect(outlook.previousDays.first.summary.tempMaxC, 23);
    expect(outlook.previousDays.first.summary.precipMm, 2);
    expect(outlook.previousDays.first.day!.tempMaxC, 17);
    expect(outlook.previousDays.first.night!.tempMinC, 0);
    expect(outlook.previousDays.first.summary.windDirectionDeg, 45);
    expect(outlook.startDay, isNotNull);
    expect(outlook.startDay!.tempMinC, 6);
    expect(outlook.startDay!.tempMaxC, 17);
    expect(outlook.startDay!.humidityMinPct, 56);
    expect(outlook.startDay!.humidityMaxPct, 67);
    expect(outlook.startDay!.windDirectionDeg, 45);
    expect(outlook.startDay!.soilMoistureEff, closeTo(0.3, 0.0001));
    expect(outlook.startDay!.snowDepthM, 0.05);
    expect(outlook.startNight, isNotNull);
    expect(outlook.startNight!.tempMinC, 0);
    expect(outlook.startNight!.tempMaxC, 23);
  });

  test('погода в точке интерполируется по соседним сэмплам', () {
    final samples = [
      _sample(temp: 10, humidity: 50, soil: 0.2),
      WeatherSample(
        distanceM: 10000,
        timeUtc: DateTime.utc(2026, 7, 24, 6),
        lat: 56,
        lon: 40,
        elevationM: 100,
        tempC: 20,
        apparentC: 19,
        humidityPct: 70,
        precipMm: 1,
        rainMm: 1,
        et0Mm: 0,
        windKmh: 15,
        snowfallCm: 0,
        snowDepthM: 0,
        soilMoistureTop: 0.4,
        soilMoistureDeep: 0.4,
        soilMoistureEff: 0.4,
        freezingLevelM: 3000,
        mode: WeatherMode.historical,
      ),
    ];

    final reading = weatherAtDistance(samples, 5000)!;
    expect(reading.tempC, closeTo(15, 0.001));
    expect(reading.apparentC, closeTo(14.5, 0.001));
    expect(reading.windKmh, closeTo(10, 0.001));
    expect(reading.timeUtc, DateTime.utc(2026, 7, 24, 5));
  });

  test('дни гонки делятся на день и ночь, день старта можно исключить', () {
    WeatherSample at(DateTime time) => WeatherSample(
      distanceM: 0,
      timeUtc: time,
      lat: 56,
      lon: 40,
      elevationM: 100,
      tempC: 10,
      apparentC: 9,
      humidityPct: 60,
      precipMm: 0.5,
      rainMm: 0.5,
      et0Mm: 0,
      windKmh: 5,
      snowfallCm: 0,
      snowDepthM: 0,
      soilMoistureTop: 0.3,
      soilMoistureDeep: 0.3,
      soilMoistureEff: 0.3,
      freezingLevelM: 3000,
      mode: WeatherMode.historical,
    );

    final periods = sampleWeatherPeriods([
      at(DateTime.utc(2026, 7, 24, 7)),
      at(DateTime.utc(2026, 7, 24, 20)),
      at(DateTime.utc(2026, 7, 25, 8)),
    ], toLocal: (utc) => utc);
    expect(periods, hasLength(3));

    final filtered = sampleWeatherPeriods(
      [at(DateTime.utc(2026, 7, 24, 7))],
      toLocal: (utc) => utc,
      excludeDate: DateTime.utc(2026, 7, 24),
    );
    expect(filtered, isEmpty);
  });
}
