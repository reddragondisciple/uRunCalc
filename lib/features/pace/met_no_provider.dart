/// Погодный провайдер MET Norway (сервис yr.no).
///
/// Бесплатный прогноз на 9 дней без ключа. В ответе есть температура,
/// «ощущается как», влажность, ветер и осадки, но нет глубины снега,
/// влажности почвы и ET0 — их подставляет [SupplementedWeatherProvider] из
/// Open-Meteo.
///
/// Условия MET Norway: свой `User-Agent`, координаты не точнее 4 знаков,
/// не чаще 20 запросов в секунду и без повторов одного запроса. Подробности
/// в docs/environment-conditions.md §5.1.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'environment_data.dart';
import 'environment_factors.dart';
import 'environment_sampling.dart';
import 'factor_profile.dart';
import 'weather_provider.dart';

/// Горизонт прогноза MET Norway в днях.
const int metNorwayForecastHorizonDays = 9;

/// MET Norway Locationforecast 2.0.
class MetNoProvider implements WeatherProvider {
  MetNoProvider({
    http.Client? client,
    DateTime Function()? now,
    this.baseUrl =
        'https://api.met.no/weatherapi/locationforecast/2.0/complete',
    this.userAgent = 'uRunCalc/2.0 github.com/reddragondisciple/uRunCalc',
    this.concurrency = 4,
    this.timeout = const Duration(seconds: 25),
    this.totalBudget = const Duration(seconds: 45),
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  final http.Client _client;
  final DateTime Function() _now;
  final String baseUrl;

  /// MET Norway блокирует запросы без идентифицирующего User-Agent.
  final String userAgent;

  /// Сколько точек запрашивать параллельно. Лимит сервиса — 20 запросов в
  /// секунду суммарно, поэтому четырёх достаточно.
  final int concurrency;
  final Duration timeout;
  final Duration totalBudget;

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    if (queries.isEmpty) {
      return const WeatherFetchResult(
        samples: [],
        mode: WeatherMode.historical,
        hasWeatherBand: false,
        warning: 'Нет точек для запроса погоды',
      );
    }

    final earliest = queries
        .map((query) => query.timeUtc)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final now = _now().toUtc();
    if (earliest.isBefore(now.subtract(const Duration(days: 1)))) {
      throw const WeatherException(
        'MET Norway (yr.no) не даёт историческую погоду',
      );
    }
    if (beyondForecastWindow(
      earliest,
      now: now,
      horizonDays: metNorwayForecastHorizonDays,
    )) {
      throw const WeatherException(
        'MET Norway (yr.no): прогноз только на 9 дней',
      );
    }

    // Одинаковые координаты встречаются у трека, который стоит на месте.
    // Один запрос на точку экономит и трафик, и лимит сервиса.
    final points = <String, WeatherSamplePoint>{};
    for (final query in queries) {
      points.putIfAbsent(_pointKey(query.point), () => query.point);
    }

    final series = <String, _MetNoSeries>{};
    final errors = <String, Object>{};
    final keys = points.keys.toList();
    final deadline = DateTime.now().add(totalBudget);
    var next = 0;

    Future<void> worker() async {
      while (true) {
        final index = next++;
        if (index >= keys.length) return;
        final remaining = deadline.difference(DateTime.now());
        if (remaining <= Duration.zero) return;
        final key = keys[index];
        try {
          series[key] = await _requestSeries(points[key]!, remaining);
        } catch (error) {
          errors[key] = error;
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < math.max(1, concurrency); i++) worker(),
    ]);

    final samples = <WeatherSample>[];
    for (final query in queries) {
      final pointSeries = series[_pointKey(query.point)];
      if (pointSeries == null) continue;
      final sample = _sample(query, pointSeries);
      if (sample != null) samples.add(sample);
    }

    if (samples.isEmpty) {
      Object? error;
      for (final value in errors.values) {
        error = value;
        break;
      }
      if (error != null) throw error;
      throw const WeatherException('MET Norway не вернул прогноз');
    }

    return WeatherFetchResult(
      samples: samples,
      mode: WeatherMode.forecast,
      hasWeatherBand: true,
      warning: samples.length == queries.length
          ? null
          : 'MET Norway: часть точек без прогноза',
    );
  }

  Future<_MetNoSeries> _requestSeries(
    WeatherSamplePoint point,
    Duration budget,
  ) async {
    final uri = Uri.parse(baseUrl).replace(
      queryParameters: {
        // MET Norway требует не более 4 знаков после запятой.
        'lat': point.lat.toStringAsFixed(4),
        'lon': point.lon.toStringAsFixed(4),
        'altitude': point.elevationM.round().toString(),
      },
    );
    final effective = budget < timeout ? budget : timeout;
    final response = await _client
        .get(uri, headers: {'User-Agent': userAgent})
        .timeout(effective);
    if (response.statusCode != 200) {
      if (response.statusCode == 403) {
        throw const WeatherException(
          'MET Norway отклонил запрос: нужен User-Agent приложения',
        );
      }
      if (response.statusCode == 429) {
        throw const WeatherException(
          'MET Norway: превышен лимит запросов, попробуйте позже',
        );
      }
      final body = response.body.length > 160
          ? '${response.body.substring(0, 160)}…'
          : response.body;
      throw WeatherException('MET Norway вернул ${response.statusCode}: $body');
    }
    return _parseSeries(response.body);
  }

  static _MetNoSeries _parseSeries(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const WeatherException('MET Norway вернул не JSON');
    }
    final properties = _map(decoded['properties']);
    final raw = properties?['timeseries'];
    if (raw is! List) {
      throw const WeatherException('В ответе MET Norway нет timeseries');
    }

    final times = <DateTime>[];
    final temperatures = <double>[];
    final apparent = <double>[];
    final humidity = <double>[];
    final windKmh = <double>[];
    final windDirection = <double>[];
    final precipitation = <double>[];
    final symbols = <String?>[];

    for (final item in raw) {
      final entry = _map(item);
      if (entry == null) continue;
      final time = _parseUtc(entry['time']);
      if (time == null) continue;
      final data = _map(entry['data']);
      if (data == null) continue;
      final instant = _map(data['instant']);
      final details = instant == null ? null : _map(instant['details']);
      if (details == null) continue;
      final temp = _num(details['air_temperature']);
      if (temp == null) continue;

      times.add(time);
      temperatures.add(temp);
      apparent.add(_num(details['apparent_air_temperature']) ?? temp);
      humidity.add(_num(details['relative_humidity']) ?? 70);
      windKmh.add((_num(details['wind_speed']) ?? 0) * 3.6);
      windDirection.add(_num(details['wind_from_direction']) ?? 0);
      precipitation.add(_precipitationRate(data));
      symbols.add(_symbolCode(data));
    }

    if (times.isEmpty) {
      throw const WeatherException('В ответе MET Norway нет почасовых данных');
    }
    return _MetNoSeries(
      times: times,
      temperatures: temperatures,
      apparent: apparent,
      humidity: humidity,
      windKmh: windKmh,
      windDirection: windDirection,
      precipitation: precipitation,
      symbols: symbols,
    );
  }

