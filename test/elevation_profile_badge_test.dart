import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/elevation_chart_view.dart';

void main() {
  group('backupBadgeOffset', () {
    const size = Size(1000, 300);
    const badge = Size(40, 12);

    test('под погодной полосой, а не внизу', () {
      final offset = backupBadgeOffset(
        size: size,
        badgeSize: badge,
        weatherBandHeight: 18,
        topLeftFree: false,
      );

      expect(offset, const Offset(4, 20));
    });

    test('в узкой полосе тоже под погодной полосой', () {
      final offset = backupBadgeOffset(
        size: const Size(1000, 30),
        badgeSize: badge,
        weatherBandHeight: 3.6,
        topLeftFree: false,
      );

      expect(offset.dy, closeTo(5.6, 1e-9));
    });

    test('свободный угол — сверху слева', () {
      final offset = backupBadgeOffset(
        size: size,
        badgeSize: badge,
        weatherBandHeight: 0,
        topLeftFree: true,
      );

      expect(offset, const Offset(4, 4));
    });

    test('занятый угол — над подписями километров', () {
      final offset = backupBadgeOffset(
        size: size,
        badgeSize: badge,
        weatherBandHeight: 0,
        topLeftFree: false,
      );

      expect(offset.dy, 300 - 18 - 12);
    });

    test('узкая полоса без погоды — у нижнего края', () {
      final offset = backupBadgeOffset(
        size: const Size(1000, 30),
        badgeSize: badge,
        weatherBandHeight: 0,
        topLeftFree: false,
      );

      expect(offset.dy, 30 - 12 - 2);
    });
  });
}
