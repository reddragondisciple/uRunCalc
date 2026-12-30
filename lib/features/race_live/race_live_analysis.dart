/// Пост-финишный разбор: план против факта, усталость, стоянки, бэктест
/// личной модели и личная история.
///
/// Чистая логика без Flutter: экран итогов только показывает результаты.
library;

import 'dart:math' as math;

import '../../core/time_math.dart' show parseDecimal;
import '../pace/calibration.dart';
import '../pace/endurance_model.dart';
import '../pace/factor_profile.dart';
import '../pace/pace_calculations.dart';
import '../pace/pace_prediction.dart';
import '../pace/reference_tracks.dart';
import 'race_live_track_record.dart';

/// Контрольная точка плана Pace/Ultra.
class RaceLivePlanPoint {
  const RaceLivePlanPoint({
    required this.km,
    this.planSeconds,
    this.limitSeconds,
  });

  final double km;
  final int? planSeconds;
  final int? limitSeconds;
}

/// План выбранной дистанции для сравнения с фактическим треком.
class RaceLivePlanReference {
  const RaceLivePlanReference({required this.points});

  final List<RaceLivePlanPoint> points;

  bool get isEmpty => points.isEmpty;
}

/// Собирает план из строк таблицы Pace/Ultra.
///
/// Время в таблице хранится как время суток по колонкам; длительность
/// получается тем же `elapsedByColumn`, что и в таблице.
RaceLivePlanReference? buildRaceLivePlanReference({
  required List<String> planTimes,
  required List<String> limitTimes,
  required List<String> distances,
  required int columns,
}) {
  if (columns <= 1) return null;
  final plan = PaceTableCalculator.elapsedByColumn(planTimes, columns: columns);
  final limit = PaceTableCalculator.elapsedByColumn(
    limitTimes,
    columns: columns,
  );
  final points = <RaceLivePlanPoint>[];
  for (var index = 1; index < columns; index++) {
    final km = index < distances.length ? parseDecimal(distances[index]) : null;
    if (km == null || !km.isFinite || km <= 0) continue;
    final planMinutes = index < plan.length ? plan[index] : null;
    final limitMinutes = index < limit.length ? limit[index] : null;
    final planSeconds = planMinutes == null ? null : planMinutes * 60;
    final limitSeconds = limitMinutes == null ? null : limitMinutes * 60;
    if (planSeconds == null && limitSeconds == null) continue;
    points.add(
      RaceLivePlanPoint(
        km: km,
        planSeconds: planSeconds,
        limitSeconds: limitSeconds,
      ),
    );
  }
  if (points.isEmpty) return null;
  points.sort((a, b) => a.km.compareTo(b.km));
  return RaceLivePlanReference(points: points);
}

/// Одна строка сравнения плана и факта.
class RaceLivePlanRow {
  const RaceLivePlanRow({
    required this.km,
    required this.actualSeconds,
    this.planSeconds,
    this.limitSeconds,
  });

  final double km;
  final int actualSeconds;
  final int? planSeconds;
  final int? limitSeconds;

  int? get deltaPlanSeconds =>
      planSeconds == null ? null : actualSeconds - planSeconds!;
  int? get deltaLimitSeconds =>
      limitSeconds == null ? null : actualSeconds - limitSeconds!;
}

class RaceLivePlanComparison {
  const RaceLivePlanComparison({required this.rows});

  final List<RaceLivePlanRow> rows;

  bool get isEmpty => rows.isEmpty;
  bool get hasPlan => rows.any((row) => row.planSeconds != null);
  bool get hasLimit => rows.any((row) => row.limitSeconds != null);
}

/// Одна стоянка из сегментов трека.
class RaceLiveStop {
  const RaceLiveStop({required this.km, required this.seconds});

  final double km;
  final int seconds;
}

/// Километровый сплит по фактическому времени (включая стоянки).
class RaceLiveKmSplit {
  const RaceLiveKmSplit({
    required this.km,
    required this.elapsedSeconds,
    required this.paceSeconds,
  });

  final int km;
  final int elapsedSeconds;
  final int paceSeconds;
}

/// Результат бэктеста личной модели на фактической трассе.
class RaceLivePersonalBacktest {
  const RaceLivePersonalBacktest({
    required this.predictedFlatPaceSecPerKm,
    required this.actualFlatPaceSecPerKm,
    required this.flatErrorPct,
    required this.predictedFinishSeconds,
    required this.actualFinishSeconds,
    required this.finishErrorSeconds,
    required this.modelKind,
    required this.usedTracks,
    required this.looError,
  });

