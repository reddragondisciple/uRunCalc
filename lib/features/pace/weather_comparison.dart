/// Сравнение прогнозов источников для одной точки трека.
///
/// Модуль чистый: сеть спрятана за [WeatherProvider], поэтому таблицу можно
/// проверять тестами без HTTP. Сравнение ничего не меняет в плане и не
/// пишется в кэш окружения — это разовый запрос по кнопке.
library;

import 'environment_data.dart';
import 'environment_sampling.dart';
import 'factor_profile.dart';
import 'weather_provider.dart';

/// Колонка таблицы: источник и его ответ.
class WeatherComparisonColumn {
  const WeatherComparisonColumn({
    required this.source,
    this.sample,
    this.error,
  });

  final WeatherSource source;

  /// Погода источника. `null` — источник не ответил, причина в [error].
  final WeatherSample? sample;

  /// Текст ошибки от провайдера. `null` при наличии [sample].
  final String? error;

  bool get hasData => sample != null;
}

/// Сравнение всех источников для точки [point] на время [timeUtc].
class WeatherComparisonResult {
  const WeatherComparisonResult({
    required this.point,
    required this.timeUtc,
    required this.columns,
  });

  final WeatherSamplePoint point;
  final DateTime timeUtc;

  /// Колонки в порядке [WeatherSource.values]: Open-Meteo, Visual Crossing,
  /// MET Norway, meteoblue.
  final List<WeatherComparisonColumn> columns;

  bool get hasAnyData => columns.any((column) => column.hasData);
}

/// Источник данных для экрана сравнения. Тесты подставляют свою реализацию.
abstract interface class WeatherComparisonLoader {
  Future<WeatherComparisonResult> compare({
    required WeatherSamplePoint point,
    required DateTime timeUtc,
    required FactorProfile profile,
  });
}

/// Параллельно опрашивает подключённые источники.
class WeatherComparisonService implements WeatherComparisonLoader {
  WeatherComparisonService({
    required WeatherProvider openMeteo,
    WeatherProvider? visualCrossing,
    WeatherProvider? metNorway,
    WeatherProvider? meteoblue,
  }) : _providers = {
         WeatherSource.openMeteo: openMeteo,
         WeatherSource.visualCrossing: ?visualCrossing,
         WeatherSource.metNorway: ?metNorway,
         WeatherSource.meteoblue: ?meteoblue,
       };

  final Map<WeatherSource, WeatherProvider> _providers;

  @override
  Future<WeatherComparisonResult> compare({
    required WeatherSamplePoint point,
    required DateTime timeUtc,
    required FactorProfile profile,
  }) async {
    final columns = await Future.wait([
      for (final source in WeatherSource.values)
        _column(
          source: source,
          point: point,
          timeUtc: timeUtc,
          profile: profile,
        ),
    ]);
    return WeatherComparisonResult(
      point: point,
      timeUtc: timeUtc,
      columns: columns,
    );
  }

  Future<WeatherComparisonColumn> _column({
    required WeatherSource source,
    required WeatherSamplePoint point,
    required DateTime timeUtc,
    required FactorProfile profile,
  }) async {
    final provider = _providers[source];
    if (provider == null) {
      return WeatherComparisonColumn(source: source);
    }
    try {
      final result = await provider.fetch(
        queries: [WeatherQuery(point: point, timeUtc: timeUtc)],
        profile: profile,
      );
      if (result.samples.isEmpty) {
        return WeatherComparisonColumn(source: source, error: result.warning);
      }
      return WeatherComparisonColumn(
        source: source,
        sample: result.samples.first,
      );
    } catch (error) {
      return WeatherComparisonColumn(source: source, error: '$error');
    }
  }
}
