/// JSON-формат сетевых ответов окружения для диск-кэша.
///
/// Кодек отделён от файловой части: его можно тестировать без `dart:io`, а
/// ключи и структура переживают перезапуск приложения.
library;

import 'environment_data.dart';
import 'osm_provider.dart';
import 'raster_coverage.dart';

/// Сериализует объекты OSM компактно: геометрия — массивы `[lat, lon]`.
Map<String, dynamic> osmDataToJson(OsmData data) => {
  'features': [
    for (final feature in data.features)
      {
        'id': feature.id,
        'tags': feature.tags,
        'geometry': [
          for (final point in feature.geometry) [point.lat, point.lon],
        ],
      },
  ],
  'places': [
    for (final place in data.places)
      {'tags': place.tags, 'lat': place.lat, 'lon': place.lon},
  ],
  if (data.warning != null) 'warning': data.warning,
};

/// Читает [OsmData] из JSON. `null` — файл повреждён или несовместим.
OsmData? osmDataFromJson(dynamic raw) {
  if (raw is! Map) return null;
  final rawFeatures = raw['features'];
  final rawPlaces = raw['places'];
  if (rawFeatures is! List || rawPlaces is! List) return null;

  final features = <OsmFeature>[];
  for (final item in rawFeatures) {
    if (item is! Map) return null;
    final rawGeometry = item['geometry'];
    if (rawGeometry is! List) return null;
    final geometry = <OsmPoint>[];
    for (final point in rawGeometry) {
      final lat = _double(point is List && point.isNotEmpty ? point[0] : null);
      final lon = _double(point is List && point.length > 1 ? point[1] : null);
      if (lat == null || lon == null) return null;
      geometry.add(OsmPoint(lat, lon));
    }
    features.add(
      OsmFeature(
        id: _int(item['id']) ?? 0,
        tags: _tags(item['tags']),
        geometry: geometry,
      ),
    );
  }

  final places = <OsmPlace>[];
  for (final item in rawPlaces) {
    if (item is! Map) return null;
    final lat = _double(item['lat']);
    final lon = _double(item['lon']);
    if (lat == null || lon == null) return null;
    places.add(OsmPlace(tags: _tags(item['tags']), lat: lat, lon: lon));
  }

  final warning = raw['warning'];
  return OsmData(
    features: features,
    places: places,
    warning: warning is String ? warning : null,
  );
}

/// Сериализует растровый результат: кандидаты, исходные коды и ошибку.
Map<String, dynamic> rasterResultToJson(RasterCoverageResult result) => {
  'candidates': [
    for (final candidate in result.candidates)
      candidate == null ? null : _candidateToJson(candidate),
  ],
  'codes': result.codes,
  if (result.warning != null) 'warning': result.warning,
};

/// Читает [RasterCoverageResult] из JSON. `null` — файл повреждён.
RasterCoverageResult? rasterResultFromJson(dynamic raw) {
  if (raw is! Map) return null;
  final rawCandidates = raw['candidates'];
  if (rawCandidates is! List) return null;
  final candidates = <RasterCandidate?>[];
  for (final item in rawCandidates) {
    if (item == null) {
      candidates.add(null);
      continue;
    }
    final candidate = _candidateFromJson(item);
    if (candidate == null) return null;
    candidates.add(candidate);
  }

  final rawCodes = raw['codes'];
  final codes = <int?>[];
  if (rawCodes is List) {
    for (final code in rawCodes) {
      codes.add(_int(code));
    }
  }
  final warning = raw['warning'];
  return RasterCoverageResult(
    candidates: candidates,
    codes: codes,
    warning: warning is String ? warning : null,
  );
}

Map<String, dynamic> _candidateToJson(RasterCandidate candidate) => {
  'type': candidate.type.name,
  'weight': candidate.weight,
  'source': candidate.source,
  if (candidate.bogKind != null) 'bogKind': candidate.bogKind,
  'bogConfidence': candidate.bogConfidence,
};

RasterCandidate? _candidateFromJson(dynamic raw) {
  if (raw is! Map) return null;
  final typeName = raw['type'];
  final weight = _double(raw['weight']);
  final source = raw['source'];
  if (typeName is! String || weight == null || source is! String) return null;
  final type = _surfaceType(typeName);
  if (type == null) return null;
  final bogKind = raw['bogKind'];
  return RasterCandidate(
    type: type,
    weight: weight,
    source: source,
    bogKind: bogKind is String ? bogKind : null,
    bogConfidence: _double(raw['bogConfidence']) ?? 0,
  );
}

SurfaceType? _surfaceType(String name) {
  for (final value in SurfaceType.values) {
    if (value.name == name) return value;
  }
  return null;
}

Map<String, String> _tags(dynamic raw) {
  if (raw is! Map) return const {};
  final result = <String, String>{};
  for (final entry in raw.entries) {
    if (entry.key is String && entry.value != null) {
      result['${entry.key}'] = '${entry.value}';
    }
  }
  return result;
}

double? _double(dynamic value) {
  if (value is num && value.isFinite) return value.toDouble();
  return null;
}

int? _int(dynamic value) {
  if (value is num && value.isFinite) return value.toInt();
  return null;
}
