import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/map/manual_coverage_mark.dart';

void main() {
  test('survives a JSON round trip', () {
    const mark = ManualCoverageMark(
      lat: 55.75,
      lon: 37.62,
      kind: ManualCoverageKind.bog,
      comment: 'глубокая колея',
      distanceM: 12345.6,
      createdAtMs: 1700000000000,
    );

    final restored = ManualCoverageMark.tryFromJson(mark.toJson());

    expect(restored, isNotNull);
    expect(restored!.lat, 55.75);
    expect(restored.lon, 37.62);
    expect(restored.kind, ManualCoverageKind.bog);
    expect(restored.comment, 'глубокая колея');
    expect(restored.distanceM, 12345.6);
    expect(restored.createdAtMs, 1700000000000);
  });

  test('keeps marks without distance and comment', () {
    final restored = ManualCoverageMark.tryFromJson({
      'lat': 55.0,
      'lon': 37.0,
      'kind': 'sand',
    });

    expect(restored, isNotNull);
    expect(restored!.kind, ManualCoverageKind.sand);
    expect(restored.comment, isEmpty);
    expect(restored.distanceM, isNull);
    expect(restored.createdAtMs, 0);
  });

  test('unknown kind falls back to other', () {
    final restored = ManualCoverageMark.tryFromJson({
      'lat': 55.0,
      'lon': 37.0,
      'kind': 'lava',
    });

    expect(restored!.kind, ManualCoverageKind.other);
  });

  test('rejects broken coordinates and non-maps', () {
    expect(ManualCoverageMark.tryFromJson('mark'), isNull);
    expect(ManualCoverageMark.tryFromJson({'lat': 55.0}), isNull);
    expect(ManualCoverageMark.tryFromJson({'lat': 91.0, 'lon': 37.0}), isNull);
    expect(ManualCoverageMark.tryFromJson({'lat': 55.0, 'lon': 181.0}), isNull);
    expect(
      ManualCoverageMark.tryFromJson({'lat': double.nan, 'lon': 37.0}),
      isNull,
    );
  });

  test('rejects negative distance', () {
    final restored = ManualCoverageMark.tryFromJson({
      'lat': 55.0,
      'lon': 37.0,
      'kind': 'ford',
      'distanceM': -1,
    });

    expect(restored, isNotNull);
    expect(restored!.distanceM, isNull);
  });

  test('copyWith changes only provided fields', () {
    const mark = ManualCoverageMark(
      lat: 55.0,
      lon: 37.0,
      kind: ManualCoverageKind.ford,
      comment: 'брод',
      distanceM: 100,
    );

    final edited = mark.copyWith(kind: ManualCoverageKind.sand, comment: '');

    expect(edited.lat, 55.0);
    expect(edited.lon, 37.0);
    expect(edited.kind, ManualCoverageKind.sand);
    expect(edited.comment, '');
    expect(edited.distanceM, 100);
  });
}
