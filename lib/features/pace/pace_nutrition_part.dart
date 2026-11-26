part of 'pace_view.dart';

extension _PaceNutritionPart on _PaceViewState {
  /// Расчёт воды и питания текущей таблицы. Значения производные: в таблицу
  /// не сохраняются и пересчитываются после любой правки плана, дистанций,
  /// трека или погоды.
  NutritionResult get _nutritionResult {
    if (!_isUltra) return NutritionResult.empty(_columns);
    return NutritionCalculator.compute(
      settings: _nutritionSettings,
      planTimes: _planTimes,
      distances: _tableDistances,
      columns: _columns,
      conditions: _nutritionConditions(),
    );
  }

  List<NutritionSegmentConditions> _nutritionConditions() {
    final weather = _environmentData?.weather ?? const <WeatherSample>[];
    final elevation = _hasElevationData ? _elevationSegments : null;
    return [
      for (var index = 0; index < _columns; index++)
        index == 0
            ? const NutritionSegmentConditions()
            : _conditionsForSegment(index, weather, elevation),
    ];
  }

  NutritionSegmentConditions _conditionsForSegment(
    int index,
    List<WeatherSample> weather,
    ElevationSegments? elevation,
  ) {
    final startKm = parseDecimal(_tableDistances[index - 1]) ?? 0;
    final endKm = parseDecimal(_tableDistances[index]) ?? startKm;
    final startM = startKm * 1000;
    final endM = endKm * 1000;
    final middleM = (startM + endM) / 2;

    var temperature = 0.0;
    var humidity = 0.0;
    var altitude = 0.0;
    var samples = 0;
    for (final sample in weather) {
      if (sample.distanceM < startM || sample.distanceM > endM) continue;
      temperature += sample.apparentC;
      humidity += sample.humidityPct;
      altitude += sample.elevationM;
      samples++;
    }
    if (samples == 0 && weather.isNotEmpty) {
      // Погодная сетка может не попасть внутрь короткого сегмента: берём
      // ближайший сэмпл, иначе поправка на условия потеряется.
      var nearest = weather.first;
      var best = (nearest.distanceM - middleM).abs();
      for (final sample in weather.skip(1)) {
        final delta = (sample.distanceM - middleM).abs();
        if (delta < best) {
          nearest = sample;
          best = delta;
        }
      }
      temperature = nearest.apparentC;
      humidity = nearest.humidityPct;
      altitude = nearest.elevationM;
      samples = 1;
    }

    final trackAltitude = samples == 0 ? _trackAltitudeAt(middleM) : null;
    return NutritionSegmentConditions(
      temperatureC: samples == 0 ? null : temperature / samples,
      humidityPct: samples == 0 ? null : humidity / samples,
      elevationM: samples == 0 ? trackAltitude : altitude / samples,
      ascentM: elevation == null || index >= elevation.ascentM.length
          ? 0
          : elevation.ascentM[index],
    );
  }

  /// Высота в середине сегмента из трека: поправка на высоту работает даже
  /// без загруженной погоды.
  double? _trackAltitudeAt(double distanceM) {
    final parsed = _loadedTrack;
    if (parsed == null || !parsed.track.hasElevation) return null;
    final localM = distanceM - parsed.startOffsetM;
    if (localM < 0 || localM > parsed.metrics.totalDistance2d) return null;
    final index = parsed.metrics.indexAtDistance(localM);
    if (index < 0 || index >= parsed.track.length) return null;
    final value = parsed.track.eles[index];
    return value.isFinite ? value : null;
  }
}

/// Цвета строки авторасчёта в рядах «Вода» и «Еда»: единицы подсказывают,
/// что это расчёт, даже когда подпись ряда скрыта в портрете.
const Color _waterAutoColor = Color(0xFF64B5F6);
const Color _foodAutoColor = Color(0xFFFFD54F);
