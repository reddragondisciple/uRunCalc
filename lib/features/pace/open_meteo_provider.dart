/// Провайдер Open-Meteo: прогноз, архив и климатические нормы.
///
/// Сеть изолирована за `WeatherProvider`, чтобы подставить прокси или кэш
/// без изменения расчёта (docs/environment-conditions.md §5.1).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'environment_data.dart';
import 'environment_factors.dart';
import 'environment_sampling.dart';
import 'factor_profile.dart';
import 'weather_core.dart';
import 'weather_summary.dart';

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

  Future<WeatherChunk> _fetchChunk({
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

  WeatherChunk _parseChunk({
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
    return WeatherChunk(samples: result, outlook: outlook);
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
    final priorTmax = mode == WeatherMode.normals
        ? 0.0
        : _maxBefore(temps, index, 48);
    final priorPrecip = mode == WeatherMode.normals
        ? 0.0
        : _sumBefore(_list(hourly['precipitation']), index, 48);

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
      priorTmaxC: priorTmax,
      priorPrecipMm: priorPrecip,
    );
  }

  /// Максимум за [hours] часов до [endIndex], не включая текущий час.
  static double _maxBefore(List<dynamic> values, int endIndex, int hours) {
    if (values.isEmpty || endIndex <= 0) return 0;
    final from = math.max(0, endIndex - hours);
    var max = double.negativeInfinity;
    for (var i = from; i < endIndex; i++) {
      final value = _valueAt(values, i);
      if (value > max) max = value;
    }
    return max.isFinite ? max : 0;
  }

  /// Сумма за [hours] часов до [endIndex], не включая текущий час.
  static double _sumBefore(List<dynamic> values, int endIndex, int hours) {
    if (values.isEmpty || endIndex <= 0) return 0;
    final from = math.max(0, endIndex - hours);
    var sum = 0.0;
    for (var i = from; i < endIndex; i++) {
      sum += _valueAt(values, i);
    }
    return sum;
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
