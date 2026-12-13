/// Погодный провайдер meteoblue (Packages API, пакет `basic-1h`).
///
/// Бесплатный тариф даёт 10 млн кредитов на год. Один вызов `basic-1h`
/// списывает 8000 кредитов независимо от числа дней в ответе. Поэтому
/// провайдер запрашивает не больше [maxPoints] точек, а остальные значения
/// достраивает интерполяцией.
///
/// meteoblue отдаёт только прогноз: истории и климатических норм на бесплатном
/// тарифе нет. Эти режимы и недостающие снег/почву закрывает Open-Meteo через
/// [SupplementedWeatherProvider].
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

/// Горизонт бесплатного прогноза meteoblue в сутках, включая сегодняшние.
///
/// `basic-1h` отдаёт семь суток. Последние гарантированные сутки — сегодня
/// плюс шесть, но запрос на сегодня плюс семь не отсекаем: `forecastDays`
/// передаётся без урезания, и если сервис уже отдал восьмые сутки, они не
/// потеряются. Лишние сутки кредитов не стоят — тариф фиксированный.
const int meteoblueForecastHorizonDays = 7;

/// Сколько точек запрашивать за один расчёт. Пять точек — компромисс между
/// детализацией трека и годовым лимитом 10 млн кредитов.
const int meteoblueDefaultPointLimit = 5;

/// Один вызов `basic-1h` стоит 8000 кредитов.
const int meteoblueCreditsPerHourlyCall = 8000;

