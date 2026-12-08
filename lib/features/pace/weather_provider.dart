/// Провайдер погоды: Open-Meteo forecast / archive / normals.
///
/// Сеть изолирована за [WeatherProvider], чтобы позже подставить прокси или
/// кэш без изменения расчёта (docs/environment-conditions.md §5.1).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'environment_data.dart';
import 'environment_factors.dart';
import 'environment_sampling.dart';
import 'factor_profile.dart';
import 'weather_summary.dart';

/// Горизонт прогноза Open-Meteo в днях. Дальше отдаём климатические нормы.
const int forecastHorizonDays = 16;

/// Горизонт прогноза Visual Crossing. У сервиса 15 дней модельного прогноза;
/// дальше доступен статистический прогноз.
const int visualCrossingForecastHorizonDays = 15;

/// Дата [date] дальше окна прогноза?
///
/// Сравниваются календарные дни, а не точное время: прогноз задаётся датой,
/// поэтому «через 16 дней и 20 часов» — это уже 17-е сутки без прогноза.
bool beyondForecastWindow(
  DateTime date, {
  DateTime? now,
  int horizonDays = forecastHorizonDays,
}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(date.year, date.month, date.day);
  return day.difference(today).inDays > horizonDays;
}

/// Куда складывать израсходованные записи API. Реализация живёт отдельно от
/// провайдера, чтобы чистый сетевой модуль не зависел от `SharedPreferences`.
abstract class WeatherQuotaSink {
  Future<void> add(int records);
}

/// Провайдер, который тарифицирует каждую точку и потому ограничивает их
/// число в одном запросе.
///
/// Нужен сервису окружения: погода запрашивается двумя пакетами (сразу после
/// трека и после OSM), но суммарно точек должно остаться не больше лимита.
abstract interface class WeatherPointLimit {
  /// Максимум точек в одном запросе; `null` — без ограничения.
  int? get pointLimit;
}

/// Запрос погоды для одной точки трека.
class WeatherQuery {
  const WeatherQuery({required this.point, required this.timeUtc});

  final WeatherSamplePoint point;
  final DateTime timeUtc;
}

/// Результат запроса погоды.
class WeatherFetchResult {
  const WeatherFetchResult({
    required this.samples,
    required this.mode,
    required this.hasWeatherBand,
    this.outlook,
    this.warning,
  });

  final List<WeatherSample> samples;
  final WeatherMode mode;

  /// `false` — только нормы, погодную полосу не рисуем.
  final bool hasWeatherBand;

  /// Подробности вокруг старта из того же ответа. `null` — данных нет.
  final WeatherOutlook? outlook;
  final String? warning;
}

/// Контракт провайдера погоды.
abstract class WeatherProvider {
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  });
}

/// Open-Meteo: бесплатный для некоммерческого использования.
class OpenMeteoProvider implements WeatherProvider {
  OpenMeteoProvider({
    http.Client? client,
    DateTime Function()? now,
    DateTime Function(DateTime utc)? toLocal,
    this.forecastUrl = 'https://api.open-meteo.com/v1/forecast',
    this.archiveUrl = 'https://archive-api.open-meteo.com/v1/archive',
    this.chunkSize = 20,
    this.timeout = const Duration(seconds: 25),
    this.totalBudget = const Duration(seconds: 45),
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now,
       _toLocal = toLocal ?? _defaultLocalTime;

  final http.Client _client;
  final DateTime Function() _now;
  final DateTime Function(DateTime utc) _toLocal;
  final String forecastUrl;
  final String archiveUrl;
  final int chunkSize;

  static DateTime _defaultLocalTime(DateTime utc) => utc.toLocal();

  /// Таймаут одного запроса: без него при «зависшей» сети экран бесконечно
  /// показывает «считаем покрытие и погоду».
  final Duration timeout;

  /// Общий лимит на все чанки. Если часть точек успела загрузиться,
  /// возвращаем её с предупреждением, а не теряем весь прогноз.
  final Duration totalBudget;

  static const List<String> _commonHourlyVariables = [
    'temperature_2m',
    'apparent_temperature',
    'relative_humidity_2m',
    'precipitation',
    'rain',
    'snowfall',
    'wind_speed_10m',
    'snow_depth',
    'et0_fao_evapotranspiration',
    'freezing_level_height',
    'wind_direction_10m',
    'weather_code',
  ];

  /// Слои влажности почвы в прогнозе — 0–10 и 10–40 см.
  ///
  /// Имена `soil_moisture_0_to_7cm`/`7_to_28cm` относятся к ERA5-Land и
  /// работают только в архиве: прогнозный endpoint отвечает на них 400.
  static final String _forecastHourlyVariables = [
    ..._commonHourlyVariables,
    'soil_moisture_0_to_10cm',
    'soil_moisture_10_to_40cm',
  ].join(',');

  /// Слои влажности почвы в архиве (ERA5-Land) — 0–7 и 7–28 см.
  static final String _archiveHourlyVariables = [
    ..._commonHourlyVariables,
    'soil_moisture_0_to_7cm',
    'soil_moisture_7_to_28cm',
  ].join(',');

  /// Архив без `weather_code`: набор для повторного запроса, если модель
  /// архива не знает этот код. Символы в этом случае не рисуются.
  static final String _archiveHourlyWithoutCode = [
    ..._commonHourlyVariables.where((name) => name != 'weather_code'),
    'soil_moisture_0_to_7cm',
    'soil_moisture_7_to_28cm',
  ].join(',');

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
        .map((q) => q.timeUtc)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final latest = queries
        .map((q) => q.timeUtc)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    final mode = _modeFor(earliest);

    final samples = <WeatherSample>[];
    WeatherOutlook? outlook;
    String? budgetWarning;
    final deadline = DateTime.now().add(totalBudget);
    for (var from = 0; from < queries.length; from += chunkSize) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        budgetWarning = samples.isEmpty
            ? 'Погода недоступна: превышен лимит времени'
            : 'Погода: часть точек без прогноза (лимит времени)';
        break;
      }
      final chunk = queries.sublist(
        from,
        math.min(from + chunkSize, queries.length),
      );
      try {
        final chunkResult = await _fetchChunk(
          chunk: chunk,
          mode: mode,
          earliest: earliest,
          latest: latest,
          profile: profile,
        ).timeout(remaining);
        samples.addAll(chunkResult.samples);
        outlook ??= chunkResult.outlook;
      } catch (error) {
        // Первый чанк не загрузился — ошибка сети, пусть сервис поставит
        // множитель 1.00. Если что-то уже есть, отдаём частичный прогноз.
        if (samples.isEmpty) rethrow;
        budgetWarning = 'Погода: часть точек без прогноза';
        break;
      }
    }

