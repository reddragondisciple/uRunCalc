/// Ручные метки как правка покрытия.
///
/// Метка-участок заменяет тип покрытия между началом и концом участка:
/// болото, песок, грязь, курумник, река и лёд перекрывают автоматическую
/// догадку OSM и растра. Погодные и обувные множители исходного участка
/// сохраняются — меняется только вклад покрытия.
library;

import 'dart:math' as math;

import '../pace/environment_data.dart';
import '../pace/factor_profile.dart';
import 'manual_coverage_mark.dart';

/// Участок покрытия с подменённым типом.
SurfaceRun _manualRun(
  SurfaceRun base, {
  required double startM,
  required double endM,
  required ManualCoverageKind kind,
  required FactorProfile profile,
}) {
  final target = kind.surfaceType ?? base.type;
  final wetness = kind.wetness;
  final isBog = kind == ManualCoverageKind.bog;

  final baseType =
      profile.surface[base.type] ?? profile.surface[SurfaceType.dirt]!;
  final targetType =
      profile.surface[target] ?? profile.surface[SurfaceType.dirt] ?? baseType;
  final ratio = baseType <= 0 ? 1.0 : targetType / baseType;

  return SurfaceRun(
    startM: startM,
    endM: endM,
    type: target,
    wetness: wetness,
    confidence: 1,
    isBog: isBog,
    bogKind: isBog ? base.bogKind : null,
    bogFactor: base.bogFactor,
    bogConfidence: base.bogConfidence,
    surfaceSource: 'manual',
    urbanity: base.urbanity,
    roadClass: base.roadClass,
    isFord: kind == ManualCoverageKind.ford || base.isFord,
    factor: base.factor * ratio,
    surfaceFactor: base.surfaceFactor * ratio,
    heatFactor: base.heatFactor,
    snowFactor: base.snowFactor,
    shoeFactor: base.shoeFactor,
  );
}

SurfaceRun _slice(SurfaceRun run, double startM, double endM) {
  return SurfaceRun(
    startM: startM,
    endM: endM,
    type: run.type,
    wetness: run.wetness,
    confidence: run.confidence,
    isBog: run.isBog,
    bogKind: run.bogKind,
    bogFactor: run.bogFactor,
    bogConfidence: run.bogConfidence,
    surfaceSource: run.surfaceSource,
    urbanity: run.urbanity,
    roadClass: run.roadClass,
    isFord: run.isFord,
    factor: run.factor,
    surfaceFactor: run.surfaceFactor,
    heatFactor: run.heatFactor,
    snowFactor: run.snowFactor,
    shoeFactor: run.shoeFactor,
  );
}

/// Тип покрытия по метке. `null` — метка не меняет покрытие.
SurfaceType? manualCoverageType(ManualCoverageMark mark) =>
    mark.kind.surfaceType;

/// Участки покрытия с учётом ручных меток-участков.
///
/// Исходный список не меняется. Если меток нет, возвращается он же.
List<SurfaceRun> applyManualCoverageOverrides(
  List<SurfaceRun> runs,
  List<ManualCoverageMark> marks, {
  FactorProfile? profile,
}) {
  final sections = <({double from, double to, ManualCoverageMark mark})>[];
  for (final mark in marks) {
    if (!mark.isSection) continue;
    if (mark.kind.surfaceType == null) continue;
    final from = mark.fromDistanceM;
    final to = mark.toDistanceM;
    if (from == null || to == null) continue;
    if ((from - to).abs() < 1) continue;
    sections.add((
      from: math.min(from, to),
      to: math.max(from, to),
      mark: mark,
    ));
  }
  if (sections.isEmpty || runs.isEmpty) return runs;

  final factorProfile = profile ?? FactorProfile.defaults();
  final result = <SurfaceRun>[];
  for (final run in runs) {
    final cuts = <double>[run.startM, run.endM];
    for (final section in sections) {
      if (section.to <= run.startM || section.from >= run.endM) continue;
      if (section.from > run.startM) cuts.add(section.from);
      if (section.to < run.endM) cuts.add(section.to);
    }
    cuts.sort();

    for (var index = 0; index + 1 < cuts.length; index++) {
      final from = cuts[index];
      final to = cuts[index + 1];
      if (to - from < 1) continue;

      final middle = (from + to) / 2;
      ({double from, double to, ManualCoverageMark mark})? hit;
      for (final section in sections) {
        if (middle >= section.from && middle <= section.to) hit = section;
      }
      if (hit == null) {
        result.add(_slice(run, from, to));
        continue;
      }
      result.add(
        _manualRun(
          run,
          startM: from,
          endM: to,
          kind: hit.mark.kind,
          profile: factorProfile,
        ),
      );
    }
  }
  return result;
}

/// Средний множитель на отрезке `[startM, endM]` по готовым участкам.
///
/// Повторяет [EnvironmentData.factorBetween], но работает со списком, к
/// которому уже применены ручные метки.
double factorBetweenRuns(List<SurfaceRun> runs, double startM, double endM) {
  if (runs.isEmpty || endM <= startM) return 1.0;
  var weighted = 0.0;
  var covered = 0.0;
  for (final run in runs) {
    final from = run.startM > startM ? run.startM : startM;
    final to = run.endM < endM ? run.endM : endM;
    if (to <= from) continue;
    weighted += run.factor * (to - from);
    covered += to - from;
  }
  if (covered <= 0) return 1.0;
  return weighted / covered;
}
