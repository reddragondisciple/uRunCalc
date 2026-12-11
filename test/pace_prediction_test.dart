import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/pace_prediction.dart';

CalibrationTrack _track({
  required String name,
  required CalibrationScenario scenario,
  required double km,
  required double pace,
  Map<SurfaceType, CalibrationAggregate> classes = const {},
  DateTime? createdAt,
}) {
  return CalibrationTrack(
    id: name,
    name: name,
    scenario: scenario,
    totalKm: km,
    movingKm: km,
    ascentM: 0,
    flatPaceSecPerKm: pace,
    classifiedShare: classes.isEmpty ? 0 : 1,
    classes: classes,
    createdAt: createdAt ?? DateTime(2026, 1, 1),
  );
}

double _riegelTime(
  double distanceKm,
  double exponent,
  double baseKm,
  double baseTimeSec,
) {
  return baseTimeSec * math.pow(distanceKm / baseKm, exponent).toDouble();
}

void main() {
  final profile = FactorProfile.defaults();

  test('без асфальтовых треков прогноза нет', () {
    final tracks = [
      _track(
        name: 'trail',
        scenario: CalibrationScenario.dirtDry,
        km: 30,
        pace: 420,
      ),
    ];
    expect(
      predictAsphaltPace(tracks: tracks, profile: profile, targetKm: 42.195),
      isNull,
    );
  });

  test('один трек: классический показатель и ультра-поправка', () {
    final tracks = [
      _track(
        name: 'city',
        scenario: CalibrationScenario.city,
        km: 10,
        pace: 300,
      ),
    ];
    final prediction = predictAsphaltPace(
      tracks: tracks,
      profile: profile,
      targetKm: 100,
    );
    expect(prediction, isNotNull);
    expect(prediction!.exponent, pacePredictionPriorExponent);
    expect(prediction.quality, PacePredictionQuality.rough);

    // Без поправки: 3000 · (100/10)^1.06. Поправка добавляет
    // (100/42.195)^0.06 к времени.
    final base = _riegelTime(100, pacePredictionPriorExponent, 10, 3000);
    final expected =
        base *
        math.pow(100 / pacePredictionMarathonKm, pacePredictionUltraGamma);
    expect(prediction.flatPaceSecPerKm, closeTo(expected / 100, 0.5));
  });

  test('два трека: показатель стягивается к 1.06, но остаётся выше', () {
    final tracks = [
      _track(
        name: 'city10',
        scenario: CalibrationScenario.city,
        km: 10,
        pace: 300,
      ),
      _track(
        name: 'city20',
        scenario: CalibrationScenario.city,
        km: 20,
        pace: 300,
      ),
    ];
    final prediction = predictAsphaltPace(
      tracks: tracks,
      profile: profile,
      targetKm: 20,
    );
    expect(prediction, isNotNull);
    expect(prediction!.exponent, closeTo(1.06, 1e-9));
    // Ровный темп на 20 км не может быть быстрее темпа на 10 км.
    expect(prediction.flatPaceSecPerKm, greaterThan(300));
  });

  test('много точек: показатель близок к заложенному', () {
    const exponent = 1.12;
    final tracks = <CalibrationTrack>[];
    for (var km = 5.0; km <= 50.0; km += 5.0) {
      final time = _riegelTime(km, exponent, 10, 3000);
      tracks.add(
        _track(
          name: 'city${km.toInt()}',
          scenario: CalibrationScenario.city,
          km: km,
          pace: time / km,
        ),
      );
    }
    final prediction = predictAsphaltPace(
      tracks: tracks,
      profile: profile,
      targetKm: 25,
    );
    expect(prediction, isNotNull);
    expect(prediction!.exponent, closeTo(exponent, 0.02));
    final expected = _riegelTime(25, exponent, 10, 3000) / 25;
    expect(prediction.flatPaceSecPerKm, closeTo(expected, expected * 0.01));
  });

  test('длинный трейл поднимает показатель, но не выше потолка', () {
    final asphalt = [
      _track(
        name: 'city10',
        scenario: CalibrationScenario.city,
        km: 10,
        pace: 300,
      ),
      _track(
        name: 'city20',
        scenario: CalibrationScenario.city,
        km: 20,
        pace: 300,
      ),
    ];
    final withoutTrail = predictAsphaltPace(
      tracks: asphalt,
      profile: profile,
      targetKm: 100,
    )!;
    final withTrail = predictAsphaltPace(
      tracks: [
        ...asphalt,
        _track(
          name: 'trail60',
          scenario: CalibrationScenario.dirtDry,
          km: 60,
          pace: 520,
        ),
      ],
      profile: profile,
      targetKm: 100,
    )!;

    expect(withTrail.trailTracks, 1);
    expect(withTrail.maxDataKm, 60);
    expect(withTrail.exponent, greaterThan(withoutTrail.exponent));
    expect(withTrail.exponent, lessThanOrEqualTo(pacePredictionMaxExponent));
    expect(
      withTrail.flatPaceSecPerKm,
      greaterThan(withoutTrail.flatPaceSecPerKm),
    );
  });

  test('трейл короче самого длинного асфальта не участвует', () {
    final prediction = predictAsphaltPace(
      tracks: [
        _track(
          name: 'city30',
          scenario: CalibrationScenario.city,
          km: 30,
          pace: 300,
        ),
        _track(
          name: 'trail20',
          scenario: CalibrationScenario.dirtDry,
          km: 20,
          pace: 500,
        ),
      ],
      profile: profile,
      targetKm: 42.195,
    )!;
    expect(prediction.trailTracks, 0);
    expect(prediction.maxDataKm, 30);
  });

  test('приведение трейла к асфальту по классам покрытия', () {
    final track = _track(
      name: 'trail',
      scenario: CalibrationScenario.dirtDry,
      km: 10,
      pace: 600,
      classes: const {
        SurfaceType.dirt: CalibrationAggregate(distanceM: 10000, flatSec: 6000),
      },
    );
    final pace = asphaltEquivalentFlatPace(track, profile);
    final dirt = profile.surface[SurfaceType.dirt]!;
    expect(pace, closeTo(600 / dirt, 1e-9));
  });

  test('множитель окружения нормализует трейл к сухому асфальту', () {
    final track = _track(
      name: 'snow',
      scenario: CalibrationScenario.snow,
      km: 10,
      pace: 900,
      classes: const {
        SurfaceType.snowPacked: CalibrationAggregate(
          distanceM: 10000,
          flatSec: 9000,
          environmentFactor: 1.5,
        ),
      },
    );
    final pace = asphaltEquivalentFlatPace(track, profile);
    expect(pace, closeTo(900 / 1.5, 1e-9));
  });

  test('без классов берётся покрытие сценария', () {
    final track = _track(
      name: 'trail',
      scenario: CalibrationScenario.dirtDry,
      km: 10,
      pace: 600,
    );
    final pace = asphaltEquivalentFlatPace(track, profile);
    final dirt = profile.surface[SurfaceType.dirt]!;
    expect(pace, closeTo(600 / dirt, 1e-9));
  });

  test('прогноз далеко за пределами данных помечается грубым', () {
    final prediction = predictAsphaltPace(
      tracks: [
        _track(
          name: 'city10',
          scenario: CalibrationScenario.city,
          km: 10,
          pace: 300,
        ),
        _track(
          name: 'city15',
          scenario: CalibrationScenario.city,
          km: 15,
          pace: 305,
        ),
      ],
      profile: profile,
      targetKm: 100,
    )!;
    expect(prediction.extrapolated, isTrue);
    expect(prediction.quality, PacePredictionQuality.rough);
  });

  test('опорная точка — самый длинный асфальтовый трек', () {
    final prediction = predictAsphaltPace(
      tracks: [
        _track(
          name: 'city10',
          scenario: CalibrationScenario.city,
          km: 10,
          pace: 300,
        ),
        _track(
          name: 'city15',
          scenario: CalibrationScenario.city,
          km: 15,
          pace: 305,
        ),
      ],
      profile: profile,
      targetKm: 30,
    )!;
    expect(prediction.referenceKm, 15);
    expect(prediction.referenceFlatPaceSecPerKm, greaterThan(0));
    final fromReference =
        prediction.referenceFlatPaceSecPerKm *
        math
            .pow(30 / prediction.referenceKm, prediction.exponent - 1)
            .toDouble();
    expect(prediction.flatPaceSecPerKm, closeTo(fromReference, 1e-6));
  });
}
