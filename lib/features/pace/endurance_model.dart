/// Прототип усталостной модели с «очками выносливости».
///
/// Идея: у атлета есть конечный запас очков. Преодоление дистанции,
/// препятствий, снега, жары и уклона тратит очки; чем меньше остаток, тем
/// сильнее падение темпа. Отдых частично восстанавливает запас. Модель пока
/// не подключена к расчёту плана — это чистый слой для анализа и подбора
/// параметров по личным трекам.
library;

import 'dart:math' as math;

import 'calibration.dart';
import 'environment_data.dart';

/// Вход одного сегмента маршрута для симуляции выносливости.
class EnduranceSegment {
  const EnduranceSegment({
    required this.distanceM,
    this.gapFactor = 1.0,
    this.surfaceFactor = 1.0,
    this.snowFactor = 1.0,
    this.heatFactor = 1.0,
    this.restBeforeSec = 0,
  });

  factory EnduranceSegment.fromCalibration(CalibrationSegment segment) {
    return EnduranceSegment(
      distanceM: segment.distanceM,
      gapFactor: segment.gapFactor,
      surfaceFactor: segment.surfaceFactor,
      snowFactor: segment.snowFactor,
      heatFactor: segment.heatFactor,
      restBeforeSec: segment.restBeforeSec,
    );
  }

  final double distanceM;
  final double gapFactor;
  final double surfaceFactor;
  final double snowFactor;
  final double heatFactor;
  final double restBeforeSec;
}

/// Параметры усталостной модели.
///
/// Стартовые значения предварительно оценены по коллекции личных треков
/// (17 тренировочных кругов и 14 соревнований User0 с покрытием OSM и
/// погодой NASA POWER; LOO-RMSE тренировок ≈ 2.5 %, соревнований ≈ 7.9 %).
/// Веса покрытия, снега и жары определены неустойчиво и требуют проверки
/// на большем числе разнообразных трасс; восстановление на отдыхе пока не
/// калибровано.
class EnduranceParameters {
  const EnduranceParameters({
    this.capacity = 100.0,
    this.baseCostPerKm = 2.24,
    this.surfaceCostPerKm = 7.8,
    this.snowCostPerKm = 7.6,
    this.heatCostPerKm = 0.25,
    this.gradeCostPerKm = 16.7,
    this.fatigueDepth = 0.29,
    this.fatiguePower = 1.9,
    this.recoveryPerHour = 0.25,
  });

  /// Запас очков выносливости на старте.
  final double capacity;

  /// Базовый расход очков на километр ровного сухого асфальта.
  final double baseCostPerKm;

  /// Дополнительный расход на единицу превышения surfaceFactor над 1.
  final double surfaceCostPerKm;

  /// Дополнительный расход на единицу превышения snowFactor над 1.
  final double snowCostPerKm;

  /// Дополнительный расход на единицу превышения heatFactor над 1.
  final double heatCostPerKm;

  /// Дополнительный расход на единицу превышения gapFactor над 1.
  final double gradeCostPerKm;

  /// Насколько замедляется темп при полном истощении запаса (доля).
  final double fatigueDepth;

  /// Степень нелинейности кривой усталости.
  final double fatiguePower;

  /// Доля недостающих очков, восстанавливаемая за час отдыха.
  final double recoveryPerHour;
}

/// Состояние после очередного сегмента.
class EndurancePoint {
  const EndurancePoint({
    required this.segment,
    required this.remaining,
    required this.fatigueMultiplier,
    required this.predictedPaceSecPerKm,
    required this.elapsedMovingSec,
  });

  final EnduranceSegment segment;
  final double remaining;
  final double fatigueMultiplier;
  final double predictedPaceSecPerKm;
  final double elapsedMovingSec;
}

