/// Чистая логика погодного графика: оси, столбики осадков, ночные участки
/// и символы погоды. Без виджетов — покрывается unit-тестами.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' show Color;

import 'environment_data.dart';

/// Цвет линии положительной температуры.
const Color temperaturePositiveColor = Color(0xFFFF7043);

/// Цвет линии отрицательной температуры.
const Color temperatureNegativeColor = Color(0xFF42A5F5);

/// Цвет линии температуры по значению: ниже нуля — синий.
Color temperatureLineColor(double celsius) =>
    celsius < 0 ? temperatureNegativeColor : temperaturePositiveColor;

/// Ось значений панели: диапазон и шаг подписей.
class ValueAxis {
  const ValueAxis({
    required this.min,
    required this.max,
    required this.labelStep,
  });

  final double min;
  final double max;
  final double labelStep;

  double get span => max - min;

  /// Доля значения на оси, 0 — низ, 1 — верх.
  double fraction(double value) {
    if (span <= 0) return 0;
    return ((value - min) / span).clamp(0.0, 1.0);
  }

  /// Подписи сетки: от первого кратного шагу значения до максимума.
  List<double> get ticks {
    if (span <= 0 || labelStep <= 0) return const [];
    final first = (min / labelStep).ceil() * labelStep;
    final result = <double>[];
    for (var v = first; v <= max + 1e-9; v += labelStep) {
      result.add(v);
    }
    return result;
  }
}

/// Ось температуры: диапазон кратен 5 °C, минимум 10 °C ширины.
ValueAxis temperatureAxis(Iterable<double> values) {
  final list = values.where((v) => v.isFinite).toList();
  if (list.isEmpty) return const ValueAxis(min: -10, max: 10, labelStep: 5);
  var min = list.reduce(math.min);
  var max = list.reduce(math.max);
  if (max - min < 8) {
    final mid = (min + max) / 2;
    min = mid - 4;
    max = mid + 4;
  }
  min = (min / 5).floorToDouble() * 5;
  max = (max / 5).ceilToDouble() * 5;
  if (max <= min) max = min + 5;
  final step = (max - min) <= 30 ? 5.0 : 10.0;
  return ValueAxis(min: min, max: max, labelStep: step);
}

/// Ось осадков: 0 до «круглого» максимума.
ValueAxis precipitationAxis(double maxMm) {
  for (final limit in const [0.5, 1.0, 2.0, 3.0, 5.0, 10.0, 20.0]) {
    if (maxMm <= limit) {
      return ValueAxis(min: 0, max: limit, labelStep: limit / 2);
    }
  }
  return const ValueAxis(min: 0, max: 20, labelStep: 10);
}

/// Ось влажности почвы: диапазон с полями, шаг 0.05.
ValueAxis soilAxis(Iterable<double> values) {
  final list = values.where((v) => v.isFinite).toList();
  if (list.isEmpty) return const ValueAxis(min: 0, max: 0.5, labelStep: 0.1);
  var min = list.reduce(math.min);
  var max = list.reduce(math.max);
  if (max - min < 0.08) {
    final mid = (min + max) / 2;
    min = mid - 0.04;
    max = mid + 0.04;
  }
  min = math.max(0, (min / 0.05).floorToDouble() * 0.05);
  max = (max / 0.05).ceilToDouble() * 0.05;
  if (max <= min) max = min + 0.05;
  final step = (max - min) <= 0.2 ? 0.05 : 0.1;
  return ValueAxis(min: min, max: max, labelStep: step);
}

/// Ось глубины снега в сантиметрах.
///
/// До 100 см шкала мелкая, чтобы зимние 25–35 см не растягивались на весь
/// график. Выше 100 см шаг укрупняется: в горах глубина бывает 150–200 см,
/// и жёсткий потолок 100 см прижимал бы такую линию к верхнему краю.
ValueAxis snowAxis(double maxCm) {
  if (!maxCm.isFinite) {
    return const ValueAxis(min: 0, max: 100, labelStep: 50);
  }
  for (final limit in const [
    2.0,
    5.0,
    10.0,
    15.0,
    20.0,
    25.0,
    30.0,
    35.0,
    40.0,
    50.0,
    75.0,
    100.0,
  ]) {
    if (maxCm <= limit) {
      return ValueAxis(min: 0, max: limit, labelStep: limit / 2);
    }
  }

  final step = maxCm <= 200
      ? 25.0
      : maxCm <= 500
      ? 50.0
      : maxCm <= 1000
      ? 100.0
      : 250.0;
  final max = (maxCm / step).ceil() * step;
  return ValueAxis(min: 0, max: max, labelStep: step * 2);
}

/// Ось ветра в м/с: 0 до кратного 5.
ValueAxis windAxis(double maxMs) {
  final max = math.max(10, (maxMs / 5).ceil() * 5).toDouble();
  return ValueAxis(min: 0, max: max, labelStep: max <= 10 ? 5 : 10);
}

