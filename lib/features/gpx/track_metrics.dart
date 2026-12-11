import 'dart:math' as math;

import 'gap_model.dart';
import 'gpx_parser.dart';
import 'gpx_track.dart';

/// Интервалы короче этого (2D, м) не учитываем в расчёте уклона и времени.
const double minIntervalMeters = 0.5;

/// Шаг сетки, на которую пересэмплируется высота для набора в личной модели, м.
///
/// Часы пишут точку каждые несколько метров, организатор — раз в ~50 м.
/// Сырая сумма зависит от плотности записи: один старт, записанный двумя
/// часами, даёт набор 554 и 855 м. Общая сетка делает плотность одинаковой.
const double ascentGridM = 10.0;

/// Полуширина окна сглаживания высоты перед суммой, м. Гасит шум GPS и
/// барометра, но сохраняет небольшие гряды трассы.
const double ascentSmoothHalfM = 30.0;

/// Набор высоты для личной модели: высота пересэмплируется по [ascentGridM]
/// по накопленной дистанции, сглаживается окном ±[ascentSmoothHalfM] и
/// суммируется. Так трек с частотой записи 2 с и трек с точками раз в 50 м
/// дают сопоставимый D+. Показ D+ в таблице остаётся сырым.
///
/// [cumDistM] — накопленное 2D-расстояние для каждой точки, [eles] — высоты
/// тех же точек. Пустое или короткое — 0.
double smoothedAscentM(List<double> cumDistM, List<double> eles) {
  if (cumDistM.length < 2 || cumDistM.length != eles.length) return 0;
  final total = cumDistM.last;
  if (!(total >= ascentGridM)) return 0;

  final gridCount = total ~/ ascentGridM + 1;
  final resampled = List<double>.filled(gridCount, 0);
  var j = 0;
  for (var k = 0; k < gridCount; k++) {
    final x = k * ascentGridM;
    while (j < cumDistM.length - 2 && cumDistM[j + 1] < x) {
      j++;
    }
    final x0 = cumDistM[j];
    final x1 = cumDistM[j + 1];
    final e0 = eles[j];
    final e1 = eles[j + 1];
    if (x1 <= x0) {
      resampled[k] = e0;
    } else {
      final t = math.min(1.0, math.max(0.0, (x - x0) / (x1 - x0)));
      resampled[k] = e0 + (e1 - e0) * t;
    }
  }

  final half = (ascentSmoothHalfM / ascentGridM).round();
  final prefix = List<double>.filled(gridCount + 1, 0);
  for (var k = 0; k < gridCount; k++) {
    prefix[k + 1] = prefix[k] + resampled[k];
  }
  final smoothed = List<double>.filled(gridCount, 0);
  for (var k = 0; k < gridCount; k++) {
    final from = math.max(0, k - half);
    final to = math.min(gridCount, k + half + 1);
    smoothed[k] = (prefix[to] - prefix[from]) / (to - from);
  }

  var ascent = 0.0;
  for (var k = 1; k < gridCount; k++) {
    final rise = smoothed[k] - smoothed[k - 1];
    if (rise > 0) ascent += rise;
  }
  return ascent;
}

/// Итог по одному сегменту между границами колонок.
class SegmentStats {
  const SegmentStats({
    required this.lengthM,
    required this.ascentM,
    required this.descentM,
    required this.gapFactor,
  });

  /// 2D-длина сегмента, м.
  final double lengthM;
  final double ascentM;
  final double descentM;

  /// Отношение ходового времени по GAP к времени по плоскому темпу.
  /// `1`, если высот нет или сегмент вне трека.
  final double gapFactor;
}

/// Накопленные метрики трека: `cumDist2d[i]` — 2D-путь от старта до точки `i`.
class TrackMetrics {
  TrackMetrics({
    required this.track,
    required this.cumDist2d,
    required this.cumDist3d,
  });

  final GpxTrack track;
  final List<double> cumDist2d;
  final List<double> cumDist3d;

  double get totalDistance2d => cumDist2d.last;
  double get totalDistance3d => cumDist3d.last;

