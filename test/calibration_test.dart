import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/track_parse.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/pace_prediction.dart';
import 'package:ultra_run_calc/features/pace/weather_summary.dart';

CalibrationTrack _track({
  required String id,
  required CalibrationTrackKind kind,
  Map<SurfaceType, ({double km, double pace})>? classes,
  double? overallPace,
  double km = 10,
  bool referenceOnly = false,
  List<CalibrationSnowBin> snowBins = const [],
}) {
  final aggregates = <SurfaceType, CalibrationAggregate>{};
  var distance = 0.0;
  var seconds = 0.0;
  if (classes != null) {
    for (final entry in classes.entries) {
      final value = entry.value;
      aggregates[entry.key] = CalibrationAggregate(
        distanceM: value.km * 1000,
        flatSec: value.pace * value.km,
      );
      distance += value.km;
      seconds += value.pace * value.km;
    }
  } else {
    distance = km;
    seconds = (overallPace ?? 300) * km;
  }
  return CalibrationTrack(
    id: id,
    name: id,
    kind: kind,
    totalKm: distance,
    movingKm: distance,
    ascentM: 0,
    flatPaceSecPerKm: distance > 0 ? seconds / distance : 0,
    classifiedShare: classes == null ? 0 : 1,
    referenceOnly: referenceOnly,
    classes: aggregates,
    snowBins: snowBins,
    createdAt: DateTime.utc(2026, 1, 1),
  );
}

String _gpx({int points = 12, int seconds = 30}) {
  final start = DateTime.utc(2026, 1, 1);
  final buffer = StringBuffer('<gpx><trk><trkseg>');
  for (var i = 0; i < points; i++) {
    final lat = 55 + i * 100 / 111111;
    final time = start.add(Duration(seconds: i * seconds)).toIso8601String();
    buffer.write(
      '<trkpt lat="$lat" lon="37"><ele>100</ele><time>$time</time></trkpt>',
    );
  }
  buffer.write('</trkseg></trk></gpx>');
  return buffer.toString();
}

String _fadeGpx({
  int intervals = 30,
  double stepM = 100,
  int startSec = 20,
  int endSec = 35,
}) {
  final start = DateTime.utc(2026, 1, 1);
  final buffer = StringBuffer('<gpx><trk><trkseg>');
  var lat = 55.0;
  var seconds = 0;
  void point() {
    final time = start.add(Duration(seconds: seconds)).toIso8601String();
    buffer.write(
      '<trkpt lat="$lat" lon="37"><ele>100</ele><time>$time</time></trkpt>',
    );
  }

  point();
  for (var i = 0; i < intervals; i++) {
    final sec = (startSec + (endSec - startSec) * i / (intervals - 1)).round();
    lat += stepM / 111111;
    seconds += sec;
    point();
  }
  buffer.write('</trkseg></trk></gpx>');
  return buffer.toString();
}

String _climbGpx({
  int points = 111,
  double stepM = 10,
  double grade = 0.2,
  int seconds = 20,
}) {
  final start = DateTime.utc(2026, 1, 1);
  final buffer = StringBuffer('<gpx><trk><trkseg>');
  var lat = 55.0;
  var ele = 100.0;
  for (var i = 0; i < points; i++) {
    final time = start.add(Duration(seconds: i * seconds)).toIso8601String();
    buffer.write(
      '<trkpt lat="$lat" lon="37"><ele>$ele</ele>'
      '<time>$time</time></trkpt>',
    );
    lat += stepM / 111111;
    ele += stepM * grade;
  }
  buffer.write('</trkseg></trk></gpx>');
  return buffer.toString();
}