/// Прогоняет маршрут через модель очков выносливости.
List<EndurancePoint> simulateEndurance({
  required List<EnduranceSegment> segments,
  required double freshPaceSecPerKm,
  EnduranceParameters parameters = const EnduranceParameters(),
}) {
  if (!(freshPaceSecPerKm > 0) || segments.isEmpty) return const [];
  final capacity = math.max(0.001, parameters.capacity);
  var remaining = capacity;
  var elapsed = 0.0;
  final result = <EndurancePoint>[];

  for (final segment in segments) {
    final distanceKm = math.max(0.0, segment.distanceM) / 1000.0;
    if (distanceKm <= 0) continue;

    if (segment.restBeforeSec > 0 && parameters.recoveryPerHour > 0) {
      final hours = segment.restBeforeSec / 3600.0;
      final recovered =
          parameters.recoveryPerHour * hours * (capacity - remaining);
      remaining = (remaining + recovered).clamp(0.0, capacity);
    }

    final costPerKm = enduranceCostPerKm(
      surfaceFactor: segment.surfaceFactor,
      snowFactor: segment.snowFactor,
      heatFactor: segment.heatFactor,
      gapFactor: segment.gapFactor,
      parameters: parameters,
    );
    final cost = costPerKm * distanceKm;
    // Темп отрезка соответствует середине отрезка: половина расхода ещё
    // впереди. После отрезка остаток уже полный, чтобы состояние не
    // отставало от пройденной дистанции.
    final midpointRemaining = math.max(0.0, remaining - cost / 2);
    remaining = math.max(0.0, remaining - cost);

    final depleted = ((capacity - midpointRemaining) / capacity).clamp(
      0.0,
      1.0,
    );
    final fatigueMultiplier =
        1 +
        parameters.fatigueDepth *
            math.pow(depleted, math.max(0.01, parameters.fatiguePower));
    final conditionFactor =
        segment.gapFactor *
        segment.surfaceFactor *
        segment.snowFactor *
        segment.heatFactor;
    final pace = freshPaceSecPerKm * conditionFactor * fatigueMultiplier;
    final segmentSec = pace * distanceKm;
    elapsed += segmentSec;
    result.add(
      EndurancePoint(
        segment: segment,
        remaining: remaining,
        fatigueMultiplier: fatigueMultiplier,
        predictedPaceSecPerKm: pace,
        elapsedMovingSec: elapsed,
      ),
    );
  }
  return result;
}

/// Стоимость одного километра по множителям условий, очков/км.
double enduranceCostPerKm({
  double surfaceFactor = 1.0,
  double snowFactor = 1.0,
  double heatFactor = 1.0,
  double gapFactor = 1.0,
  EnduranceParameters parameters = const EnduranceParameters(),
}) {
  return parameters.baseCostPerKm +
      math.max(0.0, surfaceFactor - 1.0) * parameters.surfaceCostPerKm +
      math.max(0.0, snowFactor - 1.0) * parameters.snowCostPerKm +
      math.max(0.0, heatFactor - 1.0) * parameters.heatCostPerKm +
      math.max(0.0, gapFactor - 1.0) * parameters.gradeCostPerKm;
}

/// Средний множитель усталости по сегментам, взвешенный по дистанции.
///
/// Нужен, чтобы привести средний нормализованный темп трека к «свежему»
/// темпу: `fresh = flatPace / averageFatigueMultiplier`.
double averageFatigueMultiplier({
  required List<EnduranceSegment> segments,
  EnduranceParameters parameters = const EnduranceParameters(),
}) {
  if (segments.isEmpty) return 1.0;
  final points = simulateEndurance(
    segments: segments,
    freshPaceSecPerKm: 1.0,
    parameters: parameters,
  );
  var weighted = 0.0;
  var distance = 0.0;
  for (final point in points) {
    final km = point.segment.distanceM / 1000.0;
    if (!(km > 0) || !point.fatigueMultiplier.isFinite) continue;
    weighted += point.fatigueMultiplier * km;
    distance += km;
  }
  return distance > 0 ? weighted / distance : 1.0;
}