  /// Точка трека ближе всего к `km` по 2D-пути (индекс).
  int indexAtDistance(double meters) {
    var lo = 0;
    var hi = cumDist2d.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (cumDist2d[mid] < meters) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}

/// Считает накопленные 2D- и 3D-пути.
///
/// 3D-шаг ограничиваем уклоном 100%: одиночные выбросы высоты не должны
/// раздувать расстояние.
TrackMetrics computeTrackMetrics(GpxTrack track) {
  final n = track.length;
  final cum2 = List<double>.filled(n, 0);
  final cum3 = List<double>.filled(n, 0);
  final hasEle = track.hasElevation;
  final segmentStarts = track.segmentStarts.toSet();

  for (var i = 1; i < n; i++) {
    // Между сегментами записи может быть произвольный скачок координат
    // (пауза, переезд, склейка файлов). Это не пройденный путь: длину
    // считаем только внутри сегментов, иначе она раздувается на величину
    // скачка.
    if (segmentStarts.contains(i)) {
      cum2[i] = cum2[i - 1];
      cum3[i] = cum3[i - 1];
      continue;
    }
    final ds2 = haversineMeters(
      track.lats[i - 1],
      track.lons[i - 1],
      track.lats[i],
      track.lons[i],
    );
    cum2[i] = cum2[i - 1] + ds2;

    var dEle = hasEle ? track.eles[i] - track.eles[i - 1] : 0.0;
    if (ds2 > 0 && dEle.abs() / ds2 > 1.0) {
      dEle = dEle.sign * ds2;
    }
    final ds3 = math.sqrt(ds2 * ds2 + dEle * dEle);
    cum3[i] = cum3[i - 1] + ds3;
  }

  return TrackMetrics(track: track, cumDist2d: cum2, cumDist3d: cum3);
}

/// Считает статистику сегментов по границам в метрах 2D-пути.
///
/// `boundaries` — неубывающие границы: `[0, b1, ..., bN]`. Интервалы,
/// пересекающие границу, делятся пропорционально.
///
/// Один проход по точкам трека: каждый интервал раскладывается по сегментам,
/// которые он пересекает. Раньше для каждого сегмента трек проходился заново,
/// то есть сложность была `O(точек × сегментов)`; теперь — `O(точек)`.
List<SegmentStats> computeSegments(
  TrackMetrics metrics,
  List<double> boundaries,
) {
  final count = boundaries.length - 1;
  if (count <= 0) return const [];

  final track = metrics.track;
  final cum = metrics.cumDist2d;
  final lengths = List<double>.generate(
    count,
    (s) => math.max(0.0, boundaries[s + 1] - boundaries[s]),
  );
  final ascent = List<double>.filled(count, 0);
  final descent = List<double>.filled(count, 0);
  final covered = List<double>.filled(count, 0);
  final moving = List<double>.filled(count, 0);

  final canMeasure = track.hasElevation && track.length >= 2;
  if (canMeasure) {
    // Сегмент, с которого начинается текущий интервал. Границы неубывающие,
    // поэтому указатель двигается только вперёд.
    var first = 0;
    for (var i = 1; i < track.length; i++) {
      final a = cum[i - 1];
      final b = cum[i];
      if (b <= a) continue;

      while (first < count && boundaries[first + 1] <= a) {
        first++;
      }

      final pointRise = track.eles[i] - track.eles[i - 1];
      for (var s = first; s < count && boundaries[s] < b; s++) {
        final overlap =
            math.min(b, boundaries[s + 1]) - math.max(a, boundaries[s]);
        if (overlap <= 0) continue;

        final share = overlap / (b - a);
        final dEle = pointRise * share;
        if (dEle > 0) ascent[s] += dEle;
        if (dEle < 0) descent[s] -= dEle;

        covered[s] += overlap;
        if (overlap < minIntervalMeters) {
          moving[s] += overlap; // короткий кусок считаем плоским
          continue;
        }
        final grade = dEle / overlap;
        final ds3 = math.sqrt(overlap * overlap + dEle * dEle);
        moving[s] += ds3 * gapFactor(grade);
      }
    }
  }

  return [
    for (var s = 0; s < count; s++)
      lengths[s] <= 0 ||
              !canMeasure ||
              // Трек не покрывает сегмент полностью (колонка за пределами
              // трека): по §5.1 фактор 1, а не усреднённый по части.
              covered[s] < lengths[s] * 0.99
          ? SegmentStats(
              lengthM: lengths[s],
              ascentM: ascent[s],
              descentM: descent[s],
              gapFactor: 1.0,
            )
          : SegmentStats(
              lengthM: lengths[s],
              ascentM: ascent[s],
              descentM: descent[s],
              gapFactor: moving[s] / lengths[s],
            ),
  ];
}
