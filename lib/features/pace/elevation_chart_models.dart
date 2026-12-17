/// Модели профиля трассы и подписи к слоям покрытия, погоды и крутизны.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../gpx/elevation_profile.dart';
import 'environment_data.dart';
import 'weather_summary.dart';

class ElevationMarker {
  const ElevationMarker({
    required this.km,
    required this.label,
    this.isCheckpoint = true,
  });

  final double km;
  final String label;

  /// `false` — дополнительная отметка на треке, не ПП таблицы. Рисуется
  /// тусклее, а подпись показывается только в выбранном сегменте профиля.
  final bool isCheckpoint;
}

/// Цвет по классу крутизны (§8.3: зелёный → жёлтый → оранжевый → красный).
Color gradeColor(GradeBand band) => switch (band) {
  GradeBand.flat => const Color(0xFF4CAF50),
  GradeBand.gentle => const Color(0xFFCDDC39),
  GradeBand.moderate => const Color(0xFFFF9800),
  GradeBand.steep => const Color(0xFFF44336),
  GradeBand.extreme => const Color(0xFFB71C1C),
};

/// Подпись влажности покрытия.
String wetnessLabel(Wetness wetness) => switch (wetness) {
  Wetness.dry => 'Сухо',
  Wetness.damp => 'Влажно',
  Wetness.wet => 'Мокро',
  Wetness.saturated => 'Насыщено',
  Wetness.bog => 'Болото',
};

/// Подпись типа покрытия для легенды и подсказки.
String surfaceTypeLabel(SurfaceType type) => switch (type) {
  SurfaceType.asphalt => 'Асфальт',
  SurfaceType.concrete => 'Бетон',
  SurfaceType.pavingStones => 'Плитка',
  SurfaceType.compacted => 'Укатанный грунт',
  SurfaceType.dirt => 'Грунт',
  SurfaceType.ground => 'Земля',
  SurfaceType.grass => 'Трава',
  SurfaceType.sand => 'Песок',
  SurfaceType.mud => 'Грязь',
  SurfaceType.snowPacked => 'Укатанный снег',
  SurfaceType.snowDeep => 'Глубокий снег',
  SurfaceType.rock => 'Курумник',
  SurfaceType.ice => 'Лёд',
  SurfaceType.lakeIce => 'Лёд озера',
  SurfaceType.unknown => 'Неизвестно',
};

/// Процент покрытия: целые, а для мелких долей — «<1%».
String formatSurfacePercent(double percent) {
  if (percent <= 0) return '0%';
  if (percent < 1) return '<1%';
  return '${percent.round()}%';
}

/// Доля одного типа покрытия в длине трека и добавленное им время.
class SurfaceShare {
  const SurfaceShare({
    required this.type,
    required this.percent,
    this.addedPercent = 0,
  });

  final SurfaceType type;
  final double percent;

  /// Сколько процентов к времени добавил этот тип покрытия (относительно
  /// базового времени на этом отрезке).
  final double addedPercent;
}

/// Доли типов покрытия по длине трека, от большей к меньшей.
///
/// Считаем по длине участков, а не по числу точек: короткая плитка в городе
/// не должна раздувать свой процент. Пустые участки пропускаем.
/// [fromKm] и [toKm] ограничивают окно: открытый сегмент показывает только
/// своё покрытие.
List<SurfaceShare> surfaceShares(
  EnvironmentData? environment, {
  double? fromKm,
  double? toKm,
  List<SurfaceRun>? runs,
}) {
  final source = runs ?? environment?.surface;
  if (source == null || source.isEmpty) return const [];
  final fromM = (fromKm ?? double.negativeInfinity) * 1000;
  final toM = (toKm ?? double.infinity) * 1000;
  final lengths = <SurfaceType, double>{};
  final weightedFactors = <SurfaceType, double>{};
  var total = 0.0;
  for (final run in source) {
    final start = math.max(run.startM, fromM);
    final end = math.min(run.endM, toM);
    final length = end - start;
    if (length <= 0) continue;
    lengths.update(run.type, (value) => value + length, ifAbsent: () => length);
    weightedFactors.update(
      run.type,
      (value) => value + run.surfaceFactor * length,
      ifAbsent: () => run.surfaceFactor * length,
    );
    total += length;
  }
  if (total <= 0) return const [];
  final shares = [
    for (final entry in lengths.entries)
      SurfaceShare(
        type: entry.key,
        percent: entry.value / total * 100,
        addedPercent:
            ((weightedFactors[entry.key]! / entry.value) - 1) *
            (entry.value / total) *
            100,
      ),
  ]..sort((a, b) => b.percent.compareTo(a.percent));
  return shares;
}