    return WeatherFetchResult(
      samples: samples,
      mode: mode,
      hasWeatherBand: mode != WeatherMode.normals,
      outlook: outlook,
      warning:
          budgetWarning ??
          switch (mode) {
            WeatherMode.normals => 'Прогноза нет: показаны климатические нормы',
            WeatherMode.historical => 'Историческая погода из архива',
            WeatherMode.forecast => null,
          },
    );
  }

  WeatherMode _modeFor(DateTime startUtc) {
    final now = _now().toUtc();
    if (startUtc.isBefore(now.subtract(const Duration(days: 1)))) {
      return WeatherMode.historical;
    }
    if (beyondForecastWindow(startUtc, now: now)) {
      return WeatherMode.normals;
    }
    return WeatherMode.forecast;
  }

  Future<_WeatherChunk> _fetchChunk({
    required List<WeatherQuery> chunk,
    required WeatherMode mode,
    required DateTime earliest,
    required DateTime latest,
    required FactorProfile profile,
  }) async {
    // Для норм сдвигаем даты на год назад: архив не знает будущее.
    final shiftYears = mode == WeatherMode.normals ? 1 : 0;
    // Четыре полных календарных дня до старта: запас в сутки нужен из-за
    // локального времени и часового пояса.
    var from = earliest.subtract(const Duration(days: 5));
    var to = latest.add(const Duration(days: 2));

    // Прогнозный endpoint отдаёт сегодня и ещё 15 суток. Забег может
    // начинаться внутри окна, а заканчиваться уже за ним: обрезаем конец,
    // иначе Open-Meteo вернёт 400 и пропадёт весь прогноз.
    if (mode == WeatherMode.forecast) {
      final now = _now().toUtc();
      final lastForecastDay = DateTime.utc(
        now.year,
        now.month,
        now.day,
      ).add(const Duration(days: forecastHorizonDays - 1));
      if (to.isAfter(lastForecastDay)) to = lastForecastDay;
    }
    from = _shiftYears(from, shiftYears);
    to = _shiftYears(to, shiftYears);
    if (to.isBefore(from)) to = from;

    final url = mode == WeatherMode.forecast ? forecastUrl : archiveUrl;
    final hourly = mode == WeatherMode.forecast
        ? _forecastHourlyVariables
        : _archiveHourlyVariables;
    final uri = Uri.parse(url).replace(
      queryParameters: {
        'latitude': chunk.map((q) => q.point.lat.toStringAsFixed(5)).join(','),
        'longitude': chunk.map((q) => q.point.lon.toStringAsFixed(5)).join(','),
        'elevation': chunk
            .map((q) => q.point.elevationM.round().toString())
            .join(','),
        'start_date': _date(from),
        'end_date': _date(to),
        'hourly': hourly,
        'timezone': 'UTC',
        'wind_speed_unit': 'kmh',
      },
    );

    final response = await _get(uri);
    if (response.statusCode == 200) {
      return _parseChunk(
        responseBody: response.body,
        chunk: chunk,
        mode: mode,
        profile: profile,
      );
    }

    // Некоторые прогнозные модели не знают конкретный слой влажности почвы.
    // Повторяем без слоёв: влажность посчитается по осадкам, а остальная
    // погода не пропадёт.
    if (response.statusCode == 400 && mode == WeatherMode.forecast) {
      final retryUri = uri.replace(
        queryParameters: {
          ...uri.queryParameters,
          'hourly': _commonHourlyVariables.join(','),
        },
      );
      final retry = await _get(retryUri);
      if (retry.statusCode == 200) {
        return _parseChunk(
          responseBody: retry.body,
          chunk: chunk,
          mode: mode,
          profile: profile,
        );
      }
      throw WeatherException(
        'Open-Meteo вернул ${retry.statusCode}: '
        '${_errorReason(retry.body)}',
      );
    }

    // Архив может не знать `weather_code`: повторяем без него, чтобы не
    // потерять всю историческую погоду из-за одного поля.
    if (response.statusCode == 400 && mode != WeatherMode.forecast) {
      final retryUri = uri.replace(
        queryParameters: {
          ...uri.queryParameters,
          'hourly': _archiveHourlyWithoutCode,
        },
      );
      final retry = await _get(retryUri);
      if (retry.statusCode == 200) {
        return _parseChunk(
          responseBody: retry.body,
          chunk: chunk,
          mode: mode,
          profile: profile,
        );
      }
    }

    throw WeatherException(
      'Open-Meteo вернул ${response.statusCode}: '
      '${_errorReason(response.body)}',
    );
  }

  Future<http.Response> _get(Uri uri) => _client.get(uri).timeout(timeout);

  _WeatherChunk _parseChunk({
    required String responseBody,
    required List<WeatherQuery> chunk,
    required WeatherMode mode,
    required FactorProfile profile,
  }) {
    final decoded = jsonDecode(responseBody);
    final items = decoded is List ? decoded : [decoded];
    if (items.length < chunk.length) {
      throw const WeatherException('Open-Meteo вернул меньше точек, чем нужно');
    }

    final result = <WeatherSample>[];
    for (var i = 0; i < chunk.length; i++) {
      final item = items[i];
      if (item is! Map) continue;
      final query = chunk[i];
      // Время сэмпла — запрошенная дата гонки. В архив уходит дата,
      // сдвинутая на год назад, но пользователю показываем его год.
      result.add(
        _sampleFromJson(item, query.point, query.timeUtc, mode, profile),
      );
    }

    WeatherOutlook? outlook;
    if (chunk.isNotEmpty && items.first is Map && mode != WeatherMode.normals) {
      outlook = _outlookFromHourly(items.first, chunk.first);
    }
    return _WeatherChunk(samples: result, outlook: outlook);
  }

  /// Сводка вокруг старта из уже полученного часового ряда первой точки.
  WeatherOutlook? _outlookFromHourly(
    Map<dynamic, dynamic> item,
    WeatherQuery startQuery,
  ) {
    final hourly = item['hourly'];
    if (hourly is! Map) return null;
    final times = [for (final raw in _list(hourly['time'])) _parseUtc('$raw')];
    if (times.isEmpty) return null;
    List<num?> numbers(String key) => [
      for (final value in _list(hourly[key]))
        value is num && value.isFinite ? value : null,
    ];
    final soil = hourly['soil_moisture_0_to_10cm'] is List
        ? 'soil_moisture_0_to_10cm'
        : 'soil_moisture_0_to_7cm';
    return buildWeatherOutlook(
      startUtc: startQuery.timeUtc,
      timesUtc: times,
      temperatures: numbers('temperature_2m'),
      apparentTemperatures: numbers('apparent_temperature'),
      humidityPct: numbers('relative_humidity_2m'),
      precipitationMm: numbers('precipitation'),
      windKmh: numbers('wind_speed_10m'),
      windDirectionDeg: numbers('wind_direction_10m'),
      soilMoistureEff: numbers(soil),
      snowDepthM: numbers('snow_depth'),
      toLocal: _toLocal,
    );
  }

  WeatherSample _sampleFromJson(
    Map<dynamic, dynamic> item,
    WeatherSamplePoint point,
    DateTime timeUtc,
    WeatherMode mode,
    FactorProfile profile,
  ) {
    final hourly = item['hourly'];
    if (hourly is! Map) {
      throw const WeatherException('В ответе нет почасовых данных');
    }
    final times = _list(hourly['time']);
    if (times.isEmpty) {
      throw const WeatherException('В ответе нет времени');
    }
    final parsedTimes = [for (final raw in times) _parseUtc('$raw')];
    final index = _nearestHourIndex(parsedTimes, timeUtc);

    double value(String key) => _valueAt(hourly[key], index);
    int? codeAt(String key) {
      final values = _list(hourly[key]);
      if (index < 0 || index >= values.length) return null;
      final raw = values[index];
      return raw is num && raw.isFinite ? raw.round() : null;
    }

    double sum(String key, int hours) {
      final values = _list(hourly[key]);
      var total = 0.0;
      for (var i = math.max(0, index - hours); i < index; i++) {
        total += _valueAt(values, i);
      }
      return total;
    }

    final temp = value('temperature_2m');
    final rain12 = sum('rain', 12);
    final et012 = sum('et0_fao_evapotranspiration', 12);
    final rain72 = sum('rain', 72);
    final et072 = sum('et0_fao_evapotranspiration', 72);
    final net72 = rain72 - 0.6 * et072;
    final meltwater72 = _meltwater(hourly, index, temp);

    final smTopRaw = _soilSeries(
      hourly,
      archiveKey: 'soil_moisture_0_to_7cm',
      forecastKey: 'soil_moisture_0_to_10cm',
    );
    final smDeepRaw = _soilSeries(
      hourly,
      archiveKey: 'soil_moisture_7_to_28cm',
      forecastKey: 'soil_moisture_10_to_40cm',
    );
    final smTopList = _list(smTopRaw);
    final smDeepList = _list(smDeepRaw);
    final smTop = _valueAt(smTopRaw, index);
    final smDeep = _valueAt(smDeepRaw, index);
    final soilMissing =
        _isMissing(smTopList, index) || _isMissing(smDeepList, index);
    final fallbackSoil = fallbackSoilMoistureFromRain(rain72);
    final smEff = soilMissing
        ? fallbackSoil
        : soilMoistureEffective(
            smTop: smTop,
            smDeep: smDeep,
            rain12: rain12,
            et012: et012,
            net72: net72,
            meltwater72: meltwater72,
            profile: profile,
          );

    final temps = _list(hourly['temperature_2m']);
    final avgTemp5 = _average(temps, index, 120);
    final frozenDays = _frozenDays(temps, index, 168);

    final freezingRaw = _list(hourly['freezing_level_height']);
    final freezingValue = _valueAt(freezingRaw, index);
    final freezingLevel = _isMissing(freezingRaw, index)
        ? estimateFreezingLevelM(elevationM: point.elevationM, tempC: temp)
        : freezingValue;

    return WeatherSample(
      distanceM: point.distanceM,
      timeUtc: timeUtc,
      lat: point.lat,
      lon: point.lon,
      elevationM: point.elevationM,
      tempC: temp,
      apparentC: value('apparent_temperature'),
      humidityPct: value('relative_humidity_2m'),
      precipMm: value('precipitation'),
      rainMm: value('rain'),
      et0Mm: value('et0_fao_evapotranspiration'),
      windKmh: value('wind_speed_10m'),
      snowfallCm: value('snowfall'),
      snowDepthM: value('snow_depth'),
      soilMoistureTop: smTop,
      soilMoistureDeep: smDeep,
      soilMoistureEff: smEff,
      freezingLevelM: freezingLevel,
      mode: mode,
      windDirectionDeg: value('wind_direction_10m'),
      weatherCode: codeAt('weather_code'),
      avgTemp5C: avgTemp5,
      frozenDays: frozenDays,
    );
  }

  static double _average(List<dynamic> values, int endIndex, int hours) {
    if (values.isEmpty) return 0;
    final from = math.max(0, endIndex - hours);
    var sum = 0.0;
    var count = 0;
    for (var i = from; i < endIndex && i < values.length; i++) {
      final value = values[i];
      if (value is num && value.isFinite) {
        sum += value;
        count++;
      }
    }
    return count == 0 ? 0 : sum / count;
  }

  /// Сколько суток из последних [hours] имели среднюю температуру ≤ −10 °C.
  static int _frozenDays(List<dynamic> temps, int endIndex, int hours) {
    if (temps.isEmpty) return 0;
    final from = math.max(0, endIndex - hours);
    var frozen = 0;
    for (var dayStart = from; dayStart < endIndex; dayStart += 24) {
      final dayEnd = math.min(dayStart + 24, endIndex);
      var sum = 0.0;
      var count = 0;
      for (var i = dayStart; i < dayEnd && i < temps.length; i++) {
        final value = temps[i];
        if (value is num && value.isFinite) {
          sum += value;
          count++;
        }
      }
      if (count > 0 && sum / count <= -10) frozen++;
    }
    return frozen;
  }

  /// Талая вода за 72 ч: падение глубины снега при плюсовой температуре.
  double _meltwater(HourlyMap hourly, int index, double tempC) {
    final depths = _list(hourly['snow_depth']);
    if (depths.isEmpty) return 0;
    var melt = 0.0;
    for (var i = math.max(1, index - 72); i <= index; i++) {
      final t = _valueAt(_list(hourly['temperature_2m']), i);
      if (t <= 0) continue;
      final before = _valueAt(depths, i - 1);
      final after = _valueAt(depths, i);
      final drop = before - after;
      if (drop > 0) melt += drop * 1000 * 0.3;
    }
    return melt;
  }

  static int _nearestHourIndex(List<DateTime> times, DateTime target) {
    var best = 0;
    var bestDelta = times[0].difference(target).inSeconds.abs();
    for (var i = 1; i < times.length; i++) {
      final delta = times[i].difference(target).inSeconds.abs();
      if (delta < bestDelta) {
        best = i;
        bestDelta = delta;
      }
    }
    return best;
  }

  static bool _isMissing(List<dynamic> values, int index) {
    if (values.isEmpty) return true;
    final value = values[math.min(index, values.length - 1)];
    return value == null;
  }

  static double _valueAt(dynamic raw, int index) {
    final values = _list(raw);
    if (values.isEmpty) return 0;
    final value = values[math.min(index, values.length - 1)];
    if (value is num && value.isFinite) return value.toDouble();
    return 0;
  }

  static List<dynamic> _list(dynamic raw) => raw is List ? raw : const [];

  /// Ряд влажности почвы: архив отдаёт слои 0–7/7–28 см, прогноз — 0–10/10–40.
  static dynamic _soilSeries(
    HourlyMap hourly, {
    required String archiveKey,
    required String forecastKey,
  }) {
    final archived = hourly[archiveKey];
    if (archived is List && archived.isNotEmpty) return archived;
    return hourly[forecastKey];
  }

  /// Причина ошибки из JSON Open-Meteo: поле `reason` короче и понятнее тела.
  static String _errorReason(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['reason'] is String) {
        return decoded['reason'] as String;
      }
    } on FormatException {
      // Не JSON — покажем тело как есть.
    }
    return body;
  }

  static DateTime _shiftYears(DateTime time, int years) {
    if (years == 0) return time;
    final year = time.year - years;
    final day = math.min(time.day, _daysInMonth(year, time.month));
    return DateTime.utc(
      year,
      time.month,
      day,
      time.hour,
      time.minute,
      time.second,
    );
  }

  static int _daysInMonth(int year, int month) {
    return DateTime.utc(year, month + 1, 0).day;
  }

  static String _date(DateTime time) {
    final month = time.month.toString().padLeft(2, '0');
    final day = time.day.toString().padLeft(2, '0');
    return '${time.year}-$month-$day';
  }

  /// Open-Meteo с `timezone=UTC` отдаёт время без суффикса `Z`.
  static DateTime _parseUtc(String raw) {
    final hasZone = raw.endsWith('Z') || raw.contains('+');
    final parsed = DateTime.tryParse(hasZone ? raw : '${raw}Z');
    return (parsed ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true))
        .toUtc();
  }
}

