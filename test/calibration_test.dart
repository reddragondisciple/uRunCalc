import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/track_parse.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/pace_prediction.dart';
import 'package:ultra_run_calc/features/pace/weather_summary.dart';

CalibrationTrack _track({
  required String id,
  required CalibrationScenario scenario,
  Map<SurfaceType, ({double km, double pace})>? classes,
  double? overallPace,
  double km = 10,
  bool referenceOnly = false,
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
    scenario: scenario,
    totalKm: distance,
    movingKm: distance,
    ascentM: 0,
    flatPaceSecPerKm: distance > 0 ? seconds / distance : 0,
    classifiedShare: classes == null ? 0 : 1,
    referenceOnly: referenceOnly,
    classes: aggregates,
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
        scenario: CalibrationScenario.mountains,
        parsed: parsed,
      );

      final track = built.track!;
      expect(track.movingKm, closeTo(1.1, 0.02));
      expect(track.movingSec, closeTo(2200, 1));
      expect(track.flatPaceSecPerKm.isFinite, isTrue);
      expect(track.flatPaceSecPerKm, greaterThan(0));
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
        scenario: CalibrationScenario.mountains,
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
        scenario: CalibrationScenario.dirtDry,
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
        scenario: CalibrationScenario.dirtDry,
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
        scenario: CalibrationScenario.dirtDry,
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
        scenario: CalibrationScenario.city,
        parsed: parsed,
        shoe: ShoeKind.road,
      ).track!;
      final trail = buildCalibrationTrack(
        id: 'trail',
        name: 'trail.gpx',
        scenario: CalibrationScenario.city,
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
        scenario: CalibrationScenario.city,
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
        scenario: CalibrationScenario.city,
        parsed: parsed,
      );

      final track = built.track!;
      expect(track.totalKm, closeTo(1.6, 0.03));
      expect(track.gapKm, closeTo(0.6, 0.03));
      expect(track.pathKm, closeTo(2.2, 0.05));
      expect(track.hasTimeGaps, isTrue);
    });

    test('без растра использует покрытие раздела', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final built = buildCalibrationTrack(
        id: 'a',
        name: 'flat.gpx',
        scenario: CalibrationScenario.grass,
        parsed: parsed,
      );

      final track = built.track!;
      expect(track.classifiedShare, 0);
      expect(track.classes.keys, [SurfaceType.grass]);
    });

    test('приводит темп к эталону — трейловым кроссовкам', () {
      final parsed = parseTrackContent(
        content: _gpx(),
        withCandidates: false,
      ).parsed!;
      final trail = buildCalibrationTrack(
        id: 't',
        name: 'trail.gpx',
        scenario: CalibrationScenario.city,
        parsed: parsed,
        shoe: ShoeKind.trail,
      ).track!;
      final road = buildCalibrationTrack(
        id: 'r',
        name: 'road.gpx',
        scenario: CalibrationScenario.city,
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
      final road = buildCalibrationTrack(
        id: 'r',
        name: 'mud.gpx',
        scenario: CalibrationScenario.mud,
        parsed: parsed,
        shoe: ShoeKind.road,
      ).track!;
      final trail = buildCalibrationTrack(
        id: 't',
        name: 'mud.gpx',
        scenario: CalibrationScenario.mud,
        parsed: parsed,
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
      expect(track.scenario, CalibrationScenario.city);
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
        scenario: CalibrationScenario.dirtDry,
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
        scenario: CalibrationScenario.city,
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
        scenario: CalibrationScenario.city,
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
          scenario: CalibrationScenario.city,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'dirt',
          scenario: CalibrationScenario.dirtDry,
          overallPace: 330,
        ),
      ]);

      final dirt = report.factors.single;
      expect(dirt.surface, SurfaceType.dirt);
      expect(dirt.factor, closeTo(1.10, 0.001));
      expect(dirt.method, CalibrationMethod.baseline);
      expect(dirt.quality, CalibrationQuality.rough);
    });

    test('грубое сравнение с городом уступает внутритрековому', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'a',
          scenario: CalibrationScenario.city,
          classes: {
            SurfaceType.asphalt: (km: 5, pace: 300),
            SurfaceType.dirt: (km: 5, pace: 330),
          },
        ),
        _track(
          id: 'b',
          scenario: CalibrationScenario.dirtDry,
          classes: {
            SurfaceType.asphalt: (km: 5, pace: 310),
            SurfaceType.dirt: (km: 5, pace: 341),
          },
        ),
      ]);

      final dirt = report.factors.single;
      expect(dirt.surface, SurfaceType.dirt);
      // Внутри трека больше данных, а baseline на одном треке грубый.
      expect(dirt.factor, closeTo(1.10, 0.02));
      expect(dirt.method, CalibrationMethod.withinTrack);
      expect(dirt.alternative, isNotNull);
      expect(dirt.alternative!.factor, closeTo(341 / 300, 0.02));
      expect(dirt.alternative!.method, CalibrationMethod.baseline);
    });

    test('сильное сравнение с городом остаётся основным', () {
      final report = CalibrationEngine.fit([
        for (var i = 0; i < 3; i++)
          _track(
            id: 'city$i',
            scenario: CalibrationScenario.city,
            classes: {
              SurfaceType.asphalt: (km: 5, pace: 300),
              SurfaceType.dirt: (km: 5, pace: 330 + i.toDouble()),
            },
          ),
        for (var i = 0; i < 3; i++)
          _track(
            id: 'dirt$i',
            scenario: CalibrationScenario.dirtDry,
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
          scenario: CalibrationScenario.city,
          classes: {
            SurfaceType.asphalt: (km: 5, pace: 300),
            SurfaceType.dirt: (km: 5, pace: 330),
          },
        ),
        _track(
          id: 'dirt',
          scenario: CalibrationScenario.dirtDry,
          overallPace: 400,
        ),
      ]);

      final dirt = report.factors.single;
      expect(dirt.factor, closeTo(400 / 300, 0.01));
      expect(dirt.method, CalibrationMethod.baseline);
      expect(dirt.alternative, isNotNull);
      expect(dirt.alternative!.factor, closeTo(1.10, 0.02));
      expect(dirt.alternative!.method, CalibrationMethod.withinTrack);
    });

    test('для грязи берётся класс mud, а не асфальт того же трека', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          scenario: CalibrationScenario.city,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'mud',
          scenario: CalibrationScenario.mud,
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
          scenario: CalibrationScenario.city,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'dirt',
          scenario: CalibrationScenario.dirtDry,
          overallPace: 330,
        ),
      ]);

      expect(report.factors.single.method, CalibrationMethod.baseline);
    });

    test('горный трек даёт проверку GAP, но не коэффициент', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          scenario: CalibrationScenario.city,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'mountains',
          scenario: CalibrationScenario.mountains,
          overallPace: 360,
        ),
      ]);

      expect(report.factors, isEmpty);
      expect(report.checks.single.ratio, closeTo(1.20, 0.001));
    });

    test('ручной результат не участвует в коэффициентах', () {
      final report = CalibrationEngine.fit([
        _track(
          id: 'city',
          scenario: CalibrationScenario.city,
          classes: {SurfaceType.asphalt: (km: 10, pace: 300)},
        ),
        _track(
          id: 'manual',
          scenario: CalibrationScenario.dirtDry,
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
        _track(
          id: 'dirt',
          scenario: CalibrationScenario.dirtDry,
          overallPace: 330,
        ),
      ]);
      expect(report.factors, isEmpty);
      expect(report.warning, contains('городской'));
    });
  });

  test('CalibrationTrack переживает JSON', () {
    final track = _track(
      id: 'a',
      scenario: CalibrationScenario.mud,
      classes: {
        SurfaceType.mud: (km: 3, pace: 400),
        SurfaceType.dirt: (km: 2, pace: 350),
      },
    );
    final withTimed = CalibrationTrack(
      id: track.id,
      name: track.name,
      scenario: track.scenario,
      totalKm: track.totalKm,
      movingKm: track.movingKm,
      ascentM: track.ascentM,
      flatPaceSecPerKm: track.flatPaceSecPerKm,
      timedPaceSecPerKm: 390,
      classifiedShare: track.classifiedShare,
      classes: track.classes,
      createdAt: track.createdAt,
    );
    final restored = CalibrationTrack.tryFromJson(withTimed.toJson())!;
    expect(restored.id, withTimed.id);
    expect(restored.scenario, withTimed.scenario);
    expect(restored.movingKm, closeTo(withTimed.movingKm, 1e-9));
    expect(restored.timedPaceSecPerKm, closeTo(390, 1e-9));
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
      scenario: CalibrationScenario.city,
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
      scenario: CalibrationScenario.dirtDry,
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
      scenario: CalibrationScenario.city,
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