/// «+18%» или пустая строка, если вклад меньше половины процента.
String formatAddedPercent(double percent) {
  if (percent.abs() < 0.5) return '';
  final sign = percent < 0 ? '-' : '+';
  return '$sign${percent.abs().round()}%';
}

/// Вклад сезонного снега в время на отрезке.
class SnowShare {
  const SnowShare({
    required this.percent,
    required this.addedPercent,
    required this.factor,
  });

  /// Доля длины отрезка, где снеговой множитель больше 1.00, %.
  final double percent;

  /// Сколько процентов времени добавил снег относительно всего отрезка.
  final double addedPercent;

  /// Средний снеговой множитель на покрытой снегом длине.
  final double factor;
}

/// Вклад сезонного снега на отрезке `[fromKm, toKm]`.
///
/// Как и [surfaceShares], считаем по длине участков. `percent` — доля длины
/// со снегом, `addedPercent` — вклад в общее время отрезка с учётом этой доли.
/// `null`, если погода выключена, снега нет или на отрезке нет покрытия.
SnowShare? snowShare(
  EnvironmentData? environment, {
  double? fromKm,
  double? toKm,
}) {
  if (environment == null || !environment.settings.weatherEnabled) return null;
  final source = environment.surface;
  if (source.isEmpty) return null;
  final fromM = (fromKm ?? double.negativeInfinity) * 1000;
  final toM = (toKm ?? double.infinity) * 1000;
  var total = 0.0;
  var covered = 0.0;
  var weighted = 0.0;
  for (final run in source) {
    final start = math.max(run.startM, fromM);
    final end = math.min(run.endM, toM);
    final length = end - start;
    if (length <= 0) continue;
    total += length;
    if (run.snowFactor > 1.0) {
      covered += length;
      weighted += run.snowFactor * length;
    }
  }
  if (total <= 0 || covered <= 0) return null;
  final factor = weighted / covered;
  return SnowShare(
    percent: covered / total * 100,
    addedPercent: (factor - 1) * (covered / total) * 100,
    factor: factor,
  );
}

/// Вклад погоды в время на отрезке.
class WeatherContribution {
  const WeatherContribution({
    required this.percent,
    required this.addedSeconds,
  });

  final double percent;
  final int addedSeconds;
}

/// Средний вклад погоды (жара × снег) на отрезке `[fromKm, toKm]`.
///
/// `null`, если погода выключена или на отрезке нет участков покрытия.
WeatherContribution? weatherContribution(
  EnvironmentData? environment, {
  required double fromKm,
  required double toKm,
  required double flatPaceSecPerKm,
}) {
  if (environment == null || !environment.settings.weatherEnabled) return null;
  if (toKm <= fromKm || flatPaceSecPerKm <= 0) return null;
  final fromM = fromKm * 1000;
  final toM = toKm * 1000;
  var weighted = 0.0;
  var covered = 0.0;
  for (final run in environment.surface) {
    final start = math.max(run.startM, fromM);
    final end = math.min(run.endM, toM);
    final length = end - start;
    if (length <= 0) continue;
    weighted += run.heatFactor * run.snowFactor * length;
    covered += length;
  }
  if (covered <= 0) return null;
  final factor = weighted / covered;
  final baseSeconds = (toKm - fromKm) * flatPaceSecPerKm;
  return WeatherContribution(
    percent: (factor - 1) * 100,
    addedSeconds: (baseSeconds * (factor - 1)).round(),
  );
}

