import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/endurance_model.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/pace_prediction.dart';
import 'package:ultra_run_calc/features/pace/reference_tracks.dart';

ReferenceSample _sample({
  required String id,
  required double km,
  required double pace,
  double ascent = 0,
  double? movingSec,
  DateTime? date,
  Map<SurfaceType, double> shares = const {},
  bool asphalt = false,
  double? startLat,
  double? startLon,
  double? finishLat,
  double? finishLon,
}) {
  return ReferenceSample(
    id: id,
    name: id,
    date: date ?? DateTime(2026, 1, 1),
    distanceKm: km,
    ascentM: ascent,
    flatPaceSecPerKm: pace,
    movingSec: movingSec ?? pace * km,
    surfaceShares: shares,
    isAsphalt: asphalt,
    startLat: startLat,
    startLon: startLon,
    finishLat: finishLat,
    finishLon: finishLon,
  );
}

CalibrationTrack _track({
  required String id,
  required double km,
  required double pace,
  double ascent = 0,
  double? movingSec,
  DateTime? date,
  double? startLat,
  double? startLon,
  double? finishLat,
  double? finishLon,
  String? city,
  bool referenceOnly = false,
  CalibrationScenario scenario = CalibrationScenario.dirtDry,
}) {
  return CalibrationTrack(
    id: id,
    name: id,
    scenario: scenario,
    totalKm: km,
    movingKm: km,
    ascentM: ascent,
    flatPaceSecPerKm: pace,
    classifiedShare: 0,
    movingSec: movingSec ?? pace * km,
    startLat: startLat,
    startLon: startLon,
    finishLat: finishLat,
    finishLon: finishLon,
    city: city,
    referenceOnly: referenceOnly,
    classes: const {},
    createdAt: date ?? DateTime(2026, 1, 1),
  );
}

