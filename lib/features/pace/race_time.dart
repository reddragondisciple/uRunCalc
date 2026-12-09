/// Время старта в поясе гонки: перевод между стенным временем и UTC.
///
/// В таблице живёт стенное время (`чч:мм` и номер дня). Абсолютный момент
/// нужен только погоде и сервису локации; его считаем по смещению пояса
/// старта, а не по поясу устройства.
library;

import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// База IANA загружается один раз: по имени пояса считаем смещение на дату
/// гонки, а не на момент запроса погоды.
bool _timeZonesReady = false;

void ensureTimeZones() {
  if (_timeZonesReady) return;
  tzdata.initializeTimeZones();
  _timeZonesReady = true;
}

/// Смещение пояса старта от UTC в минутах (восточное — положительное).
///
/// `null` — пояс ещё не определён или трека нет: остаётся поведение пояса
/// устройства.
class StartTimeZone {
  int? offsetMinutes;
  String? zoneId;

  DateTime toLocal(DateTime utc) =>
      raceLocalFromUtc(utc, offsetMinutes, zoneId: zoneId);

  /// UTC-момент стенного времени старта. `null` — зона неизвестна.
  DateTime? utcForWall(DateTime wall) => raceUtcFromWallAtZone(wall, zoneId);
}

/// Локальное стенное время гонки для момента [utc].
///
/// Возвращает обычный `DateTime` без флага UTC, чтобы `.hour`, `.day` и
/// сравнение календарных дат работали как для локальных значений.
DateTime raceLocalFromUtc(DateTime utc, int? offsetMinutes, {String? zoneId}) {
  if (zoneId != null) {
    ensureTimeZones();
    try {
      final local = tz.TZDateTime.from(utc, tz.getLocation(zoneId));
      return DateTime(
        local.year,
        local.month,
        local.day,
        local.hour,
        local.minute,
        local.second,
        local.millisecond,
        local.microsecond,
      );
    } catch (_) {
      // Неизвестное имя пояса — падаем на сохранённое смещение.
    }
  }
  if (offsetMinutes == null) return utc.toLocal();
  final shifted = utc.toUtc().add(Duration(minutes: offsetMinutes));
  return DateTime(
    shifted.year,
    shifted.month,
    shifted.day,
    shifted.hour,
    shifted.minute,
    shifted.second,
    shifted.millisecond,
    shifted.microsecond,
  );
}

/// UTC-момент стенного времени гонки по IANA-поясу.
///
/// В отличие от `utc_offset_seconds` Open-Meteo, учитывает переход на летнее
/// время на дату гонки. `null` — пояс неизвестен или не разобран.
DateTime? raceUtcFromWallAtZone(DateTime wall, String? zoneId) {
  if (zoneId == null) return null;
  ensureTimeZones();
  try {
    return tz.TZDateTime(
      tz.getLocation(zoneId),
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
      wall.second,
      wall.millisecond,
      wall.microsecond,
    ).toUtc();
  } catch (_) {
    return null;
  }
}

/// Смещение пояса [zoneId] на стенное время [wall], минуты.
int? zoneOffsetMinutesAt(DateTime wall, String? zoneId) {
  final utc = raceUtcFromWallAtZone(wall, zoneId);
  if (utc == null) return null;
  return ((wallClockMs(wall) - utc.millisecondsSinceEpoch) / 60000).round();
}

/// UTC-момент для стенного времени гонки [wall] и смещения [offsetMinutes].
DateTime raceUtcFromLocal(DateTime wall, int offsetMinutes) {
  final asUtc = DateTime.utc(
    wall.year,
    wall.month,
    wall.day,
    wall.hour,
    wall.minute,
    wall.second,
    wall.millisecond,
    wall.microsecond,
  );
  return asUtc.subtract(Duration(minutes: offsetMinutes));
}

/// Миллисекунды стенного времени без привязки к поясу устройства.
///
/// Компоненты даты и времени сохраняются как есть; формат совместим с
/// `DateTime.fromMillisecondsSinceEpoch(value, isUtc: true)`.
int wallClockMs(DateTime wall) => DateTime.utc(
  wall.year,
  wall.month,
  wall.day,
  wall.hour,
  wall.minute,
  wall.second,
  wall.millisecond,
  wall.microsecond,
).millisecondsSinceEpoch;

/// Стенное время из [wallClockMs].
DateTime wallClockFromMs(int ms) {
  final utc = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  return DateTime(
    utc.year,
    utc.month,
    utc.day,
    utc.hour,
    utc.minute,
    utc.second,
    utc.millisecond,
    utc.microsecond,
  );
}

/// `UTC+03:00`, `UTC-05:30`, `UTC+00:00`.
String formatUtcOffset(int offsetMinutes) {
  final sign = offsetMinutes < 0 ? '-' : '+';
  final absolute = offsetMinutes.abs();
  final hours = (absolute ~/ 60).toString().padLeft(2, '0');
  final minutes = (absolute % 60).toString().padLeft(2, '0');
  return 'UTC$sign$hours:$minutes';
}
