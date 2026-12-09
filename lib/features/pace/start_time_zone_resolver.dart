import 'dart:convert';

import 'package:http/http.dart' as http;

/// Часовой пояс старта, полученный по координатам.
class StartTimeZoneInfo {
  const StartTimeZoneInfo({required this.offsetMinutes, this.zoneId});

  /// Смещение от UTC в минутах (восточное — положительное).
  final int offsetMinutes;

  /// IANA-имя пояса, если источник его вернул.
  final String? zoneId;
}

/// Определяет пояс стартовой точки. `null` — определить не удалось.
abstract interface class StartTimeZoneResolver {
  Future<StartTimeZoneInfo?> resolve({
    required double lat,
    required double lon,
    required DateTime localDate,
  });
}

/// Пояс через Open-Meteo: запрос с `timezone=auto` возвращает
/// `utc_offset_seconds` и `timezone` заодно с погодой.
///
/// Это единственный запрос за поясом: результат сохраняется в настройках
/// дистанции, и при том же старте и дате повторно не запрашивается.
class OpenMeteoTimeZoneResolver implements StartTimeZoneResolver {
  OpenMeteoTimeZoneResolver({
    http.Client? client,
    DateTime Function()? now,
    this.timeout = const Duration(seconds: 10),
    this.forecastUrl = 'https://api.open-meteo.com/v1/forecast',
    this.archiveUrl = 'https://archive-api.open-meteo.com/v1/archive',
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  final http.Client _client;
  final DateTime Function() _now;
  final Duration timeout;
  final String forecastUrl;
  final String archiveUrl;

  /// Архив отвечает на старые даты; прогнозный endpoint — на свежие.
  static const int _archiveAfterDays = 90;

  @override
  Future<StartTimeZoneInfo?> resolve({
    required double lat,
    required double lon,
    required DateTime localDate,
  }) async {
    final date = _date(localDate);
    final archive = _useArchive(localDate);
    final first = await _request(
      archive ? archiveUrl : forecastUrl,
      lat,
      lon,
      date,
    );
    if (first != null) return first;
    // Граница прогноза и архива не резкая: пробуем второй endpoint.
    return _request(archive ? forecastUrl : archiveUrl, lat, lon, date);
  }

  bool _useArchive(DateTime date) {
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    return today.difference(target).inDays > _archiveAfterDays;
  }

  Future<StartTimeZoneInfo?> _request(
    String endpoint,
    double lat,
    double lon,
    String date,
  ) async {
    final uri = Uri.parse(endpoint).replace(
      queryParameters: {
        'latitude': lat.toStringAsFixed(5),
        'longitude': lon.toStringAsFixed(5),
        'start_date': date,
        'end_date': date,
        'hourly': 'temperature_2m',
        'timezone': 'auto',
      },
    );
    try {
      final response = await _client.get(uri).timeout(timeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      final item = decoded is List
          ? (decoded.isEmpty ? null : decoded.first)
          : decoded;
      if (item is! Map) return null;
      final offset = item['utc_offset_seconds'];
      if (offset is! num || !offset.isFinite) return null;
      final zone = item['timezone'];
      return StartTimeZoneInfo(
        offsetMinutes: (offset / 60).round(),
        zoneId: zone is String && zone.isNotEmpty ? zone : null,
      );
    } catch (_) {
      return null;
    }
  }

  String _date(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }
}