/// Множители усталости по сегментам при заданной стоимости километра.
///
/// Стоимость [costPerKm] общая для сегментов (у цели известны только
/// средние доли покрытия и GAP). [restBeforeSec] — отдых перед сегментом
/// `i`; `i`-й элемент результата — множитель темпа на этом сегменте
/// (середина расхода, как в [simulateEndurance]). Длина результата совпадает
/// с `distancesKm`; для нулевого сегмента множитель `1`.
List<double> fatigueMultipliersBySegments({
  required List<double> distancesKm,
  required double costPerKm,
  List<double> restBeforeSec = const <double>[],
  EnduranceParameters parameters = const EnduranceParameters(),
}) {
  final count = distancesKm.length;
  if (count == 0) return const <double>[];
  final result = List<double>.filled(count, 1.0);
  if (!costPerKm.isFinite || costPerKm <= 0) return result;
  final capacity = math.max(0.001, parameters.capacity);
  final power = math.max(0.01, parameters.fatiguePower);
  var remaining = capacity;
  for (var i = 0; i < count; i++) {
    final rest = i < restBeforeSec.length ? restBeforeSec[i] : 0.0;
    if (rest.isFinite && rest > 0 && parameters.recoveryPerHour > 0) {
      final hours = rest / 3600.0;
      final recovered =
          parameters.recoveryPerHour * hours * (capacity - remaining);
      remaining = (remaining + recovered).clamp(0.0, capacity);
    }
    final distanceKm = distancesKm[i];
    if (!distanceKm.isFinite || distanceKm <= 0) continue;
    final cost = costPerKm * distanceKm;
    final midpointRemaining = math.max(0.0, remaining - cost / 2);
    remaining = math.max(0.0, remaining - cost);
    final depleted = ((capacity - midpointRemaining) / capacity).clamp(
      0.0,
      1.0,
    );
    result[i] =
        1 + parameters.fatigueDepth * math.pow(depleted, power).toDouble();
  }
  return result;
}

/// Ходовое время сегментов плана по свежему темпу и стоимости км.
///
/// Возвращает время каждого сегмента с учётом GAP, окружения и усталости
/// (отдых перед сегментом берётся из [restBeforeSec]) и средний плоский
/// темп маршрута: `fresh × средний по дистанции множитель усталости`.
/// `null` — нет корректных сегментов или темпа.
({List<double> movingSec, double averageFlatPaceSecPerKm})?
enduranceMovingForPlan({
  required double freshPaceSecPerKm,
  required double costPerKm,
  required List<double> distancesKm,
  required List<double> gapFactors,
  required List<double> environmentFactors,
  List<double> restBeforeSec = const <double>[],
  EnduranceParameters parameters = const EnduranceParameters(),
}) {
  if (!freshPaceSecPerKm.isFinite ||
      freshPaceSecPerKm <= 0 ||
      !costPerKm.isFinite ||
      costPerKm <= 0) {
    return null;
  }
  final count = distancesKm.length;
  if (count == 0 ||
      gapFactors.length != count ||
      environmentFactors.length != count) {
    return null;
  }
  final multipliers = fatigueMultipliersBySegments(
    distancesKm: distancesKm,
    costPerKm: costPerKm,
    restBeforeSec: restBeforeSec,
    parameters: parameters,
  );
  final moving = <double>[];
  var weighted = 0.0;
  var distance = 0.0;
  for (var i = 0; i < count; i++) {
    final km = distancesKm[i];
    if (!km.isFinite || km <= 0) {
      moving.add(0);
      continue;
    }
    final gap = gapFactors[i].isFinite && gapFactors[i] > 0
        ? gapFactors[i]
        : 1.0;
    final environment =
        environmentFactors[i].isFinite && environmentFactors[i] > 0
        ? environmentFactors[i]
        : 1.0;
    final multiplier = multipliers[i];
    moving.add(km * freshPaceSecPerKm * gap * environment * multiplier);
    weighted += km * multiplier;
    distance += km;
  }
  if (!(distance > 0) || !(weighted > 0)) return null;
  return (
    movingSec: moving,
    averageFlatPaceSecPerKm: freshPaceSecPerKm * weighted / distance,
  );
}

