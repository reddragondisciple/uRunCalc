/// Статистика сравнения растровых источников на одном треке.
///
/// Считаем по длине сегментов между 30-метровыми точками, а не по числу
/// точек: короткий участок не должен раздувать долю класса.
library;

import 'dart:math' as math;

import 'environment_data.dart';
import 'environment_sampling.dart';
import 'jrc_water_provider.dart';
import 'osm_provider.dart';
import 'raster_coverage.dart';
import 'raster_sources.dart';

/// Итог одного растрового источника.
class RasterSourceStats {
  const RasterSourceStats({
    required this.source,
    required this.coverage,
    required this.shares,
    required this.wetlandShare,
    required this.waterShare,
    required this.noDataShare,
    this.agreement,
    this.warning,
    this.failed = false,
  });

  final SurfaceRasterSource source;

  /// Доля длины, где источник дал тип покрытия.
  final double coverage;

  /// Доли типов покрытия по длине трека (0..1).
  final Map<SurfaceType, double> shares;

  /// Доля длины с болотным признаком (wetland/затопленная растительность).
  final double wetlandShare;

  /// Доля длины, где источник видит воду.
  final double waterShare;

  /// Доля длины без данных: облака, океан, отсутствующий тайл.
  final double noDataShare;

  /// Совпадение типа с опорным источником там, где оба дали покрытие.
  final double? agreement;

  final String? warning;
  final bool failed;

  RasterSourceStats copyWith({bool? failed, String? warning}) {
    return RasterSourceStats(
      source: source,
      coverage: coverage,
      shares: shares,
      wetlandShare: wetlandShare,
      waterShare: waterShare,
      noDataShare: noDataShare,
      agreement: agreement,
      warning: warning ?? this.warning,
      failed: failed ?? this.failed,
    );
  }
}

/// Участок, где два источника дали разные типы покрытия.
class SurfaceDisagreement {
  const SurfaceDisagreement({
    required this.startM,
    required this.endM,
    required this.leftSource,
    required this.rightSource,
    required this.left,
    required this.right,
  });

  final double startM;
  final double endM;
  final SurfaceRasterSource leftSource;
  final SurfaceRasterSource rightSource;
  final SurfaceType left;
  final SurfaceType right;

  double get lengthM => endM - startM;
}

/// Короткое или длинное пересечение воды по треку.
class WaterCrossing {
  const WaterCrossing({
    required this.startM,
    required this.endM,
    required this.maxOccurrence,
    required this.maxSeasonality,
  });

  final double startM;
  final double endM;
  final int maxOccurrence;
  final int maxSeasonality;

  double get lengthM => endM - startM;

  /// Короткое пересечение — возможный брод, длинное — река/озеро вдоль трека.
  bool get possibleFord => lengthM <= 150;
}

/// Сводка водного слоя JRC.
class WaterStats {
  const WaterStats({
    required this.waterShare,
    required this.permanentShare,
    required this.seasonalShare,
    required this.crossings,
    this.warning,
  });

  final double waterShare;
  final double permanentShare;
  final double seasonalShare;
  final List<WaterCrossing> crossings;
  final String? warning;
}

/// Базовое покрытие только по OSM — для контекста на экране сравнения.
class OsmBaseline {
  const OsmBaseline({required this.coverage, required this.shares});

  final double coverage;
  final Map<SurfaceType, double> shares;
}

/// Полный результат сравнения.
class RasterComparison {
  const RasterComparison({
    required this.sources,
    required this.disagreements,
    required this.totalM,
    this.water,
    this.osm,
    this.warning,
  });

  final List<RasterSourceStats> sources;
  final List<SurfaceDisagreement> disagreements;
  final double totalM;
  final WaterStats? water;
  final OsmBaseline? osm;
  final String? warning;
}