  final double predictedFlatPaceSecPerKm;
  final double actualFlatPaceSecPerKm;
  final double flatErrorPct;
  final int predictedFinishSeconds;
  final int? actualFinishSeconds;
  final int? finishErrorSeconds;
  final ReferenceModelKind modelKind;
  final int usedTracks;
  final double looError;

  double? get finishErrorPct {
    final actual = actualFinishSeconds;
    if (actual == null || actual <= 0) return null;
    return (predictedFinishSeconds - actual) / actual * 100;
  }
}

/// Личная история по сохранённым гонкам на этой дистанции.
class RaceLiveHistorySummary {
  const RaceLiveHistorySummary({
    required this.previousFinishes,
    required this.previousBestSeconds,
    required this.isPersonalBest,
    required this.deltaToPreviousBestSeconds,
  });

  final int previousFinishes;
  final int? previousBestSeconds;
  final bool isPersonalBest;
  final int? deltaToPreviousBestSeconds;
}

RaceLiveHistorySummary buildRaceLiveHistorySummary({
  required List<RaceLiveTrackRecord> records,
  required String currentTrackId,
  required String distanceName,
  int? currentChipSeconds,
}) {
  var previousFinishes = 0;
  int? best;
  for (final record in records) {
    if (record.trackId == currentTrackId) continue;
    if (record.distanceName != distanceName) continue;
    if (record.status != 'finish' || record.chipSeconds == null) continue;
    previousFinishes++;
    if (best == null || record.chipSeconds! < best) {
      best = record.chipSeconds;
    }
  }
  final delta = currentChipSeconds != null && best != null
      ? currentChipSeconds - best
      : null;
  final isBest =
      currentChipSeconds != null && (best == null || currentChipSeconds < best);
  return RaceLiveHistorySummary(
    previousFinishes: previousFinishes,
    previousBestSeconds: best,
    isPersonalBest: currentChipSeconds != null && isBest,
    deltaToPreviousBestSeconds: delta,
  );
}

/// Разобранный анализ трека для экрана итогов.
class RaceLiveTrackAnalysis {
  const RaceLiveTrackAnalysis({
    required this.track,
    required this.fatigueCurve,
    required this.stops,
    required this.totalStopSeconds,
    required this.movingSeconds,
    required this.elapsedSeconds,
    required this.kmSplits,
    required this.fastestKm,
    required this.slowestKm,
    required this.firstHalfSeconds,
    required this.secondHalfSeconds,
    required this.fadePct,
    required this.planComparison,
    this.hrMax,
    this.hrDriftPct,
  });

  final CalibrationTrack track;
  final List<FatigueCurvePoint> fatigueCurve;
  final List<RaceLiveStop> stops;
  final int totalStopSeconds;
  final int movingSeconds;
  final int elapsedSeconds;
  final List<RaceLiveKmSplit> kmSplits;
  final RaceLiveKmSplit? fastestKm;
  final RaceLiveKmSplit? slowestKm;
  final int? firstHalfSeconds;
  final int? secondHalfSeconds;
  final double? fadePct;
  final RaceLivePlanComparison planComparison;
  final int? hrMax;
  final double? hrDriftPct;

  int? get longestStopSeconds {
    if (stops.isEmpty) return null;
    return stops.map((stop) => stop.seconds).reduce(math.max);
  }
}

