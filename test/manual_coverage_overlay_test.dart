import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/map/manual_coverage_mark.dart';
import 'package:ultra_run_calc/features/map/manual_coverage_overlay.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';

SurfaceRun _run({
  double startM = 0,
  double endM = 1000,
  SurfaceType type = SurfaceType.dirt,
  double factor = 1.1,
}) {
  return SurfaceRun(
    startM: startM,
    endM: endM,
    type: type,
    wetness: Wetness.dry,
    confidence: 1,
    factor: factor,
    surfaceFactor: factor,
  );
}

void main() {
  test('без меток участки не меняются', () {
    final runs = [_run()];
    expect(applyManualCoverageOverrides(runs, const []), same(runs));
  });

  test('метка-точка не меняет покрытие участка', () {
    final runs = [_run()];
    const mark = ManualCoverageMark(
      lat: 55,
      lon: 37,
      kind: ManualCoverageKind.ford,
      distanceM: 500,
    );
    final result = applyManualCoverageOverrides(runs, [mark]);
    expect(result, same(runs));
  });

  test('метка-участок заменяет тип на своём отрезке', () {
    final runs = [_run(type: SurfaceType.dirt, factor: 1.1)];
    const mark = ManualCoverageMark(
      lat: 55,
      lon: 37,
      kind: ManualCoverageKind.sand,
      distanceM: 200,
      endLat: 55.1,
      endLon: 37.1,
      endDistanceM: 600,
    );

    final result = applyManualCoverageOverrides(runs, [mark]);
    expect(result, hasLength(3));
    expect(result[0].type, SurfaceType.dirt);
    expect(result[0].startM, 0);
    expect(result[0].endM, 200);
    expect(result[1].type, SurfaceType.sand);
    expect(result[1].startM, 200);
    expect(result[1].endM, 600);
    expect(result[1].surfaceSource, 'manual');
    expect(result[2].type, SurfaceType.dirt);
    expect(result[2].startM, 600);
    expect(result[2].endM, 1000);
  });

  test('два участка на одном треке режутся независимо', () {
    final runs = [_run()];
    const marks = [
      ManualCoverageMark(
        lat: 55,
        lon: 37,
        kind: ManualCoverageKind.kurumlik,
        distanceM: 100,
        endLat: 55.1,
        endLon: 37.1,
        endDistanceM: 300,
      ),
      ManualCoverageMark(
        lat: 55,
        lon: 37,
        kind: ManualCoverageKind.ice,
        distanceM: 500,
        endLat: 55.1,
        endLon: 37.1,
        endDistanceM: 700,
      ),
    ];

    final result = applyManualCoverageOverrides(runs, marks);
    expect(
      [for (final run in result) '${run.startM}-${run.endM}:${run.type.name}'],
      [
        '0.0-100.0:dirt',
        '100.0-300.0:rock',
        '300.0-500.0:dirt',
        '500.0-700.0:ice',
        '700.0-1000.0:dirt',
      ],
    );
  });

  test('factorBetweenRuns учитывает правку покрытия', () {
    final runs = [_run(type: SurfaceType.dirt, factor: 1.1)];
    const mark = ManualCoverageMark(
      lat: 55,
      lon: 37,
      kind: ManualCoverageKind.sand,
      distanceM: 200,
      endLat: 55.1,
      endLon: 37.1,
      endDistanceM: 600,
    );

    final edited = applyManualCoverageOverrides(runs, [mark]);
    // 200 м грунта (1.1) + 400 м песка (1.1 × 1.05/1.06) + 400 м грунта
    // (1.1): отношение берётся из стартового профиля.
    final factor = factorBetweenRuns(edited, 0, 1000);
    expect(factor, closeTo(1.0958490566037737, 1e-9));
    // Вне покрытия множитель нейтральный.
    expect(factorBetweenRuns(edited, 2000, 3000), 1.0);
  });

  test('метка со слишком коротким участком игнорируется', () {
    final runs = [_run()];
    const mark = ManualCoverageMark(
      lat: 55,
      lon: 37,
      kind: ManualCoverageKind.sand,
      distanceM: 200,
      endLat: 55.1,
      endLon: 37.1,
      endDistanceM: 200.5,
    );
    expect(applyManualCoverageOverrides(runs, [mark]), same(runs));
  });

  test('типы меток задают покрытие и мокрость', () {
    expect(ManualCoverageKind.sand.surfaceType, SurfaceType.sand);
    expect(ManualCoverageKind.bog.surfaceType, SurfaceType.mud);
    expect(ManualCoverageKind.bog.wetness, Wetness.bog);
    expect(ManualCoverageKind.kurumlik.surfaceType, SurfaceType.rock);
    expect(ManualCoverageKind.ice.surfaceType, SurfaceType.ice);
    expect(ManualCoverageKind.other.surfaceType, isNull);
    expect(ManualCoverageKind.ford.isSection, isFalse);
    expect(ManualCoverageKind.bog.isSection, isTrue);
  });
}
