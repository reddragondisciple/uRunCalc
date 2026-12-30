/// Разбор времени RaceResult и форматирование отставания.
///
/// Чистые функции без Flutter: используются парсером live-списка,
/// расчётом соседей и тестами.
library;

/// Разбирает время вида `чч:мм:сс` (часы могут быть больше 24) в секунды.
///
/// Допускаются также `д:чч:мм:сс` и `мм:сс`. Некорректная строка, прочерк
/// или пустое значение дают `null`.
int? parseRaceResultClock(String? raw) {
  if (raw == null) return null;
  final text = raw.trim();
  if (text.isEmpty || text == '—' || text == '-') return null;
  final parts = text.split(':');
  if (parts.length < 2 || parts.length > 4) return null;
  final values = <int>[];
  for (final part in parts) {
    final value = int.tryParse(part.trim());
    if (value == null || value < 0) return null;
    values.add(value);
  }
  if (values.length == 2) {
    final seconds = values[1];
    if (seconds >= 60) return null;
    return values[0] * 60 + seconds;
  }
  if (values.length == 3) {
    final minutes = values[1];
    final seconds = values[2];
    if (minutes >= 60 || seconds >= 60) return null;
    return values[0] * 3600 + minutes * 60 + seconds;
  }
  final days = values[0];
  final hours = values[1];
  final minutes = values[2];
  final seconds = values[3];
  if (hours >= 24 || minutes >= 60 || seconds >= 60) return null;
  return days * 86400 + hours * 3600 + minutes * 60 + seconds;
}

/// Разбирает темп вида `мм:сс` или `ч:мм:сс` в секунды на километр.
int? parseRaceResultPace(String? raw) {
  if (raw == null) return null;
  final text = raw.trim();
  if (text.isEmpty || text == '—' || text == '-') return null;
  final parts = text.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  final values = <int>[];
  for (final part in parts) {
    final value = int.tryParse(part.trim());
    if (value == null || value < 0) return null;
    values.add(value);
  }
  if (values.length == 2) {
    if (values[1] >= 60) return null;
    return values[0] * 60 + values[1];
  }
  final hours = values[0];
  final minutes = values[1];
  final seconds = values[2];
  if (minutes >= 60 || seconds >= 60) return null;
  return hours * 3600 + minutes * 60 + seconds;
}

/// Знаковая разница времени: `+1:23:45` — участник позже пользователя,
/// `-0:05:10` — раньше (впереди). `null` — разницу посчитать нельзя.
String? formatRaceLiveDifference(int? seconds) {
  if (seconds == null) return null;
  final negative = seconds < 0;
  final absolute = seconds.abs();
  final hours = absolute ~/ 3600;
  final minutes = (absolute % 3600) ~/ 60;
  final secs = absolute % 60;
  final sign = seconds == 0 ? '' : (negative ? '-' : '+');
  return '$sign$hours:${minutes.toString().padLeft(2, '0')}:'
      '${secs.toString().padLeft(2, '0')}';
}

/// Форматирует время достижения ПП как `чч:мм:сс` (часы без ограничения 24).
String? formatRaceLiveClock(int? seconds) {
  if (seconds == null || seconds < 0) return null;
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final secs = seconds % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}:'
      '${secs.toString().padLeft(2, '0')}';
}

/// Форматирует километр ПП: `14.8`, `24`, `111.25`.
String? formatRaceLiveKm(double? km) {
  if (km == null || !km.isFinite || km <= 0) return null;
  if (km == km.roundToDouble()) return km.round().toString();
  var text = km.toStringAsFixed(2);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  return text;
}

/// Дистанция чекпойнта из его подписи (`72km - Рахманово`, `20.3km`).
///
/// Для финиша берётся [finishDistanceKm] — в подписи `Finish` километража
/// нет. Если расстояние определить нельзя, возвращается `null`.
double? parseRaceLiveCheckpointKm(String? label, {double? finishDistanceKm}) {
  if (label == null) return null;
  final text = label.trim().toLowerCase();
  if (text.isEmpty) return null;
  if (text.contains('finish') || text.contains('финиш')) {
    return finishDistanceKm;
  }
  final match = RegExp(r'(\d+(?:[.,]\d+)?)\s*(?:km|км)').firstMatch(text);
  if (match == null) return null;
  final value = double.tryParse(match.group(1)!.replaceAll(',', '.'));
  if (value == null || !value.isFinite || value <= 0) return null;
  return value;
}
