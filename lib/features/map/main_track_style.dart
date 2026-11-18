import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../gpx/elevation_profile.dart';
import '../gpx/gpx_parser.dart';
import '../pace/elevation_chart_view.dart' show gradeColor, surfaceOverlayColor;
import '../pace/environment_data.dart';
import 'track_map_data.dart';

/// Как показан основной трек.
enum MainTrackDisplay { color, elevation, coverage }

/// Толщина основного трека и второстепенных линий.
const double primaryTrackWidth = 4.5;
const double secondaryTrackWidth = 2.25;

/// Полупрозрачность второстепенных треков: они не должны спорить с основным.
const double secondaryTrackOpacity = 0.62;

/// Полосы под основным треком: цвет второстепенного трека, который лежит под
/// ним, шириной чуть больше основного.
const double overlapBorderWidth = 2.0;

/// Штрих: длина и промежуток в пикселях.
const List<double> overlapDash = <double>[9, 7];

/// Полутоновый контур основного трека, если под ним ничего нет.
const Color _primaryBorder = Color(0xCC000000);

/// Линии трека в выбранном режиме.
///
/// «Цвет» — один цвет трека, «подъём» — по крутизне участка, «покрытие» — по
/// типу покрытия. Режимы не меняют геометрию, поэтому переключение дешёвое.
List<Polyline> buildTrackPolylines(
  TrackMapTrack track, {
  required MainTrackDisplay display,
  required double strokeWidth,
  Color? color,
}) {
  final base = color ?? Color(track.colorValue);
  final borderColor = _primaryBorder;
  final borderWidth = track.isPrimary ? 1.2 : 0.0;

  List<Polyline> solid() => [
    for (final segment in track.segments)
      if (segment.length >= 2)
        Polyline(
          points: segment,
          strokeWidth: strokeWidth,
          color: base,
          borderStrokeWidth: borderWidth,
          borderColor: borderColor,
        ),
  ];

  if (!track.isPrimary || display == MainTrackDisplay.color) return solid();

  final vertices = track.vertices;
  final painter = switch (display) {
    MainTrackDisplay.color => null,
    MainTrackDisplay.elevation => _elevationColor,
    MainTrackDisplay.coverage => _coverageColor(track),
  };
  if (painter == null) return solid();
  if (display == MainTrackDisplay.elevation && !_hasElevation(vertices)) {
    // Без `ele` в GPX подъём показать нечем: остаётся ровный цвет.
    return solid();
  }

  final polylines = _splitByColor(
    vertices,
    painter,
    fallback: base,
    strokeWidth: strokeWidth,
    borderWidth: borderWidth,
    borderColor: borderColor,
  );
  return polylines.isEmpty ? solid() : polylines;
}

/// Границы основного трека штрихами в цветах треков, лежащих под ним.
///
/// Каждая пара точек основного трека ищет второстепенный трек рядом. Цвет
/// берётся у ближайшего. Линия рисуется шире основного трека и пунктиром,
/// поэтому цветные штрихи выступают по краям и не перекрывают саму линию.
List<Polyline> buildOverlapHalos({
  required TrackMapTrack primary,
  required List<TrackMapTrack> secondary,
  double toleranceM = 30,
}) {
  if (secondary.isEmpty || primary.vertices.isEmpty) return const [];

  final index = _SecondaryIndex(secondary, toleranceM);
  final runs = <Polyline>[];
  final currentPoints = <LatLng>[];
  Color? currentColor;

  void flush() {
    if (currentColor == null || currentPoints.length < 2) {
      currentPoints.clear();
      currentColor = null;
      return;
    }
    runs.add(
      Polyline(
        points: List<LatLng>.of(currentPoints),
        strokeWidth: primaryTrackWidth + overlapBorderWidth * 2,
        color: currentColor!.withValues(alpha: 0.95),
        pattern: StrokePattern.dashed(segments: overlapDash),
      ),
    );
    currentPoints.clear();
    currentColor = null;
  }

  for (final segment in primary.vertices) {
    for (var i = 0; i + 1 < segment.length; i++) {
      final a = segment[i];
      final b = segment[i + 1];
      final color = index.colorNear(
        (a.point.latitude + b.point.latitude) / 2,
        (a.point.longitude + b.point.longitude) / 2,
      );
      if (color == null) {
        flush();
        continue;
      }
      if (currentColor != null && currentColor != color) flush();
      if (currentPoints.isEmpty) currentPoints.add(a.point);
      currentPoints.add(b.point);
      currentColor = color;
    }
    flush();
  }
  flush();
  return runs;
}

