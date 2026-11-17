import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../core/app_strings.dart';
import '../gpx/gpx_track.dart';
import '../gpx/parsed_track.dart';

/// Тип точки на карте: от него зависит цвет и иконка маркера.
enum TrackMapMarkerKind { start, finish, checkpoint, waypoint }

/// Точка трека или ПП, которую надо показать маркером.
class TrackMapMarker {
  const TrackMapMarker({
    required this.point,
    required this.label,
    this.kind = TrackMapMarkerKind.checkpoint,
  });

  final LatLng point;
  final String label;
  final TrackMapMarkerKind kind;
}

/// Один трек на карте: разбитые по `trkseg` линии и маркеры.
class TrackMapTrack {
  TrackMapTrack({
    required this.id,
    required this.label,
    required this.colorValue,
    required List<List<LatLng>> segments,
    List<TrackMapMarker> markers = const <TrackMapMarker>[],
  }) : segments = List<List<LatLng>>.unmodifiable([
         for (final segment in segments) List<LatLng>.unmodifiable(segment),
       ]),
       markers = List<TrackMapMarker>.unmodifiable(markers);

  final String id;
  final String label;

  /// Цвет в формате ARGB (`Color.toARGB32`).
  final int colorValue;

  final List<List<LatLng>> segments;
  final List<TrackMapMarker> markers;

  bool get isEmpty => segments.every((segment) => segment.isEmpty);

  /// Границы трека вместе с маркерами: авторские `wpt` могут стоять чуть в
  /// стороне от линии, но должны попасть в кадр.
  TrackMapBounds? get bounds => TrackMapBounds.tryFromPoints([
    ...segments.expand((segment) => segment),
    ...markers.map((marker) => marker.point),
  ]);
}

/// Все треки, которые показывает один экран карты.
class TrackMapData {
  TrackMapData({required this.title, required List<TrackMapTrack> tracks})
    : tracks = List<TrackMapTrack>.unmodifiable(tracks);

  final String title;
  final List<TrackMapTrack> tracks;

  bool get isEmpty => tracks.every((track) => track.isEmpty);

  TrackMapBounds? get bounds {
    TrackMapBounds? result;
    for (final track in tracks) {
      final trackBounds = track.bounds;
      if (trackBounds == null) continue;
      result = result == null ? trackBounds : result.union(trackBounds);
    }
    return result;
  }
}

