/// Крайние значения погоды за время трека.
///
/// Сырые почасовые сэмплы не храним: после импорта достаточно минимумов и
/// максимумов, суммы осадков и режима (история или климатические нормы).
library;

import 'environment_data.dart';

/// Погода трека в компактном виде.
class WeatherSummary {
  const WeatherSummary({
    required this.mode,
    this.tempMinC,
    this.tempMaxC,
    this.precipMm,
    this.precipMinMm,
    this.precipMaxMm,
    this.humidityMinPct,
    this.humidityMaxPct,
    this.soilMoistureMin,
    this.soilMoistureMax,
    this.snowDepthMinM,
    this.snowDepthMaxM,
  });

  /// Откуда данные: история, прогноз или климатические нормы.
  final WeatherMode mode;

  final double? tempMinC;
  final double? tempMaxC;

  /// Сумма осадков за трек, мм.
  final double? precipMm;

  /// Осадки в самом сухом и самом влажном сэмпле, мм.
  final double? precipMinMm;
  final double? precipMaxMm;

  final double? humidityMinPct;
  final double? humidityMaxPct;

  /// Влажность верхнего слоя почвы, доля 0..1.
  final double? soilMoistureMin;
  final double? soilMoistureMax;

  /// Глубина снега, м.
  final double? snowDepthMinM;
  final double? snowDepthMaxM;

  bool get isNormals => mode == WeatherMode.normals;

  bool get hasTemperature => tempMinC != null && tempMaxC != null;

  bool get hasPrecipitation => precipMm != null;

  bool get hasPrecipRange =>
      precipMinMm != null && precipMaxMm != null && precipMaxMm! > precipMinMm!;

  bool get hasHumidity =>
      humidityMinPct != null && humidityMaxPct != null && humidityMaxPct! > 0;

  bool get hasSoilMoisture =>
      soilMoistureMin != null &&
      soilMoistureMax != null &&
      soilMoistureMax! > 0;

  /// Снег показываем, только если он реально был: нулевую глубину на летнем
  /// треке считать данными нельзя.
  bool get hasSnow =>
      snowDepthMinM != null && snowDepthMaxM != null && snowDepthMaxM! > 0.005;

  bool get isEmpty =>
      !hasTemperature &&
      !hasPrecipitation &&
      !hasHumidity &&
      !hasSoilMoisture &&
      !hasSnow;

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    if (tempMinC != null) 'tempMin': tempMinC,
    if (tempMaxC != null) 'tempMax': tempMaxC,
    if (precipMm != null) 'precip': precipMm,
    if (precipMinMm != null) 'precipMin': precipMinMm,
    if (precipMaxMm != null) 'precipMax': precipMaxMm,
    if (humidityMinPct != null) 'humidityMin': humidityMinPct,
    if (humidityMaxPct != null) 'humidityMax': humidityMaxPct,
    if (soilMoistureMin != null) 'soilMin': soilMoistureMin,
    if (soilMoistureMax != null) 'soilMax': soilMoistureMax,
    if (snowDepthMinM != null) 'snowMin': snowDepthMinM,
    if (snowDepthMaxM != null) 'snowMax': snowDepthMaxM,
  };

  static WeatherSummary? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final mode = _mode(raw['mode']);
    if (mode == null) return null;
    final weather = WeatherSummary(
      mode: mode,
      tempMinC: _double(raw['tempMin']),
      tempMaxC: _double(raw['tempMax']),
      precipMm: _double(raw['precip']),
      precipMinMm: _double(raw['precipMin']),
      precipMaxMm: _double(raw['precipMax']),
      humidityMinPct: _double(raw['humidityMin']),
      humidityMaxPct: _double(raw['humidityMax']),
      soilMoistureMin: _double(raw['soilMin']),
      soilMoistureMax: _double(raw['soilMax']),
      snowDepthMinM: _double(raw['snowMin']),
      snowDepthMaxM: _double(raw['snowMax']),
    );
    return weather.isEmpty ? null : weather;
  }

  /// Собирает сводку из сэмплов. `null` — сэмплов нет.
  static WeatherSummary? fromSamples(List<WeatherSample> samples) {
    if (samples.isEmpty) return null;

    double? minOf(double Function(WeatherSample) read) {
      double? result;
      for (final sample in samples) {
        final value = read(sample);
        if (!value.isFinite) continue;
        result = result == null ? value : (value < result ? value : result);
      }
      return result;
    }

    double? maxOf(double Function(WeatherSample) read) {
      double? result;
      for (final sample in samples) {
        final value = read(sample);
        if (!value.isFinite) continue;
        result = result == null ? value : (value > result ? value : result);
      }
      return result;
    }

    var precip = 0.0;
    var hasPrecip = false;
    for (final sample in samples) {
      if (!sample.precipMm.isFinite) continue;
      precip += sample.precipMm;
      hasPrecip = true;
    }

    final weather = WeatherSummary(
      mode: samples.any((sample) => sample.mode == WeatherMode.normals)
          ? WeatherMode.normals
          : samples.first.mode,
      tempMinC: minOf((sample) => sample.tempC),
      tempMaxC: maxOf((sample) => sample.tempC),
      precipMm: hasPrecip ? precip : null,
      precipMinMm: minOf((sample) => sample.precipMm),
      precipMaxMm: maxOf((sample) => sample.precipMm),
      humidityMinPct: minOf((sample) => sample.humidityPct),
      humidityMaxPct: maxOf((sample) => sample.humidityPct),
      soilMoistureMin: minOf((sample) => sample.soilMoistureTop),
      soilMoistureMax: maxOf((sample) => sample.soilMoistureTop),
      snowDepthMinM: minOf((sample) => sample.snowDepthM),
      snowDepthMaxM: maxOf((sample) => sample.snowDepthM),
    );
    return weather.isEmpty ? null : weather;
  }

  static WeatherMode? _mode(dynamic raw) {
    if (raw is! String) return null;
    for (final mode in WeatherMode.values) {
      if (mode.name == raw) return mode;
    }
    return null;
  }

  static double? _double(dynamic value) {
    if (value is! num || !value.isFinite) return null;
    return value.toDouble();
  }
}
