import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/elevation_profile.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/weather_chart.dart';
import 'package:ultra_run_calc/features/pace/weather_graph_view.dart';

WeatherSample _sample({
  required double km,
  required DateTime time,
  double temp = 10,
  double apparent = 9,
  double precip = 0,
  double soil = 0.3,
  double snowM = 0,
  double windKmh = 18,
  double? windDirection = 200,
  int? code,
  double lat = 56.66,
  double lon = 38.99,
}) {
  return WeatherSample(
    distanceM: km * 1000,
    timeUtc: time,
    lat: lat,
    lon: lon,
    elevationM: 150,
    tempC: temp,
    apparentC: apparent,
    humidityPct: 80,
    precipMm: precip,
    rainMm: precip,
    et0Mm: 0,
    windKmh: windKmh,
    snowfallCm: 0,
    snowDepthM: snowM,
    soilMoistureTop: soil,
    soilMoistureDeep: soil,
    soilMoistureEff: soil,
    freezingLevelM: 2000,
    mode: WeatherMode.forecast,
    windDirectionDeg: windDirection,
    weatherCode: code,
  );
}

void main() {
  group('оси', () {
    test('температура кратна 5 и включает ноль', () {
      final axis = temperatureAxis([-3.2, 17.4]);
      expect(axis.min % 5, 0);
      expect(axis.max % 5, 0);
      expect(axis.min <= -3.2, isTrue);
      expect(axis.max >= 17.4, isTrue);
      expect(axis.ticks, contains(0));
    });

    test('отрицательная и положительная температура разного цвета', () {
      expect(temperatureLineColor(-1), temperatureNegativeColor);
      expect(temperatureLineColor(0), temperaturePositiveColor);
      expect(temperatureLineColor(5), temperaturePositiveColor);
    });

    test('осадки: круглый максимум и половинный шаг', () {
      expect(precipitationAxis(0.3).max, 0.5);
      expect(precipitationAxis(1.6).max, 2);
      expect(precipitationAxis(12).max, 20);
      expect(precipitationAxis(2).labelStep, 1);
    });

    test('снег скрывается на нуле и растёт до круглого предела', () {
      expect(snowAxis(0).max, 2);
      expect(snowAxis(7).max, 10);
      expect(snowAxis(23).max, 25);
    });

    test('большая глубина снега не прижимается к 100 см', () {
      final snow = snowAxis(190);
      expect(snow.max, 200);
      expect(snow.fraction(190), closeTo(0.95, 1e-9));
      expect(snow.fraction(100), closeTo(0.5, 1e-9));
      expect(snowAxis(240).max, 250);
      expect(snowAxis(700).max, 700);
    });

    test('ветер не меньше 10 м/с и кратен 5', () {
      expect(windAxis(3).max, 10);
      expect(windAxis(13).max, 15);
    });

    test('почва держится в разумном диапазоне', () {
      final axis = soilAxis([0.31, 0.32]);
      expect(axis.min >= 0, isTrue);
      expect(axis.max - axis.min >= 0.08, isTrue);
    });
  });

  group('столбики осадков', () {
    test('один столбик на час планового времени, высота — максимум часа', () {
      final base = DateTime.utc(2026, 12, 6, 8);
      final bars = precipitationBars([
        _sample(km: 0, time: base, precip: 0),
        _sample(
          km: 2,
          time: base.add(const Duration(minutes: 30)),
          precip: 1.2,
        ),
        _sample(
          km: 5,
          time: base.add(const Duration(minutes: 45)),
          precip: 0.8,
        ),
        _sample(
          km: 8,
          time: base.add(const Duration(hours: 1, minutes: 10)),
          precip: 2.4,
        ),
        _sample(
          km: 11,
          time: base.add(const Duration(hours: 1, minutes: 40)),
          precip: 1.1,
        ),
      ]);
      expect(bars, hasLength(2));
      expect(bars.first.fromKm, 0);
      expect(bars.first.toKm, 8);
      expect(bars.first.mm, 1.2);
      expect(bars.last.fromKm, 8);
      expect(bars.last.toKm, 11);
      expect(bars.last.mm, 2.4);
    });

    test('сухой участок не даёт столбиков', () {
      final base = DateTime.utc(2026, 12, 6, 8);
      final bars = precipitationBars([
        _sample(km: 0, time: base),
        _sample(km: 4, time: base.add(const Duration(hours: 1))),
      ]);
      expect(bars, isEmpty);
    });
  });

  group('ночь', () {
    test('полдень по UTC летом — день, полночь по местному — ночь', () {
      // Переславль-Залесский, местное +3.
      expect(isDaylight(DateTime.utc(2026, 7, 24, 9), 56.66, 38.99), isTrue);
      expect(isDaylight(DateTime.utc(2026, 7, 24, 21), 56.66, 38.99), isFalse);
    });

    test('полярная ночь в декабре', () {
      expect(isDaylight(DateTime.utc(2026, 12, 21, 10), 78.2, 15.6), isFalse);
      expect(isDaylight(DateTime.utc(2026, 6, 21, 22), 78.2, 15.6), isTrue);
    });

    test('ночные участки склеивают соседние ночные сэмплы', () {
      final night = DateTime.utc(2026, 12, 6, 18); // 21:00 по местному
      final day = DateTime.utc(2026, 12, 7, 8);
      final spans = nightSpans([
        _sample(km: 0, time: day),
        _sample(km: 10, time: night),
        _sample(km: 20, time: night.add(const Duration(hours: 1))),
        _sample(km: 30, time: day.add(const Duration(days: 1))),
      ]);
      expect(spans, hasLength(1));
      expect(spans.first.fromKm, closeTo(5, 0.001));
      expect(spans.first.toKm, closeTo(25, 0.001));
    });
  });

  group('снег после расчистки', () {
    test('берётся из оценок участков, вне участков — сырая глубина', () {
      final runs = [
        const SnowEstimate(
          startM: 0,
          endM: 5000,
          effectiveDepthM: 0.08,
          probabilities: {SnowState.loose: 1},
        ),
      ];
      final base = DateTime.utc(2026, 12, 6, 8);
      expect(
        effectiveSnowDepthM(_sample(km: 2, time: base, snowM: 0.3), runs),
        closeTo(0.08, 1e-9),
      );
      expect(
        effectiveSnowDepthM(_sample(km: 10, time: base, snowM: 0.3), runs),
        closeTo(0.3, 1e-9),
      );
    });
  });

  group('символы погоды', () {
    test('коды WMO раскладываются по смыслу', () {
      expect(symbolFromWmo(0), WeatherSymbol.clear);
      expect(symbolFromWmo(2), WeatherSymbol.partly);
      expect(symbolFromWmo(3), WeatherSymbol.cloudy);
      expect(symbolFromWmo(45), WeatherSymbol.fog);
      expect(symbolFromWmo(53), WeatherSymbol.drizzle);
      expect(symbolFromWmo(63), WeatherSymbol.rain);
      expect(symbolFromWmo(80), WeatherSymbol.rain);
      expect(symbolFromWmo(73), WeatherSymbol.snow);
      expect(symbolFromWmo(86), WeatherSymbol.snow);
      expect(symbolFromWmo(95), WeatherSymbol.thunder);
      expect(symbolFromWmo(123), isNull);
      expect(symbolFromWmo(null), isNull);
    });

    test('без кода символ выводится из осадков и температуры', () {
      final base = DateTime.utc(2026, 12, 6, 8);
      expect(
        sampleSymbol(_sample(km: 0, time: base, precip: 1, temp: -3)),
        WeatherSymbol.snow,
      );
      expect(
        sampleSymbol(_sample(km: 0, time: base, precip: 1, temp: 4)),
        WeatherSymbol.rain,
      );
      expect(sampleSymbol(_sample(km: 0, time: base)), isNull);
    });

    test('ночью ясно — луна', () {
      expect(
        weatherSymbolGlyph(WeatherSymbol.clear, isDay: true),
        isNot(weatherSymbolGlyph(WeatherSymbol.clear, isDay: false)),
      );
    });
  });

  group('влажность под снегом', () {
    final base = DateTime.utc(2026, 12, 6, 8);

    test('скрывается только при морозе и снеге глубже сантиметра', () {
      expect(
        soilMoistureHidden(_sample(km: 0, time: base, temp: -2, snowM: 0.005)),
        isFalse,
      );
      expect(
        soilMoistureHidden(_sample(km: 0, time: base, temp: -2, snowM: 0.02)),
        isTrue,
      );
      expect(
        soilMoistureHidden(_sample(km: 0, time: base, temp: 1, snowM: 0.005)),
        isFalse,
      );
      // Ровно 1 см — ещё не сугроб: порог строгий.
      expect(
        soilMoistureHidden(_sample(km: 0, time: base, temp: -2, snowM: 0.01)),
        isFalse,
      );
    });

    test('урбанизация не влияет: смотрим прогнозную глубину', () {
      // Расчистка могла бы обнулить эффективную глубину, но правило смотрит
      // на сырой прогноз.
      final sample = _sample(km: 1, time: base, temp: -3, snowM: 0.2);
      expect(soilMoistureHidden(sample), isTrue);
    });

    test('в оттепель 0…+10 °C скрывается при снеге глубже 10 см', () {
      for (final temp in [0.0, 5.0, 10.0]) {
        expect(
          soilMoistureHidden(
            _sample(km: 0, time: base, temp: temp, snowM: 0.11),
          ),
          isTrue,
          reason: 'T = $temp °C',
        );
      }
      // Ровно 10 см и за пределами оттепели почва остаётся.
      expect(
        soilMoistureHidden(_sample(km: 0, time: base, temp: 5, snowM: 0.1)),
        isFalse,
      );
      expect(
        soilMoistureHidden(_sample(km: 0, time: base, temp: -2, snowM: 0.2)),
        isTrue,
      );
      expect(
        soilMoistureHidden(_sample(km: 0, time: base, temp: 10.1, snowM: 0.2)),
        isFalse,
      );
    });
  });

  group('painter почвы и снега', () {
    test('зимой без почвы панель рисует только снег и не падает', () {
      final base = DateTime.utc(2026, 12, 6, 8);
      final painter = WeatherGraphPainter(
        samples: [
          _sample(km: 0, time: base, temp: -5, snowM: 0.2),
          _sample(
            km: 5,
            time: base.add(const Duration(hours: 1)),
            temp: -6,
            snowM: 0.3,
          ),
        ],
        fromKm: 0,
        toKm: 5,
        checkpoints: const [],
        touchKm: null,
      );
      final recorder = ui.PictureRecorder();
      painter.paint(ui.Canvas(recorder), const Size(400, 400));
      recorder.endRecording();
    });
  });

  group('заливка профиля', () {
    test('преобладает класс подъёмов по длине', () {
      final profile = [
        const ProfilePoint(km: 0, eleM: 100, gradeFraction: 0),
        const ProfilePoint(km: 1, eleM: 300, gradeFraction: 0.2),
        const ProfilePoint(km: 2, eleM: 500, gradeFraction: 0.2),
        const ProfilePoint(km: 3, eleM: 480, gradeFraction: -0.02),
        const ProfilePoint(km: 4, eleM: 520, gradeFraction: 0.04),
      ];
      // Длинный крутой подъём (2 км по 20%) перевешивает плоский участок.
      expect(dominantClimbBand(profile), GradeBand.extreme);
    });

    test('без подъёмов считается по всем сегментам', () {
      final profile = [
        const ProfilePoint(km: 0, eleM: 500, gradeFraction: 0),
        const ProfilePoint(km: 1, eleM: 480, gradeFraction: -0.02),
        const ProfilePoint(km: 2, eleM: 450, gradeFraction: -0.03),
      ];
      expect(dominantClimbBand(profile), GradeBand.flat);
    });
  });

  test('цвета температуры заданы константами палитры', () {
    expect(temperatureNegativeColor, const Color(0xFF42A5F5));
    expect(temperaturePositiveColor, const Color(0xFFFF7043));
  });
}
