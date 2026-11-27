/// Живой расчёт по карте: целевой чекпойнт, остатки, требуемые пейсы и ETA.
///
/// Всё здесь — чистая логика без Flutter и без GPS-плагина: экран карты
/// подставляет координаты, время и разрешает километраж по треку. Так правила
/// выбора чекпойнта и формулы можно проверить unit-тестами.
library;

import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../gpx/gpx_parser.dart' show haversineMeters;
import '../pace/pace_calculations.dart';
import 'track_map_data.dart';

/// Одно измерение геолокации.
class LivePosition {
  const LivePosition({
    required this.point,
    required this.time,
    this.accuracyM,
    this.speedMps,
  });

  final LatLng point;

  /// Локальное время измерения.
  final DateTime time;

  /// Радиус точности, м. `null` — источник не сообщил.
  final double? accuracyM;

  /// Скорость по GPS, м/с. `null` — нет данных.
  final double? speedMps;
}

/// Чекпойнт, пригодный для навигации: у него есть километраж и абсолютное
/// время прибытия по плану/лимиту.
class LiveCheckpoint {
  const LiveCheckpoint({
    required this.marker,
    required this.planAt,
    required this.limitAt,
  });

  final TrackMapMarker marker;

  /// Абсолютное плановое время прибытия. `null` — в таблице нет времени.
  final DateTime? planAt;

  /// Абсолютное лимитное время прибытия.
  final DateTime? limitAt;

  String get label => marker.label;

  double get distanceM => marker.distanceM ?? 0;

  bool get isStart => marker.kind == TrackMapMarkerKind.start;

  bool get isFinish => marker.kind == TrackMapMarkerKind.finish;
}

/// Собирает чекпойнты основного трека по порядку километража.
///
/// Старт остаётся в списке: по нему удобно понимать, что пользователь ещё в
/// начале, но авто-выбор целью его не делает. `wpt` без километража в навигацию
/// не попадают.
List<LiveCheckpoint> buildLiveCheckpoints(
  TrackMapTrack track,
  DateTime raceStart,
) {
  final markers = <TrackMapMarker>[
    for (final marker in track.markers)
      if (marker.kind != TrackMapMarkerKind.waypoint &&
          marker.distanceM != null)
        marker,
  ]..sort((a, b) => a.distanceM!.compareTo(b.distanceM!));

  return [
    for (final marker in markers)
      LiveCheckpoint(
        marker: marker,
        planAt: checkpointDateTime(
          raceStart,
          marker.planClockMinutes,
          marker.planDay,
        ),
        limitAt: checkpointDateTime(
          raceStart,
          marker.limitClockMinutes,
          marker.limitDay,
        ),
      ),
  ];
}

/// Абсолютное время чекпойнта: дата старта гонки + день из таблицы + `чч:мм`.
DateTime? checkpointDateTime(
  DateTime raceStart,
  int? clockMinutes,
  int dayOffset,
) {
  if (clockMinutes == null) return null;
  final date = DateTime(raceStart.year, raceStart.month, raceStart.day);
  return date.add(Duration(days: dayOffset, minutes: clockMinutes));
}

/// Первый чекпойнт впереди по треку.
///
/// [toleranceM] — запас, при котором только что пройденный ПП ещё считается
/// текущей целью. Благодаря ему GPS-дрожание на границе не переключает
/// подпись туда-сюда. Когда позиции ещё нет, показываем первый ПП после старта.
int? autoLiveCheckpointIndex(
  List<LiveCheckpoint> checkpoints,
  double? currentDistanceM, {
  double toleranceM = 50,
}) {
  if (checkpoints.isEmpty) return null;

  var firstTarget = 0;
  while (firstTarget < checkpoints.length && checkpoints[firstTarget].isStart) {
    firstTarget++;
  }
  if (firstTarget >= checkpoints.length) return checkpoints.length - 1;
  if (currentDistanceM == null) return firstTarget;

  for (var index = firstTarget; index < checkpoints.length; index++) {
    if (checkpoints[index].distanceM > currentDistanceM - toleranceM) {
      return index;
    }
  }
  return checkpoints.length - 1;
}

/// Пейс, с которым нужно бежать от текущего момента до абсолютного [targetAt].
///
/// Возвращает секунды на километр. Отрицательное значение означает, что время
/// уже прошло: столько секунд на километр «не хватает». Такие значения экран
/// показывает красным. `null` — цель недостижима по данным (нет времени или
/// остаток по треку меньше метра).
int? requiredPaceSecPerKm({
  required DateTime now,
  required DateTime? targetAt,
  required double? remainingM,
}) {
  if (targetAt == null || remainingM == null || remainingM < 1) return null;
  final seconds = targetAt.difference(now).inSeconds;
  final km = remainingM / 1000;
  if (!km.isFinite || km <= 0) return null;
  return (seconds / km).round();
}

/// Фактический пейс по последним измерениям: километраж по треку делится на
/// время окна. `null` — точек мало, движение слишком медленное или назад.
int? actualPaceSecPerKm({
  required List<LivePosition> history,
  required double Function(LatLng point)? distanceResolver,
  Duration window = const Duration(minutes: 10),
  double minMeters = 20,
}) {
  if (distanceResolver == null || history.length < 2) return null;

  final end = history.last;
  final cutoff = end.time.subtract(window);
  var startIndex = 0;
  for (var index = 0; index < history.length; index++) {
    if (!history[index].time.isBefore(cutoff)) {
      startIndex = index;
      break;
    }
  }
  if (startIndex >= history.length - 1) {
    startIndex = math.max(0, history.length - 2);
  }

  final start = history[startIndex];
  final seconds = end.time.difference(start.time).inSeconds;
  if (seconds < 30) return null;

  final startM = distanceResolver(start.point);
  final endM = distanceResolver(end.point);
  final meters = endM - startM;
  if (!meters.isFinite || meters < minMeters) return null;

  final metersPerSecond = meters / seconds;
  if (!metersPerSecond.isFinite || metersPerSecond <= 0.05) return null;
  return (1000 / metersPerSecond).round();
}

