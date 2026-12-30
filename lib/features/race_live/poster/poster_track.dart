/// Геометрия трека для фона-карты на экране итогов.
///
/// Личные треки хранят только сводку, поэтому при импорте GPX отдельно
/// сохраняется упрощённая линия. Этого достаточно для картинки на экране:
/// высоты, покрытие и прочие метрики карте не нужны.
library;

import 'dart:math' as math;

import '../../gpx/gpx_track.dart';

/// Точка упрощённой линии трека.
class PosterTrackPoint {
  const PosterTrackPoint(this.lat, this.lon);

  final double lat;
  final double lon;

  List<double> toJson() => [lat, lon];

  static PosterTrackPoint? tryFromJson(dynamic raw) {
    if (raw is! List || raw.length < 2) return null;
    final lat = raw[0];
    final lon = raw[1];
    if (lat is! num || lon is! num) return null;
    final latValue = lat.toDouble();
    final lonValue = lon.toDouble();
    if (!latValue.isFinite || !lonValue.isFinite) return null;
    if (latValue.abs() > 90 || lonValue.abs() > 180) return null;
    return PosterTrackPoint(latValue, lonValue);
  }
}

/// Границы трека в градусах.
class PosterTrackBounds {
  const PosterTrackBounds({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  final double south;
  final double west;
  final double north;
  final double east;

  bool get isValid =>
      south.isFinite &&
      west.isFinite &&
      north.isFinite &&
      east.isFinite &&
      south <= north &&
      west <= east;

  double get centerLat => (south + north) / 2;
  double get centerLon => (west + east) / 2;

  bool get hasArea =>
      (north - south).abs() > 1e-9 || (east - west).abs() > 1e-9;
}

/// Упрощённая линия трека, разбитая на сегменты GPX.
class PosterTrackGeometry {
  PosterTrackGeometry({required List<List<PosterTrackPoint>> segments})
    : segments = List<List<PosterTrackPoint>>.unmodifiable([
        for (final segment in segments)
          if (segment.isNotEmpty) List<PosterTrackPoint>.unmodifiable(segment),
      ]);

  final List<List<PosterTrackPoint>> segments;

  bool get isEmpty => segments.every((segment) => segment.isEmpty);

  Iterable<PosterTrackPoint> get points sync* {
    for (final segment in segments) {
      yield* segment;
    }
  }

  int get pointCount {
    var count = 0;
    for (final segment in segments) {
      count += segment.length;
    }
    return count;
  }

  PosterTrackPoint? get start {
    for (final segment in segments) {
      if (segment.isNotEmpty) return segment.first;
    }
    return null;
  }

  PosterTrackPoint? get finish {
    for (final segment in segments.reversed) {
      if (segment.isNotEmpty) return segment.last;
    }
    return null;
  }

  PosterTrackBounds? get bounds {
    var hasPoint = false;
    var south = double.infinity;
    var west = double.infinity;
    var north = double.negativeInfinity;
    var east = double.negativeInfinity;
    for (final point in points) {
      if (!point.lat.isFinite || !point.lon.isFinite) continue;
      hasPoint = true;
      south = math.min(south, point.lat);
      west = math.min(west, point.lon);
      north = math.max(north, point.lat);
      east = math.max(east, point.lon);
    }
    if (!hasPoint) return null;
    return PosterTrackBounds(
      south: south,
      west: west,
      north: north,
      east: east,
    );
  }

  /// Упрощает трек равномерной выборкой, сохраняя сегменты и их концы.
  ///
  /// Для карты на экране достаточно [maxPoints] точек: большее количество
  /// только замедляет отрисовку и раздувает файл.
  factory PosterTrackGeometry.fromGpx(GpxTrack track, {int maxPoints = 3000}) {
    final starts = track.segmentStarts;
    if (track.length == 0) return PosterTrackGeometry(segments: const []);
    final startsSafe = starts.isEmpty ? const [0] : starts;
    final segments = <List<PosterTrackPoint>>[];
    final total = track.length;
    final stride = total <= maxPoints
        ? 1
        : (total / math.max(1, maxPoints)).ceil();
    for (var segIndex = 0; segIndex < startsSafe.length; segIndex++) {
      final start = startsSafe[segIndex];
      final end = segIndex + 1 < startsSafe.length
          ? startsSafe[segIndex + 1]
          : total;
      if (start < 0 || start >= total || end <= start) continue;
      final segment = <PosterTrackPoint>[];
      for (var index = start; index < end; index += stride) {
        segment.add(PosterTrackPoint(track.lats[index], track.lons[index]));
      }
      if (segment.isEmpty ||
          segment.last.lat != track.lats[end - 1] ||
          segment.last.lon != track.lons[end - 1]) {
        segment.add(PosterTrackPoint(track.lats[end - 1], track.lons[end - 1]));
      }
      if (segment.isNotEmpty) segments.add(segment);
    }
    return PosterTrackGeometry(segments: segments);
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'segments': [
      for (final segment in segments)
        [for (final point in segment) point.toJson()],
    ],
  };

  static PosterTrackGeometry? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final rawSegments = raw['segments'];
    if (rawSegments is! List) return null;
    final segments = <List<PosterTrackPoint>>[];
    for (final rawSegment in rawSegments) {
      if (rawSegment is! List) continue;
      final segment = <PosterTrackPoint>[];
      for (final rawPoint in rawSegment) {
        final point = PosterTrackPoint.tryFromJson(rawPoint);
        if (point != null) segment.add(point);
      }
      if (segment.isNotEmpty) segments.add(segment);
    }
    if (segments.isEmpty) return null;
    return PosterTrackGeometry(segments: segments);
  }
}

/// Откуда взята геометрия для фона-карты.
enum PosterTrackOrigin { personal, official }

/// Готовая геометрия и её происхождение.
class PosterTrackSource {
  const PosterTrackSource({required this.geometry, required this.origin});

  final PosterTrackGeometry geometry;
  final PosterTrackOrigin origin;
}