/// Считает статистику одного источника. [reference] — опорный источник для
/// колонки «совпадение»; обычно WorldCover.
RasterSourceStats computeRasterStats({
  required SurfaceRasterSource source,
  required List<TrackSamplePoint> points,
  required RasterCoverageResult result,
  RasterCoverageResult? reference,
}) {
  final lengths = segmentLengths(points);
  final total = lengths.fold<double>(0, (a, b) => a + b);
  if (total <= 0) {
    return RasterSourceStats(
      source: source,
      coverage: 0,
      shares: const {},
      wetlandShare: 0,
      waterShare: 0,
      noDataShare: 0,
      warning: result.warning,
    );
  }

  final shares = <SurfaceType, double>{};
  var covered = 0.0;
  var wetland = 0.0;
  var water = 0.0;
  var noData = 0.0;
  for (var i = 0; i < points.length; i++) {
    final length = lengths[i];
    if (length <= 0) continue;
    final candidate = i < result.candidates.length
        ? result.candidates[i]
        : null;
    final code = i < result.codes.length ? result.codes[i] : null;
    if (candidate != null) {
      covered += length;
      shares.update(
        candidate.type,
        (value) => value + length,
        ifAbsent: () => length,
      );
      if (candidate.bogKind != null) wetland += length;
    } else if (isWaterCode(source, code)) {
      water += length;
    } else if (isNoDataCode(source, code)) {
      noData += length;
    }
  }

  double? agreement;
  if (reference != null) {
    var both = 0.0;
    var same = 0.0;
    for (var i = 0; i < points.length; i++) {
      final length = lengths[i];
      if (length <= 0) continue;
      final left = i < result.candidates.length ? result.candidates[i] : null;
      final right = i < reference.candidates.length
          ? reference.candidates[i]
          : null;
      if (left == null || right == null) continue;
      both += length;
      if (left.type == right.type) same += length;
    }
    if (both > 0) agreement = same / both;
  }

  return RasterSourceStats(
    source: source,
    coverage: covered / total,
    shares: {
      for (final entry in shares.entries) entry.key: entry.value / total,
    },
    wetlandShare: wetland / total,
    waterShare: water / total,
    noDataShare: noData / total,
    agreement: agreement,
    warning: result.warning,
  );
}

/// Вода по коду класса конкретного источника.
bool isWaterCode(SurfaceRasterSource source, int? code) {
  if (code == null) return false;
  return switch (source) {
    SurfaceRasterSource.worldCover2021 => code == 80,
    SurfaceRasterSource.ioLulc2021 => code == 1,
    SurfaceRasterSource.copernicusLc1002019 => code == 80 || code == 200,
  };
}

/// «Нет данных»: облака, nodata, отсутствующий тайл.
bool isNoDataCode(SurfaceRasterSource source, int? code) {
  if (code == null) return true;
  return switch (source) {
    SurfaceRasterSource.worldCover2021 => code == 0,
    SurfaceRasterSource.ioLulc2021 => code == 0 || code == 10,
    SurfaceRasterSource.copernicusLc1002019 => code == 0 || code == 255,
  };
}

/// Непрерывные участки, где два источника дали разные типы.
List<SurfaceDisagreement> findDisagreements({
  required List<TrackSamplePoint> points,
  required SurfaceRasterSource leftSource,
  required RasterCoverageResult left,
  required SurfaceRasterSource rightSource,
  required RasterCoverageResult right,
}) {
  final result = <SurfaceDisagreement>[];
  final lengths = segmentLengths(points);
  var runStartM = 0.0;
  var runEndM = 0.0;
  SurfaceType? runLeft;
  SurfaceType? runRight;

  void closeRun() {
    if (runLeft == null || runRight == null) return;
    if (runEndM > runStartM) {
      result.add(
        SurfaceDisagreement(
          startM: runStartM,
          endM: runEndM,
          leftSource: leftSource,
          rightSource: rightSource,
          left: runLeft!,
          right: runRight!,
        ),
      );
    }
    runLeft = null;
    runRight = null;
  }

  for (var i = 0; i < points.length; i++) {
    final length = lengths[i];
    final l = i < left.candidates.length ? left.candidates[i] : null;
    final r = i < right.candidates.length ? right.candidates[i] : null;
    final differs = l != null && r != null && l.type != r.type;
    if (!differs || length <= 0) {
      closeRun();
      continue;
    }
    if (runLeft == null) {
      runStartM = points[i].distanceM;
      runLeft = l.type;
      runRight = r.type;
    } else if (runLeft != l.type || runRight != r.type) {
      closeRun();
      runStartM = points[i].distanceM;
      runLeft = l.type;
      runRight = r.type;
    }
    runEndM = points[i].distanceM + length;
  }
  closeRun();
  return result;
}

