import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ultra_run_calc/features/gpx/elevation_profile.dart';
import 'package:ultra_run_calc/features/map/main_track_style.dart';
import 'package:ultra_run_calc/features/map/track_map_data.dart';
import 'package:ultra_run_calc/features/pace/elevation_chart_view.dart'
    show gradeColor, surfaceOverlayColor;
import 'package:ultra_run_calc/features/pace/environment_data.dart';

const int _red = 0xFFFF0000;
const int _green = 0xFF00FF00;

TrackMapTrack _track({
  required List<TrackMapVertex> vertices,
  List<SurfaceRun> coverage = const <SurfaceRun>[],
  bool primary = true,
  int colorValue = _red,
}) {
  return TrackMapTrack(
    id: 'track',
    label: 'Track',
    colorValue: colorValue,
    vertices: <List<TrackMapVertex>>[vertices],
    coverage: coverage,
    isPrimary: primary,
  );
}

TrackMapVertex _vertex(
  double lat,
  double lon, {
  required double distanceM,
  double? elevationM,
}) {
  return TrackMapVertex(
    point: LatLng(lat, lon),
    distanceM: distanceM,
    elevationM: elevationM,
  );
}

SurfaceRun _run({
  required double startM,
  required double endM,
  required SurfaceType type,
}) {
  return SurfaceRun(
    startM: startM,
    endM: endM,
    type: type,
    wetness: Wetness.dry,
    confidence: 1,
  );
}

void main() {
  test('color mode returns one polyline per segment', () {
    final track = _track(
      vertices: <TrackMapVertex>[
        _vertex(56, 40, distanceM: 0),
        _vertex(56.001, 40.001, distanceM: 100),
        _vertex(56.002, 40.002, distanceM: 200),
      ],
    );

    final lines = buildTrackPolylines(
      track,
      display: MainTrackDisplay.color,
      strokeWidth: 4,
    );

    expect(lines, hasLength(1));
    expect(lines.single.color, const Color(_red));
    expect(lines.single.strokeWidth, 4);
    expect(lines.single.borderStrokeWidth, 1.2);
  });

  test('secondary track has no primary border', () {
    final track = _track(
      vertices: <TrackMapVertex>[
        _vertex(56, 40, distanceM: 0),
        _vertex(56.001, 40.001, distanceM: 100),
      ],
      primary: false,
    );

    final lines = buildTrackPolylines(
      track,
      display: MainTrackDisplay.elevation,
      strokeWidth: 2,
    );

    expect(lines.single.borderStrokeWidth, 0);
  });

  test('elevation mode falls back to a solid color without elevation', () {
    final track = _track(
      vertices: <TrackMapVertex>[
        _vertex(56, 40, distanceM: 0),
        _vertex(56.001, 40.001, distanceM: 100),
      ],
    );

    final lines = buildTrackPolylines(
      track,
      display: MainTrackDisplay.elevation,
      strokeWidth: 4,
    );

    expect(lines, hasLength(1));
    expect(lines.single.color, const Color(_red));
  });

  test('elevation mode splits the line by grade colors', () {
    final track = _track(
      vertices: <TrackMapVertex>[
        _vertex(56, 40, distanceM: 0, elevationM: 100),
        _vertex(56.001, 40.001, distanceM: 100, elevationM: 200),
        _vertex(56.002, 40.002, distanceM: 200, elevationM: 210),
      ],
    );

    final lines = buildTrackPolylines(
      track,
      display: MainTrackDisplay.elevation,
      strokeWidth: 4,
    );

    expect(lines, hasLength(2));
    expect(lines.map((line) => line.color).toSet(), <Color>{
      gradeColor(gradeBand(1.0)),
      gradeColor(gradeBand(0.1)),
    });
  });

  test('coverage mode uses surface runs and ignores unknown parts', () {
    final track = _track(
      vertices: <TrackMapVertex>[
        _vertex(56, 40, distanceM: 0),
        _vertex(56.001, 40.001, distanceM: 100),
        _vertex(56.002, 40.002, distanceM: 200),
        _vertex(56.003, 40.003, distanceM: 300),
      ],
      coverage: <SurfaceRun>[
        _run(startM: 0, endM: 150, type: SurfaceType.asphalt),
        _run(startM: 150, endM: 300, type: SurfaceType.mud),
      ],
    );

    final lines = buildTrackPolylines(
      track,
      display: MainTrackDisplay.coverage,
      strokeWidth: 4,
    );

    expect(lines, isNotEmpty);
    expect(lines.map((line) => line.color).toSet(), <Color>{
      surfaceOverlayColor(SurfaceType.asphalt),
      surfaceOverlayColor(SurfaceType.mud),
    });
  });

  test('coverage mode falls back when there are no runs', () {
    final track = _track(
      vertices: <TrackMapVertex>[
        _vertex(56, 40, distanceM: 0),
        _vertex(56.001, 40.001, distanceM: 100),
      ],
    );

    final lines = buildTrackPolylines(
      track,
      display: MainTrackDisplay.coverage,
      strokeWidth: 4,
    );

    expect(lines.single.color, const Color(_red));
  });

  test('overlap halos are empty without secondary tracks', () {
    final primary = _track(
      vertices: <TrackMapVertex>[
        _vertex(56, 40, distanceM: 0),
        _vertex(56.001, 40.001, distanceM: 100),
      ],
    );

    expect(buildOverlapHalos(primary: primary, secondary: const []), isEmpty);
  });

  test('overlap halos follow a nearby secondary track', () {
    final primary = _track(
      vertices: <TrackMapVertex>[
        _vertex(56, 40, distanceM: 0),
        _vertex(56.001, 40.001, distanceM: 100),
      ],
    );
    final secondary = _track(
      vertices: <TrackMapVertex>[
        _vertex(56.00002, 40.00002, distanceM: 0),
        _vertex(56.0005, 40.0005, distanceM: 50),
        _vertex(56.00102, 40.00102, distanceM: 100),
      ],
      primary: false,
      colorValue: _green,
    );

    final halos = buildOverlapHalos(
      primary: primary,
      secondary: <TrackMapTrack>[secondary],
    );

    expect(halos, isNotEmpty);
    expect(halos.single.color, const Color(_green).withValues(alpha: 0.95));
    expect(
      halos.single.strokeWidth,
      primaryTrackWidth + 2 * overlapBorderWidth,
    );
    expect(halos.single.pattern, isNotNull);
  });
}
