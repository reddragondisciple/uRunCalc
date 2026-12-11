/// Оценка льда по архиву NASA POWER и прогнозу Open-Meteo.
///
/// Для прошедшей даты считается только архив. Для будущей — архив до
/// сегодня плюс прогноз до дня гонки: FDD складываются, толщина растёт.
/// Это по-прежнему оценка, а не измерение.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'ice_estimate.dart';

class IceEstimateException implements Exception {
  const IceEstimateException(this.message);

  final String message;

  @override
  String toString() => 'IceEstimateException: $message';
}

abstract class IceEstimateProvider {
  Future<IceEstimate?> estimate({
    required double lat,
    required double lon,
    required DateTime startLocal,
  });
}

class NasaPowerIceProvider implements IceEstimateProvider {
  NasaPowerIceProvider({
    http.Client? client,
    DateTime Function()? now,
    this.timeout = const Duration(seconds: 30),
    this.url = 'https://power.larc.nasa.gov/api/temporal/daily/point',
    this.forecastUrl = 'https://api.open-meteo.com/v1/forecast',
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  final http.Client _client;
  final DateTime Function() _now;
  final Duration timeout;
  final String url;
  final String forecastUrl;

  static const String _archiveParameters =
      'T2M,T2M_MAX,T2M_MIN,PRECTOTCORR,SNODP';
  static const String _forecastDaily =
      'temperature_2m_max,temperature_2m_min,precipitation_sum,snowfall_sum';

  @override
  Future<IceEstimate?> estimate({
    required double lat,
    required double lon,
    required DateTime startLocal,
  }) async {
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    final raceDate = DateTime(
      startLocal.year,
      startLocal.month,
      startLocal.day,
    );
    final isFuture = raceDate.isAfter(today);
    final archiveEnd = isFuture ? today : raceDate;
    final seasonStart = _seasonStart(raceDate);
    if (archiveEnd.isBefore(seasonStart)) return null;

    final archive = await _archive(
      lat: lat,
      lon: lon,
      from: seasonStart,
      to: archiveEnd,
    );
    if (archive == null) return null;
    final lastData = archive.lastDate;

    if (!isFuture) {
      return _estimateFromFdd(
        lat: lat,
        lon: lon,
        startDate: startLocal,
        freezeDate: archive.freezeDate,
        fdd: archive.fdd,
        snowCm: archive.snowCm,
        source: 'NASA POWER',
        isForecast: false,
        archiveUntil: null,
        spread: 0.25,
        warning: archive.freezeDate == null
            ? 'Устойчивый ледостав не найден'
            : 'Оценка по температуре, не измерение',
      );
    }

    // Архив NASA POWER отстаёт на несколько дней и отдаёт пропуски как
    // −999. Прогноз продолжаем с последнего настоящего дня, иначе
    // недостающие дни выпадут из суммы.
    if (lastData.isAfter(raceDate)) {
      return _estimateFromFdd(
        lat: lat,
        lon: lon,
        startDate: startLocal,
        freezeDate: archive.freezeDate,
        fdd: archive.fdd,
        snowCm: archive.snowCm,
        source: 'NASA POWER',
        isForecast: false,
        archiveUntil: lastData,
        spread: 0.25,
        warning: archive.freezeDate == null
            ? 'Устойчивый ледостав не найден'
            : 'Оценка по температуре, не измерение',
      );
    }

    final forecast = await _forecast(
      lat: lat,
      lon: lon,
      from: lastData.add(const Duration(days: 1)),
      to: raceDate,
    );
    if (forecast == null) {
      // Прогноза нет — не выдаём оценку «на сегодня» за оценку на гонку.
      return null;
    }

    final totalFdd = archive.fdd + forecast.fdd;
    return _estimateFromFdd(
      lat: lat,
      lon: lon,
      startDate: startLocal,
      freezeDate: archive.freezeDate,
      fdd: totalFdd,
      snowCm: forecast.snowCm ?? archive.snowCm,
      source: 'NASA POWER + Open-Meteo прогноз',
      isForecast: true,
      archiveUntil: lastData,
      spread: 0.35,
      warning: archive.freezeDate == null
          ? 'Устойчивый ледостав не найден'
          : 'Прогноз; оценка по температуре, не измерение',
    );
  }

  IceEstimate _estimateFromFdd({
    required double lat,
    required double lon,
    required DateTime startDate,
    required DateTime? freezeDate,
    required double fdd,
    required double? snowCm,
    required String source,
    required bool isForecast,
    required DateTime? archiveUntil,
    required double spread,
    required String warning,
  }) {
    final thickness = 1.03 * math.sqrt(math.max(0, fdd));
    return IceEstimate(
      lat: lat,
      lon: lon,
      startDate: startDate,
      freezeDate: freezeDate,
      fdd: fdd,
      thicknessCm: thickness,
      thicknessMinCm: thickness * (1 - spread),
      thicknessMaxCm: thickness * (1 + spread),
      snowCm: snowCm,
      source: source,
      isForecast: isForecast,
      archiveUntil: archiveUntil,
      warning: warning,
    );
  }

  Future<_ArchiveIce?> _archive({
    required double lat,
    required double lon,
    required DateTime from,
    required DateTime to,
  }) async {
    final uri = Uri.parse(url).replace(
      queryParameters: {
        'parameters': _archiveParameters,
        'community': 'AG',
        'longitude': lon.toStringAsFixed(5),
        'latitude': lat.toStringAsFixed(5),
        'start': _date(from),
        'end': _date(to),
        'format': 'JSON',
      },
    );
    final response = await _client.get(uri).timeout(timeout);
    if (response.statusCode != 200) {
      throw IceEstimateException('NASA POWER вернул ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const IceEstimateException('NASA POWER вернул не JSON');
    }
    final properties = decoded['properties'];
    final parameters = properties is Map ? properties['parameter'] : null;
    if (parameters is! Map) {
      throw const IceEstimateException('В ответе NASA POWER нет parameter');
    }
    final temperatures = _doubleMap(parameters['T2M']);
    if (temperatures.isEmpty) return null;

    final dates = temperatures.keys.toList()..sort();
    final valid = [
      for (final key in dates)
        if (temperatures[key] != null) key,
    ];
    if (valid.isEmpty) return null;
    final lastDate = _parseDate(valid.last);

    DateTime? freeze;
    var run = 0;
    for (final key in valid) {
      final value = temperatures[key];
      if (value != null && value < 0) {
        run++;
        if (run >= 3) {
          freeze = _parseDate(key).subtract(const Duration(days: 2));
          break;
        }
      } else {
        run = 0;
      }
    }
    if (freeze == null) {
      return _ArchiveIce(
        freezeDate: null,
        fdd: 0,
        snowCm: _snowAt(parameters['SNODP'], lastDate),
        lastDate: lastDate,
      );
    }

    var fdd = 0.0;
    for (final key in valid) {
      final date = _parseDate(key);
      if (date.isBefore(freeze)) continue;
      final value = temperatures[key];
      if (value != null && value < 0) fdd += -value;
    }
    return _ArchiveIce(
      freezeDate: freeze,
      fdd: fdd,
      snowCm: _snowAt(parameters['SNODP'], lastDate),
      lastDate: lastDate,
    );
  }

  Future<_ForecastIce?> _forecast({
    required double lat,
    required double lon,
    required DateTime from,
    required DateTime to,
  }) async {
    if (to.isBefore(from)) return null;
    final uri = Uri.parse(forecastUrl).replace(
      queryParameters: {
        'latitude': lat.toStringAsFixed(5),
        'longitude': lon.toStringAsFixed(5),
        'daily': _forecastDaily,
        'hourly': 'snow_depth',
        'start_date': _isoDate(from),
        'end_date': _isoDate(to),
        'timezone': 'UTC',
      },
    );
    final http.Response response;
    try {
      response = await _client.get(uri).timeout(timeout);
    } catch (_) {
      return null;
    }
    if (response.statusCode != 200) return null;
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return null;
    final daily = decoded['daily'];
    if (daily is! Map) return null;
    final times = _list(daily['time']);
    final maxs = _list(daily['temperature_2m_max']);
    final mins = _list(daily['temperature_2m_min']);
    if (times.isEmpty || maxs.isEmpty || mins.isEmpty) return null;

    var fdd = 0.0;
    for (var i = 0; i < times.length; i++) {
      if (i >= maxs.length || i >= mins.length) break;
      final max = _double(maxs[i]);
      final min = _double(mins[i]);
      if (max == null || min == null) continue;
      final mean = (max + min) / 2;
      if (mean < 0) fdd += -mean;
    }
    final snow = _forecastSnow(decoded['hourly'], to);
    return _ForecastIce(fdd: fdd, snowCm: snow);
  }

  static double? _forecastSnow(dynamic hourly, DateTime date) {
    if (hourly is! Map) return null;
    final times = _list(hourly['time']);
    final depths = _list(hourly['snow_depth']);
    if (times.isEmpty || depths.isEmpty) return null;
    final key = _isoDate(date);
    var max = double.negativeInfinity;
    for (var i = 0; i < times.length; i++) {
      if (i >= depths.length) break;
      final time = '${times[i]}';
      if (!time.startsWith(key)) continue;
      final value = _double(depths[i]);
      if (value != null && value > max) max = value;
    }
    // Open-Meteo отдаёт snow_depth в метрах, а сводка и модель — в см.
    return max.isFinite ? max * 100 : null;
  }

  static DateTime _seasonStart(DateTime date) {
    final year = date.month >= 10 ? date.year : date.year - 1;
    return DateTime(year, 10, 1);
  }

  static String _date(DateTime date) =>
      '${date.year}${_two(date.month)}${_two(date.day)}';

  static String _isoDate(DateTime date) =>
      '${date.year}-${_two(date.month)}-${_two(date.day)}';

  static String _two(int value) => value.toString().padLeft(2, '0');

  static DateTime _parseDate(String key) => DateTime(
    int.parse(key.substring(0, 4)),
    int.parse(key.substring(4, 6)),
    int.parse(key.substring(6, 8)),
  );

  static Map<String, double?> _doubleMap(dynamic raw) {
    final result = <String, double?>{};
    if (raw is! Map) return result;
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) continue;
      result[key] = _validNumber(entry.value);
    }
    return result;
  }

  static double? _snowAt(dynamic raw, DateTime date) {
    if (raw is! Map) return null;
    return _validNumber(raw[_date(date)]);
  }

  /// NASA POWER помечает отсутствующие сутки как −999.
  static double? _validNumber(dynamic value) {
    if (value is! num || !value.isFinite) return null;
    final number = value.toDouble();
    return number > -900 ? number : null;
  }

  static List<dynamic> _list(dynamic raw) => raw is List ? raw : const [];

  static double? _double(dynamic value) =>
      value is num && value.isFinite ? value.toDouble() : null;
}

class _ArchiveIce {
  const _ArchiveIce({
    required this.freezeDate,
    required this.fdd,
    required this.snowCm,
    required this.lastDate,
  });

  final DateTime? freezeDate;
  final double fdd;
  final double? snowCm;

  /// Последний день с настоящими данными: NASA POWER отдаёт хвост как −999.
  final DateTime lastDate;
}

class _ForecastIce {
  const _ForecastIce({required this.fdd, required this.snowCm});

  final double fdd;
  final double? snowCm;
}