/// Провайдер meteoblue Packages API.
class MeteoblueProvider implements WeatherProvider, WeatherPointLimit {
  MeteoblueProvider({
    required this._apiKeyProvider,
    http.Client? client,
    DateTime Function()? now,
    this.baseUrl = 'https://my.meteoblue.com/packages',
    this.maxPoints = meteoblueDefaultPointLimit,
    this.concurrency = 3,
    this.timeout = const Duration(seconds: 25),
    this.totalBudget = const Duration(seconds: 45),
    this.quotaSink,
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  final Future<String?> Function() _apiKeyProvider;
  final http.Client _client;
  final DateTime Function() _now;
  final String baseUrl;

  /// Сколько точек запрашивать. Каждая точка — отдельный вызов API.
  final int maxPoints;

  @override
  int get pointLimit => maxPoints;

  /// Сколько запросов выполнять параллельно. Лимит сервиса — 500 вызовов
  /// в минуту, поэтому трёх достаточно.
  final int concurrency;
  final Duration timeout;
  final Duration totalBudget;

  /// Куда складывать фактически списанные кредиты из заголовка
  /// `MB-Credits-Accounted`.
  final WeatherQuotaSink? quotaSink;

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

    final sorted = [...queries]
      ..sort((a, b) => a.point.distanceM.compareTo(b.point.distanceM));
    final earliest = sorted
        .map((query) => query.timeUtc)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final latest = sorted
        .map((query) => query.timeUtc)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    final now = _now().toUtc();
    if (earliest.isBefore(now.subtract(const Duration(days: 1)))) {
      throw const WeatherException(
        'meteoblue не даёт историческую погоду на бесплатном тарифе',
      );
    }
    if (beyondForecastWindow(
      earliest,
      now: now,
      horizonDays: meteoblueForecastHorizonDays,
    )) {
      throw const WeatherException('meteoblue: прогноз только на 7 дней');
    }

    final key = await _apiKeyOrThrow();
    final fetchQueries = _thin(sorted);
    final forecastDays = _forecastDays(now: now, latest: latest);
    final deadline = DateTime.now().add(totalBudget);

    // Один запрос на уникальную точку: трек может стоять на месте.
    final points = <String, WeatherSamplePoint>{};
    for (final query in fetchQueries) {
      points.putIfAbsent(_pointKey(query.point), () => query.point);
    }

    final series = <String, _MeteoblueSeries>{};
    final errors = <String, Object>{};
    final keys = points.keys.toList();
    var next = 0;

    Future<void> worker() async {
      while (true) {
        final index = next++;
        if (index >= keys.length) return;
        final remaining = deadline.difference(DateTime.now());
        if (remaining <= Duration.zero) return;
        final pointKey = keys[index];
        try {
          series[pointKey] = await _requestSeries(
            point: points[pointKey]!,
            key: key,
            forecastDays: forecastDays,
            budget: remaining,
          );
        } catch (error) {
          errors[pointKey] = error;
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < math.max(1, concurrency); i++) worker(),
    ]);

    final fetched = <WeatherSample>[];
    var missing = 0;
    for (final query in fetchQueries) {
      final pointSeries = series[_pointKey(query.point)];
      if (pointSeries == null) {
        missing++;
        continue;
      }
      final sample = _sample(query, pointSeries);
      if (sample == null) {
        missing++;
        continue;
      }
      fetched.add(sample);
    }

    if (fetched.isEmpty) {
      Object? error;
      for (final value in errors.values) {
        error = value;
        break;
      }
      if (error != null) throw error;
      throw const WeatherException(
        'meteoblue: на эту дату прогноза нет, '
        'бесплатный тариф даёт 7 дней',
      );
    }

    final samples = interpolateWeatherSamples(sorted, fetched);
    final warning = missing == 0 ? null : 'meteoblue: часть точек без прогноза';
    return WeatherFetchResult(
      samples: samples,
      mode: WeatherMode.forecast,
      hasWeatherBand: true,
      warning: warning,
    );
  }

  /// Проверяет ключ одним запросом `basic-day` (4000 кредитов).
  ///
  /// Возвращает фактическую стоимость, чтобы экран мог обновить счётчик.
  Future<int> validateKey({required double lat, required double lon}) async {
    final key = await _apiKeyOrThrow();
    final uri = _packagesUri(
      package: 'basic-day',
      lat: lat,
      lon: lon,
      key: key,
      forecastDays: 1,
      elevationM: null,
    );
    final response = await _get(uri, timeout);
    _ensureSuccess(response);
    final cost = _creditsFrom(response, fallback: 4000);
    await quotaSink?.add(cost);
    return cost;
  }

  WeatherSample? _sample(WeatherQuery query, _MeteoblueSeries series) {
    final index = _nearestIndex(series.times, query.timeUtc);
    if (index == null) return null;
    final point = query.point;
    final temp = _valueAt(series.temperatures, index);
    final precip = math.max(0.0, _valueAt(series.precipitation, index));
    final snowFractionRaw = _optionalAt(series.snowFraction, index);
    final snowFraction = snowFractionRaw == null
        ? (temp <= 1 ? 1.0 : 0.0)
        : snowFractionRaw.clamp(0.0, 1.0).toDouble();
    // 1 мм воды ≈ 7 мм свежего снега ≈ 0.7 см.
    final snowfallCm = precip * snowFraction * 0.7;
    final rain = temp > 0 ? precip * (1 - snowFraction) : 0.0;

    return WeatherSample(
      distanceM: point.distanceM,
      timeUtc: query.timeUtc,
      lat: point.lat,
      lon: point.lon,
      elevationM: point.elevationM,
      tempC: temp,
      apparentC: _valueAt(series.apparent, index),
      humidityPct: _valueAt(series.humidity, index),
      precipMm: precip,
      rainMm: rain,
      et0Mm: 0,
      windKmh: _valueAt(series.windKmh, index),
      snowfallCm: snowfallCm,
      snowDepthM: 0,
      soilMoistureTop: 0.3,
      soilMoistureDeep: 0.3,
      soilMoistureEff: 0.3,
      freezingLevelM: estimateFreezingLevelM(
        elevationM: point.elevationM,
        tempC: temp,
      ),
      mode: WeatherMode.forecast,
      windDirectionDeg: _optionalAt(series.windDirection, index),
      weatherCode: _wmoFromPictocode(
        _optionalAt(series.pictocode, index)?.round(),
      ),
      avgTemp5C: temp,
      frozenDays: 0,
    );
  }

  /// Прореживает точки, сохраняя старт и финиш.
  List<WeatherQuery> _thin(List<WeatherQuery> queries) {
    if (maxPoints <= 1) return [queries.first];
    if (queries.length <= maxPoints) return queries;
    final step = (queries.length - 1) / (maxPoints - 1);
    return [for (var i = 0; i < maxPoints; i++) queries[(i * step).round()]];
  }

  Future<_MeteoblueSeries> _requestSeries({
    required WeatherSamplePoint point,
    required String key,
    required int forecastDays,
    required Duration budget,
  }) async {
    final uri = _packagesUri(
      package: 'basic-1h',
      lat: point.lat,
      lon: point.lon,
      key: key,
      forecastDays: forecastDays,
      elevationM: point.elevationM,
    );
    final response = await _get(uri, budget);
    _ensureSuccess(response);
    await quotaSink?.add(
      _creditsFrom(response, fallback: meteoblueCreditsPerHourlyCall),
    );
    return _parseSeries(response.body);
  }

  Uri _packagesUri({
    required String package,
    required double lat,
    required double lon,
    required String key,
    required int forecastDays,
    required double? elevationM,
  }) {
    return Uri.parse('$baseUrl/$package').replace(
      queryParameters: {
        'apikey': key,
        'lat': lat.toStringAsFixed(5),
        'lon': lon.toStringAsFixed(5),
        if (elevationM != null) 'asl': elevationM.round().toString(),
        'tz': 'UTC',
        'timeformat': 'iso8601',
        'forecastDays': forecastDays.toString(),
        'temperatureUnit': 'C',
        'windSpeedUnit': 'km/h',
        'windDirectionUnit': 'degree',
        'precipitationUnit': 'metric',
        'format': 'json',
      },
    );
  }

  Future<http.Response> _get(Uri uri, Duration budget) {
    final effective = budget < timeout ? budget : timeout;
    return _client.get(uri).timeout(effective);
  }

  /// Сколько суток прогноза просить: от сегодняшних до времени прибытия.
  ///
  /// Не урезаем до семи: API сам вернёт столько суток, сколько у него есть,
  /// а фиксированный тариф от длины ответа не зависит. Иначе гонка ровно
  /// через семь дней теряла последние часы, хотя они ещё попадают в окно.
  int _forecastDays({required DateTime now, required DateTime latest}) {
    final today = DateTime.utc(now.year, now.month, now.day);
    final last = DateTime.utc(latest.year, latest.month, latest.day);
    return (last.difference(today).inDays + 1)
        .clamp(1, forecastHorizonDays)
        .toInt();
  }

  static _MeteoblueSeries _parseSeries(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const WeatherException('meteoblue вернул не JSON');
    }
    final hourly = decoded['data_1h'];
    if (hourly is! Map) {
      throw const WeatherException('В ответе meteoblue нет data_1h');
    }
    final rawTimes = hourly['time'];
    if (rawTimes is! List || rawTimes.isEmpty) {
      throw const WeatherException('В ответе meteoblue нет времени');
    }
    final times = <DateTime>[];
    for (final raw in rawTimes) {
      final parsed = raw is String ? DateTime.tryParse(raw)?.toUtc() : null;
      if (parsed != null) times.add(parsed);
    }
    if (times.isEmpty) {
      throw const WeatherException('meteoblue вернул неверное время');
    }
    return _MeteoblueSeries(
      times: times,
      temperatures: _numbers(hourly['temperature']),
      apparent: _numbers(hourly['felttemperature']),
      humidity: _numbers(hourly['relativehumidity']),
      precipitation: _numbers(hourly['precipitation']),
      snowFraction: _numbers(hourly['snowfraction']),
      windKmh: _numbers(hourly['windspeed']),
      windDirection: _numbers(hourly['winddirection']),
      pictocode: _numbers(hourly['pictocode']),
    );
  }