/// Средний множитель усталости на однородном отрезке без смены условий.
///
/// Используется для цели, когда известны только дистанция, доли покрытия и
/// сумма GAP, а поучасткового профиля нет. Интеграл берётся точно:
/// при неполном истощении `1 + depth · u^p / (p + 1)`, после полного
/// насыщения множитель остаётся `1 + depth`.
double averageFatigueMultiplierForUniformDistance({
  required double distanceKm,
  required double costPerKm,
  EnduranceParameters parameters = const EnduranceParameters(),
}) {
  if (!(distanceKm > 0) || !(costPerKm > 0) || !(parameters.capacity > 0)) {
    return 1.0;
  }
  final power = math.max(0.01, parameters.fatiguePower);
  final fullKm = parameters.capacity / costPerKm;
  if (distanceKm <= fullKm) {
    final depleted = distanceKm / fullKm;
    return 1 +
        parameters.fatigueDepth *
            math.pow(depleted, power).toDouble() /
            (power + 1);
  }
  final fraction = fullKm / distanceKm;
  return 1 +
      parameters.fatigueDepth * (fraction / (power + 1) + (1 - fraction));
}

/// Суммарное предсказанное ходовое время по сегментам, сек.
double enduranceMovingSec({
  required List<EnduranceSegment> segments,
  required double freshPaceSecPerKm,
  EnduranceParameters parameters = const EnduranceParameters(),
}) {
  final points = simulateEndurance(
    segments: segments,
    freshPaceSecPerKm: freshPaceSecPerKm,
    parameters: parameters,
  );
  return points.isEmpty ? 0 : points.last.elapsedMovingSec;
}

/// Точка усталостной кривой: отрезок трека и нормированный темп на нём.
class FatigueCurvePoint {
  const FatigueCurvePoint({
    required this.startM,
    required this.endM,
    required this.distanceM,
    required this.normalizedSec,
    required this.normalizedPaceSecPerKm,
    required this.changeFromStartPct,
  });

  /// Накопленная ходовая дистанция от начала трека, м.
  final double startM;
  final double endM;
  final double distanceM;
  final double normalizedSec;

  /// Темп после поправки на GAP, обувь, покрытие, снег, влагу и жару.
  final double normalizedPaceSecPerKm;

  /// Относительное изменение темпа к первому отрезку, %. Рост — замедление.
  final double changeFromStartPct;

  double get distanceKm => distanceM / 1000;
}

/// Строит усталостную кривую трека по равным отрезкам дистанции.
///
/// Сегменты уже нормализованы по условиям, поэтому рост темпа от первого
/// отрезка к последующим — эмпирическая кривая усталости конкретного трека.
/// Сегмент может разрезаться на границе отрезка; темп внутри сегмента
/// считается постоянным. [chunkKm] разумно держать в диапазоне 3–5 км.
List<FatigueCurvePoint> buildFatigueCurve(
  List<CalibrationSegment> segments, {
  double chunkKm = 4.0,
}) {
  if (chunkKm <= 0 || segments.isEmpty) return const [];
  final chunkM = chunkKm * 1000;
  final result = <FatigueCurvePoint>[];
  var chunkStartM = 0.0;
  var chunkDistM = 0.0;
  var chunkNormSec = 0.0;

  void flush() {
    if (chunkDistM <= 0 || chunkNormSec <= 0) {
      chunkDistM = 0;
      chunkNormSec = 0;
      return;
    }
    final pace = chunkNormSec / (chunkDistM / 1000);
    final basePace = result.isEmpty
        ? pace
        : result.first.normalizedPaceSecPerKm;
    result.add(
      FatigueCurvePoint(
        startM: chunkStartM,
        endM: chunkStartM + chunkDistM,
        distanceM: chunkDistM,
        normalizedSec: chunkNormSec,
        normalizedPaceSecPerKm: pace,
        changeFromStartPct: basePace > 0 ? (pace / basePace - 1) * 100 : 0,
      ),
    );
    chunkStartM += chunkDistM;
    chunkDistM = 0;
    chunkNormSec = 0;
  }

  for (final segment in segments) {
    var remainingM = segment.distanceM;
    var remainingNormSec = segment.normalizedSec;
    if (remainingM <= 0 || remainingNormSec <= 0) continue;
    while (remainingM > 1e-6) {
      final spaceM = chunkM - chunkDistM;
      final takeM = math.min(remainingM, spaceM);
      final takeNormSec = remainingNormSec * (takeM / remainingM);
      chunkDistM += takeM;
      chunkNormSec += takeNormSec;
      remainingM -= takeM;
      remainingNormSec -= takeNormSec;
      if (chunkM - chunkDistM <= 1e-6) flush();
    }
  }
  flush();
  return result;
}

