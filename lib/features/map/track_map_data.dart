import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../core/app_strings.dart';
import '../gpx/gpx_import.dart';
import '../gpx/gpx_parser.dart';
import '../gpx/gpx_track.dart';
import '../gpx/parsed_track.dart';
import '../pace/environment_data.dart';
import '../pace/pace_calculations.dart';
import '../pace/weather_summary.dart';

/// Тип точки на карте: от него зависит цвет и иконка маркера.
enum TrackMapMarkerKind { start, finish, checkpoint, waypoint }

/// Точка трека или ПП, которую надо показать маркером.
class TrackMapMarker {
  const TrackMapMarker({
    required this.point,
    required this.label,
    this.kind = TrackMapMarkerKind.checkpoint,
    this.number,
    this.distanceM,
    this.limitMinutes,
    this.planMinutes,
    this.limitClockMinutes,
    this.planClockMinutes,
    this.limitDay = 0,
    this.planDay = 0,
    this.stopSeconds,
    this.weather,
    this.weatherWindKmh,
  });

  final LatLng point;
  final String label;
  final TrackMapMarkerKind kind;

  /// Номер ПП для кружка на второстепенных треках. `null` — старт/финиш/wpt.
  final int? number;

  /// Километраж от `Start`, м.
  final double? distanceM;

  /// Лимитное время прибытия на ПП, минуты от старта.
  final int? limitMinutes;

  /// Плановое время прибытия на ПП, минуты от старта.
  final int? planMinutes;

  /// Лимитное время прибытия по таблице: минуты от полуночи. `null` — клетка
  /// не заполнена. В отличие от [limitMinutes], это «обычное» время `чч:мм`.
  final int? limitClockMinutes;

  /// Плановое время прибытия по таблице: минуты от полуночи.
  final int? planClockMinutes;

  /// Номер дня гонки для лимита/плана: скачок времени назад в таблице
  /// означает переход через полночь.
  final int limitDay;
  final int planDay;

  /// Время стоянки на ПП, секунды.
  final int? stopSeconds;

  /// Погода на плановое время прибытия, уже отформатированная. `null` —
  /// погоды для этой точки нет.
  final String? weather;

  /// Скорость ветра в погоде маркера, км/ч. Нужна для цветовой индикации.
  final double? weatherWindKmh;
}

/// Вершина упрощённой линии: координата плюс то, что нужно для раскраски по
/// высоте и покрытию.
class TrackMapVertex {
  const TrackMapVertex({
    required this.point,
    this.distanceM = 0,
    this.elevationM,
  });

  final LatLng point;

  /// Километраж от `Start`, м.
  final double distanceM;

  /// Высота, м. `null` — в GPX нет `ele`.
  final double? elevationM;
}

/// Один трек на карте: разбитые по `trkseg` линии и маркеры.
class TrackMapTrack {
  TrackMapTrack({
    required this.id,
    required this.label,
    required this.colorValue,
    List<List<LatLng>>? segments,
    List<List<TrackMapVertex>>? vertices,
    List<TrackMapMarker>? markers,
    List<SurfaceRun>? coverage,
    double? lengthM,
    this.isPrimary = false,
    this.isWaypointLayer = false,
  }) : assert(
         segments != null || vertices != null,
         'Нужны segments или vertices',
       ),
       _vertices = _freezeVertices(
         vertices ??
             [
               for (final segment in segments!)
                 [for (final point in segment) TrackMapVertex(point: point)],
             ],
       ),
       markers = List<TrackMapMarker>.unmodifiable(
         markers ?? const <TrackMapMarker>[],
       ),
       coverage = List<SurfaceRun>.unmodifiable(
         coverage ?? const <SurfaceRun>[],
       ),
       lengthM = lengthM ?? _maxDistance(vertices);

  final String id;
  final String label;

  /// Цвет в формате ARGB (`Color.toARGB32`).
  final int colorValue;

  final List<List<TrackMapVertex>> _vertices;
  final List<TrackMapMarker> markers;

