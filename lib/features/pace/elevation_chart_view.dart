import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_strings.dart';
import '../gpx/elevation_format.dart';
import '../gpx/elevation_profile.dart';
import '../map/manual_coverage_mark.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_controller.dart';
import 'environment_data.dart';
import 'weather_graph_view.dart';
import 'weather_source_label.dart';
import 'weather_summary.dart';
import 'weather_wind_style.dart';

/// Маркер на профиле: километраж и подпись.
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

double? _maxWindKmh(WeatherPeriodSummary? first, WeatherPeriodSummary? second) {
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

bool _isDayHour(int? hour) => hour != null && hour >= 6 && hour < 18;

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
      windKmh: _maxWindKmh(item.day, item.night),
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
class ElevationProfilePainter extends CustomPainter {
  ElevationProfilePainter({
    required this.profile,
    required this.fromKm,
    required this.toKm,
    required this.markers,
    this.touchKm,
    this.environment,
    this.surfaceRuns,
    this.manualMarks = const <ManualCoverageMark>[],
    this.showAuxiliaryLabels = false,
    this.fillColor,
    this.showWeatherBand = true,
    this.showDistanceLabels = true,
  });

  final List<ProfilePoint> profile;
  final double fromKm;
  final double toKm;
  final List<ElevationMarker> markers;
  final double? touchKm;

  /// Покрытие, мокрость, болота, броды и погода. `null` — слой не рисуется.
  final EnvironmentData? environment;

  /// Участки покрытия с ручными метками. `null` — берём из [environment].
  final List<SurfaceRun>? surfaceRuns;

  /// Ручные метки покрытия. Рисуются пунктиром цветом типа.
  final List<ManualCoverageMark> manualMarks;

  /// Подписи дополнительных отметок показываем только в выбранном сегменте.
  final bool showAuxiliaryLabels;

  /// Полупрозрачная заливка под профилем: преобладающий цвет крутизны.
  /// `null` — без заливки (обычный профиль окна).
  final Color? fillColor;

  /// Полоса «ощущается как» у верхнего края. В погодном графике она лишняя:
  /// температура и пунктир уже нарисованы отдельной панелью.
  final bool showWeatherBand;

  /// Подписи километров внутри полотна. В графике ось общая и рисуется под
  /// профилем, поэтому внутренние подписи отключаются.
  final bool showDistanceLabels;

  @override
  void paint(Canvas canvas, Size size) {
    if (profile.isEmpty || toKm <= fromKm) return;
    final visible = profileBetween(profile, fromKm, toKm);
    if (visible.isEmpty) return;

    var minE = visible.first.eleM;
    var maxE = visible.first.eleM;
    for (final p in visible) {
      minE = math.min(minE, p.eleM);
      maxE = math.max(maxE, p.eleM);
    }
    final altStep = altitudeGridStep(maxE - minE);
    final floorE = (minE / altStep).floor() * altStep;
    final topE = (maxE / altStep).ceil() * altStep;
    final rangeE = math.max(1.0, topE - floorE);

    double xOf(double km) => (km - fromKm) / (toKm - fromKm) * size.width;
    double yOf(double ele) =>
        size.height - (ele - floorE) / rangeE * size.height;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // Погодная полоса — за сеткой и профилем, у верхнего края.
    if (showWeatherBand) _paintWeatherBand(canvas, size, xOf);

    // Заливка под линией — цвет преобладающей крутизны подъёмов.
    final fill = fillColor;
    if (fill != null) {
      final path = Path()
        ..moveTo(xOf(visible.first.km), size.height)
        ..lineTo(xOf(visible.first.km), yOf(visible.first.eleM));
      for (final point in visible.skip(1)) {
        path.lineTo(xOf(point.km), yOf(point.eleM));
      }
      path
        ..lineTo(xOf(visible.last.km), size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = fill.withValues(alpha: 0.30));
    }

    _paintGrid(canvas, size, floorE, topE, altStep, xOf, yOf);

    // Низ графика: болото, мокрость и линия покрытия.
    _paintSurfaceOverlays(canvas, size, xOf);
    _paintFords(canvas, size, xOf, profile, yOf);
    _paintManualMarks(canvas, size, xOf);

    // Линия по сегментам с цветом класса крутизны.
    final paint = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 1; i < visible.length; i++) {
      final a = visible[i - 1];
      final b = visible[i];
      paint.color = gradeColor(gradeBand(b.gradeFraction));
      canvas.drawLine(
        Offset(xOf(a.km), yOf(a.eleM)),
        Offset(xOf(b.km), yOf(b.eleM)),
        paint,
      );
    }

    _paintMarkers(canvas, size, xOf, yOf);

    final touch = touchKm;
    if (touch != null && touch >= fromKm && touch <= toKm) {
      final x = xOf(touch);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = Colors.white70
          ..strokeWidth = 1,
      );
    }
    canvas.restore();
  }

  /// Полупрозрачная полоса по `apparent_temperature`. Нет прогноза — нет
  /// полосы: климатические нормы не выдаём за погоду.
  void _paintWeatherBand(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
  ) {
    final env = environment;
    if (env == null || !env.hasForecast || env.weather.isEmpty) return;
    final samples = [...env.weather]
      ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
    final bandHeight = math.min(18.0, size.height * 0.12);
    for (var i = 0; i < samples.length; i++) {
      final sample = samples[i];
      final km = sample.distanceM / 1000;
      final prevKm = i == 0 ? fromKm : samples[i - 1].distanceM / 1000;
      final nextKm = i == samples.length - 1
          ? toKm
          : samples[i + 1].distanceM / 1000;
      final left = math.max(fromKm, (prevKm + km) / 2);
      final right = math.min(toKm, (km + nextKm) / 2);
      if (right <= left) continue;
      final paint = Paint()
        ..color = apparentTemperatureColor(
          sample.apparentC,
        ).withValues(alpha: 0.35);
      canvas.drawRect(
        Rect.fromLTRB(xOf(left), 0, xOf(right), bandHeight),
        paint,
      );
    }
  }

  /// Низ графика: широкая полоса болота, синяя линия мокрости и линия
  /// покрытия. Высота фиксированная, чтобы не отнимать место у профиля.
  void _paintSurfaceOverlays(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
  ) {
    final runs = surfaceRuns ?? environment?.surface;
    if (runs == null || runs.isEmpty) return;

    final bottom = size.height;
    const bogTop = 13.0;
    const bogBottom = 7.0;
    const wetnessY = 5.0;
    const surfaceY = 1.5;

    for (final run in runs) {
      final startKm = run.startM / 1000;
      final endKm = run.endM / 1000;
      if (endKm < fromKm || startKm > toKm) continue;
      final left = xOf(math.max(fromKm, startKm));
      final right = xOf(math.min(toKm, endKm));
      if (right <= left) continue;

      if (run.isBog) {
        canvas.drawRect(
          Rect.fromLTRB(left, bottom - bogTop, right, bottom - bogBottom),
          Paint()..color = const Color(0xFF6D4C41).withValues(alpha: 0.55),
        );
      }

      canvas.drawLine(
        Offset(left, bottom - wetnessY),
        Offset(right, bottom - wetnessY),
        Paint()
          ..color = wetnessOverlayColor(run.wetness)
          ..strokeWidth = 1.6,
      );
      canvas.drawLine(
        Offset(left, bottom - surfaceY),
        Offset(right, bottom - surfaceY),
        Paint()
          ..color = surfaceOverlayColor(run.type)
          ..strokeWidth = 4.8,
      );
    }
  }

  /// Броды: тонкая линия от низа графика до линии профиля. Сплошная —
  /// подтверждённый, пунктир — возможный. Выше профиля линия не идёт.
  void _paintFords(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
    List<ProfilePoint> points,
    double Function(double) yOf,
  ) {
    final env = environment;
    if (env == null || env.fords.isEmpty) return;
    for (final ford in env.fords) {
      final km = ford.distanceM / 1000;
      if (km < fromKm || km > toKm) continue;
      final eleM = _elevationAtKm(points, km);
      if (eleM == null) continue;
      final x = xOf(km);
      final paint = Paint()
        ..color = const Color(0xFF40C4FF)
        ..strokeWidth = 1;
      final from = Offset(x, yOf(eleM));
      final to = Offset(x, size.height);
      if (ford.confirmed) {
        canvas.drawLine(from, to, paint);
      } else {
        _drawDashedLine(canvas, from, to, paint);
      }
    }
  }

  /// Высота профиля в километраже [km] линейной интерполяцией между
  /// соседними точками. `null`, если точек нет.
  double? _elevationAtKm(List<ProfilePoint> points, double km) {
    if (points.isEmpty) return null;
    if (km <= points.first.km) return points.first.eleM;
    if (km >= points.last.km) return points.last.eleM;
    for (var i = 1; i < points.length; i++) {
      final b = points[i];
      if (b.km < km) continue;
      final a = points[i - 1];
      final span = b.km - a.km;
      if (span <= 0) return b.eleM;
      final t = (km - a.km) / span;
      return a.eleM + (b.eleM - a.eleM) * t;
    }
    return points.last.eleM;
  }

  /// Ручные метки: пунктир цветом типа поверх автоматических слоёв.
  void _paintManualMarks(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
  ) {
    if (manualMarks.isEmpty) return;
    for (final mark in manualMarks) {
      final distanceM = mark.distanceM;
      if (distanceM == null || !mark.isValid) continue;
      final km = distanceM / 1000;
      if (km < fromKm || km > toKm) continue;
      final paint = Paint()
        ..color = mark.kind.color
        ..strokeWidth = 2.4;
      final x = xOf(km);
      final endM = mark.toDistanceM;
      if (endM != null) {
        // Участок: полупрозрачная полоса и пунктирные границы.
        final endKm = endM / 1000;
        if (endKm < fromKm || km > toKm) continue;
        final left = xOf(math.max(km, fromKm));
        final right = xOf(math.min(endKm, toKm));
        canvas.drawRect(
          Rect.fromLTRB(left, 0, right, size.height),
          Paint()..color = mark.kind.color.withValues(alpha: 0.16),
        );
        for (final edge in [left, right]) {
          _drawDashedLine(
            canvas,
            Offset(edge, 0),
            Offset(edge, size.height),
            paint,
            dash: 6,
            gap: 3,
          );
        }
        continue;
      }
      _drawDashedLine(
        canvas,
        Offset(x, 0),
        Offset(x, size.height),
        paint,
        dash: 6,
        gap: 3,
      );
    }
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset from,
    Offset to,
    Paint paint, {
    double dash = 4,
    double gap = 4,
  }) {
    final delta = to - from;
    final length = delta.distance;
    if (length <= 0) return;
    final direction = delta / length;
    var travelled = 0.0;
    while (travelled < length) {
      final end = math.min(travelled + dash, length);
      canvas.drawLine(
        from + direction * travelled,
        from + direction * end,
        paint,
      );
      travelled = end + gap;
    }
  }

  void _paintGrid(
    Canvas canvas,
    Size size,
    double floorE,
    double topE,
    double altStep,
    double Function(double) xOf,
    double Function(double) yOf,
  ) {
    final grid = Paint()
      ..color = Colors.white24
      ..strokeWidth = 1;
    for (var e = floorE; e <= topE + 0.001; e += altStep) {
      final y = yOf(e);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
      _text(canvas, '${e.round()}', Offset(2, y - 12), 10);
    }
    final kmStep = distanceGridStep(toKm - fromKm);
    final firstKm = (fromKm / kmStep).ceil() * kmStep;
    for (var km = firstKm; km <= toKm + 0.001; km += kmStep) {
      final x = xOf(km);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      if (!showDistanceLabels) continue;
      _text(
        canvas,
        AppStrings.elevationChartAxisKm(
          km.toStringAsFixed(km % 1 == 0 ? 0 : 1),
        ),
        Offset(x + 2, size.height - 14),
        10,
      );
    }
  }

  void _paintMarkers(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
    double Function(double) yOf,
  ) {
    final auxiliaryLabels = <(double x, String label)>[];
    for (final m in markers) {
      if (m.km < fromKm || m.km > toKm) continue;
      final x = xOf(m.km);
      final auxiliary = !m.isCheckpoint;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = auxiliary
              ? Colors.white38
              : Colors.amberAccent.withValues(alpha: 0.7)
          ..strokeWidth = 1,
      );
      if (m.label.isEmpty) continue;
      if (!auxiliary) {
        _text(canvas, m.label, Offset(x + 2, 2), 10, color: Colors.amberAccent);
      } else if (showAuxiliaryLabels) {
        auxiliaryLabels.add((x, m.label));
      }
    }

    // Подписи дополнительных точек идут вдоль вертикальной линии.
    // Близкие точки разводим по разные стороны, чтобы подписи не накладывались.
    auxiliaryLabels.sort((a, b) => a.$1.compareTo(b.$1));
    var lastX = double.negativeInfinity;
    var toRight = false;
    for (final entry in auxiliaryLabels) {
      final x = entry.$1;
      toRight = nextAuxiliaryLabelSide(x, lastX, toRight);
      lastX = x;
      // Если профиль в этом месте проходит низко, подпись уходит вверх,
      // чтобы не пересекать линию. Сверху отступаем от подписей ПП.
      final kmAtX = fromKm + (x / size.width) * (toKm - fromKm);
      final linePoint = nearestProfilePoint(profile, kmAtX);
      final lineY = linePoint == null ? size.height : yOf(linePoint.eleM);
      final atTop = lineY > size.height * 0.72;
      canvas.save();
      canvas.translate(x + (toRight ? 4 : -4), atTop ? 24 : size.height - 28);
      canvas.rotate(atTop ? math.pi / 2 : -math.pi / 2);
      _text(
        canvas,
        entry.$2,
        Offset.zero,
        10,
        color: Colors.white70,
        maxWidth: size.height - 48,
      );
      canvas.restore();
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    double size, {
    Color color = Colors.white70,
    double? maxWidth,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: size),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: maxWidth == null ? null : '…',
    )..layout(maxWidth: maxWidth ?? double.infinity);
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(ElevationProfilePainter old) =>
      old.fromKm != fromKm ||
      old.toKm != toKm ||
      old.touchKm != touchKm ||
      !identical(old.profile, profile) ||
      !identical(old.environment, environment) ||
      old.markers.length != markers.length ||
      old.showAuxiliaryLabels != showAuxiliaryLabels ||
      old.fillColor != fillColor ||
      old.showWeatherBand != showWeatherBand ||
      old.showDistanceLabels != showDistanceLabels;
}