/// Прямоугольник в градусах. Своя модель, чтобы данные карты не зависели от
/// `flutter_map` и легко тестировались.
class TrackMapBounds {
  const TrackMapBounds({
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

  LatLng get center => LatLng((south + north) / 2, (west + east) / 2);

  static TrackMapBounds? tryFromPoints(Iterable<LatLng> points) {
    var hasPoint = false;
    var south = double.infinity;
    var west = double.infinity;
    var north = double.negativeInfinity;
    var east = double.negativeInfinity;
    for (final point in points) {
      if (!point.latitude.isFinite || !point.longitude.isFinite) continue;
      hasPoint = true;
      south = math.min(south, point.latitude);
      west = math.min(west, point.longitude);
      north = math.max(north, point.latitude);
      east = math.max(east, point.longitude);
    }
    if (!hasPoint) return null;
    return TrackMapBounds(south: south, west: west, north: north, east: east);
  }

  TrackMapBounds union(TrackMapBounds other) => TrackMapBounds(
    south: math.min(south, other.south),
    west: math.min(west, other.west),
    north: math.max(north, other.north),
    east: math.max(east, other.east),
  );
}

/// Собирает трек для карты: упрощает геометрию, режет её по `trkseg` и
/// добавляет маркеры.
///
/// Точки берём из `wpt` GPX. Если их нет — из колонок таблицы: старт, ПП и
/// финиш ставятся в точку трека на соответствующем километраже.
TrackMapTrack buildTrackMapTrack({
  required String id,
  required String label,
  required int colorValue,
  required ParsedTrack parsed,
  required List<String> distanceValues,
  required List<String> notes,
  int maxPoints = 8000,
}) {
  final track = parsed.track;
  return TrackMapTrack(
    id: id,
    label: label,
    colorValue: colorValue,
    segments: simplifyTrackSegments(track, maxPoints: maxPoints),
    markers: buildTrackMapMarkers(parsed, distanceValues, notes),
  );
}

/// Упрощает трек до примерно [maxPoints] точек, сохраняя границы сегментов.
///
/// Для обзорной карты равномерное прореживание по шагу достаточно и работает
/// за один проход: 200 тысяч точек не должны превращаться в тяжёлую полилинию.
List<List<LatLng>> simplifyTrackSegments(
  GpxTrack track, {
  int maxPoints = 8000,
}) {
  if (track.length == 0 || maxPoints <= 0) return const <List<LatLng>>[];
  final step = math.max(1, (track.length / maxPoints).ceil());
  final starts = track.segmentStarts;
  final segments = <List<LatLng>>[];

  for (var index = 0; index < starts.length; index++) {
    final start = starts[index];
    final end = index + 1 < starts.length ? starts[index + 1] : track.length;
    if (end <= start) continue;

    final points = <LatLng>[];
    for (var i = start; i < end; i += step) {
      points.add(LatLng(track.lats[i], track.lons[i]));
    }
    final last = LatLng(track.lats[end - 1], track.lons[end - 1]);
    if (points.isEmpty || points.last != last) points.add(last);
    if (points.isNotEmpty) segments.add(points);
  }
  return segments;
}

/// Маркеры трека: `wpt` важнее таблицы, потому что это авторские точки.
List<TrackMapMarker> buildTrackMapMarkers(
  ParsedTrack parsed,
  List<String> distanceValues,
  List<String> notes,
) {
  final track = parsed.track;
  if (track.waypoints.isNotEmpty) {
    return [
      for (final waypoint in track.waypoints)
        if (waypoint.lat.isFinite && waypoint.lon.isFinite)
          TrackMapMarker(
            point: LatLng(waypoint.lat, waypoint.lon),
            label: waypoint.name.trim().isEmpty
                ? AppStrings.trackMapWaypoint
                : waypoint.name.trim(),
            kind: TrackMapMarkerKind.waypoint,
          ),
    ];
  }
  if (track.length == 0 || distanceValues.isEmpty) {
    return const <TrackMapMarker>[];
  }

  final total = parsed.metrics.totalDistance2d;
  final markers = <TrackMapMarker>[];
  for (var index = 0; index < distanceValues.length; index++) {
    final km = _parseKm(distanceValues[index]);
    if (km == null || km < 0) continue;

    // Километраж таблицы отсчитывается от точки `Start`, а cumDist2d — от
    // первой точки трека. Подводку вычитаем и ограничиваем длиной трека.
    final targetM = (km * 1000 - parsed.startOffsetM).clamp(0.0, total);
    final pointIndex = parsed.metrics.indexAtDistance(targetM);
    final point = LatLng(track.lats[pointIndex], track.lons[pointIndex]);

    final isStart = index == 0;
    final isFinish = index == distanceValues.length - 1;
    final note = index < notes.length ? notes[index].trim() : '';
    final label = isStart
        ? AppStrings.paceTrackStartLabel
        : isFinish
        ? AppStrings.paceTrackFinishLabel
        : (note.isEmpty ? AppStrings.trackMapCheckpoint(index) : note);

    markers.add(
      TrackMapMarker(
        point: point,
        label: label,
        kind: isStart
            ? TrackMapMarkerKind.start
            : isFinish
            ? TrackMapMarkerKind.finish
            : TrackMapMarkerKind.checkpoint,
      ),
    );
  }
  return markers;
}

double? _parseKm(String value) {
  final normalized = value.trim().replaceAll(',', '.');
  if (normalized.isEmpty) return null;
  final parsed = double.tryParse(normalized);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}