/// Visual Crossing с экономией дневного лимита.
///
/// Бесплатный тариф даёт 1000 записей в сутки. Почасовой архив стоит 24
/// записи за сутки на точку, поэтому история запрашивается в два приёма:
/// суточные агрегаты за предыдущие дни (1 запись в сутки на точку) и ровно
/// один час прибытия (1 запись на точку). Прогноз на 15 дней стоит 1 запись
/// на точку целиком.
///
/// Точек берётся не больше [maxPoints]; остальные значения интерполируются
/// по расстоянию, чтобы полоса погоды на графике не распадалась.
class VisualCrossingProvider implements WeatherProvider, WeatherPointLimit {
  VisualCrossingProvider({
    required Future<String?> Function() apiKeyProvider,
    http.Client? client,
    DateTime Function()? now,
    DateTime Function(DateTime utc)? toLocal,
    this.baseUrl =
        'https://weather.visualcrossing.com/VisualCrossingWebServices/rest/services',
    this.maxPoints = 20,
    this.concurrency = 4,
    this.timeout = const Duration(seconds: 20),
    this.totalBudget = const Duration(seconds: 45),
    this.quotaSink,
  }) : _apiKeyProvider = apiKeyProvider,
       _client = client ?? http.Client(),
       _now = now ?? DateTime.now,
       _toLocal = toLocal ?? _defaultLocalTime;

