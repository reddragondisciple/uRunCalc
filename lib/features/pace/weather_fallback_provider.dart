/// Погодный провайдер с резервным источником.
///
/// По умолчанию основной источник — Open-Meteo. Если он недоступен и речь идёт
/// об исторической погоде или климатических нормах, пробуем NASA POWER.
/// Прогноз намеренно не подменяем: «завтра» должно оставаться прогнозом,
/// а не климатологией.
///
/// Эту же обёртку использует Visual Crossing: для него резервом служит
/// Open-Meteo, поэтому [fallbackForForecast] включается явно.
library;

import 'environment_data.dart';
import 'factor_profile.dart';
import 'weather_provider.dart';

class FallbackWeatherProvider implements WeatherProvider, WeatherPointLimit {
  FallbackWeatherProvider({
    required this.primary,
    required this.fallback,
    this.primaryLabel = 'Open-Meteo',
    this.fallbackLabel = 'NASA POWER',
    this.fallbackForForecast = false,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final WeatherProvider primary;
  final WeatherProvider fallback;
  final String primaryLabel;
  final String fallbackLabel;

  /// Подменять ли прогноз резервом. NASA POWER прогноза не отдаёт, поэтому
  /// для связки Open-Meteo → NASA POWER это выключено.
  final bool fallbackForForecast;
  final DateTime Function() _now;

  /// Лимит берём у основного источника: резерв нужен только при ошибке,
  /// и тогда ограничение уже не про его тариф.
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

    WeatherFetchResult? primaryResult;
    Object? primaryError;
    try {
      primaryResult = await primary.fetch(queries: queries, profile: profile);
    } catch (error) {
      primaryError = error;
    }

    if (mode == WeatherMode.forecast && !fallbackForForecast) {
      if (primaryError != null) throw primaryError;
      return _withSourceLabel(primaryResult!, primaryLabel);
    }
    // Основной источник ответил непустыми данными — резерв не нужен.
    if (primaryResult != null && primaryResult.samples.isNotEmpty) {
      return _withSourceLabel(primaryResult, primaryLabel);
    }

    try {
      final result = await fallback.fetch(queries: queries, profile: profile);
      final actual = result.sourceLabel ?? fallbackLabel;
      final prefix = primaryError == null
          ? '$primaryLabel не вернул данные, использован $actual'
          : '$primaryLabel недоступен, использован $actual';
      return WeatherFetchResult(
        samples: result.samples,
        mode: result.mode,
        hasWeatherBand: result.hasWeatherBand,
        outlook: result.outlook,
        warning: result.warning == null ? prefix : '$prefix: ${result.warning}',
        sourceLabel: actual,
      );
    } catch (fallbackError) {
      if (primaryError != null) {
        throw WeatherException(
          '$primaryLabel и $fallbackLabel недоступны: '
          '$primaryError; $fallbackError',
        );
      }
      throw WeatherException('$fallbackLabel недоступен: $fallbackError');
    }
  }

  /// Помечает результат источником, который его действительно отдал.
  static WeatherFetchResult _withSourceLabel(
    WeatherFetchResult result,
    String label,
  ) {
    if (result.sourceLabel != null) return result;
    return WeatherFetchResult(
      samples: result.samples,
      mode: result.mode,
      hasWeatherBand: result.hasWeatherBand,
      outlook: result.outlook,
      warning: result.warning,
      sourceLabel: label,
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
}
