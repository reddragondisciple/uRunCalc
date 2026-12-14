import 'dart:math' as math;
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'gpx_track.dart';

/// Лимиты из ТЗ: больше — отказ с сообщением.
const int gpxMaxPoints = 200000;
const int gpxMaxBytes = 50 * 1024 * 1024;

/// Точки ближе этого шага (2D, м) внутри сегмента считаются дубликатами.
const double gpxMinStepMeters = 0.5;

/// Разбирает GPX. Берёт первый `trk`, в котором есть точки.
///
/// Чистая функция: без Flutter и без файловой системы.
GpxTrack parseGpx(String source) {
  if (source.length > gpxMaxBytes) {
    throw const GpxFormatException('Файл больше 50 МБ');
  }

  final XmlDocument document;
  try {
    document = XmlDocument.parse(source);
  } on XmlException catch (error) {
    throw GpxFormatException('Не удалось разобрать XML: ${error.message}');
  }

  final root = document.rootElement;
  if (root.name.local != 'gpx') {
    throw const GpxFormatException('Это не GPX-файл');
  }

  final waypoints = readGpxWaypoints(root);

  final selected = _selectTrackPoints(root);
  if (selected == null) {
    throw const GpxFormatException('В файле нет трека с точками');
  }
  final segments = selected.segments;
  final trackElement = selected.track;

  final lats = <double>[];
  final lons = <double>[];
  final eles = <double>[];
  final times = <double>[];
  final hearts = <double>[];
  final segmentStarts = <int>[];
  var dropped = 0;

  for (final points in segments) {
    if (points.isEmpty) continue;
    final segmentStart = lats.length;
    segmentStarts.add(segmentStart);

    for (final pt in points) {
      final lat = _number(pt, 'lat');
      final lon = _number(pt, 'lon');
      if (lat == null || lon == null) {
        dropped++;
        continue;
      }
      if (lats.length >= gpxMaxPoints) {
        throw const GpxFormatException('Больше 200 000 точек');
      }

      final inSegment = lats.length > segmentStart;
      if (inSegment &&
          haversineMeters(lats.last, lons.last, lat, lon) < gpxMinStepMeters) {
        dropped++;
        continue;
      }

      lats.add(lat);
      lons.add(lon);
      eles.add(_number(pt, 'ele') ?? double.nan);
      times.add(_timeSeconds(pt));
      hearts.add(_heartRate(pt));
    }
  }

  if (lats.length < 2) {
    throw const GpxFormatException('Слишком мало точек для трека');
  }

  final totals = _trackTotals(trackElement);
  return GpxTrack(
    lats: Float64List.fromList(lats),
    lons: Float64List.fromList(lons),
    eles: Float64List.fromList(eles),
    timesSec: Float64List.fromList(times),
    heartRates: Float64List.fromList(hearts),
    segmentStarts: segmentStarts,
    waypoints: waypoints,
    droppedPoints: dropped,
    deviceTotalDistanceM: totals.distanceM,
    deviceTotalTimeSec: totals.timeSec,
  );
}

/// Выбирает точки первого трека с точками; если треков нет — `rte/rtept`.
///
/// Возвращает сегменты в порядке файла и сам `trk` (для `<extensions>`).
/// `null` — в файле нет ни трека, ни маршрута с точками.
({List<List<XmlElement>> segments, XmlElement? track})? _selectTrackPoints(
  XmlElement root,
) {
  for (final trk in _children(root, 'trk')) {
    final candidates = [
      for (final seg in _children(trk, 'trkseg'))
        _children(seg, 'trkpt').toList(),
    ];
    if (candidates.any((points) => points.isNotEmpty)) {
      return (segments: candidates, track: trk);
    }
  }
  // Suunto и другие планировщики часто отдают маршрут как `rte/rtept`,
  // без `trk`. Для расчёта высот и покрытия такой файл подходит так же,
  // как трек: времени в нём нет, поэтому hasTime останется false.
  final routes = [
    for (final rte in _children(root, 'rte')) _children(rte, 'rtept').toList(),
  ];
  if (routes.any((points) => points.isNotEmpty)) {
    return (segments: routes, track: null);
  }
  return null;
}