void main() {
  final profile = FactorProfile.defaults();
  final now = DateTime(2026, 12, 9);

  test('ручной результат использует заданный ровный темп', () {
    final sample = referenceSampleFromTrack(
      CalibrationTrack(
        id: 'manual',
        name: 'manual',
        scenario: CalibrationScenario.snow,
        totalKm: 40,
        movingKm: 40,
        ascentM: 455,
        flatPaceSecPerKm: 377,
        classifiedShare: 0,
        movingSec: null,
        referenceOnly: true,
        classes: const {},
        createdAt: DateTime(2026, 1, 1),
      ),
      profile,
    )!;
    expect(sample.flatPaceSecPerKm, 377);
    expect(sample.surfaceShares, isEmpty);
    expect(sample.movingSec, isNull);
  });

  test('один трейловый трек уже даёт прогноз', () {
    final prediction = predictPersonalPace(
      tracks: [_track(id: 'trail', km: 30, pace: 420, ascent: 800)],
      profile: profile,
      targetKm: 100,
      targetAscentM: 3000,
      now: now,
    );
    expect(prediction, isNotNull);
    expect(prediction!.samplesUsed, 1);
    expect(prediction.model, PacePredictionModel.flat);
    expect(prediction.quality, PacePredictionQuality.rough);
    expect(prediction.flatPaceSecPerKm, greaterThan(420));
  });

  test('показатель подбирается по нескольким трекам', () {
    const exponent = 1.20;
    final samples = <ReferenceSample>[];
    for (var km = 5.0; km <= 100; km += 5) {
      final time = 3000 * math.pow(km / 10, exponent).toDouble();
      samples.add(_sample(id: 's$km', km: km, pace: time / km));
    }
    final result = fitReferenceModel(
      samples: samples,
      target: const ReferenceTarget(distanceKm: 100),
      now: now,
    );
    expect(result, isNotNull);
    expect(result!.fit.kind, ReferenceModelKind.flat);
    expect(result.fit.b, closeTo(exponent, 0.04));
    expect(result.prediction.flatPaceSecPerKm, greaterThan(300));
  });

  test('асфальтовый эталон задаёт абсолютный уровень', () {
    List<ReferenceSample> build({required bool asphalt}) => [
      _sample(id: 'asphalt', km: 21, pace: 406, asphalt: asphalt),
      _sample(id: 'w25', km: 25.7, pace: 612, ascent: 400),
      _sample(id: 'w37', km: 37.1, pace: 695, ascent: 404),
      _sample(id: 'w40', km: 39.8, pace: 583, ascent: 312),
      _sample(id: 'w40b', km: 40.1, pace: 614, ascent: 455),
    ];
    // Без рельефа выбирается плоская модель: так тест проверяет именно
    // асфальтовый якорь, а не выбор flat/km-effort.
    const target = ReferenceTarget(distanceKm: 40.5);

    final anchored = fitReferenceModel(
      samples: build(asphalt: true),
      target: target,
      now: now,
    )!;
    final unanchored = fitReferenceModel(
      samples: build(asphalt: false),
      target: target,
      now: now,
    )!;

    expect(anchored.fit.kind, ReferenceModelKind.flat);
    // Без якоря зимние треки дают заметно более медленный ровный темп.
    expect(
      anchored.prediction.flatPaceSecPerKm,
      lessThan(unanchored.prediction.flatPaceSecPerKm),
    );
    // С якорем прогноз совпадает с асфальтовым забегом и наклоном b:
    // 6:46 на 21 км → около 7:20 на 40.5 км, а не 8:27.
    final expected = 406 * math.pow(40.5 / 21, anchored.fit.b - 1);
    expect(anchored.prediction.flatPaceSecPerKm, closeTo(expected, 2));
  });

  test('рекомендуемая модель выбирается по ошибке leave-one-out', () {
    expect(
      recommendedPersonalModel(
        standardAvailable: false,
        enduranceAvailable: false,
      ),
      isNull,
    );
    expect(
      recommendedPersonalModel(
        standardAvailable: true,
        enduranceAvailable: false,
      ),
      PersonalModelSelection.standard,
    );
    expect(
      recommendedPersonalModel(
        standardAvailable: false,
        enduranceAvailable: true,
      ),
      PersonalModelSelection.endurance,
    );
    expect(
      recommendedPersonalModel(
        standardAvailable: true,
        enduranceAvailable: true,
        standardError: 0.05,
        enduranceError: 0.07,
      ),
      PersonalModelSelection.standard,
    );
    expect(
      recommendedPersonalModel(
        standardAvailable: true,
        enduranceAvailable: true,
        standardError: 0.07,
        enduranceError: 0.05,
      ),
      PersonalModelSelection.endurance,
    );
    expect(
      recommendedPersonalModel(
        standardAvailable: true,
        enduranceAvailable: true,
        standardError: 0.05,
        enduranceError: 0.05,
      ),
      PersonalModelSelection.standard,
    );
    expect(
      recommendedPersonalModel(
        standardAvailable: true,
        enduranceAvailable: true,
      ),
      isNull,
    );
  });

  test('трек с той же трассой весит больше похожего', () {
    final sameCourse = _sample(
      id: 'same',
      km: 40,
      pace: 500,
      finishLat: 55.0,
      finishLon: 37.0,
    );
    final otherCourse = _sample(
      id: 'other',
      km: 40,
      pace: 400,
      finishLat: 56.0,
      finishLon: 38.0,
    );

    final onSame = fitReferenceModel(
      samples: [sameCourse, otherCourse],
      target: const ReferenceTarget(
        distanceKm: 40.5,
        finishLat: 55.0,
        finishLon: 37.0,
      ),
      now: now,
    )!;
    final onOther = fitReferenceModel(
      samples: [sameCourse, otherCourse],
      target: const ReferenceTarget(
        distanceKm: 40.5,
        finishLat: 56.0,
        finishLon: 38.0,
      ),
      now: now,
    )!;

    // Медленный трек на той же трассе должен перевесить быстрый «чужой».
    expect(
      onSame.prediction.flatPaceSecPerKm,
      greaterThan(onOther.prediction.flatPaceSecPerKm),
    );
  });

  test('свежий трек весит больше старого', () {
    final prediction = predictPersonalPace(
      tracks: [
        _track(id: 'old', km: 50, pace: 300, date: DateTime(2018, 1, 1)),
        _track(id: 'recent', km: 50, pace: 400, date: DateTime(2026, 6, 1)),
      ],
      profile: profile,
      targetKm: 50,
      now: now,
    );
    expect(prediction, isNotNull);
    expect(prediction!.flatPaceSecPerKm, greaterThan(360));
  });

  test('похожий по km-effort трек весит больше', () {
    final prediction = predictPersonalPace(
      tracks: [
        _track(id: 'flat', km: 50, pace: 360),
        _track(id: 'hilly', km: 50, pace: 440, ascent: 3000),
      ],
      profile: profile,
      targetKm: 50,
      targetAscentM: 3000,
      now: now,
    );
    expect(prediction, isNotNull);
    expect(prediction!.flatPaceSecPerKm, greaterThan(400));
  });

  test('один выброс не уводит прогноз', () {
    final samples = <ReferenceSample>[];
    for (var km = 10.0; km <= 50; km += 10) {
      final time = 3000 * math.pow(km / 10, 1.1).toDouble();
      samples.add(_sample(id: 's$km', km: km, pace: time / km));
    }
    final baseline = fitReferenceModel(
      samples: samples,
      target: const ReferenceTarget(distanceKm: 50),
      now: now,
    )!;
    final withOutlier = fitReferenceModel(
      samples: [
        ...samples,
        _sample(id: 'bad', km: 40, pace: 1500),
      ],
      target: const ReferenceTarget(distanceKm: 50),
      now: now,
    )!;
    final delta =
        (withOutlier.prediction.flatPaceSecPerKm -
                baseline.prediction.flatPaceSecPerKm)
            .abs();
    expect(delta / baseline.prediction.flatPaceSecPerKm, lessThan(0.08));
  });

  test(
    'модель очков выносливости выбирается явно и показывает оба варианта',
    () {
      const params = EnduranceParameters();
      const freshPace = 300.0;
      const cost = 2.24;
      final samples = <ReferenceSample>[];
      for (var km = 8.0; km <= 64; km += 4) {
        final baseFatigue = averageFatigueMultiplierForUniformDistance(
          distanceKm: km,
          costPerKm: cost,
          parameters: params,
        );
        // Снежные забеги того же бегуна на той же дистанции: плоская модель
        // не может объяснить их скачок, а модель очков списывает его на снег.
        final snow = km.toInt() % 8 == 0 ? 1.35 : 1.0;
        final fatigue = baseFatigue * snow;
        samples.add(
          ReferenceSample(
            id: 'e$km',
            name: 'e$km',
            date: DateTime(2026, 1, 1),
            distanceKm: km,
            ascentM: 0,
            flatPaceSecPerKm: freshPace * fatigue,
            movingSec: freshPace * fatigue * km,
            freshFlatPaceSecPerKm: freshPace,
            enduranceFatigueMultiplier: fatigue,
          ),
        );
      }
      final result = fitReferenceModel(
        samples: samples,
        target: const ReferenceTarget(distanceKm: 40, gapKm: 40),
        now: now,
        profile: profile,
        selection: PersonalModelSelection.endurance,
      );
      expect(result, isNotNull);
      expect(result!.fit.kind, ReferenceModelKind.endurance);
      expect(result.prediction.model, PacePredictionModel.endurance);
      expect(result.standard, isNotNull);
      expect(result.endurance, isNotNull);
      expect(result.endurance!.prediction.model, PacePredictionModel.endurance);
      expect(result.standard!.prediction.model, PacePredictionModel.flat);
      final fatigue = averageFatigueMultiplierForUniformDistance(
        distanceKm: 40,
        costPerKm: cost,
        parameters: params,
      );
      expect(
        result.prediction.flatPaceSecPerKm,
        closeTo(freshPace * fatigue, freshPace * 0.03),
      );
      final steep = fitReferenceModel(
        samples: samples,
        target: const ReferenceTarget(distanceKm: 40, gapKm: 80),
        now: now,
        profile: profile,
        selection: PersonalModelSelection.endurance,
      )!;
      expect(
        steep.prediction.flatPaceSecPerKm,
        greaterThan(result.prediction.flatPaceSecPerKm),
      );
    },
  );

  test('запланированные стоянки снижают усталость цели endurance', () {
    const params = EnduranceParameters();
    const freshPace = 300.0;
    const cost = 2.24;
    final samples = <ReferenceSample>[];
    for (var km = 8.0; km <= 64; km += 4) {
      final baseFatigue = averageFatigueMultiplierForUniformDistance(
        distanceKm: km,
        costPerKm: cost,
        parameters: params,
      );
      samples.add(
        ReferenceSample(
          id: 'e$km',
          name: 'e$km',
          date: DateTime(2026, 1, 1),
          distanceKm: km,
          ascentM: 0,
          flatPaceSecPerKm: freshPace * baseFatigue,
          movingSec: freshPace * baseFatigue * km,
          freshFlatPaceSecPerKm: freshPace,
          enduranceFatigueMultiplier: baseFatigue,
        ),
      );
    }
    const target = ReferenceTarget(distanceKm: 40, gapKm: 40);
    final withoutStops = fitReferenceModel(
      samples: samples,
      target: target,
      now: now,
      profile: profile,
      selection: PersonalModelSelection.endurance,
    )!;
    final withStops = fitReferenceModel(
      samples: samples,
      target: const ReferenceTarget(
        distanceKm: 40,
        gapKm: 40,
        routeSegments: [
          ReferenceTargetSegment(distanceKm: 20),
          ReferenceTargetSegment(distanceKm: 20, restBeforeSec: 3600),
        ],
      ),
      now: now,
      profile: profile,
      selection: PersonalModelSelection.endurance,
    )!;
    expect(withStops.fit.enduranceMultiplier, greaterThanOrEqualTo(1.0));
    expect(
      withStops.fit.enduranceMultiplier,
      lessThan(withoutStops.fit.enduranceMultiplier),
    );
    expect(
      withStops.prediction.flatPaceSecPerKm,
      lessThan(withoutStops.prediction.flatPaceSecPerKm),
    );
    expect(withStops.prediction.enduranceFreshPaceSecPerKm, isNotNull);
    expect(withStops.prediction.enduranceCostPerKm, closeTo(cost, 1e-9));
  });

  test('без сегментов выбор очков выносливости откатывается на обычную', () {
    final samples = [
      _sample(id: 'a', km: 20, pace: 400, ascent: 400),
      _sample(id: 'b', km: 40, pace: 470, ascent: 800),
    ];
    final result = fitReferenceModel(
      samples: samples,
      target: const ReferenceTarget(distanceKm: 40, ascentM: 800),
      now: now,
      profile: profile,
      selection: PersonalModelSelection.endurance,
    )!;
    expect(result.endurance, isNull);
    expect(result.standard, isNotNull);
    expect(result.enduranceUnavailable, isTrue);
    expect(result.fit.kind, ReferenceModelKind.flat);
    expect(result.prediction.model, PacePredictionModel.flat);
  });

  test('сводка с сегментами даёт свежий темп для модели очков', () {
    final track = CalibrationTrack(
      id: 'seg',
      name: 'seg',
      scenario: CalibrationScenario.city,
      totalKm: 10,
      movingKm: 10,
      ascentM: 0,
      flatPaceSecPerKm: 300,
      classifiedShare: 1,
      movingSec: 3000,
      classes: const {},
      createdAt: DateTime(2026, 1, 1),
      segments: [
        for (var i = 0; i < 10; i++)
          const CalibrationSegment(
            startM: 0,
            endM: 1000,
            distanceM: 1000,
            normalizedSec: 300,
            movingSec: 300,
            surface: SurfaceType.asphalt,
            wetness: Wetness.dry,
            effectiveSnowDepthM: 0,
            surfaceFactor: 1,
            snowFactor: 1,
            heatFactor: 1,
            gapFactor: 1,
          ),
      ],
    );
    final sample = referenceSampleFromTrack(track, profile)!;
    expect(sample.enduranceFatigueMultiplier, greaterThan(1));
    expect(sample.freshFlatPaceSecPerKm, lessThan(300));
    expect(
      sample.freshFlatPaceSecPerKm! * sample.enduranceFatigueMultiplier!,
      closeTo(300, 1e-6),
    );
  });

  test('km-effort модель выбирается, когда она точнее', () {
    final samples = <ReferenceSample>[];
    final rows = [
      (20.0, 60.0),
      (30.0, 40.0),
      (40.0, 50.0),
      (50.0, 70.0),
      (60.0, 65.0),
      (70.0, 100.0),
    ];
    for (var i = 0; i < rows.length; i++) {
      final km = rows[i].$1;
      final effort = rows[i].$2;
      final ascent = (effort - km) * 100;
      final sec = 2400 * math.pow(effort / 20, 1.15).toDouble();
      samples.add(
        _sample(
          id: 'k$i',
          km: km,
          pace: sec / km,
          ascent: ascent,
          movingSec: sec,
        ),
      );
    }
    final result = fitReferenceModel(
      samples: samples,
      target: const ReferenceTarget(distanceKm: 60, ascentM: 1000),
      now: now,
    );
    expect(result, isNotNull);
    expect(result!.fit.kind, ReferenceModelKind.kmEffort);
    expect(result.prediction.model, PacePredictionModel.kmEffort);
  });

  test('km-effort переводится в плоский темп через gap-сумму', () {
    const a = 6.0;
    const b = 1.15;
    const fit = ReferenceFit(
      kind: ReferenceModelKind.kmEffort,
      a: a,
      b: b,
      used: 6,
      rms: 0.02,
      looError: 0.03,
      maxDistanceKm: 80,
      maxKmEffort: 100,
      extrapolated: false,
      quality: PacePredictionQuality.strong,
    );
    const target = ReferenceTarget(distanceKm: 60, ascentM: 1000, gapKm: 75);
    final pace = fit.predictedFlatPace(target);
    final expected = math.exp(a + b * math.log(target.kmEffort));
    expect(pace * 75, closeTo(expected, 1));
  });

  test('сводка калибровки хранит новые поля', () {
    final track = _track(
      id: 't',
      km: 30,
      pace: 400,
      ascent: 900,
      movingSec: 12000,
      date: DateTime(2025, 5, 1),
      startLat: 55.75,
      startLon: 37.62,
      finishLat: 55.76,
      finishLon: 37.63,
    );
    final restored = CalibrationTrack.tryFromJson(track.toJson());
    expect(restored, isNotNull);
    expect(restored!.movingSec, 12000);
    expect(restored.ascentM, 900);
    expect(restored.startLat, closeTo(55.75, 1e-9));
    expect(restored.startLon, closeTo(37.62, 1e-9));
    expect(restored.finishLat, closeTo(55.76, 1e-9));
    expect(restored.finishLon, closeTo(37.63, 1e-9));
    expect(restored.modelEnabled, isTrue);
  });

  test('список треков сортируется по похожести на цель', () {
    final flat = _track(id: 'flat', km: 50, pace: 360);
    final hilly = _track(id: 'hilly', km: 50, pace: 440, ascent: 3000);
    final infos = referenceTrackInfos(
      tracks: [flat, hilly],
      profile: profile,
      target: const ReferenceTarget(distanceKm: 50, ascentM: 3000),
    );
    expect(infos.first.track.id, 'hilly');
    expect(infos.first.similarity, greaterThan(infos.last.similarity));
  });

  test('повторяющиеся трассы группируются по финишу', () {
    final long = _track(
      id: 'long',
      km: 40,
      pace: 400,
      ascent: 400,
      startLat: 56.70,
      startLon: 38.80,
      finishLat: 56.75,
      finishLon: 38.85,
    );
    final short = _track(
      id: 'short',
      km: 20,
      pace: 390,
      ascent: 200,
      startLat: 56.72,
      startLon: 38.82,
      finishLat: 56.751,
      finishLon: 38.851,
    );
    final same = _track(
      id: 'same',
      km: 41,
      pace: 405,
      ascent: 420,
      startLat: 56.71,
      startLon: 38.81,
      finishLat: 56.75,
      finishLon: 38.85,
    );
    final other = _track(
      id: 'other',
      km: 40,
      pace: 400,
      ascent: 400,
      startLat: 55.0,
      startLon: 37.0,
      finishLat: 55.0,
      finishLon: 37.0,
    );
    final infos = referenceTrackInfos(
      tracks: [long, short, same, other],
      profile: profile,
      target: const ReferenceTarget(
        distanceKm: 40,
        ascentM: 400,
        finishLat: 56.75,
        finishLon: 38.85,
      ),
    );
    final longInfo = infos.firstWhere((info) => info.track.id == 'long');
    expect(longInfo.sameFinishCount, 3);
    expect(longInfo.sameCourseCount, 2);
    expect(longInfo.sameFinishMinKm, 20);
    expect(longInfo.sameFinishMaxKm, 41);
    expect(longInfo.sameCourseAsTarget, isTrue);

    final shortInfo = infos.firstWhere((info) => info.track.id == 'short');
    expect(shortInfo.sameFinishCount, 3);
    expect(shortInfo.sameCourseCount, 1);
    expect(shortInfo.sameCourseAsTarget, isFalse);
    expect(shortInfo.sameFinishAsTarget, isTrue);

    final otherInfo = infos.firstWhere((info) => info.track.id == 'other');
    expect(otherInfo.sameFinishCount, 1);
    expect(otherInfo.sameCourseAsTarget, isFalse);
    expect(otherInfo.sameFinishAsTarget, isFalse);
  });

  test('трек можно исключить из личной модели', () {
    final track = _track(id: 't', km: 30, pace: 400);
    final disabled = track.withModelEnabled(false);
    expect(disabled.modelEnabled, isFalse);
    expect(disabled.withModelEnabled(true).modelEnabled, isTrue);

    final restored = CalibrationTrack.tryFromJson(disabled.toJson());
    expect(restored, isNotNull);
    expect(restored!.modelEnabled, isFalse);

    final samples = referenceSamplesFromTracks([disabled, track], profile);
    expect(samples.length, 1);
    expect(samples.single.id, 't');
  });

  test('DNF-трек не входит в модель и в группы', () {
    final track = _track(
      id: 'dnf',
      km: 45,
      pace: 500,
      ascent: 400,
      finishLat: 55.0,
      finishLon: 37.0,
    );
    final dnf = track.withDnf(true);
    expect(dnf.isDnf, isTrue);
    expect(dnf.withDnf(false).isDnf, isFalse);

    final restored = CalibrationTrack.tryFromJson(dnf.toJson());
    expect(restored, isNotNull);
    expect(restored!.isDnf, isTrue);

    expect(referenceSamplesFromTracks([dnf], profile), isEmpty);
    final infos = referenceTrackInfos(
      tracks: [dnf],
      profile: profile,
      target: const ReferenceTarget(distanceKm: 45),
    );
    expect(infos, isEmpty);
  });

  test('время трека приводится к условиям, как и темп', () {
    final track = CalibrationTrack(
      id: 'env',
      name: 'env',
      scenario: CalibrationScenario.dirtDry,
      totalKm: 40,
      movingKm: 40,
      ascentM: 300,
      flatPaceSecPerKm: 400,
      classifiedShare: 1,
      movingSec: 17600,
      classes: {
        SurfaceType.dirt: const CalibrationAggregate(
          distanceM: 40000,
          flatSec: 16000,
          environmentFactor: 1.2,
        ),
      },
      createdAt: DateTime(2026, 1, 1),
    );
    final sample = referenceSampleFromTrack(track, profile)!;
    expect(sample.flatPaceSecPerKm, closeTo(400 / 1.2, 1e-6));
    expect(sample.movingSec, closeTo(17600 / 1.2, 1e-6));
  });

  test('модельный D+ используется, а старая сводка откатывается на сырой', () {
    CalibrationTrack withAscent(double? model) => CalibrationTrack(
      id: 'asc',
      name: 'asc',
      scenario: CalibrationScenario.dirtDry,
      totalKm: 30,
      movingKm: 30,
      ascentM: 260,
      modelAscentM: model,
      flatPaceSecPerKm: 400,
      classifiedShare: 0,
      classes: const {},
      createdAt: DateTime(2026, 1, 1),
    );
    expect(referenceSampleFromTrack(withAscent(180), profile)!.ascentM, 180);
    expect(referenceSampleFromTrack(withAscent(null), profile)!.ascentM, 260);
    // Плоский трек с модельным набором ноль не должен откатиться на сырой.
    expect(referenceSampleFromTrack(withAscent(0), profile)!.ascentM, 0);
  });

  test('модельный D+ сохраняется в JSON и читается без него', () {
    final track = _track(id: 'json', km: 30, pace: 400, ascent: 300);
    final withModel = CalibrationTrack(
      id: track.id,
      name: track.name,
      scenario: track.scenario,
      totalKm: 30,
      movingKm: 30,
      ascentM: 300,
      modelAscentM: 0,
      flatPaceSecPerKm: 400,
      classifiedShare: 0,
      classes: const {},
      createdAt: DateTime(2026, 1, 1),
    );
    final restored = CalibrationTrack.tryFromJson(withModel.toJson());
    expect(restored!.modelAscentM, 0);

    final json = withModel.toJson()..remove('modelAscent');
    expect(CalibrationTrack.tryFromJson(json)!.modelAscentM, isNull);
  });

  test('диапазон строится по 80%-квантилю, а не по медиане', () {
    final samples = <ReferenceSample>[];
    final rows = [
      (5.0, 0.0),
      (10.0, 0.04),
      (15.0, -0.03),
      (20.0, 0.12),
      (25.0, -0.02),
      (30.0, 0.09),
      (35.0, -0.11),
      (40.0, 0.05),
    ];
    for (final (km, noise) in rows) {
      final time = 2400 * math.pow(km / 10, 1.15).toDouble() * (1 + noise);
      samples.add(_sample(id: 'n$km', km: km, pace: time / km));
    }
    final result = fitReferenceModel(
      samples: samples,
      target: const ReferenceTarget(distanceKm: 40),
      now: now,
    )!;
    final band = result.prediction.bandErrorPct;
    expect(band, isNotNull);
    expect(band!, greaterThanOrEqualTo(result.prediction.looErrorPct!));
    expect(result.fit.bandError, band);
  });

  test(
    'без погоды тренировки не входят в модель, когда погода цели учтена',
    () {
      CalibrationTrack withClass(String id, double pace, double? env) =>
          CalibrationTrack(
            id: id,
            name: id,
            scenario: CalibrationScenario.dirtDry,
            totalKm: 30,
            movingKm: 30,
            ascentM: 300,
            flatPaceSecPerKm: pace,
            classifiedShare: 0,
            movingSec: pace * 30,
            classes: {
              SurfaceType.dirt: CalibrationAggregate(
                distanceM: 30000,
                flatSec: pace * 30,
                environmentFactor: env,
              ),
            },
            createdAt: DateTime(2026, 1, 1),
          );
      final normalized = withClass('norm', 420, 1.1);
      final raw = withClass('raw', 300, null);

      final gated = predictPersonalPace(
        tracks: [normalized, raw],
        profile: profile,
        targetKm: 40,
        requireWeather: true,
        now: now,
      )!;
      final onlyNormalized = predictPersonalPace(
        tracks: [normalized],
        profile: profile,
        targetKm: 40,
        now: now,
      )!;
      final mixed = predictPersonalPace(
        tracks: [normalized, raw],
        profile: profile,
        targetKm: 40,
        now: now,
      )!;

      expect(
        gated.flatPaceSecPerKm,
        closeTo(onlyNormalized.flatPaceSecPerKm, 1e-6),
      );
      expect(gated.excludedNoWeather, 1);
      expect(gated.samplesUsed, 1);
      expect(mixed.flatPaceSecPerKm, isNot(closeTo(gated.flatPaceSecPerKm, 1)));
      expect(mixed.excludedNoWeather, 0);
    },
  );
}