/// Строит анализ по сохранённому треку (сегменты уже в сводке).
RaceLiveTrackAnalysis buildRaceLiveTrackAnalysis({
  required CalibrationTrack track,
  RaceLivePlanReference? plan,
  RaceLiveTrackRecord? record,
}) {
  final segments = track.segments;
  final stops = <RaceLiveStop>[];
  var totalStop = 0;
  var moving = 0.0;
  for (final segment in segments) {
    if (segment.restBeforeSec > 0) {
      final seconds = segment.restBeforeSec.round();
      if (seconds > 0) {
        stops.add(RaceLiveStop(km: segment.startM / 1000, seconds: seconds));
        totalStop += seconds;
      }
    }
    moving += segment.movingSec;
  }
  stops.sort((a, b) => a.km.compareTo(b.km));
  final legacyMoving = moving.round();
  final legacyElapsed = legacyMoving + totalStop;
  late final int movingSeconds;
  late final int elapsedSeconds;
  late final int totalStopSeconds;
  final fullElapsed = track.elapsedSec;
  if (fullElapsed != null && fullElapsed > 0) {
    // Новые треки хранят полное время от первой до последней точки.
    // Всё, что не распознано как движение, считаем стоянками и отдыхом:
    // ходовое + стоянки = полное время трека.
    elapsedSeconds = fullElapsed.round();
    final storedMoving = track.movingSec;
    movingSeconds = math.min(
      elapsedSeconds,
      storedMoving != null && storedMoving > 0
          ? storedMoving.round()
          : legacyMoving,
    );
    totalStopSeconds = math.max(0, elapsedSeconds - movingSeconds);
  } else {
    // Старые сводки: прежний расчёт по сегментам.
    movingSeconds = legacyMoving;
    totalStopSeconds = totalStop;
    elapsedSeconds = legacyElapsed;
  }

  final totalMeters = _trackMeters(segments);
  final kmSplits = <RaceLiveKmSplit>[];
  if (totalMeters > 0) {
    var previous = 0;
    final wholeKm = (totalMeters / 1000).floor();
    for (var km = 1; km <= wholeKm; km++) {
      final elapsed = _elapsedSecondsAt(segments, km * 1000.0);
      if (elapsed == null) break;
      final seconds = elapsed.round();
      kmSplits.add(
        RaceLiveKmSplit(
          km: km,
          elapsedSeconds: seconds,
          paceSeconds: math.max(0, seconds - previous),
        ),
      );
      previous = seconds;
    }
  }
  RaceLiveKmSplit? fastest;
  RaceLiveKmSplit? slowest;
  for (final split in kmSplits) {
    if (split.paceSeconds <= 0) continue;
    if (fastest == null || split.paceSeconds < fastest.paceSeconds) {
      fastest = split;
    }
    if (slowest == null || split.paceSeconds > slowest.paceSeconds) {
      slowest = split;
    }
  }

  int? firstHalf;
  int? secondHalf;
  double? fade;
  if (totalMeters > 0) {
    final total = _elapsedSecondsAt(segments, totalMeters, allowEnd: true);
    final first = _elapsedSecondsAt(segments, totalMeters / 2);
    if (total != null && first != null) {
      firstHalf = first.round();
      secondHalf = (total - first).round();
      if (first > 0) {
        fade = ((secondHalf / first) - 1) * 100;
      }
    }
  }

  final planComparison = _comparePlan(segments, plan);
  return RaceLiveTrackAnalysis(
    track: track,
    fatigueCurve: buildFatigueCurve(segments, chunkKm: 4.0),
    stops: stops,
    totalStopSeconds: totalStopSeconds,
    movingSeconds: movingSeconds,
    elapsedSeconds: elapsedSeconds,
    kmSplits: kmSplits,
    fastestKm: fastest,
    slowestKm: slowest,
    firstHalfSeconds: firstHalf,
    secondHalfSeconds: secondHalf,
    fadePct: fade,
    planComparison: planComparison,
    hrMax: record?.hrMax,
    hrDriftPct: record?.hrDriftPct,
  );
}

RaceLivePlanComparison _comparePlan(
  List<CalibrationSegment> segments,
  RaceLivePlanReference? plan,
) {
  if (plan == null || plan.isEmpty || segments.isEmpty) {
    return const RaceLivePlanComparison(rows: []);
  }
  final totalMeters = _trackMeters(segments);
  final totalSeconds = _elapsedSecondsAt(segments, totalMeters, allowEnd: true);
  if (totalSeconds == null) return const RaceLivePlanComparison(rows: []);
  final rows = <RaceLivePlanRow>[];
  for (final point in plan.points) {
    final meters = point.km * 1000;
    final actual = _elapsedSecondsAt(segments, meters);
    final seconds = actual?.round();
    if (seconds == null) continue;
    rows.add(
      RaceLivePlanRow(
        km: point.km,
        actualSeconds: seconds,
        planSeconds: point.planSeconds,
        limitSeconds: point.limitSeconds,
      ),
    );
  }
  return RaceLivePlanComparison(rows: rows);
}

double _trackMeters(List<CalibrationSegment> segments) {
  var maxEnd = 0.0;
  for (final segment in segments) {
    final end = segment.endM > segment.startM
        ? segment.endM
        : segment.startM + segment.distanceM;
    if (end > maxEnd) maxEnd = end;
  }
  return maxEnd;
}