/// Возвращает GPX с добавленными или заменёнными `<ele>` в точках трека.
///
/// [elevations] — по одной высоте на точку в порядке [parseGpx]: после
/// отбрасывания битых координат и дубликатов ближе [gpxMinStepMeters].
/// Остальные элементы, атрибуты и `<extensions>` сохраняются. Нужен для
/// импорта: примерные высоты из рельефа записываются в сохранённый GPX.
String gpxWithElevations(String source, List<double> elevations) {
  if (source.length > gpxMaxBytes) {
    throw const GpxFormatException('Файл больше 50 МБ');
  }

  final XmlDocument document;
  try {
    document = XmlDocument.parse(source);
  } on XmlException catch (error) {
    throw GpxFormatException('Не удалось разобрать XML: ${error.message}');
  }

  final root = document.rootElement;
  if (root.name.local != 'gpx') {
    throw const GpxFormatException('Это не GPX-файл');
  }
  final selected = _selectTrackPoints(root);
  if (selected == null) {
    throw const GpxFormatException('В файле нет трека с точками');
  }

  var index = 0;
  for (final points in selected.segments) {
    var hasPrevious = false;
    var previousLat = 0.0;
    var previousLon = 0.0;
    for (final point in points) {
      final lat = _number(point, 'lat');
      final lon = _number(point, 'lon');
      if (lat == null || lon == null) continue;
      if (hasPrevious &&
          haversineMeters(previousLat, previousLon, lat, lon) <
              gpxMinStepMeters) {
        continue;
      }
      if (index >= elevations.length) {
        throw const GpxFormatException('Не хватает высот для точек трека');
      }
      final elevation = elevations[index++];
      if (!elevation.isFinite) {
        throw const GpxFormatException('Высота точки не является числом');
      }
      _setElevation(point, elevation);
      hasPrevious = true;
      previousLat = lat;
      previousLon = lon;
    }
  }
  if (index != elevations.length) {
    throw const GpxFormatException('Высот больше, чем точек трека');
  }

  final result = document.toXmlString();
  if (result.length > gpxMaxBytes) {
    throw const GpxFormatException('Файл с высотами больше 50 МБ');
  }
  return result;
}

void _setElevation(XmlElement point, double elevation) {
  final text = elevation.toStringAsFixed(1);
  for (final child in _children(point, 'ele')) {
    child.innerText = text;
    return;
  }
  point.prepend(XmlElement(XmlName('ele'), [], [XmlText(text)]));
}

/// Итоги из `<extensions>` первого трека: `totalDistance`, `totalTime`.
({double? distanceM, double? timeSec}) _trackTotals(XmlElement? track) {
  if (track == null) return (distanceM: null, timeSec: null);
  double? distance;
  double? time;
  for (final extensions in _children(track, 'extensions')) {
    distance ??= _positiveDouble(_childText(extensions, 'totalDistance'));
    time ??= _positiveDouble(_childText(extensions, 'totalTime'));
  }
  return (distanceM: distance, timeSec: time);
}

double? _positiveDouble(String? raw) {
  if (raw == null) return null;
  final value = double.tryParse(raw.trim());
  return value != null && value.isFinite && value > 0 ? value : null;
}

/// GPX-файл с точками: чекпойнты или знаковые места.
///
/// В отличие от [GpxTrack], такой файл может не содержать трека вовсе.
/// Короткие `trk/trkseg` или `rte/rtept`, если они есть, сохраняются как
/// линии для карты, но не считаются дистанцией.
class GpxWaypointFile {
  const GpxWaypointFile({
    required this.name,
    required this.waypoints,
    required this.segments,
  });

  final String name;
  final List<GpxWaypoint> waypoints;
  final List<List<GpxGeoPoint>> segments;

  bool get isEmpty => waypoints.isEmpty && segments.isEmpty;
}

/// Разбирает GPX как набор точек, не требуя наличия трека.
///
/// Используется для отдельных файлов чекпойнтов и знаковых мест. Ограничения
/// по размеру и формату такие же, как у [parseGpx].
GpxWaypointFile parseWaypointsGpx(String source) {
  if (source.length > gpxMaxBytes) {
    throw const GpxFormatException('Файл больше 50 МБ');
  }

  final XmlDocument document;
  try {
    document = XmlDocument.parse(source);
  } on XmlException catch (error) {
    throw GpxFormatException('Не удалось разобрать XML: ${error.message}');
  }

  final root = document.rootElement;
  if (root.name.local != 'gpx') {
    throw const GpxFormatException('Это не GPX-файл');
  }

  final waypoints = readGpxWaypoints(root);
  final segments = _readWaypointFileSegments(root);
  final result = GpxWaypointFile(
    name: _waypointFileName(root),
    waypoints: waypoints,
    segments: segments,
  );
  if (result.isEmpty) {
    throw const GpxFormatException('В файле нет точек');
  }
  return result;
}