Color _elevationColor(TrackMapVertex from, TrackMapVertex to, Color fallback) {
  final rise = to.elevationM;
  final start = from.elevationM;
  if (rise == null || start == null) return fallback;
  final run = to.distanceM - from.distanceM;
  if (run <= 0.5) return fallback;
  return gradeColor(gradeBand((rise - start) / run));
}

Color Function(TrackMapVertex, TrackMapVertex, Color) _coverageColor(
  TrackMapTrack track,
) {
  final coverage = track.coverage;
  if (coverage.isEmpty) {
    return (_, _, fallback) => fallback;
  }
  return (from, to, fallback) {
    final middle = (from.distanceM + to.distanceM) / 2;
    SurfaceRun? hit;
    for (final run in coverage) {
      if (middle >= run.startM && middle <= run.endM) {
        hit = run;
        break;
      }
    }
    if (hit == null) return fallback;
    return surfaceOverlayColor(hit.type);
  };
}

bool _hasElevation(List<List<TrackMapVertex>> vertices) {
  for (final segment in vertices) {
    for (final vertex in segment) {
      if (vertex.elevationM != null) return true;
    }
  }
  return false;
}

List<Polyline> _splitByColor(
  List<List<TrackMapVertex>> vertices,
  Color Function(TrackMapVertex, TrackMapVertex, Color) colorOf, {
  required Color fallback,
  required double strokeWidth,
  required double borderWidth,
  required Color borderColor,
}) {
  final result = <Polyline>[];
  for (final segment in vertices) {
    if (segment.length < 2) continue;
    var points = <LatLng>[segment.first.point];
    Color? current;
    for (var i = 0; i + 1 < segment.length; i++) {
      final color = colorOf(segment[i], segment[i + 1], fallback);
      if (current == null) {
        current = color;
      } else if (color != current) {
        if (points.length >= 2) {
          result.add(
            Polyline(
              points: points,
              strokeWidth: strokeWidth,
              color: current,
              borderStrokeWidth: borderWidth,
              borderColor: borderColor,
            ),
          );
        }
        points = <LatLng>[segment[i].point];
        current = color;
      }
      points.add(segment[i + 1].point);
    }
    if (current != null && points.length >= 2) {
      result.add(
        Polyline(
          points: points,
          strokeWidth: strokeWidth,
          color: current,
          borderStrokeWidth: borderWidth,
          borderColor: borderColor,
        ),
      );
    }
  }
  return result;
}

/// Пространственный индекс точек второстепенных треков.
///
/// Ячейка ~200 м: для допуска 30 м хватает окрестности 3×3. Без индекса
/// проверка «что лежит под основным треком» была бы квадратичной.
class _SecondaryIndex {
  _SecondaryIndex(List<TrackMapTrack> tracks, double toleranceM)
    : _toleranceM = toleranceM,
      _cellDegrees = _cellFor(toleranceM) {
    for (final track in tracks) {
      final color = Color(track.colorValue);
      for (final segment in track.vertices) {
        for (final vertex in segment) {
          _cells
              .putIfAbsent(
                _key(vertex.point.latitude, vertex.point.longitude),
                () => [],
              )
              .add((
                lat: vertex.point.latitude,
                lon: vertex.point.longitude,
                color: color,
              ));
        }
      }
    }
  }

  final double _toleranceM;
  final double _cellDegrees;
  final Map<int, List<({double lat, double lon, Color color})>> _cells = {};

  static double _cellFor(double toleranceM) {
    // 1° широты ≈ 111 км. Ячейка примерно в 6 раз больше допуска.
    final degrees = toleranceM * 6 / 111000;
    return degrees < 0.0005 ? 0.0005 : degrees;
  }

  int _key(double lat, double lon) {
    final latCell = (lat / _cellDegrees).floor();
    final lonCell = (lon / _cellDegrees).floor();
    return latCell * 1000003 + lonCell;
  }

  /// Цвет ближайшего трека в пределах допуска или `null`.
  Color? colorNear(double lat, double lon) {
    final latCell = (lat / _cellDegrees).floor();
    final lonCell = (lon / _cellDegrees).floor();
    Color? best;
    var bestMeters = _toleranceM;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final cell = _cells[(latCell + dy) * 1000003 + lonCell + dx];
        if (cell == null) continue;
        for (final point in cell) {
          final meters = haversineMeters(lat, lon, point.lat, point.lon);
          if (meters <= bestMeters) {
            bestMeters = meters;
            best = point.color;
          }
        }
      }
    }
    return best;
  }
}