/// Время от старта трека до [meters] по сегментам. Стоянка перед сегментом
/// уже входит во время следующей точки; на финише допускается небольшое
/// расхождение GPS с планом.
double? _elapsedSecondsAt(
  List<CalibrationSegment> segments,
  double meters, {
  bool allowEnd = false,
}) {
  if (segments.isEmpty) return null;
  final totalMeters = _trackMeters(segments);
  if (meters <= 0) return 0;
  if (meters > totalMeters) {
    if (!allowEnd &&
        meters - totalMeters > math.max(1000.0, totalMeters * 0.02)) {
      return null;
    }
    return _totalElapsed(segments);
  }
  var elapsed = 0.0;
  for (final segment in segments) {
    final start = segment.startM;
    final end = segment.endM > start ? segment.endM : start + segment.distanceM;
    if (meters <= start) return elapsed;
    final timeAtStart = elapsed + segment.restBeforeSec;
    if (meters <= end) {
      final fraction = segment.distanceM > 0
          ? ((meters - start) / segment.distanceM).clamp(0.0, 1.0)
          : 1.0;
      return timeAtStart + segment.movingSec * fraction;
    }
    elapsed += segment.restBeforeSec + segment.movingSec;
  }
  return elapsed;
}

double _totalElapsed(List<CalibrationSegment> segments) {
  var elapsed = 0.0;
  for (final segment in segments) {
    elapsed += segment.restBeforeSec + segment.movingSec;
  }
  return elapsed;
}

/// Бэктест личной модели: обучение на библиотеке без текущей гонки.
RaceLivePersonalBacktest? buildRaceLivePersonalBacktest({
  required List<CalibrationTrack> library,
  required CalibrationTrack current,
  required FactorProfile profile,
  required PersonalModelSelection selection,
  int? actualChipSeconds,
}) {
  final otherTracks = [
    for (final track in library)
      if (track.id != current.id) track,
  ];
  final samples = referenceSamplesFromTracks(otherTracks, profile);
  if (samples.isEmpty) return null;

  final segments = current.segments;
  var gapKm = 0.0;
  for (final segment in segments) {
    gapKm += segment.distanceM / 1000 * segment.gapFactor;
  }
  final target = ReferenceTarget(
    distanceKm: current.movingKm,
    ascentM: current.modelAscentM ?? current.ascentM,
    maxEleM: current.maxEleM,
    surfaceShares: current.surfaceShares,
    gapKm: segments.isEmpty ? null : gapKm,
    startLat: current.startLat,
    startLon: current.startLon,
    finishLat: current.finishLat,
    finishLon: current.finishLon,
    routeSegments: [
      for (final segment in segments)
        ReferenceTargetSegment(
          distanceKm: segment.distanceM / 1000,
          restBeforeSec: segment.restBeforeSec,
        ),
    ],
  );
  final result = fitReferenceModel(
    samples: samples,
    target: target,
    profile: profile,
    selection: selection,
    now: current.createdAt,
  );
  if (result == null) return null;
  final predictedFlat = result.prediction.flatPaceSecPerKm;
  final actualFlat = asphaltEquivalentFlatPace(current, profile);
  if (!(predictedFlat > 0) || !(actualFlat > 0) || !predictedFlat.isFinite) {
    return null;
  }
  var stops = 0.0;
  for (final segment in segments) {
    stops += segment.restBeforeSec;
  }
  final actualMoving = current.movingSec ?? actualFlat * current.movingKm;
  final predictedMoving = actualMoving * predictedFlat / actualFlat;
  final predictedFinish = (predictedMoving + stops).round();
  final actualFinish =
      actualChipSeconds ??
      (current.movingSec != null ? (actualMoving + stops).round() : null);
  return RaceLivePersonalBacktest(
    predictedFlatPaceSecPerKm: predictedFlat,
    actualFlatPaceSecPerKm: actualFlat,
    flatErrorPct: (predictedFlat / actualFlat - 1) * 100,
    predictedFinishSeconds: predictedFinish,
    actualFinishSeconds: actualFinish,
    finishErrorSeconds: actualFinish == null
        ? null
        : predictedFinish - actualFinish,
    modelKind: result.fit.kind,
    usedTracks: result.fit.used,
    looError: result.fit.looError,
  );
}