  /// Участки покрытия, если для трека их считали. Используются режимом
  /// «покрытие»; ручные метки уже применены к этому списку.
  final List<SurfaceRun> coverage;

  /// Длина трека, м. По ней считаются цвета треков мероприятия.
  final double lengthM;

  /// Основной трек: рисуется толще, подписи всегда видны.
  final bool isPrimary;

  /// Слой точек (знаковые места): не дистанция, маркеры показываем даже на
  /// второстепенных слоях, длина не участвует в цветовой шкале.
  final bool isWaypointLayer;

  List<List<TrackMapVertex>> get vertices => _vertices;

  late final List<List<LatLng>> segments = List<List<LatLng>>.unmodifiable([
    for (final segment in _vertices)
      List<LatLng>.unmodifiable([for (final vertex in segment) vertex.point]),
  ]);

  bool get isEmpty =>
      _vertices.every((segment) => segment.length < 2) && markers.isEmpty;

  TrackMapTrack copyWith({
    int? colorValue,
    bool? isPrimary,
    bool? isWaypointLayer,
  }) {
    return TrackMapTrack(
      id: id,
      label: label,
      colorValue: colorValue ?? this.colorValue,
      vertices: _vertices,
      markers: markers,
      coverage: coverage,
      lengthM: lengthM,
      isPrimary: isPrimary ?? this.isPrimary,
      isWaypointLayer: isWaypointLayer ?? this.isWaypointLayer,
    );
  }

  /// Границы трека вместе с маркерами: авторские `wpt` могут стоять чуть в
  /// стороне от линии, но должны попасть в кадр.
  TrackMapBounds? get bounds => TrackMapBounds.tryFromPoints([
    ..._vertices.expand((segment) => segment.map((v) => v.point)),
    ...markers.map((marker) => marker.point),
  ]);

  /// Точка трека на километраже [distanceM]. Для участков ручных меток.
  LatLng? pointAtDistance(double distanceM) {
    TrackMapVertex? best;
    var bestDelta = double.infinity;
    for (final segment in _vertices) {
      for (final vertex in segment) {
        final delta = (vertex.distanceM - distanceM).abs();
        if (delta < bestDelta) {
          best = vertex;
          bestDelta = delta;
        }
      }
    }
    return best?.point;
  }

  /// Кусок линии между километражами — для отрисовки участка ручной метки.
  List<LatLng> pointsBetween(double fromM, double toM) {
    final from = math.min(fromM, toM);
    final to = math.max(fromM, toM);
    final points = <LatLng>[];
    for (final segment in _vertices) {
      for (final vertex in segment) {
        if (vertex.distanceM < from || vertex.distanceM > to) continue;
        points.add(vertex.point);
      }
    }
    return points;
  }

  static List<List<TrackMapVertex>> _freezeVertices(
    List<List<TrackMapVertex>> vertices,
  ) {
    return List<List<TrackMapVertex>>.unmodifiable([
      for (final segment in vertices)
        List<TrackMapVertex>.unmodifiable(segment),
    ]);
  }

  static double _maxDistance(List<List<TrackMapVertex>>? vertices) {
    if (vertices == null) return 0;
    var maxDistance = 0.0;
    for (final segment in vertices) {
      for (final vertex in segment) {
        if (vertex.distanceM > maxDistance) maxDistance = vertex.distanceM;
      }
    }
    return maxDistance;
  }
}

/// Одна строка подсказки о точке трека.
class TrackMapInfoRow {
  const TrackMapInfoRow(this.label, this.value, {this.windKmh});

  final String label;
  final String value;

  /// Скорость ветра в строке, км/ч. Нужна для цветовой индикации.
  final double? windKmh;
}

/// Сводка о точке трека, показанная в нижней панели карты.
class TrackMapPointInfo {
  const TrackMapPointInfo({
    required this.km,
    this.nextCheckpoint,
    this.rows = const <TrackMapInfoRow>[],
  });

  final double km;

  /// Подпись следующего ПП и расстояние до него, уже отформатированные.
  final String? nextCheckpoint;