  static List<double?> _numbers(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final value in raw)
        value is num && value.isFinite ? value.toDouble() : null,
    ];
  }

  static double _valueAt(List<double?> values, int index) {
    final value = _optionalAt(values, index);
    return value ?? 0;
  }

  static double? _optionalAt(List<double?> values, int index) {
    if (values.isEmpty) return null;
    final value = values[math.min(index, values.length - 1)];
    return value;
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
    // Часовой ряд: дальше трёх часов значение уже не про эту точку.
    return bestDelta <= 3 * 3600 ? best : null;
  }

  /// Код WMO по почасовому pictocode meteoblue (1–35).
  static int? _wmoFromPictocode(int? code) {
    if (code == null) return null;
    return switch (code) {
      1 => 0,
      2 => 1,
      3 => 2,
      4 => 3,
      5 => 45,
      6 => 48,
      7 || 28 => 61,
      8 || 29 => 63,
      9 || 30 => 65,
      10 || 11 || 19 || 20 => 66,
      12 || 21 => 67,
      13 || 31 => 71,
      14 || 32 => 73,
      15 || 33 => 75,
      16 => 80,
      17 => 81,
      18 => 82,
      22 => 85,
      23 || 24 => 86,
      25 || 34 => 95,
      26 || 35 => 96,
      27 => 99,
      _ => null,
    };
  }

  Future<String> _apiKeyOrThrow() async {
    final key = (await _apiKeyProvider())?.trim();
    if (key == null || key.isEmpty) {
      throw const WeatherException('meteoblue: не задан API-ключ');
    }
    return key;
  }

  static void _ensureSuccess(http.Response response) {
    if (response.statusCode == 200) return;
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const WeatherException(
        'meteoblue: неверный API-ключ или нет доступа',
      );
    }
    if (response.statusCode == 429) {
      throw const WeatherException(
        'meteoblue: превышен лимит запросов или кредитов',
      );
    }
    final body = response.body.length > 160
        ? '${response.body.substring(0, 160)}…'
        : response.body;
    throw WeatherException('meteoblue вернул ${response.statusCode}: $body');
  }

  static int _creditsFrom(http.Response response, {required int fallback}) {
    final raw = response.headers['mb-credits-accounted'];
    final value = raw == null ? null : int.tryParse(raw.trim());
    return value != null && value > 0 ? value : fallback;
  }

  static String _pointKey(WeatherSamplePoint point) =>
      '${point.lat.toStringAsFixed(4)},'
      '${point.lon.toStringAsFixed(4)},'
      '${point.elevationM.round()}';
}

class _MeteoblueSeries {
  const _MeteoblueSeries({
    required this.times,
    required this.temperatures,
    required this.apparent,
    required this.humidity,
    required this.precipitation,
    required this.snowFraction,
    required this.windKmh,
    required this.windDirection,
    required this.pictocode,
  });

  final List<DateTime> times;
  final List<double?> temperatures;
  final List<double?> apparent;
  final List<double?> humidity;
  final List<double?> precipitation;
  final List<double?> snowFraction;
  final List<double?> windKmh;
  final List<double?> windDirection;
  final List<double?> pictocode;
}
