import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:ultra_run_calc/features/gpx/gpx_parser.dart';
import 'package:ultra_run_calc/features/gpx/gpx_track.dart';
import 'package:ultra_run_calc/features/gpx/parsed_track.dart';
import 'package:ultra_run_calc/features/gpx/track_metrics.dart';
import 'package:ultra_run_calc/features/map/track_map_data.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';

GpxTrack _track({
  required List<double> lats,
  required List<double> lons,
  List<int> segmentStarts = const [0],
  List<GpxWaypoint> waypoints = const [],
}) {
  final n = lats.length;
  return GpxTrack(
    lats: Float64List.fromList(lats),
    lons: Float64List.fromList(lons),
    eles: Float64List.fromList(List<double>.filled(n, double.nan)),
    segmentStarts: segmentStarts,
    waypoints: waypoints,
    droppedPoints: 0,
  );
}

ParsedTrack _parsed(GpxTrack track, {double startOffsetM = 0}) {
  return ParsedTrack(
    track: track,
    metrics: computeTrackMetrics(track),
    candidates: const [],
    totalAscentM: 0,
    totalDescentM: 0,
    startOffsetM: startOffsetM,
  );
}

void main() {
  test('упрощение сохраняет границы сегментов trkseg', () {
    final lats = List<double>.filled(100, 0);
    final lons = List<double>.generate(100, (i) => i * 0.0001);
    final track = _track(lats: lats, lons: lons, segmentStarts: const [0, 60]);

    final segments = simplifyTrackSegments(track, maxPoints: 10);

    expect(segments.length, 2);
    expect(segments[0].first, const LatLng(0, 0));
    expect(segments[0].last.longitude, closeTo(59 * 0.0001, 1e-12));
    expect(segments[0].length, lessThan(12));
    expect(segments[1].first, LatLng(0, 60 * 0.0001));
    expect(segments[1].last.longitude, closeTo(99 * 0.0001, 1e-12));
  });

  test('маркеры без wpt берутся из колонок таблицы', () {
    final track = _track(lats: const [0, 0, 0], lons: const [0, 0.0045, 0.009]);
    final parsed = _parsed(track);

    final markers = buildTrackMapMarkers(
      parsed,
      const ['0', '0,5', '1.0'],
      const ['', 'Брод', ''],
    );

    expect(markers.length, 3);
    expect(markers[0].kind, TrackMapMarkerKind.start);
    expect(markers[0].point.longitude, closeTo(0, 1e-9));
    expect(markers[1].kind, TrackMapMarkerKind.checkpoint);
    expect(markers[1].label, 'Брод');
    expect(markers[1].point.longitude, closeTo(0.0045, 1e-6));
    expect(markers[2].kind, TrackMapMarkerKind.finish);
    expect(markers[2].point.longitude, closeTo(0.009, 1e-6));
  });

  test('маркеры хранят стенное время таблицы и день через полночь', () {
    final track = _track(lats: const [0, 0, 0], lons: const [0, 0.0045, 0.009]);
    final parsed = _parsed(track);

    final markers = buildTrackMapMarkers(
      parsed,
      const ['0', '0.5', '1.0'],
      const ['', '', ''],
      limitTimes: const ['2200', '2300', '0100'],
      planTimes: const ['2215', '2330', '0130'],
    );

    expect(markers[0].limitClockMinutes, 22 * 60);
    expect(markers[1].limitClockMinutes, 23 * 60);
    expect(markers[2].limitClockMinutes, 1 * 60);
    expect(markers[2].limitDay, 1);
    expect(markers[2].planDay, 1);
    // Прошедшее время остаётся относительным и считается через полночь.
    expect(markers[1].limitMinutes, 60);
    expect(markers[2].limitMinutes, 180);
  });

  test('погода маркера берётся на плановое время и соседние точки', () {
    final track = _track(lats: const [0, 0, 0], lons: const [0, 0.0045, 0.009]);
    final parsed = _parsed(track);
    WeatherSample sample({
      required double distanceM,
      required DateTime timeUtc,
      required double temp,
    }) => WeatherSample(
      distanceM: distanceM,
      timeUtc: timeUtc,
      lat: 0,
      lon: 0,
      elevationM: 0,
      tempC: temp,
      apparentC: temp - 1,
      humidityPct: 60,
      precipMm: 0.2,
      rainMm: 0.2,
      et0Mm: 0,
      windKmh: 10,
      windDirectionDeg: 90,
      snowfallCm: 0,
      snowDepthM: 0,
      soilMoistureTop: 0.3,
      soilMoistureDeep: 0.3,
      soilMoistureEff: 0.3,
      freezingLevelM: 3000,
      mode: WeatherMode.forecast,
    );
    final environment = EnvironmentData(
      settings: const EnvironmentSettings(weatherEnabled: true),
      hasForecast: true,
      weather: [
        sample(distanceM: 0, timeUtc: DateTime.utc(2026, 7, 24, 4), temp: 10),
        sample(
          distanceM: 1000,
          timeUtc: DateTime.utc(2026, 7, 24, 5),
          temp: 20,
        ),
      ],
    );

    final markers = buildTrackMapMarkers(
      parsed,
      const ['0', '0.5', '1.0'],
      const ['', '', ''],
      planTimes: const ['1200', '1230', '1300'],
      environment: environment,
    );

    expect(markers[1].weather, isNotNull);
    expect(markers[1].weather, contains('+15°'));
    expect(markers[1].weather, contains('🌧 0.2 мм'));
    expect(markers[1].weather, contains('💨 ➡️ 2.8 м/с'));
  });

  test('wpt добавляется к отметкам таблицы', () {
    final track = _track(
      lats: const [0, 0, 0],
      lons: const [0, 0.0045, 0.009],
      waypoints: const [GpxWaypoint(name: 'Болото', lat: 10, lon: 20)],
    );
    final parsed = _parsed(track);

    final markers = buildTrackMapMarkers(
      parsed,
      const ['0', '1'],
      const ['', ''],
    );

    // Отметки таблицы остаются: у ПП есть лимит, план и стоянка. Авторский
    // wpt идёт отдельным маркером, потому что он далеко от трека.
    expect(markers.length, 3);
    expect(markers[0].kind, TrackMapMarkerKind.start);
    expect(markers[1].kind, TrackMapMarkerKind.finish);
    final waypoint = markers.last;
    expect(waypoint.kind, TrackMapMarkerKind.waypoint);
    expect(waypoint.label, endsWith('км · Болото'));
    expect(waypoint.point, const LatLng(10, 20));
  });

  test('маркеры учитывают подводку старта', () {
    final track = _track(lats: const [0, 0, 0], lons: const [0, 0.0045, 0.009]);
    // 100 м подводки: колонка 0,6 км попадает в первую точку трека.
    final parsed = _parsed(track, startOffsetM: 100);

    final markers = buildTrackMapMarkers(parsed, const [
      '0.1',
      '0.6',
    ], const []);

    expect(markers.first.point.longitude, closeTo(0, 1e-6));
    expect(markers.last.point.longitude, closeTo(0.0045, 1e-6));
  });

  test('bounds объединяет треки и отбрасывает пустые', () {
    final first = buildTrackMapTrack(
      id: 'a',
      label: 'A',
      colorValue: 0xFF000000,
      parsed: _parsed(_track(lats: const [10, 11], lons: const [20, 21])),
      distanceValues: const [],
      notes: const [],
    );
    final second = buildTrackMapTrack(
      id: 'b',
      label: 'B',
      colorValue: 0xFF000000,
      parsed: _parsed(_track(lats: const [5, 12], lons: const [18, 22])),
      distanceValues: const [],
      notes: const [],
    );

    final bounds = TrackMapData(title: 'Тест', tracks: [first, second]).bounds;

    expect(bounds, isNotNull);
    expect(bounds!.south, 5);
    expect(bounds.north, 12);
    expect(bounds.west, 18);
    expect(bounds.east, 22);
    expect(TrackMapData(title: 'Пусто', tracks: const []).bounds, isNull);
  });

  test('bounds учитывают маркеры-путевые точки', () {
    final withWaypoint = TrackMapTrack(
      id: 'w',
      label: 'W',
      colorValue: 0xFF000000,
      segments: const [
        [LatLng(10, 20), LatLng(11, 21)],
      ],
      markers: const [TrackMapMarker(point: LatLng(12, 22), label: 'Финиш')],
    );

    final bounds = withWaypoint.bounds;

    expect(bounds, isNotNull);
    expect(bounds!.north, 12);
    expect(bounds.east, 22);
  });

  test('слой знаковых мест — не дистанция и показывает имена точек', () {
    final file = parseWaypointsGpx(
      File('test/fixtures/mfu-landmarks.gpx').readAsStringSync(),
    );
    final layer = buildWaypointMapTrack(
      id: 'places',
      label: file.name,
      colorValue: 0xFF999999,
      file: file,
    );

    expect(layer.isWaypointLayer, isTrue);
    expect(layer.lengthM, 0);
    expect(layer.isEmpty, isFalse);
    expect(layer.vertices, hasLength(2));
    expect(layer.markers, hasLength(13));
    expect(
      layer.markers.every((m) => m.kind == TrackMapMarkerKind.waypoint),
      isTrue,
    );
    expect(layer.markers.map((m) => m.label), contains('озеро Утино'));
    expect(layer.bounds!.north, greaterThan(56.67));
  });

  test('внешние wpt подписывают ПП и добавляются отдельными маркерами', () {
    final track = _track(lats: const [0, 0, 0], lons: const [0, 0.0045, 0.009]);
    final parsed = _parsed(track);
    final external = [
      const GpxWaypoint(name: 'ПП Ширдау', lat: 0, lon: 0.0045),
      const GpxWaypoint(name: 'Дальняя точка', lat: 1, lon: 0),
    ];

    final markers = buildTrackMapMarkers(
      parsed,
      const ['0', '0.5', '1'],
      const ['', '', ''],
      extraWaypoints: external,
    );

    expect(markers[1].label, 'ПП Ширдау');
    final waypoint = markers
        .where((m) => m.kind == TrackMapMarkerKind.waypoint)
        .single;
    expect(waypoint.label, contains('Дальняя точка'));
    expect(waypoint.label, contains('км · '));
    expect(waypoint.distanceM, isNotNull);
  });
}