/// Один часовой столбик осадков: километры и интенсивность.
class PrecipBar {
  const PrecipBar({required this.fromKm, required this.toKm, required this.mm});

  final double fromKm;
  final double toKm;
  final double mm;
}

/// Столбики осадков по одному на час планового времени.
///
/// Ширина столбика — сколько километров план проходит за этот час, высота —
/// максимум осадков внутри часа. Время берётся из сэмплов: они уже стоят на
/// плановом времени прибытия в точку.
List<PrecipBar> precipitationBars(List<WeatherSample> samples) {
  if (samples.length < 2) {
    return [
      if (samples.length == 1 && samples.first.precipMm > 0)
        PrecipBar(
          fromKm: samples.first.distanceM / 1000,
          toKm: samples.first.distanceM / 1000,
          mm: samples.first.precipMm,
        ),
    ];
  }
  final sorted = [...samples]
    ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
  final bars = <PrecipBar>[];
  var hour = _hourIndex(sorted.first.timeUtc);
  var fromKm = sorted.first.distanceM / 1000;
  var mm = 0.0;
  for (var i = 0; i < sorted.length; i++) {
    final sample = sorted[i];
    final sampleHour = _hourIndex(sample.timeUtc);
    if (sampleHour != hour) {
      final toKm = sample.distanceM / 1000;
      if (toKm > fromKm && mm > 0) {
        bars.add(PrecipBar(fromKm: fromKm, toKm: toKm, mm: mm));
      }
      hour = sampleHour;
      fromKm = toKm;
      mm = 0;
    }
    mm = math.max(mm, sample.precipMm);
  }
  final last = sorted.last.distanceM / 1000;
  if (last > fromKm && mm > 0) {
    bars.add(PrecipBar(fromKm: fromKm, toKm: last, mm: mm));
  }
  return bars;
}

/// Номер часа эпохи: сэмплы одного часа дают один столбик.
int _hourIndex(DateTime time) => time.millisecondsSinceEpoch ~/ 3600000;

/// Участок ночи по расстоянию.
class NightSpan {
  const NightSpan({required this.fromKm, required this.toKm});

  final double fromKm;
  final double toKm;
}

/// Ночные участки по положению солнца в точках трека.
///
/// Считается по координатам и времени, поэтому не зависит от провайдера и
/// работает для старых кэшей без `is_day`.
List<NightSpan> nightSpans(List<WeatherSample> samples) {
  if (samples.length < 2) return const [];
  final sorted = [...samples]
    ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
  final spans = <NightSpan>[];
  double? start;
  for (var i = 0; i < sorted.length; i++) {
    final sample = sorted[i];
    final day = isDaylight(sample.timeUtc, sample.lat, sample.lon);
    final km = sample.distanceM / 1000;
    if (!day && start == null) {
      start = i == 0 ? km : (sorted[i - 1].distanceM / 1000 + km) / 2;
    } else if (day && start != null) {
      spans.add(
        NightSpan(
          fromKm: start,
          toKm: (km + sorted[i - 1].distanceM / 1000) / 2,
        ),
      );
      start = null;
    }
  }
  if (start != null) {
    spans.add(NightSpan(fromKm: start, toKm: sorted.last.distanceM / 1000));
  }
  return spans;
}

/// Солнце выше горизонта (с учётом рефракции и радиуса диска).
bool isDaylight(DateTime timeUtc, double lat, double lon) {
  final elevation = solarElevationDeg(timeUtc, lat, lon);
  return elevation > -0.833;
}

/// Высота солнца над горизонтом в градусах.
///
/// Упрощённый расчёт по альманаху (точность ~0.1°): для дня/ночи и символов
/// этого достаточно, внешние данные не нужны.
double solarElevationDeg(DateTime timeUtc, double lat, double lon) {
  final utc = timeUtc.toUtc();
  final jd = utc.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
  final d = jd - 2451545.0;
  final meanLongitude = (280.460 + 0.9856474 * d) % 360;
  final meanAnomaly = _radians((357.528 + 0.9856003 * d) % 360);
  final eclipticLongitude =
      meanLongitude +
      1.915 * math.sin(meanAnomaly) +
      0.020 * math.sin(2 * meanAnomaly);
  final obliquity = _radians(23.439 - 0.0000004 * d);
  final lambda = _radians(eclipticLongitude);
  final declination = math.asin(math.sin(obliquity) * math.sin(lambda));
  final rightAscension = math.atan2(
    math.cos(obliquity) * math.sin(lambda),
    math.cos(lambda),
  );
  final gmst = (280.46061837 + 360.98564736629 * d) % 360;
  final hourAngle = _radians(gmst + lon) - rightAscension;
  final phi = _radians(lat);
  final sinElevation =
      math.sin(phi) * math.sin(declination) +
      math.cos(phi) * math.cos(declination) * math.cos(hourAngle);
  return _degrees(math.asin(sinElevation.clamp(-1.0, 1.0)));
}