/// Данные для карты, собранные экраном таблицы.
class ElevationChartData {
  const ElevationChartData({
    required this.profile,
    required this.markers,
    required this.totalAscentM,
    required this.totalDescentM,
    required this.boundariesKm,
    this.boundariesPlanSeconds = const <double?>[],
    this.environment,
    this.surfaceRuns,
    this.manualMarks = const <ManualCoverageMark>[],
    this.flatPaceSecPerKm = 360,
    this.onMap,
  });

  final List<ProfilePoint> profile;
  final List<ElevationMarker> markers;
  final double totalAscentM;
  final double totalDescentM;

  /// Километраж колонок ПП от старта, по возрастанию. Используется для
  /// фокуса на сегменте «ПП i → ПП i+1».
  final List<double> boundariesKm;

  /// Плановое время прибытия на границы, секунды от старта. Пустой список —
  /// время по плану неизвестно.
  final List<double?> boundariesPlanSeconds;

  /// Покрытие, мокрость, болота, броды и погода. `null` — слои не рисуются.
  final EnvironmentData? environment;

  /// Участки покрытия с ручными метками. `null` — берём из [environment].
  final List<SurfaceRun>? surfaceRuns;

  /// Ручные метки покрытия: пунктир в профиле.
  final List<ManualCoverageMark> manualMarks;