  final Future<String?> Function() _apiKeyProvider;
  final http.Client _client;
  final DateTime Function() _now;
  final DateTime Function(DateTime utc) _toLocal;
  final String baseUrl;

  static DateTime _defaultLocalTime(DateTime utc) => utc.toLocal();

  /// Сколько точек запрашивать. Каждая точка истории — около 9 записей,
  /// поэтому 20 точек оставляют запас даже на длинные многодневные забеги.
  final int maxPoints;

  @override
  int get pointLimit => maxPoints;

  /// Сколько почасовых запросов выполнять параллельно.
  final int concurrency;
  final Duration timeout;
  final Duration totalBudget;
  final WeatherQuotaSink? quotaSink;

  /// Поля, которые реально нужны расчёту. Сельскохозяйственные элементы
  /// (`et0`, `soilmoisture*`) на бесплатном тарифе недоступны, поэтому
  /// влажность почвы оценивается по осадкам.
  static const String _hourlyElements =
      'datetime,datetimeEpoch,temp,feelslike,humidity,precip,snow,'
      'snowdepth,windspeed,winddir,preciptype,conditions';
  static const String _dailyElements =
      'datetime,datetimeEpoch,temp,tempmax,tempmin,feelslike,feelslikemax,'
      'feelslikemin,humidity,precip,snow,snowdepth,windspeed,winddir,'
      'preciptype,conditions';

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

    final sortedQueries = [...queries]
      ..sort((a, b) => a.point.distanceM.compareTo(b.point.distanceM));
    final earliest = sortedQueries
        .map((query) => query.timeUtc)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final latest = sortedQueries
        .map((query) => query.timeUtc)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    final mode = _modeFor(earliest);
    final key = await _apiKeyOrThrow();
    final fetchQueries = _thin(sortedQueries);
    final deadline = DateTime.now().add(totalBudget);

    final _WeatherChunk fetched;
    final warnings = <String>[];
    if (mode == WeatherMode.forecast) {
      fetched = await _fetchForecast(
        queries: fetchQueries,
        key: key,
        mode: mode,
        earliest: earliest,
        latest: latest,
        deadline: deadline,
        warnings: warnings,
      );
    } else {
      fetched = await _fetchHistory(
        queries: fetchQueries,
        key: key,
        mode: mode,
        earliest: earliest,
        latest: latest,
        deadline: deadline,
        warnings: warnings,
      );
    }

