import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/track_metrics.dart';
import 'package:ultra_run_calc/features/gpx/track_parse.dart';

/// Трек с равномерным подъёмом на [climbM] за [lengthM] и синусоидальным
/// шумом [noiseM], точки через [stepM].
({List<double> cum, List<double> eles}) _climb({
  required double lengthM,
  required double climbM,
  required double stepM,
  double noiseM = 0,
}) {
  final cum = <double>[];
  final eles = <double>[];
  for (var x = 0.0; x <= lengthM; x += stepM) {
    cum.add(x);
    final base = 100 + climbM * x / lengthM;
    eles.add(base + noiseM * math.sin(x * 0.7));
  }
  return (cum: cum, eles: eles);
}

void main() {
  group('smoothedAscentM', () {
    test(
      'шум на плоской трассе гасится во много раз относительно сырой суммы',
      () {
        final track = _climb(lengthM: 3000, climbM: 0, stepM: 3, noiseM: 1.5);
        var raw = 0.0;
        for (var i = 1; i < track.eles.length; i++) {
          final rise = track.eles[i] - track.eles[i - 1];
          if (rise > 0) raw += rise;
        }
        final smoothed = smoothedAscentM(track.cum, track.eles);
        expect(raw, greaterThan(500));
        expect(smoothed, lessThan(raw / 10));
      },
    );

    test('реальный подъём сохраняется при шуме', () {
      final track = _climb(lengthM: 4000, climbM: 200, stepM: 3, noiseM: 2);
      expect(smoothedAscentM(track.cum, track.eles), closeTo(200, 20));
    });

    test('частота записи не меняет результат', () {
      final dense = _climb(lengthM: 4000, climbM: 200, stepM: 3, noiseM: 2);
      final sparse = _climb(lengthM: 4000, climbM: 200, stepM: 50);
      final a = smoothedAscentM(dense.cum, dense.eles);
      final b = smoothedAscentM(sparse.cum, sparse.eles);
      expect((a - b).abs() / a, lessThan(0.05));
    });

    test('одиночный выброс высоты почти не добавляет набора', () {
      final track = _climb(lengthM: 2000, climbM: 0, stepM: 10);
      track.eles[100] += 50;
      final ascent = smoothedAscentM(track.cum, track.eles);
      expect(ascent, lessThan(15));
    });

    test('короткий или пустой трек даёт ноль', () {
      expect(smoothedAscentM(const [], const []), 0);
      expect(smoothedAscentM(const [0, 5], const [100, 120]), 0);
    });
  });

  group('ParsedTrack.modelAscentM', () {
    test('трек без высот не даёт модельного набора', () {
      final parsed = parseTrackContent(
        content: _noEleFixture(),
        withCandidates: false,
      ).parsed!;
      expect(parsed.track.hasElevation, isFalse);
      expect(parsed.modelAscentM, isNull);
    });

    test('модельный набор не больше сырого и показ D+ не меняется', () {
      final parsed = parseTrackContent(
        content: _hillFixture(),
        withCandidates: false,
      ).parsed!;
      final model = parsed.modelAscentM;
      expect(model, isNotNull);
      expect(model!, lessThanOrEqualTo(parsed.totalAscentM + 1e-9));
      expect(parsed.totalAscentM, greaterThan(0));
    });
  });
}

String _noEleFixture() => _fixture('no_ele.gpx');

String _hillFixture() => _fixture('hill.gpx');

String _fixture(String name) => File('test/fixtures/$name').readAsStringSync();