/// Крайние значения загруженной погоды для строки под профилем.
///
/// Климатические нормы подписываем явно: это не фактическая погода дня.
String weatherSummaryText(
  WeatherSummary weather, {
  bool totalPrecipitation = true,
}) {
  final parts = <String>[];
  if (weather.hasTemperature) {
    parts.add(
      'температура ${_weatherNumber(weather.tempMinC!)}…'
      '${_weatherSigned(weather.tempMaxC!)} °C',
    );
  }
  if (weather.hasApparent) {
    parts.add(
      'ощущается ${_weatherNumber(weather.apparentMinC!)}…'
      '${_weatherSigned(weather.apparentMaxC!)} °C',
    );
  }
  if (weather.hasPrecipitation) {
    if (weather.hasPrecipRange) {
      parts.add(
        'осадки ${_weatherNumber(weather.precipMinMm!)}–'
        '${_weatherNumber(weather.precipMaxMm!)} мм'
        '${totalPrecipitation ? ' (всего ${_weatherNumber(weather.precipMm!)} мм)' : ''}',
      );
    } else if (weather.precipMaxMm != null && !totalPrecipitation) {
      parts.add('осадки до ${_weatherNumber(weather.precipMaxMm!, 1)} мм');
    } else {
      parts.add('осадки ${_weatherNumber(weather.precipMm!)} мм');
    }
  }
  if (weather.hasHumidity) {
    parts.add(
      'влажность ${_weatherNumber(weather.humidityMinPct!)}–'
      '${_weatherNumber(weather.humidityMaxPct!)}%',
    );
  }
  if (weather.hasSoilMoisture) {
    parts.add(
      'влажность почвы ${_weatherNumber(weather.soilMoistureMin!, 2)}–'
      '${_weatherNumber(weather.soilMoistureMax!, 2)}',
    );
  }
  if (weather.hasSnow) {
    parts.add(
      'снег ${_weatherNumber(weather.snowDepthMinM! * 100)}–'
      '${_weatherNumber(weather.snowDepthMaxM! * 100)} см',
    );
  }
  if (weather.hasWind && weather.windMaxKmh! > 0) {
    parts.add(
      'ветер до '
      '${AppStrings.weatherWindSpeedFromKmh(weather.windMaxKmh!)} м/с',
    );
  }
  if (parts.isEmpty) return '';
  final prefix = weather.isNormals ? 'Климатические нормы' : 'Погода';
  return '$prefix: ${parts.join(' · ')}';
}

String _humidityText(double? min, double? max) {
  if (min == null || max == null) return '';
  final low = _weatherNumber(min);
  final high = _weatherNumber(max);
  return (max - min).abs() < 0.5 ? '$low%' : '$low–$high%';
}

String _windText(double? speed, double? direction) {
  if (speed == null) return '';
  return AppStrings.weatherWindValue(
    direction: direction == null
        ? null
        : AppStrings.weatherWindDirection(direction),
    kmh: speed,
  );
}

String? _precipText(double? value) {
  if (value == null || value < 0.05) return null;
  return _weatherNumber(value, 1);
}

String? _soilText(double? value) =>
    value == null ? null : _weatherNumber(value, 2);

String? _snowText(double? value) =>
    value == null || value <= 0.005 ? null : _weatherNumber(value * 100);

String _partText(WeatherPeriodSummary period, {required bool day}) {
  final temp = day ? period.tempMaxC : period.tempMinC;
  final apparent = day ? period.apparentMaxC : period.apparentMinC;
  final humidity = _humidityText(period.humidityMinPct, period.humidityMaxPct);
  return AppStrings.weatherPart(
    label: day ? AppStrings.weatherDayPart : AppStrings.weatherNightPart,
    temp: _weatherSigned(temp),
    apparent: apparent == null ? null : _weatherSigned(apparent),
    humidity: humidity.isEmpty ? null : humidity,
  );
}

double? maxWindKmh(WeatherPeriodSummary? first, WeatherPeriodSummary? second) {
  final a = first?.windMaxKmh;
  final b = second?.windMaxKmh;
  if (a == null) return b;
  if (b == null) return a;
  return math.max(a, b);
}

/// Общие условия дня: суммы осадков за день и ночь, максимум ветра и снега.
String _conditionsText(WeatherPeriodSummary? day, WeatherPeriodSummary? night) {
  double? precip;
  final sums = [day?.precipMm, night?.precipMm].whereType<double>().toList();
  if (sums.isNotEmpty) {
    precip = sums.fold<double>(0.0, (sum, value) => sum + value);
  } else {
    final maxes = [
      day?.precipMaxMm,
      night?.precipMaxMm,
    ].whereType<double>().toList();
    if (maxes.isNotEmpty) precip = maxes.reduce(math.max);
  }

  final windSource = day == null
      ? night
      : night == null
      ? day
      : (day.windMaxKmh ?? -1) >= (night.windMaxKmh ?? -1)
      ? day
      : night;
  final soils = [
    day?.soilMoistureEff,
    night?.soilMoistureEff,
  ].whereType<double>().toList();
  final soil = soils.isEmpty
      ? null
      : soils.fold(0.0, (sum, value) => sum + value) / soils.length;
  final snows = [
    day?.snowDepthM,
    night?.snowDepthM,
  ].whereType<double>().toList();

  return AppStrings.weatherConditions(
    precip: _precipText(precip),
    wind: _windText(windSource?.windMaxKmh, windSource?.windDirectionDeg),
    soil: _soilText(soil),
    snow: _snowText(snows.isEmpty ? null : snows.reduce(math.max)),
  );
}