  /// Высота, покрытие, погода и прочие данные в этой части трека.
  final List<TrackMapInfoRow> rows;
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
/// Точки берём из колонок таблицы: старт, ПП и финиш ставятся в точку трека на
/// соответствующем километраже и получают лимит, план и стоянку. Авторские
/// `wpt` из GPX добавляются отдельными маркерами, если не совпали с ПП.
TrackMapTrack buildTrackMapTrack({
  required String id,
  required String label,
  required int colorValue,
  required ParsedTrack parsed,
  required List<String> distanceValues,
  required List<String> notes,
  List<String> limitTimes = const <String>[],
  List<String> planTimes = const <String>[],
  List<int> stopsSec = const <int>[],
  List<SurfaceRun> coverage = const <SurfaceRun>[],
  EnvironmentData? environment,
  bool isPrimary = false,
  int maxPoints = 8000,
  List<GpxWaypoint> extraWaypoints = const <GpxWaypoint>[],
}) {
  return TrackMapTrack(
    id: id,
    label: label,
    colorValue: colorValue,
    vertices: simplifyTrackVertices(parsed, maxPoints: maxPoints),
    markers: buildTrackMapMarkers(
      parsed,
      distanceValues,
      notes,
      limitTimes: limitTimes,
      planTimes: planTimes,
      stopsSec: stopsSec,
      environment: environment,
      extraWaypoints: extraWaypoints,
    ),
    coverage: coverage,
    lengthM: parsed.metrics.totalDistance2d,
    isPrimary: isPrimary,
  );
}

/// Слой точек на карте: знаковые места из отдельного GPX.
///
/// Такой слой не является дистанцией: длина нулевая, километраж точек не
/// считается. Короткие линии из файла (если они есть) рисуем как есть.
TrackMapTrack buildWaypointMapTrack({
  required String id,
  required String label,
  required int colorValue,
  required GpxWaypointFile file,
}) {
  return TrackMapTrack(
    id: id,
    label: label,
    colorValue: colorValue,
    vertices: [
      for (final segment in file.segments)
        [
          for (final point in segment)
            TrackMapVertex(point: LatLng(point.lat, point.lon)),
        ],
    ],
    markers: [
      for (final waypoint in file.waypoints)
        if (waypoint.lat.isFinite &&
            waypoint.lon.isFinite &&
            waypoint.name.trim().isNotEmpty)
          TrackMapMarker(
            point: LatLng(waypoint.lat, waypoint.lon),
            label: waypoint.name.trim(),
            kind: TrackMapMarkerKind.waypoint,
          ),
    ],
    lengthM: 0,
    isWaypointLayer: true,
  );
}

/// Упрощает трек до примерно [maxPoints] точек, сохраняя границы сегментов.
///
/// Для обзорной карты равномерное прореживание по шагу достаточно и работает
/// за один проход: 200 тысяч точек не должны превращаться в тяжёлую полилинию.
/// Вместе с координатой берём километраж и высоту: по ним линия красится в
/// режимах «подъём» и «покрытие».
List<List<TrackMapVertex>> simplifyTrackVertices(
  ParsedTrack parsed, {
  int maxPoints = 8000,
}) {
  final track = parsed.track;
  if (track.length == 0 || maxPoints <= 0) {
    return const <List<TrackMapVertex>>[];
  }
  final step = math.max(1, (track.length / maxPoints).ceil());
  final starts = track.segmentStarts;
  final cum = parsed.metrics.cumDist2d;
  final segments = <List<TrackMapVertex>>[];

  TrackMapVertex vertexAt(int index) {
    final ele = track.eles[index];
    return TrackMapVertex(
      point: LatLng(track.lats[index], track.lons[index]),
      distanceM: parsed.distanceFromStartM(cum[index]),
      elevationM: ele.isFinite ? ele : null,
    );
  }

  for (var index = 0; index < starts.length; index++) {
    final start = starts[index];
    final end = index + 1 < starts.length ? starts[index + 1] : track.length;
    if (end <= start) continue;

    final vertices = <TrackMapVertex>[];
    for (var i = start; i < end; i += step) {
      vertices.add(vertexAt(i));
    }
    final last = vertexAt(end - 1);
    if (vertices.isEmpty || vertices.last.point != last.point) {
      vertices.add(last);
    }
    if (vertices.isNotEmpty) segments.add(vertices);
  }
  return segments;
}

/// Упрощённые линии без дополнительных данных. Оставлено для тестов и для
/// случаев, когда нужна только геометрия.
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

/// Маркеры трека.
///
/// Основа — колонки таблицы: у ПП есть лимит, план и стоянка. Если километраж
/// в таблице не заполнен, показываем `wpt` из GPX. Авторские точки, которые не
/// совпали с ПП, добавляются отдельными маркерами.
List<TrackMapMarker> buildTrackMapMarkers(
  ParsedTrack parsed,
  List<String> distanceValues,
  List<String> notes, {
  List<String> limitTimes = const <String>[],
  List<String> planTimes = const <String>[],
  List<int> stopsSec = const <int>[],
  EnvironmentData? environment,
  List<GpxWaypoint> extraWaypoints = const <GpxWaypoint>[],
}) {
  final track = parsed.track;
  final waypoints = [
    for (final waypoint in [...track.waypoints, ...extraWaypoints])
      if (waypoint.lat.isFinite && waypoint.lon.isFinite)
        (
          point: LatLng(waypoint.lat, waypoint.lon),
          label: waypoint.name.trim(),
        ),
  ];

  TrackMapMarker waypointMarker(({LatLng point, String label}) waypoint) {
    final name = waypoint.label.isEmpty
        ? AppStrings.trackMapWaypoint
        : waypoint.label;
    final distance = waypointDistanceM(parsed, waypoint.point);
    return TrackMapMarker(
      point: waypoint.point,
      label: distance == null ? name : formatWaypointLabel(distance, name),
      distanceM: distance,
      kind: TrackMapMarkerKind.waypoint,
    );
  }

  if (track.length == 0 || distanceValues.isEmpty) {
    return [for (final waypoint in waypoints) waypointMarker(waypoint)];
  }

  final total = parsed.metrics.totalDistance2d;
  final limit = PaceTableCalculator.elapsedByColumn(
    limitTimes,
    columns: distanceValues.length,
  );
  final plan = PaceTableCalculator.elapsedByColumn(
    planTimes,
    columns: distanceValues.length,
  );
  final limitDays = PaceTableCalculator.computeDays(
    limitTimes,
    columns: distanceValues.length,
  );
  final planDays = PaceTableCalculator.computeDays(
    planTimes,
    columns: distanceValues.length,
  );

  int? clockAt(List<String> times, int index) =>
      index < times.length ? PaceTableCalculator.parseTime(times[index]) : null;

  final markers = <TrackMapMarker>[];
  for (var index = 0; index < distanceValues.length; index++) {
    final km = parseDistanceKm(distanceValues[index]);
    if (km == null || km < 0) continue;

    // Километраж таблицы отсчитывается от точки `Start`, а cumDist2d — от
    // первой точки трека. Подводку вычитаем и ограничиваем длиной трека.
    final targetM = (km * 1000 - parsed.startOffsetM).clamp(0.0, total);
    final pointIndex = parsed.metrics.indexAtDistance(targetM);
    final point = LatLng(track.lats[pointIndex], track.lons[pointIndex]);

    final isStart = index == 0;
    final isFinish = index == distanceValues.length - 1;
    final note = index < notes.length ? notes[index].trim() : '';
    final waypoint = _nearestWaypoint(waypoints, point);
    final label = isStart
        ? AppStrings.paceTrackStartLabel
        : isFinish
        ? AppStrings.paceTrackFinishLabel
        : waypoint != null && waypoint.isNotEmpty
        ? waypoint
        : (note.isEmpty ? AppStrings.trackMapCheckpoint(index) : note);

    // Без плана показываем погоду по лимитам: время прибытия всё равно
    // известно из строки «Лимит», и это лучше, чем пустой маркер.
    final arrival = plan[index] ?? limit[index];
    final markerWeather = environment == null || arrival == null
        ? null
        : _markerWeather(environment, km);
    markers.add(
      TrackMapMarker(
        point: point,
        label: label,
        kind: isStart
            ? TrackMapMarkerKind.start
            : isFinish
            ? TrackMapMarkerKind.finish
            : TrackMapMarkerKind.checkpoint,
        number: isStart || isFinish ? null : index,
        distanceM: km * 1000,
        limitMinutes: limit[index],
        planMinutes: plan[index],
        limitClockMinutes: clockAt(limitTimes, index),
        planClockMinutes: clockAt(planTimes, index),
        limitDay: index < limitDays.length ? limitDays[index] : 0,
        planDay: index < planDays.length ? planDays[index] : 0,
        stopSeconds: index < stopsSec.length ? stopsSec[index] : null,
        weather: markerWeather?.text,
        weatherWindKmh: markerWeather?.windKmh,
      ),
    );
  }

  // Авторские точки, которые не совпали с ПП, показываем отдельными маркерами.
  for (final waypoint in waypoints) {
    final matched = markers.any(
      (marker) =>
          haversineMeters(
            marker.point.latitude,
            marker.point.longitude,
            waypoint.point.latitude,
            waypoint.point.longitude,
          ) <
          200,
    );
    if (matched) continue;
    markers.add(waypointMarker(waypoint));
  }
  return markers;
}

/// Погода для маркера ПП: ближайшие сэмплы интерполируются по расстоянию.
({String text, double windKmh})? _markerWeather(
  EnvironmentData environment,
  double km,
) {
  if (!environment.hasForecast) return null;
  final reading = weatherAtDistance(environment.weather, km * 1000);
  if (reading == null) return null;
  String signed(double value) {
    final rounded = value.round();
    return rounded > 0 ? '+$rounded' : '$rounded';
  }

  String? precip(double value) {
    if (value < 0.05) return null;
    final text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  return (
    text: AppStrings.trackMapCheckpointWeatherText(
      temp: signed(reading.tempC),
      apparent: signed(reading.apparentC),
      precip: precip(reading.precipMm),
      wind: AppStrings.weatherWindValue(
        direction: reading.windDirectionDeg == null
            ? null
            : AppStrings.weatherWindDirection(reading.windDirectionDeg!),
        kmh: reading.windKmh,
      ),
    ),
    windKmh: reading.windKmh,
  );
}

/// Километраж произвольной точки карты от `Start` активного трека.
double? waypointDistanceM(ParsedTrack parsed, LatLng point) {
  final track = parsed.track;
  if (track.length == 0) return null;
  var bestIndex = 0;
  var bestMeters = double.infinity;
  for (var i = 0; i < track.length; i++) {
    final meters = haversineMeters(
      point.latitude,
      point.longitude,
      track.lats[i],
      track.lons[i],
    );
    if (meters < bestMeters) {
      bestMeters = meters;
      bestIndex = i;
    }
  }
  return parsed.distanceFromStartM(parsed.metrics.cumDist2d[bestIndex]);
}

String? _nearestWaypoint(
  List<({LatLng point, String label})> waypoints,
  LatLng point,
) {
  ({LatLng point, String label})? best;
  var bestMeters = 200.0;
  for (final waypoint in waypoints) {
    final meters = haversineMeters(
      point.latitude,
      point.longitude,
      waypoint.point.latitude,
      waypoint.point.longitude,
    );
    if (meters < bestMeters) {
      best = waypoint;
      bestMeters = meters;
    }
  }
  return best?.label;
}

/// Километраж таблицы: `«12,5»` или `«12.5»`.
double? parseDistanceKm(String value) {
  final normalized = value.trim().replaceAll(',', '.');
  if (normalized.isEmpty) return null;
  final parsed = double.tryParse(normalized);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}