  /// Плоский темп для перевода процентов погоды в часы и минуты.
  final double flatPaceSecPerKm;

  /// Открыть карту трека. `null` — кнопки карты нет.
  final VoidCallback? onMap;
}

/// Открывает профиль трассы на весь экран. В ландшафте — полупрозрачный
/// слой поверх таблицы, в портрете — обычный экран: погодному графику нужна
/// высота. Закрывается крестиком, свайпом вниз (ландшафт) и системной
/// кнопкой «назад».
Future<void> showElevationChart(
  BuildContext context,
  ElevationChartData data, {
  double? initialFromKm,
  double? initialToKm,
  UltraTourController? tour,
}) {
  final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
  if (landscape) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black54,
        pageBuilder: (_, _, _) => _ElevationChartScaffold(
          data: data,
          landscape: true,
          initialFromKm: initialFromKm,
          initialToKm: initialToKm,
          tour: tour,
        ),
      ),
    );
  }
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _ElevationChartScaffold(
        data: data,
        landscape: false,
        initialFromKm: initialFromKm,
        initialToKm: initialToKm,
        tour: tour,
      ),
    ),
  );
}

class _ElevationChartScaffold extends StatefulWidget {
  const _ElevationChartScaffold({
    required this.data,
    required this.landscape,
    this.initialFromKm,
    this.initialToKm,
    this.tour,
  });