String _segmentConditions(WeatherPeriodSummary period) =>
    AppStrings.weatherConditions(
      precip: _precipText(period.precipMaxMm ?? period.precipMm),
      wind: _windText(period.windMaxKmh, period.windDirectionDeg),
      soil: _soilText(period.soilMoistureEff),
      snow: _snowText(period.snowDepthM),
    );

bool isDayHour(int? hour) => hour != null && hour >= 6 && hour < 18;

/// Строка предыдущего дня: максимум дня, минимум ночи, осадки и ветер.
String weatherPreviousDayLine(WeatherDaySummary day) {
  final dayMax = day.day?.tempMaxC ?? day.summary.tempMaxC;
  final nightMin = day.night?.tempMinC ?? day.summary.tempMinC;
  final precip = day.summary.precipMm ?? day.summary.precipMaxMm;
  final wind = _windText(day.summary.windMaxKmh, day.summary.windDirectionDeg);
  return AppStrings.weatherPreviousDayLine(
    date: AppStrings.weatherDateShort(day.date),
    dayMax: _weatherSigned(dayMax),
    nightMin: _weatherSigned(nightMin),
    precip: _precipText(precip),
    wind: wind.isEmpty ? '—' : wind,
  );
}

/// Строка дня старта: дата, день/ночь и общие условия.
String? weatherStartDayLine(WeatherOutlook? outlook, DateTime? startDate) {
  if (outlook == null) return null;
  final day = outlook.startDay;
  final night = outlook.startNight;
  if (day == null && night == null) return null;
  final date = startDate == null
      ? AppStrings.weatherStartDay
      : AppStrings.weatherDateShort(startDate);
  return AppStrings.weatherRaceDayLine(
    date: date,
    dayPart: day == null ? null : _partText(day, day: true),
    nightPart: night == null ? null : _partText(night, day: false),
    conditions: _conditionsText(day, night),
  );
}

/// Совпадают ли календарные даты. Часовой пояс уже учтён в [local].
bool sameCalendarDate(DateTime date, DateTime? local) =>
    local != null &&
    date.year == local.year &&
    date.month == local.month &&
    date.day == local.day;

/// Строки погоды по дням гонки. [bold] — это день старта.
List<({String text, bool bold, double? windKmh})> weatherPlanDayLines(
  List<WeatherSamplePeriod> periods, {
  DateTime? startDate,
}) {
  final byDate =
      <
        String,
        ({
          DateTime date,
          WeatherPeriodSummary? day,
          WeatherPeriodSummary? night,
        })
      >{};
  for (final period in periods) {
    final key = '${period.date.year}-${period.date.month}-${period.date.day}';
    final current = byDate[key];
    byDate[key] = (
      date: period.date,
      day: period.isDay ? period.summary : current?.day,
      night: period.isDay ? current?.night : period.summary,
    );
  }
  final dates = byDate.values.toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  final result = <({String text, bool bold, double? windKmh})>[];
  for (final item in dates) {
    final dayPart = item.day == null ? null : _partText(item.day!, day: true);
    final nightPart = item.night == null
        ? null
        : _partText(item.night!, day: false);
    if (dayPart == null && nightPart == null) continue;
    final text = AppStrings.weatherRaceDayLine(
      date: AppStrings.weatherDateShort(item.date),
      dayPart: dayPart,
      nightPart: nightPart,
      conditions: _conditionsText(item.day, item.night),
    );
    result.add((
      text: text,
      bold: sameCalendarDate(item.date, startDate),
      windKmh: maxWindKmh(item.day, item.night),
    ));
  }
  return result;
}

/// Период сегмента из сводки по попавшим в него сэмплам.
WeatherPeriodSummary weatherPeriodFromSummary(WeatherSummary weather) {
  final minTemp = weather.tempMinC ?? weather.tempMaxC ?? 0;
  final maxTemp = weather.tempMaxC ?? minTemp;
  return WeatherPeriodSummary(
    tempMinC: minTemp,
    tempMaxC: maxTemp,
    apparentMinC: weather.apparentMinC,
    apparentMaxC: weather.apparentMaxC,
    humidityMinPct: weather.humidityMinPct,
    humidityMaxPct: weather.humidityMaxPct,
    precipMaxMm: weather.precipMaxMm,
    windMaxKmh: weather.windMaxKmh,
    windDirectionDeg: weather.windDirectionDeg,
    soilMoistureEff: weather.soilMoistureMax,
    snowDepthM: weather.snowDepthMaxM,
  );
}