double _radians(double degrees) => degrees * math.pi / 180;
double _degrees(double radians) => radians * 180 / math.pi;

/// Скрыта ли влажность почвы в точке.
///
/// Под морозом и слоем снега больше сантиметра модель меряет мёрзлый грунт, а
/// в оттепель 0…+10 °C сугроб глубже 10 см укрывает почву от прогрева:
/// влажность в обоих случаях недостоверна, и график её не показывает. Снег
/// берётся из прогноза — [WeatherSample.snowDepthM], без поправок на
/// урбанизацию.
bool soilMoistureHidden(WeatherSample sample) =>
    soilMoistureHiddenAt(tempC: sample.tempC, snowDepthM: sample.snowDepthM);

/// То же для значений точки, где нет самого сэмпла (например, `WeatherReading`
/// под тапом).
bool soilMoistureHiddenAt({required double tempC, required double snowDepthM}) {
  // Мороз: даже тонкий слой снега означает мёрзлый грунт.
  if (tempC < 0 && snowDepthM > 0.01) return true;
  // Оттепель: почву скрывает уже основательный сугроб.
  return tempC >= 0 && tempC <= 10 && snowDepthM > 0.10;
}

/// Глубина снега в точке после расчистки и укатки.
///
/// [runs] — оценки `EnvironmentData.snow` по участкам покрытия: в них уже
/// учтены урбанизированность (расчистка), класс дороги и «укатанный снег».
/// Если участок не покрыт оценкой, возвращается сырая глубина сэмпла.
double effectiveSnowDepthM(WeatherSample sample, List<SnowEstimate> runs) =>
    effectiveSnowDepthAtDistance(runs, sample.distanceM, sample.snowDepthM);

/// То же для произвольного расстояния: точка тапа может не совпадать с
/// погодным сэмплом.
double effectiveSnowDepthAtDistance(
  List<SnowEstimate> runs,
  double distanceM,
  double fallbackM,
) {
  for (final run in runs) {
    if (distanceM >= run.startM && distanceM <= run.endM) {
      return run.effectiveDepthM;
    }
  }
  return fallbackM;
}

/// Символ погоды для панели символов.
enum WeatherSymbol { clear, partly, cloudy, fog, drizzle, rain, snow, thunder }

/// Символ по коду WMO. Неизвестный код — `null`, символ не рисуется.
WeatherSymbol? symbolFromWmo(int? code) {
  if (code == null) return null;
  if (code == 0) return WeatherSymbol.clear;
  if (code == 1 || code == 2) return WeatherSymbol.partly;
  if (code == 3) return WeatherSymbol.cloudy;
  if (code == 45 || code == 48) return WeatherSymbol.fog;
  if (code >= 51 && code <= 57) return WeatherSymbol.drizzle;
  if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82)) {
    return WeatherSymbol.rain;
  }
  if ((code >= 71 && code <= 77) || code == 85 || code == 86) {
    return WeatherSymbol.snow;
  }
  if (code >= 95 && code <= 99) return WeatherSymbol.thunder;
  return null;
}

/// Символ для сэмпла: код провайдера, а без кода — грубая оценка по осадкам.
WeatherSymbol? sampleSymbol(WeatherSample sample) {
  final byCode = symbolFromWmo(sample.weatherCode);
  if (byCode != null) return byCode;
  if (sample.precipMm >= 0.1) {
    return sample.tempC <= 0.5 ? WeatherSymbol.snow : WeatherSymbol.rain;
  }
  return null;
}

/// Глиф символа. Ночью ясно — луна, остальные символы те же.
String weatherSymbolGlyph(WeatherSymbol symbol, {required bool isDay}) {
  return switch (symbol) {
    WeatherSymbol.clear => isDay ? '☀️' : '🌙',
    WeatherSymbol.partly => '⛅',
    WeatherSymbol.cloudy => '☁️',
    WeatherSymbol.fog => '🌫️',
    WeatherSymbol.drizzle => '🌦️',
    WeatherSymbol.rain => '🌧️',
    WeatherSymbol.snow => '❄️',
    WeatherSymbol.thunder => '⛈️',
  };
}

/// Сэмплы в диапазоне плюс по одному соседу с каждой стороны, чтобы линия
/// не обрывалась на краях. Отсортированы по расстоянию.
List<WeatherSample> visibleSamples(
  List<WeatherSample> samples,
  double fromKm,
  double toKm,
) {
  if (samples.isEmpty) return const [];
  final sorted = [...samples]
    ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
  final result = <WeatherSample>[];
  for (var i = 0; i < sorted.length; i++) {
    final km = sorted[i].distanceM / 1000;
    if (km < fromKm) {
      if (i + 1 < sorted.length && sorted[i + 1].distanceM / 1000 >= fromKm) {
        result.add(sorted[i]);
      }
      continue;
    }
    if (km > toKm) {
      result.add(sorted[i]);
      break;
    }
    result.add(sorted[i]);
  }
  return result;
}
