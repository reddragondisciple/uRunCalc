/// Провайдер Visual Crossing: прогноз, история и климатические нормы.
///
/// Бесплатный тариф ограничен числом записей, поэтому провайдер прореживает
/// точки и интерполирует значения между ними.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'environment_data.dart';
import 'environment_factors.dart';
import 'factor_profile.dart';
import 'weather_core.dart';

class VisualCrossingProvider implements WeatherProvider, WeatherPointLimit {
  VisualCrossingProvider({
    required this._apiKeyProvider,
    http.Client? client,
    DateTime Function()? now,
    DateTime Function(DateTime utc)? toLocal,
    this.baseUrl = 'https://weather.visualcrossing.com/VisualCrossingWebServices/rest/services',
    this.maxPoints = 20,
    this.concurrency = 4,
    this.timeout = const Duration(seconds: 20),
    this.totalBudget = const Duration(seconds: 45),
    this.quotaSink,
  }) : _client = client ?? http.Client(),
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

    final WeatherChunk fetched;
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

  Future<WeatherChunk> _fetchForecast({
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
    return WeatherChunk(samples: samples, outlook: outlook);
  }

  Future<WeatherChunk> _fetchHistory({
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
    return WeatherChunk(samples: samples, outlook: outlook);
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
    final types = _strings(selected?['preciptype'])
        .map((type) => type.toLowerCase());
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
    result.add(interpolatedWeatherSampleAt(points, query, distance));
  }
  return result;
}