/// Период сегмента по одному интерполированному показанию.
WeatherPeriodSummary weatherPeriodFromReading(WeatherReading reading) =>
    WeatherPeriodSummary(
      tempMinC: reading.tempC,
      tempMaxC: reading.tempC,
      apparentMinC: reading.apparentC,
      apparentMaxC: reading.apparentC,
      humidityMinPct: reading.humidityPct,
      humidityMaxPct: reading.humidityPct,
      precipMaxMm: reading.precipMm,
      windMaxKmh: reading.windKmh,
      windDirectionDeg: reading.windDirectionDeg,
      soilMoistureEff: reading.soilMoistureEff,
      snowDepthM: reading.snowDepthM,
    );

/// Строка погоды открытого сегмента.
String weatherSegmentLine({
  required WeatherPeriodSummary period,
  required String km,
  String? time,
  required bool day,
}) => AppStrings.weatherSegmentLine(
  km: km,
  time: time,
  part: _partText(period, day: day),
  conditions: _segmentConditions(period),
);

String _weatherNumber(double value, [int decimals = 0]) {
  final text = value.toStringAsFixed(decimals);
  if (!text.contains('.')) return text;
  var trimmed = text;
  while (trimmed.endsWith('0')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  if (trimmed.endsWith('.')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  return trimmed;
}

String _weatherSigned(double value, [int decimals = 0]) {
  final text = _weatherNumber(value, decimals);
  return value > 0 ? '+$text' : text;
}

/// «+0:24» или «-0:05»: добавленное время в часах и минутах.
String formatAddedDuration(int seconds) {
  final sign = seconds < 0 ? '-' : '+';
  final abs = seconds.abs();
  final hours = abs ~/ 3600;
  final minutes = (abs % 3600) ~/ 60;
  return '$sign$hours:${minutes.toString().padLeft(2, '0')}';
}

/// Цвет линии покрытия на графике. Легенды нет, цвет только различает типы.
Color surfaceOverlayColor(SurfaceType type) => switch (type) {
  SurfaceType.asphalt => const Color(0xFFB0BEC5),
  SurfaceType.concrete => const Color(0xFFCFD8DC),
  SurfaceType.pavingStones => const Color(0xFFD7B377),
  SurfaceType.compacted => const Color(0xFFC8A96B),
  SurfaceType.dirt => const Color(0xFF8D6E63),
  SurfaceType.ground => const Color(0xFF795548),
  SurfaceType.grass => const Color(0xFF66BB6A),
  SurfaceType.sand => const Color(0xFFE6C86E),
  SurfaceType.mud => const Color(0xFF4E342E),
  SurfaceType.snowPacked => const Color(0xFFB3E5FC),
  SurfaceType.snowDeep => const Color(0xFFE1F5FE),
  SurfaceType.rock => const Color(0xFF9E9E9E),
  SurfaceType.ice => const Color(0xFF80DEEA),
  SurfaceType.lakeIce => const Color(0xFF4DD0E1),
  SurfaceType.unknown => const Color(0xFF8D6E63),
};

/// Прозрачность синей линии мокрости.
Color wetnessOverlayColor(Wetness wetness) => switch (wetness) {
  Wetness.dry => const Color(0x2664B5F6),
  Wetness.damp => const Color(0x6681D4FA),
  Wetness.wet => const Color(0xAA42A5F5),
  Wetness.saturated => const Color(0xDD29B6F6),
  Wetness.bog => const Color(0xEE26C6DA),
};

/// Цвет полупрозрачной полосы по «ощущается как». Без легенды.
Color apparentTemperatureColor(double apparentC) {
  if (apparentC <= -15) return const Color(0xFF3949AB);
  if (apparentC <= -5) return const Color(0xFF42A5F5);
  if (apparentC <= 5) return const Color(0xFF4DD0E1);
  if (apparentC <= 15) return const Color(0xFF81C784);
  if (apparentC <= 22) return const Color(0xFFFFF176);
  if (apparentC <= 28) return const Color(0xFFFFB74D);
  if (apparentC <= 35) return const Color(0xFFFF7043);
  return const Color(0xFFD32F2F);
}

/// Пиксельный зазор: если вертикальные линии ближе, подписи разводим по
/// разные стороны.
const double _auxiliaryLabelGap = 26;

/// Сторона подписи следующей отметки: первая и удалённые — слева, близкие пары
/// попеременно меняют сторону.
bool nextAuxiliaryLabelSide(double x, double lastX, bool lastToRight) =>
    x - lastX >= _auxiliaryLabelGap ? false : !lastToRight;

/// Рисует профиль: сетку, линию с цветом по крутизне, маркеры ПП и
/// подсветку тапа. Путь строится один раз на данные и диапазон.