  WeatherSample? _sample(WeatherQuery query, _MetNoSeries series) {
    final index = _nearestIndex(series.times, query.timeUtc);
    if (index == null) return null;
    final point = query.point;
    final temp = series.temperatures[index];
    final precip = series.precipitation[index];
    final symbol = series.symbols[index];
    final isSnow = _isSnow(symbol);
    final rain = isSnow || temp <= 0 ? 0.0 : precip;
    // MET Norway не отдаёт снег и почву. Нейтральное значение не должно
    // ухудшать расчёт, если Open-Meteo-дополнение недоступно.
    const soil = 0.3;

    return WeatherSample(
      distanceM: point.distanceM,
      timeUtc: query.timeUtc,
      lat: point.lat,
      lon: point.lon,
      elevationM: point.elevationM,
      tempC: temp,
      apparentC: series.apparent[index],
      humidityPct: series.humidity[index],
      precipMm: precip,
      rainMm: rain,
      et0Mm: 0,
      windKmh: series.windKmh[index],
      snowfallCm: 0,
      snowDepthM: 0,
      soilMoistureTop: soil,
      soilMoistureDeep: soil,
      soilMoistureEff: soil,
      freezingLevelM: estimateFreezingLevelM(
        elevationM: point.elevationM,
        tempC: temp,
      ),
      mode: WeatherMode.forecast,
      windDirectionDeg: series.windDirection[index],
      weatherCode: _wmoFromSymbol(symbol),
      avgTemp5C: temp,
      frozenDays: 0,
    );
  }