/// Сводка воды JRC: доля воды и непрерывные пересечения.
WaterStats computeWaterStats({
  required List<TrackSamplePoint> points,
  required JrcWaterResult result,
}) {
  final lengths = segmentLengths(points);
  final total = lengths.fold<double>(0, (a, b) => a + b);
  if (total <= 0) {
    return WaterStats(
      waterShare: 0,
      permanentShare: 0,
      seasonalShare: 0,
      crossings: const [],
      warning: result.warning,
    );
  }

  var water = 0.0;
  var permanent = 0.0;
  var seasonal = 0.0;
  final crossings = <WaterCrossing>[];
  var runStartM = 0.0;
  var runEndM = 0.0;
  var maxOccurrence = 0;
  var maxSeasonality = 0;

  void closeRun() {
    if (runEndM > runStartM) {
      crossings.add(
        WaterCrossing(
          startM: runStartM,
          endM: runEndM,
          maxOccurrence: maxOccurrence,
          maxSeasonality: maxSeasonality,
        ),
      );
    }
    maxOccurrence = 0;
    maxSeasonality = 0;
    runStartM = 0;
    runEndM = 0;
  }

  for (var i = 0; i < points.length; i++) {
    final length = lengths[i];
    if (length <= 0) continue;
    final sample = i < result.samples.length ? result.samples[i] : null;
    if (sample == null || !sample.hasWater) {
      closeRun();
      continue;
    }
    water += length;
    if (sample.isPermanent) permanent += length;
    if (sample.isSeasonal) seasonal += length;
    if (runEndM == 0) runStartM = points[i].distanceM;
    runEndM = points[i].distanceM + length;
    maxOccurrence = math.max(maxOccurrence, sample.occurrence ?? 0);
    maxSeasonality = math.max(maxSeasonality, sample.seasonality ?? 0);
  }
  closeRun();

  return WaterStats(
    waterShare: water / total,
    permanentShare: permanent / total,
    seasonalShare: seasonal / total,
    crossings: crossings,
    warning: result.warning,
  );
}

/// Базовое покрытие по OSM без растра.
OsmBaseline computeOsmBaseline({
  required List<TrackSamplePoint> points,
  required OsmSurfaceResult result,
}) {
  final lengths = segmentLengths(points);
  final total = lengths.fold<double>(0, (a, b) => a + b);
  if (total <= 0) {
    return OsmBaseline(coverage: result.coverage, shares: const {});
  }
  final byType = <SurfaceType, double>{};
  for (final run in result.runs) {
    final length = math.max(0.0, run.endM - run.startM);
    if (length <= 0) continue;
    byType.update(run.type, (value) => value + length, ifAbsent: () => length);
  }
  return OsmBaseline(
    coverage: result.coverage,
    shares: {
      for (final entry in byType.entries) entry.key: entry.value / total,
    },
  );
}

/// Длины сегментов между соседними точками. Последняя точка не добавляет
/// длину, чтобы не удваивать хвост.
List<double> segmentLengths(List<TrackSamplePoint> points) {
  final lengths = List<double>.filled(points.length, 0);
  for (var i = 0; i < points.length - 1; i++) {
    lengths[i] = math.max(0, points[i + 1].distanceM - points[i].distanceM);
  }
  return lengths;
}