void main() {
  group('buildCalibrationTrack', () {
    test('крутой подъём не считается остановкой', () {
      final parsed = parseTrackContent(
        content: _climbGpx(),
        withCandidates: false,
      ).parsed!;
      final built = buildCalibrationTrack(
        id: 'climb',
        name: 'climb.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      );

      final track = built.track!;
      expect(track.movingKm, closeTo(1.1, 0.02));
      expect(track.movingSec, closeTo(2200, 1));
      expect(track.flatPaceSecPerKm.isFinite, isTrue);
      expect(track.flatPaceSecPerKm, greaterThan(0));
    });

    test('полное время трека хранится от первой до последней точки', () {
      final parsed = parseTrackContent(
        content: _gpx(points: 12, seconds: 30),
        withCandidates: false,
      ).parsed!;
      final track = buildCalibrationTrack(
        id: 'full-time',
        name: 'full-time.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      ).track!;

      expect(track.elapsedSec, closeTo(330, 1e-6));
    });

    test('GPS-дрейф на крутом уклоне остаётся за пределами ходового', () {
      final start = DateTime.utc(2026, 1, 1);
      final steps = [
        for (var i = 0; i < 60; i++) 10.0,
        // Дрейф: 1 м за 20 с на подъёме. GAP-скорость ~0.125 м/с — не бег.
        for (var i = 0; i < 10; i++) 1.0,
        for (var i = 0; i < 50; i++) 10.0,
      ];
      final buffer = StringBuffer('<gpx><trk><trkseg>');
      var lat = 55.0;
      var ele = 100.0;
      var seconds = 0;
      void writePoint() {
        final time = start.add(Duration(seconds: seconds)).toIso8601String();
        buffer.write(
          '<trkpt lat="$lat" lon="37"><ele>$ele</ele>'
          '<time>$time</time></trkpt>',
        );
      }

      writePoint();
      for (final step in steps) {
        lat += step / 111111;
        ele += step * 0.2;
        seconds += 20;
        writePoint();
      }
      buffer.write('</trkseg></trk></gpx>');

      final parsed = parseTrackContent(
        content: buffer.toString(),
        withCandidates: false,
      ).parsed!;
      final track = buildCalibrationTrack(
        id: 'drift',
        name: 'drift.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      ).track!;

      expect(track.movingKm, closeTo(1.1, 0.02));
      expect(track.movingSec, closeTo(2200, 1));
    });

    test('погода сохраняется в множителе окружения', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final weather = WeatherSummary(
        mode: WeatherMode.historical,
        tempMinC: -6,
        tempMaxC: -5,
        snowDepthMinM: 0.20,
        snowDepthMaxM: 0.22,
      );
      final built = buildCalibrationTrack(
        id: 'snow',
        name: 'snow.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
        surfaceRuns: const [
          SurfaceRun(
            startM: 0,
            endM: 2000,
            type: SurfaceType.dirt,
            wetness: Wetness.dry,
            confidence: 1,
            surfaceFactor: 1.2,
            heatFactor: 1.1,
            snowFactor: 1.13636,
            factor: 1.5,
            shoeFactor: 1.0,
          ),
        ],
        weather: weather,
      );

      final track = built.track!;
      final aggregate = track.classes[SurfaceType.dirt]!;
      expect(track.hasWeatherNormalization, isTrue);
      expect(aggregate.environmentFactor, closeTo(1.5, 1e-9));
      final normalized = asphaltEquivalentFlatPace(
        track,
        FactorProfile.defaults(),
      );
      expect(normalized, closeTo(track.flatPaceSecPerKm / 1.5, 0.5));

      final restored = CalibrationTrack.tryFromJson(track.toJson())!;
      expect(
        restored.classes[SurfaceType.dirt]!.environmentFactor,
        closeTo(1.5, 1e-9),
      );
    });

    test('усталость измеряется по началу и концу трека', () {
      final parsed = parseTrackContent(
        content: _fadeGpx(),
        withCandidates: false,
      ).parsed!;
      final track = buildCalibrationTrack(
        id: 'fade',
        name: 'fade.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      ).track!;

      expect(track.fatigueStartPaceSecPerKm, closeTo(215, 10));
      expect(track.fatigueEndPaceSecPerKm, closeTo(335, 15));
      expect(track.fatiguePct, closeTo(56, 10));
      final restored = CalibrationTrack.tryFromJson(track.toJson())!;
      expect(restored.fatiguePct, closeTo(track.fatiguePct!, 1e-9));
      expect(
        restored.fatigueStartPaceSecPerKm,
        closeTo(track.fatigueStartPaceSecPerKm!, 1e-9),
      );
      expect(
        restored.fatigueEndPaceSecPerKm,
        closeTo(track.fatigueEndPaceSecPerKm!, 1e-9),
      );
    });

    test('трек разбивается на сегменты для усталостной модели', () {
      final parsed = parseTrackContent(
        content: _fadeGpx(intervals: 30),
        withCandidates: false,
      ).parsed!;
      final track = buildCalibrationTrack(
        id: 'segments',
        name: 'segments.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      ).track!;

      expect(track.segments, isNotEmpty);
      final totalM = track.segments.fold<double>(
        0,
        (sum, segment) => sum + segment.distanceM,
      );
      expect(totalM, closeTo(track.movingKm * 1000, 1));
      expect(
        track.segments.every((segment) => segment.normalizedPaceSecPerKm > 0),
        isTrue,
      );
      final restored = CalibrationTrack.tryFromJson(track.toJson())!;
      expect(restored.segments, hasLength(track.segments.length));
      expect(
        restored.segments.first.normalizedPaceSecPerKm,
        closeTo(track.segments.first.normalizedPaceSecPerKm, 1e-6),
      );
    });

    test('усталость убирается из снежных корзин', () {
      final parsed = parseTrackContent(
        content: _fadeGpx(),
        withCandidates: false,
      ).parsed!;
      final run = const SurfaceRun(
        startM: 0,
        endM: 4000,
        type: SurfaceType.dirt,
        wetness: Wetness.dry,
        confidence: 1,
        surfaceFactor: 1.05,
        heatFactor: 1.0,
        snowFactor: 1.1,
        factor: 1.155,
        effectiveSnowDepthM: 0.25,
        tempC: -8,
        crustFactor: 1.0,
      );
      final track = buildCalibrationTrack(
        id: 'fade-snow',
        name: 'fade-snow.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
        surfaceRuns: [run],
      ).track!;

      expect(track.fatiguePct!, greaterThan(40));
      expect(track.snowBins, hasLength(1));
      // Без поправки средний темп был бы около 275/1.05 = 262 с/км;
      // после снятия усталости он близок к свежему темпу начала трека.
      expect(
        track.snowBins.single.adjustedFlatPaceSecPerKm,
        closeTo(215 / 1.05, 12),
      );
    });

    test('снежный сценарий сохраняет снежные корзины с глубиной', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final built = buildCalibrationTrack(
        id: 'snow',
        name: 'snow.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
        surfaceRuns: const [
          SurfaceRun(
            startM: 0,
            endM: 2000,
            type: SurfaceType.dirt,
            wetness: Wetness.dry,
            confidence: 1,
            surfaceFactor: 1.05,
            heatFactor: 1.0,
            snowFactor: 1.1,
            factor: 1.155,
            effectiveSnowDepthM: 0.25,
            tempC: -8,
            crustFactor: 1.0,
          ),
        ],
      );

      final track = built.track!;
      // Базовое покрытие остаётся тем, что под снегом, а не подменяется.
      expect(track.classes.keys, [SurfaceType.dirt]);
      expect(track.snowBins, hasLength(1));
      final bin = track.snowBins.single;
      expect(bin.tempC, closeTo(-8, 0.001));
      expect(bin.effectiveDepthM, closeTo(0.25, 0.001));
      expect(
        bin.adjustedFlatSec,
        closeTo(track.classes[SurfaceType.dirt]!.flatSec / 1.05, 1e-6),
      );

      final restored = CalibrationTrack.tryFromJson(track.toJson())!;
      expect(restored.snowBins, hasLength(1));
      expect(restored.snowBins.single.effectiveDepthM, closeTo(0.25, 1e-6));
      expect(restored.snowBins.single.tempC, closeTo(-8, 1e-6));
    });

    test('нормы погоды и старые сводки не нормализуют темп', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final run = const SurfaceRun(
        startM: 0,
        endM: 2000,
        type: SurfaceType.dirt,
        wetness: Wetness.dry,
        confidence: 1,
        factor: 1.5,
        shoeFactor: 1.0,
      );
      final normals = buildCalibrationTrack(
        id: 'normals',
        name: 'normals.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
        surfaceRuns: [run],
        weather: const WeatherSummary(
          mode: WeatherMode.normals,
          tempMinC: -6,
          tempMaxC: -5,
          snowDepthMaxM: 0.2,
        ),
      ).track!;
      expect(normals.hasWeatherNormalization, isFalse);
      expect(normals.classes[SurfaceType.dirt]!.environmentFactor, isNull);

      final legacy = Map<String, dynamic>.from(normals.toJson());
      final classes = Map<String, dynamic>.from(legacy['classes'] as Map);
      final dirt = Map<String, dynamic>.from(classes['dirt'] as Map)
        ..remove('env');
      classes['dirt'] = dirt;
      legacy['classes'] = classes;
      final old = CalibrationTrack.tryFromJson(legacy)!;
      expect(old.classes[SurfaceType.dirt]!.environmentFactor, isNull);
      expect(
        asphaltEquivalentFlatPace(old, FactorProfile.defaults()),
        closeTo(
          old.flatPaceSecPerKm /
              FactorProfile.defaults().surface[SurfaceType.dirt]!,
          0.5,
        ),
      );
    });

    test('множитель окружения складывается с весом по длине', () {
      final merged =
          const CalibrationAggregate(
            distanceM: 100,
            flatSec: 100,
            environmentFactor: 1.2,
          ) +
          const CalibrationAggregate(
            distanceM: 300,
            flatSec: 300,
            environmentFactor: 1.6,
          );
      expect(merged.distanceM, 400);
      expect(merged.flatSec, 400);
      expect(merged.environmentFactor, closeTo(1.5, 1e-9));
    });

    test('время по дистанции интерполируется по треку', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      expect(calibrationElapsedSecAt(parsed, 0), closeTo(0, 1e-9));
      expect(calibrationElapsedSecAt(parsed, 550), closeTo(165, 2));
      expect(calibrationElapsedSecAt(parsed, 2000), closeTo(330, 2));
    });

    test('считает ровный темп и раскладывает покрытие по участкам', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final built = buildCalibrationTrack(
        id: 'a',
        name: 'flat.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
        surfaceRuns: const [
          SurfaceRun(
            startM: 0,
            endM: 500,
            type: SurfaceType.asphalt,
            wetness: Wetness.dry,
            confidence: 1,
          ),
          SurfaceRun(
            startM: 500,
            endM: 1200,
            type: SurfaceType.dirt,
            wetness: Wetness.dry,
            confidence: 1,
          ),
        ],
      );

      final track = built.track!;
      expect(track.flatPaceSecPerKm, closeTo(300, 1));
      expect(track.timedPaceSecPerKm, closeTo(300, 1));
      expect(track.classifiedShare, closeTo(1, 0.01));
      expect(track.classes[SurfaceType.asphalt]!.distanceM, closeTo(500, 1));
      expect(track.classes[SurfaceType.dirt]!.distanceM, closeTo(600, 1));
    });

    test('фактический темп не меняется от обуви, ровный — меняется', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final road = buildCalibrationTrack(
        id: 'road',
        name: 'road.gpx',
        kind: CalibrationTrackKind.asphalt,
        parsed: parsed,
        shoe: ShoeKind.road,
      ).track!;
      final trail = buildCalibrationTrack(
        id: 'trail',
        name: 'trail.gpx',
        kind: CalibrationTrackKind.asphalt,
        parsed: parsed,
        shoe: ShoeKind.trail,
      ).track!;

      expect(road.timedPaceSecPerKm, closeTo(300, 1));
      expect(trail.timedPaceSecPerKm, closeTo(300, 1));
      // В дорожных кроссовках на асфальте ровный темп приводится к более
      // медленному эталону трейловых.
      expect(road.flatPaceSecPerKm, closeTo(300 / 0.95, 1));
      expect(trail.flatPaceSecPerKm, closeTo(300, 1));
      expect(
        road.classActualPaceSecPerKm(
          SurfaceType.asphalt,
          FactorProfile.defaults(),
        ),
        closeTo(300, 1),
      );
    });

    test('старая сводка восстанавливает фактический темп из агрегатов', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final road = buildCalibrationTrack(
        id: 'road',
        name: 'road.gpx',
        kind: CalibrationTrackKind.asphalt,
        parsed: parsed,
        shoe: ShoeKind.road,
      ).track!;
      final legacy = Map<String, dynamic>.from(road.toJson())
        ..remove('timedPace');
      final old = CalibrationTrack.tryFromJson(legacy)!;
      final profile = FactorProfile.defaults();

      expect(old.timedPaceSecPerKm, isNull);
      expect(old.flatPaceSecPerKm, closeTo(300 / 0.95, 1));
      expect(old.actualPaceSecPerKm(profile), closeTo(300, 1));
    });

    test('запоминает длину разрывов времени', () {
      final start = DateTime.utc(2026, 1, 1);
      final buffer = StringBuffer('<gpx><trk><trkseg>');
      var seconds = 0;
      void point(double lat) {
        final time = start.add(Duration(seconds: seconds)).toIso8601String();
        buffer.write(
          '<trkpt lat="$lat" lon="37"><ele>100</ele>'
          '<time>$time</time></trkpt>',
        );
      }

      for (var i = 0; i < 12; i++) {
        point(55 + i * 100 / 111111);
        seconds += 10;
      }
      // Пауза на час: координаты уходят на 600 м, времени на путь нет.
      final afterGap = 55 + (11 * 100 + 600) / 111111;
      seconds += 3600;
      point(afterGap);
      for (var i = 1; i <= 5; i++) {
        seconds += 10;
        point(afterGap + i * 100 / 111111);
      }
      buffer.write('</trkseg></trk></gpx>');

      final parsed = parseTrackContent(
        content: buffer.toString(),
        withCandidates: false,
      ).parsed!;
      final built = buildCalibrationTrack(
        id: 'a',
        name: 'gap.gpx',
        kind: CalibrationTrackKind.asphalt,
        parsed: parsed,
      );

      final track = built.track!;
      expect(track.totalKm, closeTo(1.6, 0.03));
      expect(track.gapKm, closeTo(0.6, 0.03));
      expect(track.pathKm, closeTo(2.2, 0.05));
      expect(track.hasTimeGaps, isTrue);
    });

    test('длинный разрыв с медленным перемещением считается отдыхом', () {
      final start = DateTime.utc(2026, 1, 1);
      const step = 100 / 111111;
      final buffer = StringBuffer('<gpx><trk><trkseg>');
      void writePoint(double lat, int sec) {
        final time = start.add(Duration(seconds: sec)).toIso8601String();
        buffer.write(
          '<trkpt lat="$lat" lon="37"><ele>100</ele>'
          '<time>$time</time></trkpt>',
        );
      }

      for (var i = 0; i < 12; i++) {
        writePoint(55 + i * step, i * 30);
      }
      // 300 с почти на месте: 2 м за разрыв — это отдых, а не бег.
      final restLat = 55 + 11 * step + 2 / 111111;
      writePoint(restLat, 11 * 30 + 300);
      for (var i = 1; i <= 5; i++) {
        writePoint(restLat + i * step, 11 * 30 + 300 + i * 30);
      }
      buffer.write('</trkseg></trk></gpx>');

      final parsed = parseTrackContent(
        content: buffer.toString(),
        withCandidates: false,
      ).parsed!;
      final track = buildCalibrationTrack(
        id: 'rest',
        name: 'rest.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      ).track!;

      expect(track.movingKm, closeTo(1.6, 0.03));
      expect(track.gapKm, closeTo(0.002, 0.001));
      expect(
        track.segments.where((segment) => segment.restBeforeSec > 0),
        hasLength(1),
      );
      expect(
        track.segments
            .firstWhere((segment) => segment.restBeforeSec > 0)
            .restBeforeSec,
        closeTo(300, 1),
      );
    });

    test('длинный разрыв при правдоподобной скорости остаётся движением', () {
      final start = DateTime.utc(2026, 1, 1);
      final buffer = StringBuffer('<gpx><trk><trkseg>');
      const step = 500 / 111111;
      for (var i = 0; i < 4; i++) {
        final time = start.add(Duration(seconds: i * 120)).toIso8601String();
        buffer.write(
          '<trkpt lat="${55 + i * step}" lon="37"><ele>100</ele>'
          '<time>$time</time></trkpt>',
        );
      }
      buffer.write('</trkseg></trk></gpx>');
      final parsed = parseTrackContent(
        content: buffer.toString(),
        withCandidates: false,
      ).parsed!;
      final track = buildCalibrationTrack(
        id: 'sparse',
        name: 'sparse.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      ).track!;

      expect(track.movingKm, closeTo(1.5, 0.01));
      expect(track.movingSec, closeTo(360, 1));
      expect(track.gapKm, closeTo(0, 1e-6));
      expect(
        track.segments.every((segment) => segment.restBeforeSec == 0),
        isTrue,
      );
    });

    test('граница trkseg учитывается как отдых', () {
      final start = DateTime.utc(2026, 1, 1);
      final buffer = StringBuffer('<gpx><trk><trkseg>');
      void writePoint(double lat, int sec) {
        final time = start.add(Duration(seconds: sec)).toIso8601String();
        buffer.write(
          '<trkpt lat="$lat" lon="37"><ele>100</ele>'
          '<time>$time</time></trkpt>',
        );
      }

      const step = 100 / 111111;
      for (var i = 0; i < 7; i++) {
        writePoint(55 + i * step, i * 30);
      }
      buffer.write('</trkseg><trkseg>');
      final boundaryLat = 55 + 6 * step;
      writePoint(boundaryLat, 480);
      for (var i = 1; i <= 6; i++) {
        writePoint(boundaryLat + i * step, 480 + i * 30);
      }
      buffer.write('</trkseg></trk></gpx>');

      final parsed = parseTrackContent(
        content: buffer.toString(),
        withCandidates: false,
      ).parsed!;
      final track = buildCalibrationTrack(
        id: 'segments',
        name: 'segments.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      ).track!;

      expect(track.movingKm, closeTo(1.2, 0.02));
      expect(track.movingSec, closeTo(360, 2));
      final rests = track.segments
          .where((segment) => segment.restBeforeSec > 0)
          .toList();
      expect(rests, hasLength(1));
      expect(rests.single.restBeforeSec, closeTo(300, 1));
    });

    test('без разбора трек остаётся неразобранным', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final built = buildCalibrationTrack(
        id: 'a',
        name: 'flat.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      );

      final track = built.track!;
      expect(track.classifiedShare, 0);
      expect(track.hasAutoSurface, isFalse);
      expect(track.classes.keys, [SurfaceType.unknown]);
    });

    test('приводит темп к эталону — трейловым кроссовкам', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final trail = buildCalibrationTrack(
        id: 't',
        name: 'trail.gpx',
        kind: CalibrationTrackKind.asphalt,
        parsed: parsed,
        shoe: ShoeKind.trail,
      ).track!;
      final road = buildCalibrationTrack(
        id: 'r',
        name: 'road.gpx',
        kind: CalibrationTrackKind.asphalt,
        parsed: parsed,
        shoe: ShoeKind.road,
      ).track!;

      // Гладкая подошва быстрее на сухом асфальте: 0.95 против 1.00.
      expect(trail.flatPaceSecPerKm, closeTo(300, 1));
      expect(road.flatPaceSecPerKm, closeTo(300 / 0.95, 1));
      expect(road.shoe, ShoeKind.road);
      expect(trail.shoe, ShoeKind.trail);
    });

    test('в грязи дорожные проигрывают трейловым', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      const mudRun = SurfaceRun(
        startM: 0,
        endM: 100000,
        type: SurfaceType.mud,
        wetness: Wetness.saturated,
        confidence: 1,
      );
      final road = buildCalibrationTrack(
        id: 'r',
        name: 'mud.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
        surfaceRuns: const [mudRun],
        shoe: ShoeKind.road,
      ).track!;
      final trail = buildCalibrationTrack(
        id: 't',
        name: 'mud.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
        surfaceRuns: const [mudRun],
        shoe: ShoeKind.trail,
      ).track!;

      expect(road.flatPaceSecPerKm, closeTo(300 / 1.23, 1));
      expect(trail.flatPaceSecPerKm, closeTo(300, 1));
      expect(road.classes.keys, [SurfaceType.mud]);
    });

    test('эталонный забег считается из дистанции и времени', () {
      final profile = FactorProfile.defaults();
      final built = buildCalibrationReference(
        id: 'city',
        name: 'city.gpx',
        distanceKm: 21.61,
        timeSec: 8789,
        shoe: ShoeKind.road,
        profile: profile,
      );

      final track = built.track!;
      final actual = 8789 / 21.61;
      expect(track.kind, CalibrationTrackKind.asphalt);
      expect(track.movingKm, closeTo(21.61, 1e-9));
      expect(track.timedPaceSecPerKm, closeTo(actual, 1e-6));
      expect(track.flatPaceSecPerKm, closeTo(actual / 0.95, 1e-6));
      expect(track.classes[SurfaceType.asphalt], isNotNull);
      expect(track.classifiedShare, 0);
      expect(track.hasAutoSurface, isFalse);

      final trail = buildCalibrationReference(
        id: 'city',
        name: 'city.gpx',
        distanceKm: 21.61,
        timeSec: 8789,
        shoe: ShoeKind.trail,
        profile: profile,
      ).track!;
      expect(trail.flatPaceSecPerKm, closeTo(actual, 1e-6));
    });

    test('эталонный забег отклоняет пустые значения', () {
      expect(
        buildCalibrationReference(
          id: 'a',
          name: 'a',
          distanceKm: 0,
          timeSec: 1000,
        ).error,
        contains('Дистанция'),
      );
      expect(
        buildCalibrationReference(
          id: 'a',
          name: 'a',
          distanceKm: 10,
          timeSec: 0,
        ).error,
        contains('Время'),
      );
    });

    test('трек без времени отклоняется', () {
      const gpx =
          '<gpx><trk><trkseg>'
          '<trkpt lat="55" lon="37"><ele>100</ele></trkpt>'
          '<trkpt lat="55.001" lon="37"><ele>100</ele></trkpt>'
          '</trkseg></trk></gpx>';
      final parsed = parseTrackContent(
        content: gpx,
        withCandidates: false,
      ).parsed!;
      final built = buildCalibrationTrack(
        id: 'a',
        name: 'no-time.gpx',
        kind: CalibrationTrackKind.trail,
        parsed: parsed,
      );
      expect(built.track, isNull);
      expect(built.error, contains('времени'));
    });
  });

  group('обувь в сохранённом треке', () {
    test('смена обуви пересчитывает агрегаты без исходного GPX', () {
      final profile = FactorProfile.defaults();
      final neutral = _track(
        id: 'city',
        kind: CalibrationTrackKind.asphalt,
        classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
      );
      final road = neutral.withShoe(ShoeKind.road, profile);
      // Нейтральная сводка — темп в трейловых; для дорожных он был бы меньше.
      expect(road.flatPaceSecPerKm, closeTo(300 * 0.95, 0.001));
      expect(
        road.classes[SurfaceType.asphalt]!.flatPaceSecPerKm,
        closeTo(300 * 0.95, 0.001),
      );

      final back = road.withShoe(null, profile);
      expect(back.flatPaceSecPerKm, closeTo(300, 0.001));
      expect(back.shoe, isNull);

      final restored = CalibrationTrack.tryFromJson(road.toJson());
      expect(restored, isNotNull);
      expect(restored!.shoe, ShoeKind.road);
      expect(restored.flatPaceSecPerKm, closeTo(285, 0.001));
    });

    test('старые записи без обуви читаются как нейтральные', () {
      final json = _track(
        id: 'old',
        kind: CalibrationTrackKind.asphalt,
        overallPace: 300,
      ).toJson();
      json.remove('shoe');
      final restored = CalibrationTrack.tryFromJson(json);
      expect(restored, isNotNull);
      expect(restored!.shoe, isNull);
    });
  });

  group('CalibrationEngine', () {
    test('сравнивает раздел с городским эталоном', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          kind: CalibrationTrackKind.asphalt,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'dirt',
          kind: CalibrationTrackKind.trail,
          classes: {SurfaceType.dirt: (km: 10, pace: 330)},
        ),
      ]);

      final dirt = report.factors.single;
      expect(dirt.surface, SurfaceType.dirt);
      expect(dirt.factor, closeTo(1.10, 0.001));
      expect(dirt.method, CalibrationMethod.baseline);
      expect(dirt.quality, CalibrationQuality.rough);
    });

    test('внутритрековая оценка показывается альтернативой', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          kind: CalibrationTrackKind.asphalt,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'mixed',
          kind: CalibrationTrackKind.trail,
          classes: {
            SurfaceType.asphalt: (km: 5, pace: 310),
            SurfaceType.dirt: (km: 5, pace: 341),
          },
        ),
      ]);

      final dirt = report.factors.single;
      expect(dirt.surface, SurfaceType.dirt);
      expect(dirt.factor, closeTo(341 / 300, 0.02));
      expect(dirt.method, CalibrationMethod.baseline);
      expect(dirt.alternative, isNotNull);
      expect(dirt.alternative!.factor, closeTo(341 / 310, 0.02));
      expect(dirt.alternative!.method, CalibrationMethod.withinTrack);
    });

    test('сильное сравнение с городом остаётся основным', () {
      final report = CalibrationEngine.fit([
        for (var i = 0; i < 3; i++)
          _track(
            id: 'city$i',
            kind: CalibrationTrackKind.asphalt,
            classes: {
              SurfaceType.asphalt: (km: 5, pace: 300),
              SurfaceType.dirt: (km: 5, pace: 330 + i.toDouble()),
            },
          ),
        for (var i = 0; i < 3; i++)
          _track(
            id: 'dirt$i',
            kind: CalibrationTrackKind.trail,
            classes: {
              SurfaceType.asphalt: (km: 5, pace: 310),
              SurfaceType.dirt: (km: 5, pace: 341 + i.toDouble()),
            },
          ),
      ]);

      final dirt = report.factors.single;
      expect(dirt.method, CalibrationMethod.baseline);
      expect(dirt.quality, CalibrationQuality.strong);
      expect(dirt.alternative, isNotNull);
      expect(dirt.alternative!.method, CalibrationMethod.withinTrack);
    });

    test('внутритрековая оценка остаётся справочной', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          kind: CalibrationTrackKind.asphalt,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'mixed',
          kind: CalibrationTrackKind.trail,
          classes: {
            SurfaceType.asphalt: (km: 5, pace: 330),
            SurfaceType.dirt: (km: 5, pace: 363),
          },
        ),
      ]);

      final dirt = report.factors.single;
      expect(dirt.factor, closeTo(363 / 300, 0.01));
      expect(dirt.method, CalibrationMethod.baseline);
      expect(dirt.alternative, isNotNull);
      expect(dirt.alternative!.factor, closeTo(1.10, 0.02));
      expect(dirt.alternative!.method, CalibrationMethod.withinTrack);
    });

    test('для грязи берётся класс mud, а не асфальт того же трека', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          kind: CalibrationTrackKind.asphalt,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'mud',
          kind: CalibrationTrackKind.trail,
          classes: {
            SurfaceType.asphalt: (km: 5, pace: 330),
            SurfaceType.mud: (km: 10, pace: 400),
          },
        ),
      ]);

      final mud = report.factors.single;
      expect(mud.surface, SurfaceType.mud);
      expect(mud.factor, closeTo(400 / 300, 0.02));
      expect(mud.method, CalibrationMethod.baseline);
      expect(mud.alternative, isNotNull);
      expect(mud.alternative!.factor, closeTo(400 / 330, 0.02));
    });

    test('несвязанный класс уходит в сравнение с эталоном', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          kind: CalibrationTrackKind.asphalt,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'dirt',
          kind: CalibrationTrackKind.trail,
          classes: {SurfaceType.dirt: (km: 10, pace: 330)},
        ),
      ]);

      final factor = report.factors.single;
      expect(factor.method, CalibrationMethod.baseline);
      expect(factor.alternative, isNull);
    });

    test('снежная кривая калибруется по снежным корзинам', () {
      final profile = FactorProfile.defaults();
      // Город 5:00/км, снег 0.25 м при −8 °C даёт множитель 1.1575:
      // это соответствует tempCoeff ≈ 3.0 вместо стартовых 2.0.
      final snowPace = 300 * 1.1575;
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          kind: CalibrationTrackKind.asphalt,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'snow',
          kind: CalibrationTrackKind.trail,
          overallPace: snowPace,
          km: 4,
          snowBins: [
            CalibrationSnowBin(
              distanceM: 4000,
              adjustedFlatSec: snowPace * 4,
              tempC: -8,
              effectiveDepthM: 0.25,
            ),
          ],
        ),
      ], profile: profile);

      final curve = report.snowCurve!;
      expect(curve.applicable, isTrue);
      expect(curve.quality, CalibrationQuality.rough);
      expect(
        curve.knots.firstWhere((knot) => knot.tempC == -8).calibrated,
        isTrue,
      );
      expect(curve.proposed.at(-8), closeTo(3.0, 0.35));
      // Узлы без наблюдений остаются около текущего профиля, без обрыва.
      expect(
        curve.proposed.at(-15),
        closeTo(profile.snow.tempCoeff.at(-15), 0.15),
      );
      expect(
        curve.proposed.at(-2),
        closeTo(profile.snow.tempCoeff.at(-2), 0.15),
      );
      expect(report.factors, isEmpty);
    });

    test('снежная калибровка не режется старым потолком 5', () {
      final profile = FactorProfile.defaults();
      final snowPace = 300 * 2.0;
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          kind: CalibrationTrackKind.asphalt,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'snow',
          kind: CalibrationTrackKind.trail,
          overallPace: snowPace,
          km: 4,
          snowBins: [
            CalibrationSnowBin(
              distanceM: 4000,
              adjustedFlatSec: snowPace * 4,
              tempC: -8,
              effectiveDepthM: 0.25,
            ),
          ],
        ),
      ], profile: profile);

      final curve = report.snowCurve!;
      expect(curve.proposed.at(-8), greaterThan(5.0));
      expect(curve.proposed.at(-8), lessThanOrEqualTo(20.0));
    });

    test('трек без снежных корзин не строит снежную кривую', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          kind: CalibrationTrackKind.asphalt,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'old-snow',
          kind: CalibrationTrackKind.trail,
          classes: {SurfaceType.dirt: (km: 10, pace: 400)},
        ),
      ]);

      expect(report.snowCurve, isNull);
    });

    test('withSnowTempCoeff меняет только кривую снега', () {
      final profile = FactorProfile.defaults();
      final next = profile.withSnowTempCoeff(
        const ProfileCurve([(x: -8, y: 2.5), (x: 0, y: 0.5)]),
      );
      expect(next.snow.tempCoeff.at(-8), closeTo(2.5, 1e-9));
      expect(next.snow.depthCoeff, profile.snow.depthCoeff);
      expect(next.surface[SurfaceType.dirt], profile.surface[SurfaceType.dirt]);
    });

    test('ручной результат не участвует в коэффициентах', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          kind: CalibrationTrackKind.asphalt,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'manual',
          kind: CalibrationTrackKind.trail,
          overallPace: 500,
          referenceOnly: true,
        ),
      ]);

      // Без обычного трека раздела коэффициент не строится: ручной
      // результат живёт только в личной модели.
      expect(report.factors, isEmpty);
    });

    test('без города возвращает подсказку', () {
      final report = CalibrationEngine.fit([
        _track(id: 'dirt', kind: CalibrationTrackKind.trail, overallPace: 330),
      ]);
      expect(report.factors, isEmpty);
      expect(report.warning, contains('асфальт'));
    });
  });

  test('CalibrationTrack переживает JSON', () {
    final track = _track(
      id: 'a',
      kind: CalibrationTrackKind.trail,
      classes: {
        SurfaceType.mud: (km: 3, pace: 400),
        SurfaceType.dirt: (km: 2, pace: 350),
      },
    );
    final withTimed = CalibrationTrack(
      id: track.id,
      name: track.name,
      kind: track.kind,
      totalKm: track.totalKm,
      movingKm: track.movingKm,
      ascentM: track.ascentM,
      descentM: 800,
      flatPaceSecPerKm: track.flatPaceSecPerKm,
      timedPaceSecPerKm: 390,
      movingSec: 3600,
      elapsedSec: 3900,
      classifiedShare: track.classifiedShare,
      classes: track.classes,
      createdAt: track.createdAt,
    );
    final restored = CalibrationTrack.tryFromJson(withTimed.toJson())!;
    expect(restored.id, withTimed.id);
    expect(restored.kind, withTimed.kind);
    expect(restored.movingKm, closeTo(withTimed.movingKm, 1e-9));
    expect(restored.timedPaceSecPerKm, closeTo(390, 1e-9));
    expect(restored.descentM, 800);
    expect(restored.elapsedSec, 3900);
    expect(
      restored.classes[SurfaceType.mud]!.flatPaceSecPerKm,
      closeTo(400, 1e-9),
    );

    // Старые сводки без фактического темпа читаются, поле остаётся пустым.
    final legacy = Map<String, dynamic>.from(withTimed.toJson())
      ..remove('timedPace');
    expect(CalibrationTrack.tryFromJson(legacy)!.timedPaceSecPerKm, isNull);
  });

  test('CalibrationTrack хранит длину разрывов и читает старый JSON', () {
    final track = CalibrationTrack(
      id: 'a',
      name: 'a.gpx',
      kind: CalibrationTrackKind.asphalt,
      totalKm: 10,
      movingKm: 9.5,
      gapKm: 15,
      ascentM: 10,
      flatPaceSecPerKm: 300,
      classifiedShare: 1,
      classes: const {},
      createdAt: DateTime.utc(2026, 1, 1),
    );

    expect(track.pathKm, closeTo(25, 1e-9));
    expect(track.hasTimeGaps, isTrue);
    final restored = CalibrationTrack.tryFromJson(track.toJson())!;
    expect(restored.gapKm, closeTo(15, 1e-9));

    final legacy = Map<String, dynamic>.from(track.toJson())..remove('gapKm');
    final old = CalibrationTrack.tryFromJson(legacy)!;
    expect(old.gapKm, 0);
    expect(old.hasTimeGaps, isFalse);
  });

  test('ручной результат переживает JSON', () {
    final track = _track(
      id: 'manual',
      kind: CalibrationTrackKind.trail,
      overallPace: 400,
      referenceOnly: true,
    );
    final json = track.toJson();
    expect(json['refOnly'], isTrue);
    final restored = CalibrationTrack.tryFromJson(json)!;
    expect(restored.referenceOnly, isTrue);
  });

  test('CalibrationTrack переживает JSON с местом, пульсом и погодой', () {
    final track = CalibrationTrack(
      id: 'a',
      name: 'a.gpx',
      kind: CalibrationTrackKind.asphalt,
      totalKm: 21.1,
      movingKm: 21,
      ascentM: 10,
      flatPaceSecPerKm: 300,
      classifiedShare: 1,
      classes: const {},
      createdAt: DateTime.utc(2026, 1, 1),
      city: 'Москва',
      region: 'Москва',
      avgHeartRate: 148,
      weather: const WeatherSummary(
        mode: WeatherMode.historical,
        tempMinC: -3,
        tempMaxC: 2,
        precipMm: 4,
        humidityMinPct: 70,
        humidityMaxPct: 90,
        soilMoistureMin: 0.3,
        soilMoistureMax: 0.5,
        snowDepthMinM: 0.02,
        snowDepthMaxM: 0.06,
      ),
    );

    final restored = CalibrationTrack.tryFromJson(track.toJson())!;
    expect(restored.city, 'Москва');
    expect(restored.region, 'Москва');
    expect(restored.place, 'Москва');
    expect(restored.avgHeartRate, 148);
    expect(restored.weather!.tempMinC, -3);
    expect(restored.weather!.snowDepthMaxM, 0.06);
    expect(restored.weather!.isNormals, isFalse);
  });

  test('withSurfaceFactors меняет только выбранные коэффициенты', () {
    final profile = FactorProfile.defaults();
    final updated = profile.withSurfaceFactors({
      SurfaceType.dirt: 1.07,
      SurfaceType.mud: 1.40,
    });
    expect(updated.surface[SurfaceType.dirt], 1.07);
    expect(updated.surface[SurfaceType.mud], 1.40);
    expect(
      updated.surface[SurfaceType.asphalt],
      profile.surface[SurfaceType.asphalt],
    );
    expect(updated.wetness[Wetness.wet], profile.wetness[Wetness.wet]);
  });
}
