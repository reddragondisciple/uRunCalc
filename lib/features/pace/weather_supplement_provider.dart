/// Погодный провайдер, который дополняет основной источник Open-Meteo.
///
/// MET Norway (yr.no) и meteoblue не отдают глубину снега, влажность почвы,
/// ET0 и высоту нуля изотермы. Эти поля берутся из Open-Meteo, а температура,
/// «ощущается как», ветер и осадки остаются от выбранного источника.
///
/// Если основной источник не умеет историю, климатические нормы или просто
/// недоступен, запрос целиком уходит в Open-Meteo. Так выбор yr.no не ломает
/// расчёт старых забегов.
library;

import 'environment_data.dart';
import 'factor_profile.dart';
import 'weather_provider.dart';

class SupplementedWeatherProvider
    implements WeatherProvider, WeatherPointLimit {
  SupplementedWeatherProvider({
    required this.primary,
    required this.supplement,
    this.primaryLabel = 'MET Norway (yr.no)',
    this.supplementLabel = 'Open-Meteo',
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final WeatherProvider primary;
  final WeatherProvider supplement;
  final String primaryLabel;
  final String supplementLabel;
  final DateTime Function() _now;

  /// Лимит точек берём у основного источника: Open-Meteo бесплатный и
  /// принимает столько точек, сколько подготовил сервис.
  @override
  int? get pointLimit {
    final provider = primary;
    if (provider is WeatherPointLimit) {
      return (provider as WeatherPointLimit).pointLimit;
    }
    return null;
  }

  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    if (queries.isEmpty) {
      return primary.fetch(queries: queries, profile: profile);
    }

    final earliest = queries
        .map((query) => query.timeUtc)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final mode = _modeFor(earliest);

    // История и нормы — не сильная сторона прогнозных источников.
    if (mode != WeatherMode.forecast) {
      final result = await supplement.fetch(queries: queries, profile: profile);
      final actual = result.sourceLabel ?? supplementLabel;
      return _prefixed(
        result,
        '$primaryLabel не умеет историю и нормы, использован $actual',
        actual,
      );
    }

    WeatherFetchResult? primaryResult;
    Object? primaryError;
    try {
      primaryResult = await primary.fetch(queries: queries, profile: profile);
    } catch (error) {
      primaryError = error;
    }

    if (primaryResult == null || primaryResult.samples.isEmpty) {
      try {
        final result = await supplement.fetch(
          queries: queries,
          profile: profile,
        );
        final actual = result.sourceLabel ?? supplementLabel;
        return _prefixed(
          result,
          primaryError == null
              ? '$primaryLabel не вернул прогноз, использован $actual'
              : '$primaryLabel: ${_reason(primaryError)}, '
                    'использован $actual',
          actual,
        );
      } catch (fallbackError) {
        if (primaryError != null) {
          throw WeatherException(
            '$primaryLabel и $supplementLabel недоступны: '
            '$primaryError; $fallbackError',
          );
        }
        rethrow;
      }
    }

    WeatherFetchResult? supplementResult;
    Object? supplementError;
    try {
      supplementResult = await supplement.fetch(
        queries: queries,
        profile: profile,
      );
    } catch (error) {
      supplementError = error;
    }

    final samples = _merge(
      primaryResult.samples,
      supplementResult?.samples,
      queries,
    );
    return WeatherFetchResult(
      samples: samples,
      mode: primaryResult.mode,
      hasWeatherBand: primaryResult.hasWeatherBand,
      outlook: primaryResult.outlook ?? supplementResult?.outlook,
      warning: _warning(
        primaryResult.warning,
        supplementResult?.warning,
        supplementError,
      ),
      sourceLabel: primaryResult.sourceLabel ?? primaryLabel,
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

  static List<WeatherSample> _merge(
    List<WeatherSample> primary,
    List<WeatherSample>? supplement,
    List<WeatherQuery> queries,
  ) {
    if (supplement == null || supplement.isEmpty) return primary;
    final primaryByKey = {for (final sample in primary) _key(sample): sample};
    final supplementByKey = {
      for (final sample in supplement) _key(sample): sample,
    };
    final result = <WeatherSample>[];
    for (final query in queries) {
      final key = _queryKey(query);
      final primarySample = primaryByKey[key];
      final supplementSample =
          supplementByKey[key] ??
          _nearestByDistance(supplement, query.point.distanceM);
      if (primarySample == null && supplementSample == null) continue;
      if (primarySample == null) {
        result.add(supplementSample!);
        continue;
      }
      result.add(_mergeSample(primarySample, supplementSample));
    }
    return result;
  }

  static String _key(WeatherSample sample) =>
      '${sample.timeUtc.millisecondsSinceEpoch}:'
      '${sample.distanceM.toStringAsFixed(1)}';

  static String _queryKey(WeatherQuery query) =>
      '${query.timeUtc.millisecondsSinceEpoch}:'
      '${query.point.distanceM.toStringAsFixed(1)}';

  static WeatherSample? _nearestByDistance(
    List<WeatherSample> samples,
    double distanceM,
  ) {
    if (samples.isEmpty) return null;
    var best = samples.first;
    var bestDelta = (best.distanceM - distanceM).abs();
    for (final sample in samples) {
      final delta = (sample.distanceM - distanceM).abs();
      if (delta < bestDelta) {
        best = sample;
        bestDelta = delta;
      }
    }
    return best;
  }

  /// Оставляет у основного источника температуру, ветер и осадки, а снег,
  /// почву, ET0 и высоту нуля изотермы берёт из Open-Meteo.
  static WeatherSample _mergeSample(
    WeatherSample primary,
    WeatherSample? supplement,
  ) {
    if (supplement == null) return primary;
    return WeatherSample(
      distanceM: primary.distanceM,
      timeUtc: primary.timeUtc,
      lat: primary.lat,
      lon: primary.lon,
      elevationM: primary.elevationM,
      tempC: primary.tempC,
      apparentC: primary.apparentC,
      humidityPct: primary.humidityPct,
      precipMm: primary.precipMm,
      rainMm: primary.rainMm,
      et0Mm: supplement.et0Mm,
      windKmh: primary.windKmh,
      snowfallCm: supplement.snowfallCm,
      snowDepthM: supplement.snowDepthM,
      soilMoistureTop: supplement.soilMoistureTop,
      soilMoistureDeep: supplement.soilMoistureDeep,
      soilMoistureEff: supplement.soilMoistureEff,
      freezingLevelM: supplement.freezingLevelM ?? primary.freezingLevelM,
      mode: primary.mode,
      windDirectionDeg: primary.windDirectionDeg,
      weatherCode: primary.weatherCode ?? supplement.weatherCode,
      // У прогнозного источника нет истории за 5–7 дней: берём готовый
      // расчёт Open-Meteo, иначе зимняя логика болот осталась бы без данных.
      avgTemp5C: supplement.avgTemp5C,
      frozenDays: supplement.frozenDays,
      priorTmaxC: supplement.priorTmaxC,
      priorPrecipMm: supplement.priorPrecipMm,
    );
  }

  /// Убирает повтор названия источника из текста ошибки.
  String _reason(Object error) {
    final text = '$error'.replaceAll('\n', ' ');
    final prefix = '$primaryLabel: ';
    return text.startsWith(prefix) ? text.substring(prefix.length) : text;
  }

  static String? _warning(
    String? primary,
    String? supplement,
    Object? supplementError,
  ) {
    final parts = <String>[];
    if (primary != null) parts.add(primary);
    if (supplementError != null) {
      parts.add(
        'Open-Meteo: снег и влажность почвы недоступны '
        '($supplementError)',
      );
    } else if (supplement != null) {
      parts.add(supplement);
    }
    return parts.isEmpty ? null : parts.toSet().join('; ');
  }

  static WeatherFetchResult _prefixed(
    WeatherFetchResult result,
    String prefix,
    String sourceLabel,
  ) {
    return WeatherFetchResult(
      samples: result.samples,
      mode: result.mode,
      hasWeatherBand: result.hasWeatherBand,
      outlook: result.outlook,
      warning: result.warning == null ? prefix : '$prefix: ${result.warning}',
      sourceLabel: result.sourceLabel ?? sourceLabel,
    );
  }
}
