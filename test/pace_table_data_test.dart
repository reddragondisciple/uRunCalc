import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/map/manual_coverage_mark.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/pace_table_data.dart';
import 'package:ultra_run_calc/features/pace/plan_source.dart';

void main() {
  PaceTableData sample() => PaceTableData(
    columns: 3,
    fitTable: true,
    times: ['0500', '0700', '0800'],
    distances: ['0.00', '10', '20'],
    planTimes: ['0500', '0730', '0800'],
    planPaces: ['', '0730', '0830'],
    notes: ['Start', '', 'Finish'],
    water: ['', '500 мл', ''],
    food: ['', 'гель', ''],
    boldColumns: [1],
    planSource: const PlanSource.reference(
      km: 21.097,
      sec: 5400,
      riegel: true,
      paceSec: 330,
    ),
    manualMarks: const [
      ManualCoverageMark(
        lat: 55.75,
        lon: 37.62,
        kind: ManualCoverageKind.ford,
        comment: 'по камням',
        distanceM: 5000,
        createdAtMs: 1,
      ),
    ],
    environment: EnvironmentSettings(
      surfaceEnabled: true,
      weatherEnabled: true,
      shoesEnabled: true,
      groomedSnow: true,
      startUtc: DateTime.utc(2026, 7, 24, 19, 3),
      shoe: ShoeKind.trail,
    ),
  );

  test('survives a JSON round trip', () {
    final restored = PaceTableData.tryFromJson(sample().toJson());

    expect(restored, isNotNull);
    expect(restored!.columns, 3);
    expect(restored.fitTable, isTrue);
    expect(restored.times, ['0500', '0700', '0800']);
    expect(restored.planTimes, ['0500', '0730', '0800']);
    expect(restored.notes, ['Start', '', 'Finish']);
    expect(restored.boldColumns, [1]);
    expect(restored.planSource.kind, PlanSourceKind.reference);
    expect(restored.planSource.referenceKm, closeTo(21.097, 1e-9));
    expect(restored.planSource.referenceSec, 5400);
    expect(restored.planSource.riegel, isTrue);
    expect(restored.planSource.paceSec, 330);
    expect(restored.seeded, isFalse);
    expect(restored.environment.surfaceEnabled, isTrue);
    expect(restored.environment.weatherEnabled, isTrue);
    expect(restored.environment.shoesEnabled, isTrue);
    expect(restored.environment.groomedSnow, isTrue);
    expect(restored.environment.shoe, ShoeKind.trail);
    expect(restored.environment.startUtc, DateTime.utc(2026, 7, 24, 19, 3));
    expect(restored.manualMarks, hasLength(1));
    expect(restored.manualMarks.first.kind, ManualCoverageKind.ford);
    expect(restored.manualMarks.first.comment, 'по камням');
    expect(restored.manualMarks.first.distanceM, 5000);
  });

  test('personal plan source survives a JSON round trip', () {
    const source = PlanSource.personal(
      paceSec: 360,
      tracks: 12,
      kmEffort: true,
    );
    final restored = PlanSource.tryFromJson(source.toJson());
    expect(restored, isNotNull);
    expect(restored!.kind, PlanSourceKind.personal);
    expect(restored.paceSec, 360);
    expect(restored.trackCount, 12);
    expect(restored.usesKmEffort, isTrue);
    expect(restored.usesEndurance, isFalse);
  });

  test('endurance plan source survives a JSON round trip and label', () {
    const source = PlanSource.personal(
      paceSec: 360,
      tracks: 12,
      kmEffort: false,
      endurance: true,
    );
    final restored = PlanSource.tryFromJson(source.toJson());
    expect(restored, isNotNull);
    expect(restored!.usesEndurance, isTrue);
    expect(restored.usesKmEffort, isFalse);
    expect(
      AppStrings.pacePlanSourcePersonal(kmEffort: false, endurance: true),
      'по личной модели (очки выносливости)',
    );
    expect(
      AppStrings.pacePlanSourcePersonal(kmEffort: true),
      'по личной модели (km-effort)',
    );
    expect(
      AppStrings.pacePlanSourcePersonal(kmEffort: false),
      'по личной модели (дистанция)',
    );
  });

  test('skips broken manual marks on load', () {
    final restored = PaceTableData.tryFromJson({
      'columns': 3,
      'manualMarks': [
        {'lat': 55.0, 'lon': 37.0, 'kind': 'sand'},
        'bad',
        {'lat': 200.0, 'lon': 37.0},
      ],
    });

    expect(restored!.manualMarks, hasLength(1));
    expect(restored.manualMarks.first.kind, ManualCoverageKind.sand);
  });

  test('a table with only manual marks is not empty', () {
    final restored = PaceTableData.tryFromJson({'columns': 3});
    expect(restored!.isEmpty, isTrue);

    final withMark = PaceTableData.tryFromJson({
      'columns': 3,
      'manualMarks': [
        {'lat': 55.0, 'lon': 37.0, 'kind': 'bog'},
      ],
    });

    expect(withMark!.isEmpty, isFalse);
  });

  test('old table without environment loads with everything off', () {
    final restored = PaceTableData.tryFromJson({'columns': 3});

    expect(restored!.environment.anyEnabled, isFalse);
    expect(restored.environment.startUtc, isNull);
    expect(restored.environment.shoe, isNull);
    expect(restored.planSource.isNone, isTrue);
  });

  test('lists are immutable after construction', () {
    final data = sample();

    expect(() => data.times[0] = '0900', throwsUnsupportedError);
    expect(() => data.boldColumns.add(2), throwsUnsupportedError);
  });

  test('normalizes JSON lists to the column count', () {
    final restored = PaceTableData.tryFromJson({
      'columns': 5,
      'tableTimes': ['0500'],
    });

    expect(restored!.times.length, 5);
    expect(restored.times.first, '0500');
    expect(restored.times.last, '');
  });

  test('rejects invalid columns and clamps large values', () {
    expect(PaceTableData.tryFromJson({'columns': 'x'}), isNull);

    final clamped = PaceTableData.tryFromJson({'columns': 100});
    expect(clamped!.columns, 20);
  });

  test('detects an empty table', () {
    final empty = PaceTableData.tryFromJson({'columns': 3});

    expect(empty!.isEmpty, isTrue);
    expect(sample().isEmpty, isFalse);
  });
}