/// Сводка по однородным условиям: сколько километров и каким темпом
/// пройдено на каждом сочетании покрытия, влажности и глубины снега.
class ConditionPacePoint {
  const ConditionPacePoint({
    required this.surface,
    required this.wetness,
    required this.snowDepthM,
    required this.distanceM,
    required this.normalizedSec,
    required this.share,
    required this.normalizedPaceSecPerKm,
  });

  final SurfaceType surface;
  final Wetness wetness;

  /// Средневзвешенная эффективная глубина снега, м.
  final double snowDepthM;
  final double distanceM;
  final double normalizedSec;
  final double share;
  final double normalizedPaceSecPerKm;

  double get distanceKm => distanceM / 1000;
}

/// Группирует сегменты по покрытию, влажности и глубине снега (шаг 10 см).
///
/// Темп здесь уже очищен от условий, поэтому различия между группами — это
/// сочетание рельефа, техники, усилия и накопленной усталости; такую сводку
/// нельзя интерпретировать как чистый коэффициент покрытия.
List<ConditionPacePoint> buildConditionPaceBreakdown(
  List<CalibrationSegment> segments,
) {
  final accum = <String, _ConditionAccumulator>{};
  var totalM = 0.0;
  for (final segment in segments) {
    if (segment.distanceM <= 0 || segment.normalizedSec <= 0) continue;
    final key = _conditionKey(
      segment.surface,
      segment.wetness,
      segment.effectiveSnowDepthM,
    );
    final acc = accum.putIfAbsent(
      key,
      () => _ConditionAccumulator(
        surface: segment.surface,
        wetness: segment.wetness,
      ),
    );
    acc.add(segment);
    totalM += segment.distanceM;
  }
  if (totalM <= 0) return const [];
  final result = [
    for (final acc in accum.values)
      if (acc.distanceM > 0 && acc.normalizedSec > 0)
        ConditionPacePoint(
          surface: acc.surface,
          wetness: acc.wetness,
          snowDepthM: acc.snowDepthWeighted / acc.distanceM,
          distanceM: acc.distanceM,
          normalizedSec: acc.normalizedSec,
          share: acc.distanceM / totalM,
          normalizedPaceSecPerKm: acc.normalizedSec / (acc.distanceM / 1000),
        ),
  ];
  result.sort((a, b) => b.distanceM.compareTo(a.distanceM));
  return result;
}

class _ConditionAccumulator {
  _ConditionAccumulator({required this.surface, required this.wetness});

  final SurfaceType surface;
  final Wetness wetness;
  double distanceM = 0;
  double normalizedSec = 0;
  double snowDepthWeighted = 0;

  void add(CalibrationSegment segment) {
    distanceM += segment.distanceM;
    normalizedSec += segment.normalizedSec;
    snowDepthWeighted += segment.effectiveSnowDepthM * segment.distanceM;
  }
}

String _conditionKey(SurfaceType surface, Wetness wetness, double snowDepthM) {
  final snowBucket = snowDepthM >= 0.02
      ? (snowDepthM * 10).round().clamp(0, 20)
      : 0;
  return '${surface.name}|${wetness.name}|$snowBucket';
}