    final samples = fetched.samples.length == sortedQueries.length
        ? fetched.samples
        : interpolateWeatherSamples(sortedQueries, fetched.samples);
    final warning = _warning(mode, warnings);
    return WeatherFetchResult(
      samples: samples,
      mode: mode,
      hasWeatherBand: mode != WeatherMode.normals,
      outlook: fetched.outlook,
      warning: warning,
    );
  }

  /// Проверяет ключ одним запросом текущей погоды (1 запись).
  ///
  /// Возвращает фактическую стоимость, чтобы экран мог обновить счётчик.
  Future<int> validateKey({required double lat, required double lon}) async {
    final key = await _apiKeyOrThrow();
    final uri =
        Uri.parse(
          '$baseUrl/timeline/${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}',
        ).replace(
          queryParameters: {
            'key': key,
            'unitGroup': 'metric',
            'timezone': 'Z',
            'include': 'current',
            'elements': 'datetime,temp',
          },
        );
    final response = await _get(uri, timeout);
    _ensureSuccess(response);
    final cost = _queryCost(response, fallback: 1);
    await quotaSink?.add(cost);
    return cost;
  }

  WeatherMode _modeFor(DateTime startUtc) {
    final now = _now().toUtc();
    // Прогноз Visual Crossing содержит часы текущих суток, но не вчерашние.
    // Поэтому всё, что началось до сегодняшнего дня, честнее брать из архива.
    if (startUtc.isBefore(_startOfDay(now))) {
      return WeatherMode.historical;
    }
    if (beyondForecastWindow(
      startUtc,
      now: now,
      horizonDays: visualCrossingForecastHorizonDays,
    )) {
      return WeatherMode.normals;
    }
    return WeatherMode.forecast;
  }

  /// Прореживает точки, сохраняя старт и финиш. Остальные значения потом
  /// восстанавливаются интерполяцией.
  List<WeatherQuery> _thin(List<WeatherQuery> queries) {
    if (maxPoints <= 1) return [queries.first];
    if (queries.length <= maxPoints) return queries;
    final step = (queries.length - 1) / (maxPoints - 1);
    final result = <WeatherQuery>[];
    for (var i = 0; i < maxPoints; i++) {
      result.add(queries[(i * step).round()]);
    }
    return result;
  }

  Future<_WeatherChunk> _fetchForecast({
    required List<WeatherQuery> queries,
    required String key,
    required WeatherMode mode,
    required DateTime earliest,
    required DateTime latest,
    required DateTime deadline,
    required List<String> warnings,
  }) async {
    final now = _now().toUtc();
    final today = _startOfDay(now);
    // Бесплатный прогноз покрывает 15 суток вместе с сегодняшним днём.
    final lastForecastDay = today.add(
      const Duration(days: visualCrossingForecastHorizonDays - 1),
    );
    var start = _startOfDay(earliest).subtract(const Duration(days: 7));
    if (start.isBefore(today)) start = today;
    var end = _startOfDay(latest);
    if (end.isAfter(lastForecastDay)) end = lastForecastDay;
    if (end.isBefore(start)) end = start;
    final days = await _requestMulti(
      queries: queries,
      key: key,
      start: start,
      end: end,
      include: 'days,hours',
      elements: _dailyElements,
      deadline: deadline,
    );
    final samples = <WeatherSample>[];
    for (var i = 0; i < queries.length; i++) {
      final pointDays = i < days.length ? days[i] : const <_VcDay>[];
      final sample = _sampleFor(query: queries[i], days: pointDays, mode: mode);
      if (sample == null) {
        warnings.add('часть точек без прогноза');
        continue;
      }
      samples.add(sample);
    }
    if (samples.isEmpty) {
      throw const WeatherException('Visual Crossing не вернул прогноз');
    }
    final outlook = mode == WeatherMode.normals || days.isEmpty
        ? null
        : _outlookFromDays(days.first, queries.first, mode);
    return _WeatherChunk(samples: samples, outlook: outlook);
  }

  Future<_WeatherChunk> _fetchHistory({
    required List<WeatherQuery> queries,
    required String key,
    required WeatherMode mode,
    required DateTime earliest,
    required DateTime latest,
    required DateTime deadline,
    required List<String> warnings,
  }) async {
    final start = _startOfDay(earliest).subtract(const Duration(days: 7));
    final end = _startOfDay(latest);
    var daily = <List<_VcDay>>[];
    try {
      daily = await _requestMulti(
        queries: queries,
        key: key,
        start: start,
        end: end,
        include: mode == WeatherMode.normals ? 'days,statsfcst' : 'days',
        elements: _dailyElements,
        deadline: deadline,
      );
    } catch (error) {
      // Без предыстории погода всё равно полезна: влажность оценим по
      // нулевым осадкам, а среднюю температуру возьмём из часа прибытия.
      if (_isFatal(error)) rethrow;
      warnings.add('нет данных за предыдущие дни');
    }

    final hours = await _requestHours(
      queries: queries,
      key: key,
      mode: mode,
      deadline: deadline,
      warnings: warnings,
    );

    final samples = <WeatherSample>[];
    for (var i = 0; i < queries.length; i++) {
      final hour = i < hours.length ? hours[i] : null;
      final day = i < daily.length ? daily[i] : const <_VcDay>[];
      final sample = _sampleFor(
        query: queries[i],
        days: day,
        hour: hour,
        mode: mode,
      );
      if (sample == null) {
        warnings.add('часть точек без данных');
        continue;
      }
      // Суточное значение хуже точного часа, но лучше пропуска.
      if (hour == null) warnings.add('часть точек по суточным данным');
      samples.add(sample);
    }
    if (samples.isEmpty) {
      throw const WeatherException('Visual Crossing не вернул погоду');
    }
    final outlook = mode == WeatherMode.normals || daily.isEmpty
        ? null
        : _outlookFromDays(daily.first, queries.first, mode);
    return _WeatherChunk(samples: samples, outlook: outlook);
  }

  /// Почасовой запрос ровно на один час прибытия. Стоит 1 запись.
  Future<List<Map<dynamic, dynamic>?>> _requestHours({
    required List<WeatherQuery> queries,
    required String key,
    required WeatherMode mode,
    required DateTime deadline,
    required List<String> warnings,
  }) async {
    final result = List<Map<dynamic, dynamic>?>.filled(queries.length, null);
    // Точки на одном часе и в одном месте дают одинаковую погоду. Кэш
    // избавляет от повторных записей, когда трек топчется на месте.
    final shared = <String, Future<Map<dynamic, dynamic>?>>{};
    var next = 0;
    var timedOut = false;

    Future<void> worker() async {
      while (true) {
        final index = next++;
        if (index >= queries.length) return;
        final remaining = deadline.difference(DateTime.now());
        if (remaining <= Duration.zero) {
          timedOut = true;
          return;
        }
        final query = queries[index];
        final hour = _truncateToHour(query.timeUtc.toUtc());
        final cacheKey =
            '${query.point.lat.toStringAsFixed(4)},'
            '${query.point.lon.toStringAsFixed(4)}@'
            '${hour.millisecondsSinceEpoch ~/ 1000}';
        try {
          final future = shared.putIfAbsent(
            cacheKey,
            () => _requestHour(query: query, key: key, mode: mode),
          );
          result[index] = await future.timeout(remaining);
        } on WeatherException catch (error) {
          if (_isFatal(error)) rethrow;
          // Одна точка не ответила — её значение восстановит интерполяция.
        } on TimeoutException {
          timedOut = true;
        } catch (_) {
          // Сетевые ошибки по одной точке не должны терять весь прогноз.
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < math.max(1, concurrency); i++) worker(),
    ]);
    if (timedOut) warnings.add('часть точек без данных (лимит времени)');
    return result;
  }

  Future<Map<dynamic, dynamic>?> _requestHour({
    required WeatherQuery query,
    required String key,
    required WeatherMode mode,
  }) async {
    final start = _truncateToHour(query.timeUtc.toUtc());
    final end = start.add(const Duration(hours: 1));
    final uri = _timelineUri(
      lat: query.point.lat,
      lon: query.point.lon,
      start: _dateTime(start),
      end: _dateTime(end),
      key: key,
      include: mode == WeatherMode.normals ? 'hours,statsfcst' : 'hours',
      elements: _hourlyElements,
      extra: const {'options': 'useexacttimeinterval'},
    );
    final response = await _get(uri, timeout);
    _ensureSuccess(response);
    await quotaSink?.add(_queryCost(response, fallback: 1));
    final days = _parseDays(_decodeMap(response.body)['days']);
    for (final day in days) {
      if (day.hours.isNotEmpty) return day.hours.values.first;
    }
    return null;
  }

  /// Суточные данные для всех точек одним запросом.
  Future<List<List<_VcDay>>> _requestMulti({
    required List<WeatherQuery> queries,
    required String key,
    required DateTime start,
    required DateTime end,
    required String include,
    required String elements,
    required DateTime deadline,
  }) async {
    if (queries.length == 1) {
      return [
        await _requestDaily(
          query: queries.single,
          key: key,
          start: start,
          end: end,
          include: include,
          elements: elements,
        ),
      ];
    }

    try {
      return await _requestMultiChunk(
        queries: queries,
        key: key,
        start: start,
        end: end,
        include: include,
        elements: elements,
        deadline: deadline,
      );
    } catch (error) {
      if (_isFatal(error)) rethrow;
      // Дедлайн общий: дробить запрос уже бессмысленно.
      if (error is WeatherException &&
          error.message.contains('лимит времени')) {
        rethrow;
      }
      if (queries.length <= 1) rethrow;
      // Слишком длинный URL или ответ: делим точки пополам.
      final mid = queries.length ~/ 2;
      final left = await _requestMulti(
        queries: queries.sublist(0, mid),
        key: key,
        start: start,
        end: end,
        include: include,
        elements: elements,
        deadline: deadline,
      );
      final right = await _requestMulti(
        queries: queries.sublist(mid),
        key: key,
        start: start,
        end: end,
        include: include,
        elements: elements,
        deadline: deadline,
      );
      return [...left, ...right];
    }
  }

  Future<List<List<_VcDay>>> _requestMultiChunk({
    required List<WeatherQuery> queries,
    required String key,
    required DateTime start,
    required DateTime end,
    required String include,
    required String elements,
    required DateTime deadline,
  }) async {
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      throw const WeatherException('Visual Crossing: превышен лимит времени');
    }
    final uri = Uri.parse('$baseUrl/timelinemulti').replace(
      queryParameters: {
        'key': key,
        'locations': queries
            .map(
              (query) =>
                  '${query.point.lat.toStringAsFixed(5)},'
                  '${query.point.lon.toStringAsFixed(5)}',
            )
            .join('|'),
        'datestart': _date(start),
        'dateend': _date(end),
        'unitGroup': 'metric',
        'timezone': 'Z',
        'include': include,
        'elements': elements,
      },
    );
    final response = await _get(uri, remaining);
    _ensureSuccess(response);
    final decoded = _decodeMap(response.body);
    final locations = decoded['locations'];
    if (locations is! List || locations.length < queries.length) {
      throw const WeatherException(
        'Visual Crossing вернул меньше точек, чем нужно',
      );
    }
    final cost = _queryCost(
      response,
      fallback: queries.length * _daysBetween(start, end),
    );
    await quotaSink?.add(cost);
    return [
      for (var i = 0; i < queries.length; i++)
        _parseDays((locations[i] as Map)['days']),
    ];
  }

  Future<List<_VcDay>> _requestDaily({
    required WeatherQuery query,
    required String key,
    required DateTime start,
    required DateTime end,
    required String include,
    required String elements,
  }) async {
    final uri = _timelineUri(
      lat: query.point.lat,
      lon: query.point.lon,
      start: _date(start),
      end: _date(end),
      key: key,
      include: include,
      elements: elements,
    );
    final response = await _get(uri, timeout);
    _ensureSuccess(response);
    await quotaSink?.add(
      _queryCost(response, fallback: _daysBetween(start, end)),
    );
    return _parseDays(_decodeMap(response.body)['days']);
  }

  WeatherOutlook? _outlookFromDays(
    List<_VcDay> days,
    WeatherQuery startQuery,
    WeatherMode mode,
  ) {
    if (days.isEmpty || mode == WeatherMode.normals) return null;
    final startLocal = _toLocal(startQuery.timeUtc);
    final startDate = DateTime.utc(
      startLocal.year,
      startLocal.month,
      startLocal.day,
    );
    final nextDate = startDate.add(const Duration(days: 1));

    final previous =
        days.where((day) => day.dateUtc.isBefore(startDate)).toList()
          ..sort((a, b) => a.dateUtc.compareTo(b.dateUtc));
    final previousDays = <WeatherDaySummary>[];
    for (final day
        in previous.length <= 4
            ? previous
            : previous.sublist(previous.length - 4)) {
      final summary = _vcDailySummary(day.raw);
      if (summary == null) continue;
      previousDays.add(WeatherDaySummary(date: day.dateUtc, summary: summary));
    }

    WeatherPeriodSummary? startDay;
    WeatherPeriodSummary? startNight;
    final hourly = <Map<dynamic, dynamic>>[];
    for (final day in days) {
      for (final hour in day.hours.values) {
        hourly.add(hour);
      }
    }
    final dayHours = <Map<dynamic, dynamic>>[];
    final nightHours = <Map<dynamic, dynamic>>[];
    for (final hour in hourly) {
      final time = _vcHourTime(hour);
      if (time == null) continue;
      final local = _toLocal(time);
      final date = DateTime.utc(local.year, local.month, local.day);
      if (date == startDate) {
        if (local.hour >= 6 && local.hour < 18) {
          dayHours.add(hour);
        } else if (local.hour >= 18) {
          nightHours.add(hour);
        }
      } else if (date == nextDate && local.hour < 6) {
        nightHours.add(hour);
      }
    }
    if (dayHours.length >= 6) {
      startDay = _vcHourlySummary(dayHours);
    }
    if (nightHours.length >= 6) {
      startNight = _vcHourlySummary(nightHours);
    }

    final outlook = WeatherOutlook(
      previousDays: previousDays,
      startDay: startDay,
      startNight: startNight,
    );
    return outlook.isEmpty ? null : outlook;
  }

  static DateTime? _vcHourTime(Map<dynamic, dynamic> raw) {
    final epoch = raw['datetimeEpoch'];
    if (epoch is num && epoch.isFinite) {
      return DateTime.fromMillisecondsSinceEpoch(
        epoch.round() * 1000,
        isUtc: true,
      );
    }
    final text = raw['datetime'];
    if (text is! String) return null;
    return DateTime.tryParse(
      '${text.length >= 8 ? text : '${text.padLeft(5, '0')}:00'}Z',
    )?.toUtc();
  }

  static WeatherPeriodSummary? _vcDailySummary(Map<dynamic, dynamic> raw) {
    final tempMax = _num(raw['tempmax']) ?? _num(raw['temp']);
    final tempMin = _num(raw['tempmin']) ?? tempMax;
    if (tempMax == null || tempMin == null) return null;
    final apparentMax =
        _num(raw['feelslikemax']) ?? _num(raw['feelslike']) ?? tempMax;
    final apparentMin =
        _num(raw['feelslikemin']) ?? _num(raw['feelslike']) ?? tempMin;
    final precip = _num(raw['precip']);
    final snowDepth = _num(raw['snowdepth']);
    return WeatherPeriodSummary(
      tempMinC: tempMin,
      tempMaxC: tempMax,
      apparentMinC: apparentMin,
      apparentMaxC: apparentMax,
      humidityMinPct: _num(raw['humidity']),
      humidityMaxPct: _num(raw['humidity']),
      precipMm: precip,
      precipMaxMm: precip,
      windMaxKmh: _num(raw['windspeed']),
      windDirectionDeg: _num(raw['winddir']),
      snowDepthM: snowDepth == null ? null : snowDepth / 100,
    );
  }

  static WeatherPeriodSummary? _vcHourlySummary(
    List<Map<dynamic, dynamic>> hours,
  ) {
    final temps = <double>[];
    final apparent = <double>[];
    final humidity = <double>[];
    final precip = <double>[];
    final winds = <double>[];
    final snows = <double>[];
    double? maxWind;
    double? windDirection;
    for (final hour in hours) {
      final temp = _num(hour['temp']);
      if (temp != null) temps.add(temp);
      final feels = _num(hour['feelslike']);
      if (feels != null) apparent.add(feels);
      final moist = _num(hour['humidity']);
      if (moist != null) humidity.add(moist);
      final rain = _num(hour['precip']);
      if (rain != null) precip.add(rain);
      final wind = _num(hour['windspeed']);
      if (wind != null) {
        winds.add(wind);
        if (maxWind == null || wind > maxWind) {
          maxWind = wind;
          windDirection = _num(hour['winddir']);
        }
      }
      final depth = _num(hour['snowdepth']);
      if (depth != null) snows.add(depth / 100);
    }
    if (temps.isEmpty) return null;
    return WeatherPeriodSummary(
      tempMinC: temps.reduce(math.min),
      tempMaxC: temps.reduce(math.max),
      apparentMinC: apparent.isEmpty ? null : apparent.reduce(math.min),
      apparentMaxC: apparent.isEmpty ? null : apparent.reduce(math.max),
      humidityMinPct: humidity.isEmpty ? null : humidity.reduce(math.min),
      humidityMaxPct: humidity.isEmpty ? null : humidity.reduce(math.max),
      precipMm: precip.isEmpty
          ? null
          : precip.fold<double>(0.0, (sum, value) => sum + value),
      precipMaxMm: precip.isEmpty ? null : precip.reduce(math.max),
      windMaxKmh: maxWind,
      windDirectionDeg: windDirection,
      snowDepthM: snows.isEmpty ? null : snows.reduce(math.max),
    );
  }

  /// Код WMO по текстовым условиям Visual Crossing.
  static int? _vcWeatherCode(dynamic raw) {
    if (raw is! String) return null;
    final text = raw.toLowerCase();
    if (text.contains('thunder')) return 95;
    if (text.contains('snow')) return 71;
    if (text.contains('ice') || text.contains('freezing')) return 66;
    if (text.contains('drizzle')) return 51;
    if (text.contains('rain') || text.contains('shower')) return 61;
    if (text.contains('fog')) return 45;
    if (text.contains('overcast')) return 3;
    if (text.contains('cloud') || text.contains('partly')) return 2;
    if (text.contains('clear') || text.contains('sunny')) return 0;
    return null;
  }

  WeatherSample? _sampleFor({
    required WeatherQuery query,
    required List<_VcDay> days,
    WeatherMode mode = WeatherMode.historical,
    Map<dynamic, dynamic>? hour,
  }) {
    Map<dynamic, dynamic>? selected = hour;
    if (selected == null && days.isNotEmpty) {
      selected = _nearestHour(days, query.timeUtc.toUtc());
    }

    final point = query.point;
    final day = _dayOn(days, query.timeUtc);
    // Нет ни часа, ни суточного значения — точка вне ответа.
    if (selected == null && day == null) return null;
    final temp = _num(selected?['temp']) ?? _num(day?['temp']) ?? 0;
    final humidity =
        _num(selected?['humidity']) ?? _num(day?['humidity']) ?? 70;
    final precip = _num(selected?['precip']) ?? 0;
    final snow = _num(selected?['snow']) ?? 0;
    final snowDepthCm =
        _num(selected?['snowdepth']) ?? _num(day?['snowdepth']) ?? 0;
    final wind = _num(selected?['windspeed']) ?? 0;
    final windDirection = _num(selected?['winddir']) ?? _num(day?['winddir']);
    final apparent = _num(selected?['feelslike']) ?? temp;
    final types = _strings(
      selected?['preciptype'],
    ).map((type) => type.toLowerCase());
    final isSnow = types.any((type) => type.contains('snow'));
    final isRain = types.any(
      (type) => type.contains('rain') || type.contains('drizzle'),
    );
    // `precip` — жидкий эквивалент. Если тип осадков не указан, считаем
    // дождём только при положительной температуре.
    final rain = isSnow ? 0.0 : (isRain || temp > 0 ? precip : 0.0);

    final previous = _previousDays(days, query.timeUtc);
    final rain72 = previous
        .take(3)
        .fold(0.0, (sum, day) => sum + (_num(day['precip']) ?? 0));
    final temps = previous
        .take(5)
        .map((day) => _num(day['temp']))
        .whereType<double>()
        .toList();
    final avgTemp5 = temps.isEmpty
        ? temp
        : temps.reduce((a, b) => a + b) / temps.length;
    final frozenDays = previous
        .take(7)
        .where((day) => (_num(day['temp']) ?? 0) <= -10)
        .length;
    final soil = fallbackSoilMoistureFromRain(rain72);

    return WeatherSample(
      distanceM: point.distanceM,
      timeUtc: query.timeUtc,
      lat: point.lat,
      lon: point.lon,
      elevationM: point.elevationM,
      tempC: temp,
      apparentC: apparent,
      humidityPct: humidity,
      precipMm: precip,
      rainMm: rain,
      et0Mm: 0,
      windKmh: wind,
      snowfallCm: snow,
      snowDepthM: snowDepthCm / 100,
      soilMoistureTop: soil,
      soilMoistureDeep: soil,
      soilMoistureEff: soil,
      freezingLevelM: estimateFreezingLevelM(
        elevationM: point.elevationM,
        tempC: temp,
      ),
      mode: mode,
      windDirectionDeg: windDirection,
      weatherCode: _vcWeatherCode(
        selected?['conditions'] ?? day?['conditions'],
      ),
      avgTemp5C: avgTemp5,
      frozenDays: frozenDays,
    );
  }

  String? _warning(WeatherMode mode, List<String> warnings) {
    final base = switch (mode) {
      WeatherMode.forecast => null,
      WeatherMode.historical => 'Историческая погода Visual Crossing',
      WeatherMode.normals =>
        'Прогноза нет: статистический прогноз Visual Crossing',
    };
    final extra = warnings.toSet().join('; ');
    if (base == null) return extra.isEmpty ? null : 'Visual Crossing: $extra';
    return extra.isEmpty ? base : '$base: $extra';
  }

  Future<String> _apiKeyOrThrow() async {
    final key = (await _apiKeyProvider())?.trim();
    if (key == null || key.isEmpty) {
      throw const WeatherException('Visual Crossing: не задан API-ключ');
    }
    return key;
  }

  Uri _timelineUri({
    required double lat,
    required double lon,
    required String key,
    required String include,
    required String elements,
    String? start,
    String? end,
    Map<String, String> extra = const {},
  }) {
    final path =
        '$baseUrl/timeline/${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}'
        '${start == null ? '' : '/$start'}${end == null ? '' : '/$end'}';
    return Uri.parse(path).replace(
      queryParameters: {
        'key': key,
        'unitGroup': 'metric',
        'timezone': 'Z',
        'include': include,
        'elements': elements,
        ...extra,
      },
    );
  }

  Future<http.Response> _get(Uri uri, Duration budget) {
    final effective = budget < timeout ? budget : timeout;
    return _client.get(uri).timeout(effective);
  }

  static void _ensureSuccess(http.Response response) {
    if (response.statusCode == 200) return;
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const WeatherException(
        'Visual Crossing: неверный API-ключ или нет доступа',
      );
    }
    if (response.statusCode == 429) {
      throw const WeatherException(
        'Visual Crossing: превышен дневной лимит записей',
      );
    }
    final body = response.body.length > 160
        ? '${response.body.substring(0, 160)}…'
        : response.body;
    throw WeatherException(
      'Visual Crossing вернул ${response.statusCode}: $body',
    );
  }

  static bool _isFatal(Object error) {
    final text = error.toString().toLowerCase();
    return text.contains('ключ') ||
        text.contains('дневной лимит') ||
        text.contains('query limit');
  }

  static Map<dynamic, dynamic> _decodeMap(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const WeatherException('Visual Crossing вернул не JSON');
    }
    return decoded;
  }

  static int _queryCost(http.Response response, {required int fallback}) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final cost = decoded['queryCost'];
        if (cost is num && cost.isFinite && cost > 0) return cost.round();
      }
    } catch (_) {
      // Стоимость не критична: ниже вернём оценку.
    }
    return fallback;
  }

  static List<_VcDay> _parseDays(dynamic raw) {
    if (raw is! List) return const [];
    final result = <_VcDay>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final date = _dateFromJson(item);
      if (date == null) continue;
      final hours = <int, Map<dynamic, dynamic>>{};
      final rawHours = item['hours'];
      if (rawHours is List) {
        for (final hour in rawHours) {
          if (hour is! Map) continue;
          final epoch = _hourEpoch(hour, date);
          if (epoch != null) hours[epoch] = hour;
        }
      }
      result.add(_VcDay(raw: item, dateUtc: date, hours: hours));
    }
    result.sort((a, b) => a.dateUtc.compareTo(b.dateUtc));
    return result;
  }

  static DateTime? _dateFromJson(Map<dynamic, dynamic> raw) {
    final epoch = raw['datetimeEpoch'];
    if (epoch is num && epoch.isFinite) {
      final time = DateTime.fromMillisecondsSinceEpoch(
        epoch.round() * 1000,
        isUtc: true,
      );
      return DateTime.utc(time.year, time.month, time.day);
    }
    final text = raw['datetime'];
    if (text is String) {
      final parsed = DateTime.tryParse('${text}Z');
      if (parsed != null) {
        final utc = parsed.toUtc();
        return DateTime.utc(utc.year, utc.month, utc.day);
      }
    }
    return null;
  }

  static int? _hourEpoch(Map<dynamic, dynamic> raw, DateTime day) {
    final epoch = raw['datetimeEpoch'];
    if (epoch is num && epoch.isFinite) return epoch.round();
    final text = raw['datetime'];
    if (text is! String) return null;
    final parsed = DateTime.tryParse(
      '${_date(day)}T${text.length >= 8 ? text : '${text.padLeft(5, '0')}:00'}Z',
    );
    if (parsed == null) return null;
    return parsed.toUtc().millisecondsSinceEpoch ~/ 1000;
  }

  static Map<dynamic, dynamic>? _dayOn(List<_VcDay> days, DateTime timeUtc) {
    final target = DateTime.utc(timeUtc.year, timeUtc.month, timeUtc.day);
    for (final day in days) {
      if (day.dateUtc == target) return day.raw;
    }
    return null;
  }

  static List<Map<dynamic, dynamic>> _previousDays(
    List<_VcDay> days,
    DateTime timeUtc,
  ) {
    final target = DateTime.utc(timeUtc.year, timeUtc.month, timeUtc.day);
    final previous = days
        .where((day) => day.dateUtc.isBefore(target))
        .map((day) => day.raw)
        .toList();
    previous.sort(
      (a, b) =>
          (_dateFromJson(b) ?? target).compareTo(_dateFromJson(a) ?? target),
    );
    return previous;
  }

  static Map<dynamic, dynamic>? _nearestHour(
    List<_VcDay> days,
    DateTime timeUtc,
  ) {
    final target = _truncateToHour(timeUtc).millisecondsSinceEpoch ~/ 1000;
    Map<dynamic, dynamic>? best;
    var bestDelta = 1 << 40;
    for (final day in days) {
      for (final entry in day.hours.entries) {
        final delta = (entry.key - target).abs();
        if (delta < bestDelta) {
          bestDelta = delta;
          best = entry.value;
        }
      }
    }
    // Час должен быть рядом: иначе дневное значение честнее случайного.
    return bestDelta <= 2 * 3600 ? best : null;
  }

  static double? _num(dynamic value) =>
      value is num && value.isFinite ? value.toDouble() : null;

  static List<String> _strings(dynamic value) {
    if (value is String && value.isNotEmpty) return [value];
    if (value is List) {
      return [
        for (final item in value)
          if (item is String) item,
      ];
    }
    return const [];
  }

  static DateTime _startOfDay(DateTime time) {
    final utc = time.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day);
  }

  static DateTime _truncateToHour(DateTime time) {
    final utc = time.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day, utc.hour);
  }

  static int _daysBetween(DateTime start, DateTime end) {
    final from = _startOfDay(start);
    final to = _startOfDay(end);
    return math.max(1, to.difference(from).inDays + 1);
  }

  static String _date(DateTime time) {
    final utc = time.toUtc();
    final month = utc.month.toString().padLeft(2, '0');
    final day = utc.day.toString().padLeft(2, '0');
    return '${utc.year}-$month-$day';
  }

  static String _dateTime(DateTime time) {
    final utc = time.toUtc();
    final hour = utc.hour.toString().padLeft(2, '0');
    return '${_date(utc)}T$hour:00:00';
  }
}

