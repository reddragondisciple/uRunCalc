import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/endurance_model.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';

void main() {
  test('ровный бег тратит очки и постепенно замедляет темп', () {
    final segments = [
      for (var i = 0; i < 10; i++) const EnduranceSegment(distanceM: 1000),
    ];
    final points = simulateEndurance(
      segments: segments,
      freshPaceSecPerKm: 300,
    );

    expect(points, hasLength(10));
    expect(points.first.remaining, lessThan(100));
    expect(points.last.remaining, lessThan(points.first.remaining));
    expect(points.last.fatigueMultiplier, greaterThan(1));
    expect(
      points.last.predictedPaceSecPerKm,
      greaterThan(points.first.predictedPaceSecPerKm),
    );
    expect(points.last.elapsedMovingSec, greaterThan(3000));
  });

  test('снег и препятствия расходуют очки быстрее ровного асфальта', () {
    final flat = simulateEndurance(
      segments: const [EnduranceSegment(distanceM: 10000)],
      freshPaceSecPerKm: 300,
    );
    final snowy = simulateEndurance(
      segments: const [
        EnduranceSegment(distanceM: 10000, snowFactor: 1.3, surfaceFactor: 1.2),
      ],
      freshPaceSecPerKm: 300,
    );

    expect(snowy.single.remaining, lessThan(flat.single.remaining));
    expect(
      snowy.single.predictedPaceSecPerKm,
      greaterThan(flat.single.predictedPaceSecPerKm),
    );
  });

  test('отдых частично восстанавливает очки и ускоряет следующий отрезок', () {
    EndurancePoint run(bool withRest) => simulateEndurance(
      segments: [
        const EnduranceSegment(distanceM: 10000, snowFactor: 1.3),
        EnduranceSegment(
          distanceM: 5000,
          snowFactor: 1.3,
          restBeforeSec: withRest ? 3600 : 0,
        ),
      ],
      freshPaceSecPerKm: 300,
    ).last;

    final tired = run(false);
    final rested = run(true);
    expect(rested.remaining, greaterThan(tired.remaining));
    expect(rested.fatigueMultiplier, lessThan(tired.fatigueMultiplier));
    expect(rested.predictedPaceSecPerKm, lessThan(tired.predictedPaceSecPerKm));
  });

  test('множители усталости по сегментам учитывают отдых перед сегментом', () {
    const parameters = EnduranceParameters();
    final cost = enduranceCostPerKm(parameters: parameters);
    const distances = [10.0, 10.0];
    final withoutRest = fatigueMultipliersBySegments(
      distancesKm: distances,
      costPerKm: cost,
      parameters: parameters,
    );
    final withRest = fatigueMultipliersBySegments(
      distancesKm: distances,
      costPerKm: cost,
      restBeforeSec: const [0, 3600],
      parameters: parameters,
    );
    expect(withRest[0], closeTo(withoutRest[0], 1e-12));
    expect(withRest[1], lessThan(withoutRest[1]));

    final points = simulateEndurance(
      segments: const [
        EnduranceSegment(distanceM: 10000),
        EnduranceSegment(distanceM: 10000, restBeforeSec: 3600),
      ],
      freshPaceSecPerKm: 1.0,
      parameters: parameters,
    );
    expect(withRest[0], closeTo(points[0].fatigueMultiplier, 1e-9));
    expect(withRest[1], closeTo(points[1].fatigueMultiplier, 1e-9));
  });

  test('план по очкам выносливости ускоряет сегмент после стоянки', () {
    const parameters = EnduranceParameters();
    final cost = enduranceCostPerKm(parameters: parameters);
    final withoutStops = enduranceMovingForPlan(
      freshPaceSecPerKm: 300,
      costPerKm: cost,
      distancesKm: const [10, 10],
      gapFactors: const [1, 1],
      environmentFactors: const [1, 1],
    )!;
    final withStop = enduranceMovingForPlan(
      freshPaceSecPerKm: 300,
      costPerKm: cost,
      distancesKm: const [10, 10],
      gapFactors: const [1, 1],
      environmentFactors: const [1, 1],
      restBeforeSec: const [0, 3600],
    )!;

    expect(withStop.movingSec[0], closeTo(withoutStops.movingSec[0], 1e-9));
    expect(withStop.movingSec[1], lessThan(withoutStops.movingSec[1]));
    expect(
      withStop.averageFlatPaceSecPerKm,
      lessThan(withoutStops.averageFlatPaceSecPerKm),
    );
  });

  test('сегмент калибровки преобразуется в сегмент модели', () {
    final segment = CalibrationSegment.tryFromJson(
      const CalibrationSegment(
        startM: 0,
        endM: 1000,
        distanceM: 1000,
        normalizedSec: 300,
        movingSec: 310,
        surface: SurfaceType.dirt,
        wetness: Wetness.wet,
        effectiveSnowDepthM: 0.2,
        surfaceFactor: 1.1,
        snowFactor: 1.15,
        heatFactor: 1.0,
        gapFactor: 1.02,
        restBeforeSec: 60,
      ).toJson(),
    )!;
    final input = EnduranceSegment.fromCalibration(segment);
    expect(input.distanceM, 1000);
    expect(input.surfaceFactor, closeTo(1.1, 1e-9));
    expect(input.restBeforeSec, 60);
    expect(segment.normalizedPaceSecPerKm, closeTo(300, 1e-9));
  });

  test(
    'средний множитель усталости растёт с дистанцией и совпадает с интегралом',
    () {
      final segments = [
        for (var i = 0; i < 20; i++) const EnduranceSegment(distanceM: 1000),
      ];
      final fast = averageFatigueMultiplier(
        segments: [
          for (var i = 0; i < 5; i++) const EnduranceSegment(distanceM: 1000),
        ],
      );
      final long = averageFatigueMultiplier(segments: segments);
      expect(fast, greaterThan(1));
      expect(long, greaterThan(fast));
      final analytic = averageFatigueMultiplierForUniformDistance(
        distanceKm: 20,
        costPerKm: const EnduranceParameters().baseCostPerKm,
      );
      expect(long, closeTo(analytic, 0.01));
    },
  );

  test('предварительно калиброванные параметры дают ~+24% к 40 км', () {
    final points = simulateEndurance(
      segments: [
        for (var i = 0; i < 40; i++) const EnduranceSegment(distanceM: 1000),
      ],
      freshPaceSecPerKm: 300,
    );
    expect(points.last.remaining, closeTo(100 - 40 * 2.24, 1e-6));
    expect(points.last.fatigueMultiplier, closeTo(1.230, 0.005));
    expect(points.last.predictedPaceSecPerKm, closeTo(369.0, 1.5));
  });

  test(
    'усталостная кривая режет трек на равные отрезки и видит замедление',
    () {
      final segments = [
        _segment(meters: 3000, paceSecPerKm: 300),
        _segment(meters: 3000, paceSecPerKm: 330),
        _segment(meters: 3000, paceSecPerKm: 360),
      ];
      final curve = buildFatigueCurve(segments, chunkKm: 4.0);

      expect(curve, hasLength(3));
      expect(curve[0].distanceKm, closeTo(4.0, 1e-9));
      expect(curve[1].distanceKm, closeTo(4.0, 1e-9));
      expect(curve[2].distanceKm, closeTo(1.0, 1e-9));
      expect(curve[0].changeFromStartPct, closeTo(0, 1e-9));
      // Первый отрезок: 3 км по 300 + 1 км по 330 = 1230 сек, 307.5 с/км.
      expect(curve[0].normalizedPaceSecPerKm, closeTo(307.5, 1e-9));
      expect(curve.last.changeFromStartPct, greaterThan(10));
      expect(curve.last.startM, closeTo(8000, 1e-9));
    },
  );

  test('сводка по условиям группирует снег по глубине и считает доли', () {
    final segments = [
      _segment(
        meters: 2000,
        paceSecPerKm: 300,
        surface: SurfaceType.dirt,
        wetness: Wetness.wet,
      ),
      _segment(
        meters: 3000,
        paceSecPerKm: 360,
        surface: SurfaceType.dirt,
        wetness: Wetness.wet,
        snowDepthM: 0.12,
      ),
      _segment(
        meters: 5000,
        paceSecPerKm: 390,
        surface: SurfaceType.dirt,
        wetness: Wetness.wet,
        snowDepthM: 0.14,
      ),
    ];
    final breakdown = buildConditionPaceBreakdown(segments);

    expect(breakdown, hasLength(2));
    final snow = breakdown.first;
    expect(snow.distanceM, 8000);
    expect(snow.share, closeTo(0.8, 1e-9));
    expect(snow.snowDepthM, closeTo(0.1325, 1e-9));
    expect(snow.normalizedPaceSecPerKm, closeTo(378.75, 1e-6));
    expect(breakdown.last.wetness, Wetness.wet);
    expect(breakdown.last.share, closeTo(0.2, 1e-9));
  });
}

CalibrationSegment _segment({
  required double meters,
  required double paceSecPerKm,
  SurfaceType surface = SurfaceType.asphalt,
  Wetness wetness = Wetness.dry,
  double snowDepthM = 0,
}) {
  return CalibrationSegment(
    startM: 0,
    endM: meters,
    distanceM: meters,
    normalizedSec: meters / 1000 * paceSecPerKm,
    movingSec: meters / 1000 * paceSecPerKm,
    surface: surface,
    wetness: wetness,
    effectiveSnowDepthM: snowDepthM,
    surfaceFactor: 1,
    snowFactor: 1,
    heatFactor: 1,
    gapFactor: 1,
  );
}