  final ElevationChartData data;
  final bool landscape;

  /// Начальный фокус: сегмент, по клетке которого открыли окно.
  final double? initialFromKm;
  final double? initialToKm;

  /// Обучающий тур: «Далее» закрывает окно профиля.
  final UltraTourController? tour;

  @override
  State<_ElevationChartScaffold> createState() =>
      _ElevationChartScaffoldState();
}

class _ElevationChartScaffoldState extends State<_ElevationChartScaffold> {
  static final ButtonStyle _compactButton = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(0, 36),
  );

  /// Текущее окно по километрам. По умолчанию — весь трек.
  late double _fromKm;
  late double _toKm;
  double? _touchKm;

  /// Второй вид погодного блока: график по трассе вместо текста по дням.
  /// Доступен только в портретном окне: в ландшафте не хватает высоты.
  bool _graphMode = false;

  double get _wholeFrom =>
      widget.data.profile.isEmpty ? 0 : widget.data.profile.first.km;
  double get _wholeTo =>
      widget.data.profile.isEmpty ? 0 : widget.data.profile.last.km;

  bool get _focused => _fromKm > _wholeFrom || _toKm < _wholeTo;

  @override
  void initState() {
    super.initState();
    final tour = widget.tour;
    if (tour != null) {
      // «Далее» на шаге профиля закрывает окно.
      tour.bindAdvance(() {
        if (mounted) Navigator.of(context).pop();
      });
    }
    final wholeFrom = _wholeFrom;
    final wholeTo = _wholeTo;
    final from = widget.initialFromKm;
    final to = widget.initialToKm;
    if (from != null && to != null && to > from && wholeTo > wholeFrom) {
      final clampedFrom = math.max(wholeFrom, from);
      final clampedTo = math.min(wholeTo, to);
      if (clampedTo > clampedFrom) {
        _fromKm = clampedFrom;
        _toKm = clampedTo;
        return;
      }
    }
    _fromKm = wholeFrom;
    _toKm = wholeTo;
  }

  void _focusSegment(double km) {
    final bounds = widget.data.boundariesKm;
    if (bounds.length < 2) return;
    // Сегмент, в который попал тап: между соседними колонками ПП.
    for (var i = 0; i + 1 < bounds.length; i++) {
      if (km >= bounds[i] && km <= bounds[i + 1]) {
        setState(() {
          _fromKm = bounds[i];
          _toKm = bounds[i + 1];
          _touchKm = null;
        });
        return;
      }
    }
  }

  void _resetFocus() {
    setState(() {
      _fromKm = _wholeFrom;
      _toKm = _wholeTo;
      _touchKm = null;
    });
  }

  /// Индекс открытого сегмента или `null`, если показан весь трек.
  int? _currentSegmentIndex() {
    final bounds = widget.data.boundariesKm;
    if (bounds.length < 2) return null;
    for (var i = 0; i + 1 < bounds.length; i++) {
      if ((_fromKm - bounds[i]).abs() < 1e-6 &&
          (_toKm - bounds[i + 1]).abs() < 1e-6) {
        return i;
      }
    }
    return null;
  }

  String _addedSuffix(double percent) {
    final formatted = formatAddedPercent(percent);
    return formatted.isEmpty ? '' : ' ($formatted)';
  }

  /// Листает сегменты. `direction = 1` — следующий (свайп влево).
  void _pageSegment(int direction) {
    final bounds = widget.data.boundariesKm;
    if (bounds.length < 2) return;
    final current = _currentSegmentIndex();
    final int next;
    if (current == null) {
      next = direction > 0 ? 0 : bounds.length - 2;
    } else {
      next = current + direction;
    }
    if (next < 0 || next + 1 >= bounds.length) return;
    setState(() {
      _fromKm = bounds[next];
      _toKm = bounds[next + 1];
      _touchKm = null;
    });
  }

  double _kmAt(Offset local, double width) {
    final ratio = (local.dx / width).clamp(0.0, 1.0);
    return _fromKm + ratio * (_toKm - _fromKm);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final theme = Theme.of(context);
    final hasData = data.profile.isNotEmpty;

    final touch = _touchKm == null
        ? null
        : nearestProfilePoint(data.profile, _touchKm!);
    final touchRun = touch == null
        ? null
        : data.environment?.runAt(touch.km * 1000);
    final shares = surfaceShares(
      data.environment,
      fromKm: _fromKm,
      toKm: _toKm,
      runs: data.surfaceRuns,
    );
    final weather = weatherContribution(
      data.environment,
      fromKm: _fromKm,
      toKm: _toKm,
      flatPaceSecPerKm: data.flatPaceSecPerKm,
    );
    final weatherSource = data.environment == null
        ? null
        : weatherSourceLabel(data.environment!.settings.weatherSource);

    final samples = data.environment?.weather ?? const <WeatherSample>[];
    final hasWeather = samples.isNotEmpty;
    final showGraph = _graphMode && !widget.landscape && hasWeather;
    final fromM = _fromKm * 1000;
    final toM = _toKm * 1000;
    final rangeSamples = [
      for (final sample in samples)
        if (sample.distanceM >= fromM && sample.distanceM <= toM) sample,
    ];
    final rangeReading = rangeSamples.isEmpty
        ? weatherAtDistance(samples, (fromM + toM) / 2)
        : null;
    final weatherSummary = WeatherSummary.fromSamples(rangeSamples);
    final rangePeriod = weatherSummary != null
        ? weatherPeriodFromSummary(weatherSummary)
        : (rangeReading == null
              ? null
              : weatherPeriodFromReading(rangeReading));

    final segmentIndex = _currentSegmentIndex();
    DateTime? rangeStartLocal;
    DateTime? rangeEndLocal;
    final startUtc = data.environment?.settings.startUtc;
    if (startUtc != null &&
        segmentIndex != null &&
        segmentIndex + 1 < data.boundariesPlanSeconds.length) {
      final fromSeconds = data.boundariesPlanSeconds[segmentIndex];
      final toSeconds = data.boundariesPlanSeconds[segmentIndex + 1];
      if (fromSeconds != null &&
          toSeconds != null &&
          toSeconds >= fromSeconds) {
        rangeStartLocal = startUtc
            .add(Duration(milliseconds: (fromSeconds * 1000).round()))
            .toLocal();
        rangeEndLocal = startUtc
            .add(Duration(milliseconds: (toSeconds * 1000).round()))
            .toLocal();
      }
    }

    final kmLabel =
        '${_fromKm.toStringAsFixed(1)}–${_toKm.toStringAsFixed(1)} км';
    final segmentTimeText = rangeStartLocal == null || rangeEndLocal == null
        ? null
        : AppStrings.weatherTimeRange(rangeStartLocal, rangeEndLocal);
    final segmentHour =
        rangeStartLocal?.hour ??
        rangeReading?.timeUtc?.toLocal().hour ??
        (rangeSamples.isEmpty
            ? null
            : rangeSamples.first.timeUtc.toLocal().hour);
    final segmentLine = rangePeriod == null
        ? ''
        : weatherSegmentLine(
            period: rangePeriod,
            km: kmLabel,
            time: segmentTimeText,
            day: segmentHour == null || _isDayHour(segmentHour),
          );

    final outlook = data.environment?.outlook;
    final startDate = data.environment?.settings.startUtc?.toLocal();
    final previousDayLines = [
      for (final day in outlook?.previousDays ?? const <WeatherDaySummary>[])
        (text: weatherPreviousDayLine(day), windKmh: day.summary.windMaxKmh),
    ];
    final startDayLine = weatherStartDayLine(outlook, startDate);
    final startDayWindKmh = _maxWindKmh(outlook?.startDay, outlook?.startNight);
    final rawPeriods = data.environment?.hasForecast == true
        ? sampleWeatherPeriods(samples)
        : const <WeatherSamplePeriod>[];
    final samplePeriods = [
      for (final period in rawPeriods)
        if (!(sameCalendarDate(period.date, startDate) &&
            ((period.isDay && outlook?.startDay != null) ||
                (!period.isDay && outlook?.startNight != null))))
          period,
    ];
    final planDayLines = weatherPlanDayLines(
      samplePeriods,
      startDate: startDate,
    );

    final detailStyle = theme.textTheme.bodySmall?.copyWith(fontSize: 13);

    Widget weatherLine(
      String text, {
      Key? key,
      bool bold = false,
      bool singleLine = false,
      double? fontSize,
      double? windKmh,
    }) {
      final style = detailStyle?.copyWith(
        fontSize: fontSize,
        fontWeight: bold ? FontWeight.bold : null,
      );
      final textWidget = Text.rich(
        windHighlightSpan(text, windKmh, style),
        key: key,
        maxLines: singleLine ? 1 : null,
        softWrap: !singleLine,
        overflow: singleLine ? TextOverflow.ellipsis : null,
      );
      final child = singleLine
          ? SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: textWidget,
              ),
            )
          : textWidget;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
        child: Align(alignment: Alignment.centerLeft, child: child),
      );
    }

    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  showGraph
                      ? AppStrings.weatherGraphHeader
                      : AppStrings.elevationChartTitle,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (hasData && data.boundariesKm.length >= 2)
                Flexible(
                  child: TextButton(
                    key: const ValueKey('elevation-chart-segment'),
                    style: _compactButton,
                    onPressed: _touchKm == null
                        ? null
                        : () => _focusSegment(_touchKm!),
                    child: const Text(
                      AppStrings.elevationChartSegmentFocus,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              if (_focused)
                Flexible(
                  child: TextButton(
                    key: const ValueKey('elevation-chart-reset'),
                    style: _compactButton,
                    onPressed: _resetFocus,
                    child: const Text(
                      AppStrings.elevationChartWholeDistance,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              if (hasWeather && !widget.landscape)
                IconButton(
                  key: const ValueKey('elevation-chart-weather-mode'),
                  tooltip: showGraph
                      ? AppStrings.weatherGraphToText
                      : AppStrings.weatherGraphToGraph,
                  icon: Icon(showGraph ? Icons.notes : Icons.show_chart),
                  onPressed: () => setState(() => _graphMode = !_graphMode),
                ),
              if (data.onMap != null)
                IconButton(
                  key: const ValueKey('elevation-chart-map'),
                  tooltip: AppStrings.trackMapTitle,
                  icon: const Icon(Icons.map_outlined),
                  onPressed: data.onMap,
                ),
              IconButton(
                key: const ValueKey('elevation-chart-close'),
                tooltip: AppStrings.elevationChartClose,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
        if (weather != null && !showGraph)
          weatherLine(
            AppStrings.elevationChartWeather(
              time: formatAddedDuration(weather.addedSeconds),
              percent: formatAddedPercent(weather.percent).isEmpty
                  ? '+0%'
                  : formatAddedPercent(weather.percent),
              source: weatherSource,
            ),
            key: const ValueKey('elevation-chart-weather'),
          ),
        if (!showGraph && hasWeather)
          GestureDetector(
            key: const ValueKey('elevation-chart-weather-block'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0).abs() > 200) {
                setState(() => _graphMode = true);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_focused) ...[
                  if (segmentLine.isNotEmpty)
                    weatherLine(
                      segmentLine,
                      key: const ValueKey('elevation-chart-weather-details'),
                      windKmh: rangePeriod?.windMaxKmh,
                    ),
                ] else ...[
                  for (var index = 0; index < previousDayLines.length; index++)
                    weatherLine(
                      previousDayLines[index].text,
                      key: ValueKey('elevation-chart-weather-outlook-$index'),
                      singleLine: true,
                      fontSize: 12,
                      windKmh: previousDayLines[index].windKmh,
                    ),
                  if (startDayLine != null)
                    weatherLine(
                      startDayLine,
                      key: const ValueKey('elevation-chart-weather-start-day'),
                      bold: true,
                      windKmh: startDayWindKmh,
                    ),
                  for (var index = 0; index < planDayLines.length; index++)
                    weatherLine(
                      planDayLines[index].text,
                      key: ValueKey('elevation-chart-weather-plan-$index'),
                      bold: planDayLines[index].bold,
                      windKmh: planDayLines[index].windKmh,
                    ),
                ],
              ],
            ),
          ),
        if (!showGraph && hasWeather && !widget.landscape)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                AppStrings.weatherGraphSwipeToGraph,
                key: const ValueKey('elevation-chart-weather-swipe-hint'),
                style: detailStyle?.copyWith(
                  fontSize: 10,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        if (!showGraph)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                AppStrings.elevationChartSummary(
                  ascent: formatElevationMeters(data.totalAscentM),
                  descent: formatElevationMeters(data.totalDescentM),
                ),
                key: const ValueKey('elevation-chart-summary'),
                style: detailStyle,
              ),
            ),
          ),
        if (shares.isNotEmpty && !showGraph)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TourAnchor(
                id: 'elevation-chart-surface-legend',
                child: Wrap(
                  key: const ValueKey('elevation-chart-surface-legend'),
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    for (final share in shares)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: surfaceOverlayColor(share.type),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${surfaceTypeLabel(share.type)} '
                            '${formatSurfacePercent(share.percent)}'
                            '${_addedSuffix(share.addedPercent)}',
                            style: detailStyle,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (showGraph)
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxGraph = math.max(150.0, constraints.maxHeight - 90);
                final graphHeight = math.min(
                  constraints.maxHeight * 0.70,
                  maxGraph,
                );
                final climbBand = dominantClimbBand(
                  data.profile,
                  fromKm: _fromKm,
                  toKm: _toKm,
                );
                return Column(
                  children: [
                    SizedBox(
                      height: graphHeight,
                      child: WeatherGraph(
                        environment: data.environment,
                        sourceLabel: weatherSource,
                        fromKm: _fromKm,
                        toKm: _toKm,
                        checkpoints: [
                          for (final marker in data.markers)
                            if (marker.isCheckpoint && marker.label.isNotEmpty)
                              WeatherGraphCheckpoint(
                                km: marker.km,
                                label: marker.label,
                              ),
                        ],
                        touchKm: _touchKm,
                        onTouchKm: (km) => setState(() => _touchKm = km),
                        onSwipeBack: () => setState(() => _graphMode = false),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                        child: LayoutBuilder(
                          builder: (context, strip) {
                            final size = Size(strip.maxWidth, strip.maxHeight);
                            return GestureDetector(
                              key: const ValueKey(
                                'elevation-chart-graph-profile',
                              ),
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (d) => setState(
                                () => _touchKm = _kmAt(
                                  d.localPosition,
                                  size.width,
                                ),
                              ),
                              child: CustomPaint(
                                size: size,
                                painter: ElevationProfilePainter(
                                  profile: data.profile,
                                  fromKm: _fromKm,
                                  toKm: _toKm,
                                  markers: data.markers,
                                  showAuxiliaryLabels: false,
                                  touchKm: _touchKm,
                                  environment: data.environment,
                                  surfaceRuns: data.surfaceRuns,
                                  manualMarks: data.manualMarks,
                                  fillColor: climbBand == null
                                      ? null
                                      : gradeColor(climbBand),
                                  showWeatherBand: false,
                                  showDistanceLabels: false,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    WeatherTimeAxis(
                      samples: samples,
                      fromKm: _fromKm,
                      toKm: _toKm,
                    ),
                  ],
                );
              },
            ),
          )
        else
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: !hasData
                  ? Center(child: Text(AppStrings.elevationChartNoData))
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final size = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        return GestureDetector(
                          key: const ValueKey('elevation-chart-canvas'),
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) => setState(
                            () => _touchKm = _kmAt(d.localPosition, size.width),
                          ),
                          onDoubleTapDown: (d) {
                            final km = _kmAt(d.localPosition, size.width);
                            setState(() => _touchKm = km);
                            _focusSegment(km);
                          },
                          onHorizontalDragEnd: (d) {
                            final velocity = d.primaryVelocity ?? 0;
                            if (velocity < -200) {
                              _pageSegment(1);
                            } else if (velocity > 200) {
                              _pageSegment(-1);
                            }
                          },
                          child: CustomPaint(
                            size: size,
                            painter: ElevationProfilePainter(
                              profile: data.profile,
                              fromKm: _fromKm,
                              toKm: _toKm,
                              markers: data.markers,
                              showAuxiliaryLabels: _focused,
                              touchKm: _touchKm,
                              environment: data.environment,
                              surfaceRuns: data.surfaceRuns,
                              manualMarks: data.manualMarks,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        if (!showGraph)
          if (touch != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  AppStrings.elevationChartPoint(
                    km: touch.km.toStringAsFixed(2),
                    ele: touch.eleM.round().toString(),
                    grade: '${(touch.gradeFraction * 100).toStringAsFixed(1)}%',
                    surface: touchRun == null
                        ? null
                        : surfaceTypeLabel(touchRun.type),
                  ),
                  key: const ValueKey('elevation-chart-touch'),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                AppStrings.elevationChartHint,
                style: theme.textTheme.bodySmall,
              ),
            ),
      ],
    );

    return PopScope(
      canPop: true,
      child: widget.landscape
          ? Material(
              color: Colors.black.withValues(alpha: 0.85),
              child: SafeArea(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragEnd: (d) {
                    if ((d.primaryVelocity ?? 0) > 300) {
                      Navigator.of(context).maybePop();
                    }
                  },
                  child: content,
                ),
              ),
            )
          : Material(
              color: theme.scaffoldBackgroundColor,
              child: SafeArea(child: content),
            ),
    );
  }
}