/// Суточная запись Visual Crossing вместе с часами.
class _VcDay {
  const _VcDay({required this.raw, required this.dateUtc, required this.hours});

  final Map<dynamic, dynamic> raw;
  final DateTime dateUtc;
  final Map<int, Map<dynamic, dynamic>> hours;
}

/// Восстанавливает пропущенные точки по расстоянию.
///
/// Источники с тарификацией за точку (Visual Crossing, meteoblue) запрашивают
/// только несколько опорных точек. Остальные значения линейно достраиваются,
/// чтобы погодная полоса не распадалась на отдельные столбики.
List<WeatherSample> interpolateWeatherSamples(
  List<WeatherQuery> queries,
  List<WeatherSample> fetched,
) {
  if (fetched.isEmpty) return const [];
  final points = [...fetched]
    ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
  final result = <WeatherSample>[];
  for (final query in queries) {
    final distance = query.point.distanceM;
    result.add(_interpolatedWeatherSampleAt(points, query, distance));
  }
  return result;
}

WeatherSample _interpolatedWeatherSampleAt(
  List<WeatherSample> points,
  WeatherQuery query,
  double distance,
) {
  if (points.length == 1 || distance <= points.first.distanceM) {
    return copyWeatherSampleForQuery(points.first, query);
  }
  if (distance >= points.last.distanceM) {
    return copyWeatherSampleForQuery(points.last, query);
  }
  var lower = points.first;
  var upper = points.last;
  for (var i = 0; i < points.length - 1; i++) {
    if (distance >= points[i].distanceM &&
        distance <= points[i + 1].distanceM) {
      lower = points[i];
      upper = points[i + 1];
      break;
    }
  }
  final span = upper.distanceM - lower.distanceM;
  final t = span <= 0 ? 0.0 : (distance - lower.distanceM) / span;
  double lerp(double a, double b) => a + (b - a) * t;
  final freezingA = lower.freezingLevelM;
  final freezingB = upper.freezingLevelM;
  final freezing = freezingA == null || freezingB == null
      ? (t < 0.5 ? freezingA : freezingB)
      : lerp(freezingA, freezingB);

  return WeatherSample(
    distanceM: query.point.distanceM,
    timeUtc: query.timeUtc,
    lat: query.point.lat,
    lon: query.point.lon,
    elevationM: query.point.elevationM,
    tempC: lerp(lower.tempC, upper.tempC),
    apparentC: lerp(lower.apparentC, upper.apparentC),
    humidityPct: lerp(lower.humidityPct, upper.humidityPct),
    precipMm: lerp(lower.precipMm, upper.precipMm),
    rainMm: lerp(lower.rainMm, upper.rainMm),
    et0Mm: lerp(lower.et0Mm, upper.et0Mm),
    windKmh: lerp(lower.windKmh, upper.windKmh),
    snowfallCm: lerp(lower.snowfallCm, upper.snowfallCm),
    snowDepthM: lerp(lower.snowDepthM, upper.snowDepthM),
    soilMoistureTop: lerp(lower.soilMoistureTop, upper.soilMoistureTop),
    soilMoistureDeep: lerp(lower.soilMoistureDeep, upper.soilMoistureDeep),
    soilMoistureEff: lerp(lower.soilMoistureEff, upper.soilMoistureEff),
    freezingLevelM: freezing,
    mode: lower.mode,
    windDirectionDeg: t < 0.5 ? lower.windDirectionDeg : upper.windDirectionDeg,
    weatherCode: t < 0.5 ? lower.weatherCode : upper.weatherCode,
    avgTemp5C: lerp(lower.avgTemp5C, upper.avgTemp5C),
    frozenDays: lerp(
      lower.frozenDays.toDouble(),
      upper.frozenDays.toDouble(),
    ).round(),
  );
}