/// Запасной фактический пейс, когда GPS ещё не накопил окно: средний темп от
/// времени старта гонки до текущего километража.
int? fallbackActualPaceSecPerKm({
  required DateTime now,
  required DateTime raceStart,
  required double? currentDistanceM,
}) {
  if (currentDistanceM == null || currentDistanceM < 50) return null;
  final seconds = now.difference(raceStart).inSeconds;
  if (seconds <= 0) return null;
  final metersPerSecond = currentDistanceM / seconds;
  if (!metersPerSecond.isFinite || metersPerSecond <= 0.05) return null;
  return (1000 / metersPerSecond).round();
}

/// Прогноз прибытия: текущий момент плюс остаток по треку в фактическом темпе.
DateTime? estimatedArrival({
  required DateTime now,
  required double? remainingM,
  required int? paceSecPerKm,
}) {
  if (remainingM == null ||
      remainingM <= 0 ||
      paceSecPerKm == null ||
      paceSecPerKm <= 0) {
    return null;
  }
  final seconds = (remainingM / 1000 * paceSecPerKm).round();
  return now.add(Duration(seconds: seconds));
}

/// Сколько календарных дней прошло с даты старта гонки, начиная с единицы.
int raceDayNumber(DateTime raceStart, DateTime now) {
  final start = DateTime(raceStart.year, raceStart.month, raceStart.day);
  final today = DateTime(now.year, now.month, now.day);
  return today.difference(start).inDays + 1;
}

/// Стабильный ключ чекпойнта для сохранения ручного выбора между сессиями.
String liveMarkerKey(TrackMapMarker marker) =>
    '${marker.kind.name}|${marker.number ?? ''}|'
    '${marker.distanceM?.round() ?? ''}';

/// Надпись в кружочке целевой точки — такая же, как на карте: номер ПП,
/// `С` для старта и `Ф` для финиша.
String? liveBadgeText(TrackMapMarker marker) {
  if (marker.number != null) return '${marker.number}';
  return switch (marker.kind) {
    TrackMapMarkerKind.start => 'С',
    TrackMapMarkerKind.finish => 'Ф',
    TrackMapMarkerKind.checkpoint || TrackMapMarkerKind.waypoint => null,
  };
}

/// Прямое расстояние от текущей точки до чекпойнта, м.
double? directDistanceM(LiveCheckpoint checkpoint, LatLng? current) {
  if (current == null) return null;
  final point = checkpoint.marker.point;
  return haversineMeters(
    current.latitude,
    current.longitude,
    point.latitude,
    point.longitude,
  );
}

/// `чч:мм` из минут от полуночи. `null` — прочерк.
String formatClockMinutes(int? minutes) {
  if (minutes == null) return '—';
  final normalized =
      ((minutes % PaceTableCalculator.minutesPerDay) +
          PaceTableCalculator.minutesPerDay) %
      PaceTableCalculator.minutesPerDay;
  final hours = normalized ~/ 60;
  final rest = normalized % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${rest.toString().padLeft(2, '0')}';
}

/// Пейс `м:сс`; отрицательный — со знаком минус (просроченное время).
String formatPace(int? seconds) {
  if (seconds == null) return '—';
  final sign = seconds < 0 ? '-' : '';
  final value = seconds.abs();
  return '$sign${value ~/ 60}:${(value % 60).toString().padLeft(2, '0')}';
}

/// Обратный отсчёт до абсолютного времени: `ч:мм`. После просрочки показывает
/// отрицательное время с момента просрочки (`-ч:мм`), а не прочерк.
String formatCountdown(Duration? remaining) {
  if (remaining == null) return '—';
  final seconds = remaining.inSeconds;
  final sign = seconds < 0 ? '-' : '';
  final total = seconds.abs();
  final minutes = (total % 3600) ~/ 60;
  // Многодневные просрочки компактнее показывать в днях, иначе число
  // не помещается в свёрнутой панели.
  if (total >= 2 * 24 * 3600) {
    final days = total ~/ (24 * 3600);
    final hours = (total % (24 * 3600)) ~/ 3600;
    return '$sign$days д $hours:${minutes.toString().padLeft(2, '0')}';
  }
  final hours = total ~/ 3600;
  return '$sign$hours:${minutes.toString().padLeft(2, '0')}';
}

/// Остаток до ПП: метры до километра, дальше километры.
String formatLiveDistance(double? meters) {
  if (meters == null || !meters.isFinite) return '—';
  if (meters.abs() < 1000) return '${meters.round()} м';
  final km = meters / 1000;
  return '${km.toStringAsFixed(km.abs() >= 10 ? 0 : 1)} км';
}

/// Время прибытия `чч:мм` с пометкой следующего дня, если он отличается от
/// дня [relativeTo].
String formatArrivalClock(DateTime? at, {required DateTime relativeTo}) {
  if (at == null) return '—';
  final clock = formatClockMinutes(at.hour * 60 + at.minute);
  final day = DateTime(at.year, at.month, at.day);
  final base = DateTime(relativeTo.year, relativeTo.month, relativeTo.day);
  final days = day.difference(base).inDays;
  return days > 0 ? '$clock (+$days)' : clock;
}
