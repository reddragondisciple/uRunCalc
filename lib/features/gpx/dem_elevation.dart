/// Примерные высоты трека по данным рельефа (DEM).
///
/// Open-Meteo Elevation API отдаёт высоты по Copernicus DEM GLO-90: это не
/// барометрические измерения трека, а приблизительная модель рельефа. Нужна
/// как запасной вариант для GPX без `<ele>`.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'parsed_track.dart';

/// Шаг опроса рельефа вдоль трека, м.
const double demSampleStepM = 250;

/// Максимум точек опроса на один трек.
const int demMaxSamplePoints = 1000;

/// Лимит Open-Meteo на один запрос координат.
const int demMaxPointsPerRequest = 100;

/// Точка опроса рельефа: расстояние от начала трека и координаты.
class DemSamplePoint {
  const DemSamplePoint({
    required this.distanceM,
    required this.lat,
    required this.lon,
  });

  final double distanceM;
  final double lat;
  final double lon;
}

/// Ошибка получения примерных высот.
class ElevationLookupException implements Exception {
  const ElevationLookupException(this.message);

  final String message;

  @override
  String toString() => 'ElevationLookupException: $message';
}

/// Отбирает точки трека для запроса высот.
///
/// Шаг не мельче [stepM]; всего не больше [maxPoints] точек, включая финиш.
/// Точки идут по 2D-дистанции, как в таблице и профиле.
List<DemSamplePoint> sampleDemPoints(
  ParsedTrack parsed, {
  double stepM = demSampleStepM,
  int maxPoints = demMaxSamplePoints,
}) {
  final track = parsed.track;
  final cum = parsed.metrics.cumDist2d;
  if (track.length < 2 || cum.isEmpty) return const [];
  final total = cum.last;
  if (total <= 0 || maxPoints < 2) return const [];

  final step = math.max(stepM, total / (maxPoints - 1));
  final result = <DemSamplePoint>[];
  var next = 0.0;
  for (var i = 0; i < track.length; i++) {
    if (cum[i] + 1e-6 < next) continue;
    if (result.length >= maxPoints - 1) break;
    result.add(
      DemSamplePoint(distanceM: cum[i], lat: track.lats[i], lon: track.lons[i]),
    );
    next = cum[i] + step;
  }
  if (result.isEmpty || result.last.distanceM < total - 1e-6) {
    result.add(
      DemSamplePoint(
        distanceM: total,
        lat: track.lats.last,
        lon: track.lons.last,
      ),
    );
  }
  return result;
}

/// Интерполирует высоты опорных точек на все точки трека по 2D-дистанции.
///
/// [targetDistances] — накопленные метры от начала трека (обычно
/// `TrackMetrics.cumDist2d`). Длины [samples] и [elevations] совпадают.
List<double> interpolateDemElevations({
  required List<DemSamplePoint> samples,
  required List<double> elevations,
  required List<double> targetDistances,
}) {
  if (samples.isEmpty || samples.length != elevations.length) {
    throw const ElevationLookupException('Нет опорных высот для трека');
  }
  final result = List<double>.filled(targetDistances.length, elevations.first);
  var index = 0;
  for (var i = 0; i < targetDistances.length; i++) {
    final distance = targetDistances[i];
    while (index + 1 < samples.length &&
        samples[index + 1].distanceM < distance) {
      index++;
    }
    if (distance <= samples.first.distanceM) {
      result[i] = elevations.first;
      continue;
    }
    if (distance >= samples.last.distanceM) {
      result[i] = elevations.last;
      continue;
    }
    final a = samples[index];
    final b = samples[index + 1];
    final span = b.distanceM - a.distanceM;
    final t = span <= 0 ? 0.0 : (distance - a.distanceM) / span;
    result[i] =
        elevations[index] + (elevations[index + 1] - elevations[index]) * t;
  }
  return result;
}

/// Провайдер высот по рельефу.
///
/// Клиент можно подменить в тестах. Если клиент создан внутри, [close]
/// закрывает его.
class ElevationLookup {
  ElevationLookup({
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  /// Запрашивает высоты для точек. Результат — в том же порядке.
  Future<List<double>> lookup(List<DemSamplePoint> points) async {
    if (points.isEmpty) return const [];
    final result = <double>[];
    for (
      var start = 0;
      start < points.length;
      start += demMaxPointsPerRequest
    ) {
      final end = math.min(start + demMaxPointsPerRequest, points.length);
      final chunk = points.sublist(start, end);
      final uri = Uri.https('api.open-meteo.com', '/v1/elevation', {
        'latitude': chunk.map((p) => p.lat.toStringAsFixed(5)).join(','),
        'longitude': chunk.map((p) => p.lon.toStringAsFixed(5)).join(','),
      });
      final response = await _client.get(uri).timeout(timeout);
      if (response.statusCode != 200) {
        throw ElevationLookupException(
          'Open-Meteo вернул ${response.statusCode}: ${response.body}',
        );
      }
      final decoded = jsonDecode(response.body);
      final raw = decoded is Map ? decoded['elevation'] : null;
      if (raw is! List || raw.length < chunk.length) {
        throw const ElevationLookupException(
          'Open-Meteo вернул неполный список высот',
        );
      }
      for (var i = 0; i < chunk.length; i++) {
        final value = raw[i];
        if (value is! num || !value.isFinite) {
          throw const ElevationLookupException(
            'Open-Meteo вернул некорректную высоту',
          );
        }
        result.add(value.toDouble());
      }
    }
    return result;
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}