  /// Осадки за час. На коротком горизонте MET Norway отдаёт `next_1_hours`,
  /// дальше — `next_6_hours` или `next_12_hours`; суммы приводим к часу.
  static double _precipitationRate(Map<dynamic, dynamic> data) {
    final one = _periodAmount(data['next_1_hours']);
    if (one != null) return one;
    final six = _periodAmount(data['next_6_hours']);
    if (six != null) return six / 6;
    final twelve = _periodAmount(data['next_12_hours']);
    if (twelve != null) return twelve / 12;
    return 0;
  }

  static double? _periodAmount(dynamic raw) {
    final period = _map(raw);
    final details = period == null ? null : _map(period['details']);
    return details == null ? null : _num(details['precipitation_amount']);
  }

  static String? _symbolCode(Map<dynamic, dynamic> data) {
    for (final key in const ['next_1_hours', 'next_6_hours', 'next_12_hours']) {
      final period = _map(data[key]);
      final summary = period == null ? null : _map(period['summary']);
      final code = summary == null ? null : summary['symbol_code'];
      if (code is String && code.isNotEmpty) return code;
    }
    return null;
  }

  static bool _isSnow(String? symbol) {
    final code = symbol?.toLowerCase();
    return code != null && (code.contains('snow') || code.contains('sleet'));
  }

  /// Код WMO по символу MET Norway (Weathericons 2.0).
  static int? _wmoFromSymbol(String? symbol) {
    final code = symbol?.toLowerCase();
    if (code == null) return null;
    if (code.contains('thunder')) return 95;
    if (code.contains('heavyrain')) return 65;
    if (code.contains('lightrain')) {
      return code.contains('shower') ? 80 : 61;
    }
    if (code.contains('rainshowers')) return 81;
    if (code.contains('rain')) return 63;
    if (code.contains('sleet')) return 66;
    if (code.contains('heavysnow')) return 75;
    if (code.contains('lightsnow')) return 71;
    if (code.contains('snow')) return 73;
    if (code.contains('fog')) return 45;
    if (code.contains('partlycloudy')) return 2;
    if (code.contains('cloudy')) return 3;
    if (code.contains('fair')) return 1;
    if (code.contains('clearsky')) return 0;
    return null;
  }

  static int? _nearestIndex(List<DateTime> times, DateTime target) {
    if (times.isEmpty) return null;
    var best = 0;
    var bestDelta = times[0].difference(target).inSeconds.abs();
    for (var i = 1; i < times.length; i++) {
      final delta = times[i].difference(target).inSeconds.abs();
      if (delta < bestDelta) {
        best = i;
        bestDelta = delta;
      }
    }
    // Поздние точки идут с шагом 6 ч. Дальше 6 ч прогноза уже нет.
    return bestDelta <= 6 * 3600 ? best : null;
  }

  static String _pointKey(WeatherSamplePoint point) =>
      '${point.lat.toStringAsFixed(4)},'
      '${point.lon.toStringAsFixed(4)},'
      '${point.elevationM.round()}';

  static DateTime? _parseUtc(dynamic raw) {
    if (raw is! String) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  static Map<dynamic, dynamic>? _map(dynamic raw) => raw is Map ? raw : null;

  static double? _num(dynamic raw) =>
      raw is num && raw.isFinite ? raw.toDouble() : null;
}

class _MetNoSeries {
  const _MetNoSeries({
    required this.times,
    required this.temperatures,
    required this.apparent,
    required this.humidity,
    required this.windKmh,
    required this.windDirection,
    required this.precipitation,
    required this.symbols,
  });

  final List<DateTime> times;
  final List<double> temperatures;
  final List<double> apparent;
  final List<double> humidity;
  final List<double> windKmh;
  final List<double> windDirection;
  final List<double> precipitation;
  final List<String?> symbols;
}
