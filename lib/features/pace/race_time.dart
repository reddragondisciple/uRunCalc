/// Время старта в поясе гонки: перевод между стенным временем и UTC.
///
/// В таблице живёт стенное время (`чч:мм` и номер дня). Абсолютный момент
/// нужен только погоде и сервису локации; его считаем по смещению пояса
/// старта, а не по поясу устройства.
library;

/// Смещение пояса старта от UTC в минутах (восточное — положительное).
///
/// `null` — пояс ещё не определён или трека нет: остаётся поведение пояса
/// устройства.
class StartTimeZone {
  int? offsetMinutes;
  String? zoneId;

  DateTime toLocal(DateTime utc) => raceLocalFromUtc(utc, offsetMinutes);
}

/// Локальное стенное время гонки для момента [utc].
///
/// Возвращает обычный `DateTime` без флага UTC, чтобы `.hour`, `.day` и
/// сравнение календарных дат работали как для локальных значений.
DateTime raceLocalFromUtc(DateTime utc, int? offsetMinutes) {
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