/// Копия сэмпла с координатами и временем запроса.
WeatherSample copyWeatherSampleForQuery(
  WeatherSample sample,
  WeatherQuery query,
) {
  return WeatherSample(
    distanceM: query.point.distanceM,
    timeUtc: query.timeUtc,
    lat: query.point.lat,
    lon: query.point.lon,
    elevationM: query.point.elevationM,
    tempC: sample.tempC,
    apparentC: sample.apparentC,
    humidityPct: sample.humidityPct,
    precipMm: sample.precipMm,
    rainMm: sample.rainMm,
    et0Mm: sample.et0Mm,
    windKmh: sample.windKmh,
    snowfallCm: sample.snowfallCm,
    snowDepthM: sample.snowDepthM,
    soilMoistureTop: sample.soilMoistureTop,
    soilMoistureDeep: sample.soilMoistureDeep,
    soilMoistureEff: sample.soilMoistureEff,
    freezingLevelM: sample.freezingLevelM,
    mode: sample.mode,
    windDirectionDeg: sample.windDirectionDeg,
    weatherCode: sample.weatherCode,
    avgTemp5C: sample.avgTemp5C,
    frozenDays: sample.frozenDays,
  );
}

/// Тип для читаемости `hourly` в разборе.
typedef HourlyMap = Map<dynamic, dynamic>;

class _WeatherChunk {
  const _WeatherChunk({required this.samples, this.outlook});

  final List<WeatherSample> samples;
  final WeatherOutlook? outlook;
}

/// Ошибка провайдера погоды.
class WeatherException implements Exception {
  const WeatherException(this.message);

  final String message;

  @override
  String toString() => message;
}