/// Читает все `wpt` корневого элемента: имя и координаты.
List<GpxWaypoint> readGpxWaypoints(XmlElement root) {
  final result = <GpxWaypoint>[];
  for (final wpt in _children(root, 'wpt')) {
    final lat = _number(wpt, 'lat');
    final lon = _number(wpt, 'lon');
    if (lat == null || lon == null) continue;
    result.add(
      GpxWaypoint(name: _childText(wpt, 'name') ?? '', lat: lat, lon: lon),
    );
  }
  return result;
}

String _waypointFileName(XmlElement root) {
  for (final trk in _children(root, 'trk')) {
    final name = _childText(trk, 'name');
    if (name != null && name.trim().isNotEmpty) return name.trim();
  }
  for (final rte in _children(root, 'rte')) {
    final name = _childText(rte, 'name');
    if (name != null && name.trim().isNotEmpty) return name.trim();
  }
  return '';
}

List<List<GpxGeoPoint>> _readWaypointFileSegments(XmlElement root) {
  final sources = <List<XmlElement>>[];
  for (final trk in _children(root, 'trk')) {
    for (final seg in _children(trk, 'trkseg')) {
      sources.add(_children(seg, 'trkpt').toList());
    }
  }
  for (final rte in _children(root, 'rte')) {
    sources.add(_children(rte, 'rtept').toList());
  }

  final result = <List<GpxGeoPoint>>[];
  for (final points in sources) {
    final segment = <GpxGeoPoint>[];
    for (final pt in points) {
      final lat = _number(pt, 'lat');
      final lon = _number(pt, 'lon');
      if (lat == null || lon == null) continue;
      if (segment.isNotEmpty &&
          haversineMeters(segment.last.lat, segment.last.lon, lat, lon) <
              gpxMinStepMeters) {
        continue;
      }
      segment.add(GpxGeoPoint(lat, lon));
    }
    if (segment.isNotEmpty) result.add(segment);
  }
  return result;
}

/// Расстояние по большому кругу, метры.
double haversineMeters(double lat1, double lon1, double lat2, double lon2) {
  const earthRadius = 6371000.0;
  final phi1 = lat1 * math.pi / 180;
  final phi2 = lat2 * math.pi / 180;
  final dPhi = (lat2 - lat1) * math.pi / 180;
  final dLambda = (lon2 - lon1) * math.pi / 180;
  final a =
      math.pow(math.sin(dPhi / 2), 2) +
      math.cos(phi1) * math.cos(phi2) * math.pow(math.sin(dLambda / 2), 2);
  return 2 * earthRadius * math.asin(math.min(1.0, math.sqrt(a.toDouble())));
}

Iterable<XmlElement> _children(XmlNode parent, String localName) {
  return parent.children.whereType<XmlElement>().where(
    (element) => element.name.local == localName,
  );
}

String? _childText(XmlElement parent, String localName) {
  for (final child in _children(parent, localName)) {
    return child.innerText.trim();
  }
  return null;
}

/// Число из атрибута (`lat`, `lon`) или дочернего элемента (`ele`).
double? _number(XmlElement element, String name) {
  final raw = element.getAttribute(name) ?? _childText(element, name);
  if (raw == null) return null;
  final value = double.tryParse(raw.trim());
  if (value == null || !value.isFinite) return null;
  return value;
}

/// Пульс точки, уд/мин. `NaN`, если `hr` нет или он битый.
double _heartRate(XmlElement element) {
  final attribute = element.getAttribute('hr');
  if (attribute != null) {
    final value = double.tryParse(attribute.trim());
    if (value != null && value.isFinite && value > 0) return value;
  }
  for (final node in element.descendants.whereType<XmlElement>()) {
    if (node.name.local != 'hr') continue;
    final value = double.tryParse(node.innerText.trim());
    if (value != null && value.isFinite && value > 0) return value;
  }
  return double.nan;
}

/// Время точки в epoch seconds UTC. `NaN`, если `time` нет или он битый.
double _timeSeconds(XmlElement element) {
  final raw = _childText(element, 'time');
  if (raw == null || raw.isEmpty) return double.nan;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return double.nan;
  return parsed.toUtc().millisecondsSinceEpoch / 1000.0;
}
