/// Прогноз плоского темпа по личным асфальтовым трекам.
///
/// Модель — Ригель `T = a · D^k`: время растёт степенно с дистанцией.
/// Показатель `k` подгоняется по асфальтовым трекам и, если есть трейловые
/// треки длиннее самого длинного асфальтового, по ним тоже — после приведения
/// к асфальту через коэффициенты покрытия. Свободный член `a` всегда
/// закрепляется только на асфальте: абсолютная скорость берётся из
/// асфальтовых данных, а форма замедления может опираться на длинные трейлы.
///
/// Дополнительно к Ригелю применяется поправка на ультра-дистанции: после
/// марафона (или после самой длинной записи, если она дальше) время растёт
/// чуть быстрее. Это компенсирует известную оптимистичность Ригеля на
/// 100 км и дальше.
///
/// Чистая логика без Flutter: вход — сводки треков и профиль коэффициентов,
/// выход — прогноз и его качество. Экран только показывает результат.
library;

import 'dart:math' as math;

import 'calibration.dart';
import 'environment_data.dart';
import 'factor_profile.dart';

/// Показатель Ригеля по умолчанию: элитный ориентир из литературы.
const double pacePredictionPriorExponent = 1.06;

/// Нижняя граница показателя: быстрее классического Ригеля не прогнозируем.
const double pacePredictionMinExponent = 1.06;

/// Верхняя граница показателя: защита от одного «случайно медленного» трека.
const double pacePredictionMaxExponent = 1.30;

/// Сила prior: сколько «виртуальных треков» тянет `k` к 1.06.
const double pacePredictionPriorWeight = 1.5;

/// Вес трейлового трека в подгонке показателя. Трейл приводится к асфальту
/// приблизительно (усилие и техничность не видны), поэтому весит меньше.
const double pacePredictionTrailWeight = 0.4;

/// С какой дистанции включается ультра-поправка, км.
const double pacePredictionMarathonKm = 42.195;

/// Добавочный показатель замедления после марафона.
const double pacePredictionUltraGamma = 0.06;

/// Минимальная ходовая длина трека, км.
const double pacePredictionMinTrackKm = 1.0;

/// Насколько прогноз уходит за пределы данных, чтобы считать его грубым.
const double pacePredictionExtrapolationFactor = 1.25;

/// Насколько можно доверять прогнозу.
enum PacePredictionQuality {
  /// Данных достаточно: несколько асфальтовых треков, разброс небольшой.
  strong,

  /// Данных мало или прогноз далеко за пределами известных дистанций.
  rough,
}

/// Какая модель дала личный прогноз.
enum PacePredictionModel { flat, kmEffort, endurance }

/// Готовый прогноз плоского темпа для конкретной дистанции.
class PacePrediction {
  const PacePrediction({
    required this.targetKm,
    required this.flatPaceSecPerKm,
    required this.exponent,
    required this.quality,
    required this.asphaltTracks,
    required this.trailTracks,
    required this.maxDataKm,
    required this.extrapolated,
    required this.referenceKm,
    required this.referenceFlatPaceSecPerKm,
    this.samplesUsed,
    this.model,
    this.looErrorPct,
    this.bandErrorPct,
    this.excludedNoWeather = 0,
    this.enduranceFallback = false,
    this.enduranceFreshPaceSecPerKm,
    this.enduranceCostPerKm,
  });

  /// Дистанция, для которой считался прогноз, км.
  final double targetKm;

  /// Прогноз ровного темпа на асфальте, сек/км.
  final double flatPaceSecPerKm;

  /// Итоговый показатель Ригеля (после стягивания и зажима).
  final double exponent;

  final PacePredictionQuality quality;

  /// Сколько асфальтовых треков участвовало в подгонке.
  final int asphaltTracks;

  /// Сколько длинных трейловых треков участвовало в подгонке.
  final int trailTracks;

  /// Самая длинная запись, на которую опирается прогноз, км.
  final double maxDataKm;

  /// Цель заметно дальше (или ближе) известных данных.
  final bool extrapolated;

  /// Опорная точка для диалога плана: самый длинный асфальтовый трек.
  final double referenceKm;

  /// Ровный темп модели в [referenceKm], сек/км.
  final double referenceFlatPaceSecPerKm;

  /// Сколько треков реально попало в личную модель. `null` — прогноз
  /// старой асфальтовой модели.
  final int? samplesUsed;

  /// Какая личная модель дала прогноз. `null` — старая асфальтовая модель.
  final PacePredictionModel? model;

  /// Медианная ошибка leave-one-out, доля (0.07 = 7%).
  final double? looErrorPct;

  /// Ошибка для диапазона: 80-й перцентиль leave-one-out, доля. Медиана
  /// покрывает лишь половину случаев, поэтому диапазон строят по ней.
  /// `null` — старая модель: берём [looErrorPct].
  final double? bandErrorPct;

  /// Сколько тренировок выпало из модели, потому что нет данных о погоде и
  /// погода цели учитывается. `0` — ничего не выпало.
  final int excludedNoWeather;

  /// Выбрана модель очков выносливости, но для неё не хватило треков с
  /// сегментами, поэтому показан прогноз обычной модели.
  final bool enduranceFallback;

  /// Свежий плоский темп модели очков выносливости без накопленной
  /// усталости, сек/км. Нужен, чтобы разложить прогноз по сегментам плана
  /// с запланированными стоянками. `null` — модель не endurance.
  final double? enduranceFreshPaceSecPerKm;

  /// Стоимость километра в очках выносливости для цели (средние покрытие и
  /// GAP). Нужна для пересчёта множителей усталости по сегментам при смене
  /// стоянок в диалоге плана. `null` — модель не endurance.
  final double? enduranceCostPerKm;

  bool get hasHistory => asphaltTracks > 0;

  /// Копия с отметкой отката с модели очков выносливости.
  PacePrediction withEnduranceFallback() => PacePrediction(
    targetKm: targetKm,
    flatPaceSecPerKm: flatPaceSecPerKm,
    exponent: exponent,
    quality: quality,
    asphaltTracks: asphaltTracks,
    trailTracks: trailTracks,
    maxDataKm: maxDataKm,
    extrapolated: extrapolated,
    referenceKm: referenceKm,
    referenceFlatPaceSecPerKm: referenceFlatPaceSecPerKm,
    samplesUsed: samplesUsed,
    model: model,
    looErrorPct: looErrorPct,
    bandErrorPct: bandErrorPct,
    excludedNoWeather: excludedNoWeather,
    enduranceFallback: true,
    enduranceFreshPaceSecPerKm: enduranceFreshPaceSecPerKm,
    enduranceCostPerKm: enduranceCostPerKm,
  );
}

/// Прогноз по истории треков. `null` — асфальтовых треков нет.
///
/// [tracks] — сводки из `CalibrationTrackStore`, [profile] — профиль
/// коэффициентов покрытия (нужен, чтобы привести трейловые треки к асфальту).
PacePrediction? predictAsphaltPace({
  required List<CalibrationTrack> tracks,
  required FactorProfile profile,
  required double targetKm,
}) {
  if (!targetKm.isFinite || targetKm <= 0) return null;

  final asphalt = <CalibrationTrack>[];
  for (final track in tracks) {
    if (track.scenario != CalibrationScenario.city) continue;
    if (!_usable(track)) continue;
    asphalt.add(track);
  }
  if (asphalt.isEmpty) return null;

  asphalt.sort((a, b) => a.movingKm.compareTo(b.movingKm));
  final maxAsphaltKm = asphalt.last.movingKm;

  // Трейл берём только длиннее самого длинного асфальта: короткие трейлы
  // не добавляют информации о замедлении и только размывают выборку.
  final trail = <CalibrationTrack>[];
  for (final track in tracks) {
    if (track.scenario == CalibrationScenario.city) continue;
    if (track.movingKm <= maxAsphaltKm) continue;
    if (!_usable(track)) continue;
    trail.add(track);
  }
  trail.sort((a, b) => a.movingKm.compareTo(b.movingKm));

  final observations = <_Observation>[];
  for (final track in asphalt) {
    observations.add(
      _Observation(
        distanceKm: track.movingKm,
        timeSec: track.flatPaceSecPerKm * track.movingKm,
        weight: 1.0,
        asphalt: true,
      ),
    );
  }
  for (final track in trail) {
    final pace = asphaltEquivalentFlatPace(track, profile);
    observations.add(
      _Observation(
        distanceKm: track.movingKm,
        timeSec: pace * track.movingKm,
        weight: pacePredictionTrailWeight,
        asphalt: false,
      ),
    );
  }

  final fit = _fitExponent(observations);
  final intercept = _anchorIntercept(observations, fit.exponent);
  if (intercept == null) return null;

  final maxDataKm = observations.map((o) => o.distanceKm).reduce(math.max);
  final timeSec = _predictTime(
    intercept: intercept,
    exponent: fit.exponent,
    targetKm: targetKm,
    maxDataKm: maxDataKm,
  );
  if (timeSec == null) return null;

  final pace = timeSec / targetKm;
  if (!pace.isFinite || pace <= 0) return null;

  // Опорная точка диалога — самый длинный асфальтовый трек. В ней модель
  // даёт почти его собственный темп, но без случайного шума одной записи.
  final referenceKm = maxAsphaltKm;
  final referencePace =
      math.exp(intercept + fit.exponent * math.log(referenceKm)) / referenceKm;
  if (!referencePace.isFinite || referencePace <= 0) return null;

  final extrapolated = targetKm > maxDataKm * pacePredictionExtrapolationFactor;
  return PacePrediction(
    targetKm: targetKm,
    flatPaceSecPerKm: pace,
    exponent: fit.exponent,
    quality: _quality(
      asphaltCount: asphalt.length,
      trailCount: trail.length,
      rms: fit.rms,
      extrapolated: extrapolated,
    ),
    asphaltTracks: asphalt.length,
    trailTracks: trail.length,
    maxDataKm: maxDataKm,
    extrapolated: extrapolated,
    referenceKm: referenceKm,
    referenceFlatPaceSecPerKm: referencePace,
  );
}

/// Ровный темп трека, приведённый к асфальту, сек/км.
///
/// Внутри трека покрытие известно по классам: каждый класс делится на свой
/// коэффициент из [profile] и суммируется с весом по длине. Если классов нет,
/// берётся покрытие сценария.
double asphaltEquivalentFlatPace(
  CalibrationTrack track,
  FactorProfile profile,
) {
  // Ручной результат уже задан в «сухом асфальте»: не применяем к нему
  // ещё раз коэффициент раздела.
  if (track.referenceOnly) return track.flatPaceSecPerKm;
  if (track.classes.isEmpty) {
    return track.flatPaceSecPerKm /
        _surfaceFactor(track.scenario.targetSurface, profile);
  }

  var weighted = 0.0;
  var weight = 0.0;
  for (final entry in track.classes.entries) {
    final distanceM = entry.value.distanceM;
    final pace = entry.value.flatPaceSecPerKm;
    if (!distanceM.isFinite || distanceM <= 0) continue;
    if (!pace.isFinite || pace <= 0) continue;
    final stored = entry.value.environmentFactor;
    final factor = stored != null && stored.isFinite && stored > 0
        ? stored
        : _surfaceFactor(entry.key, profile);
    weighted += distanceM * pace / factor;
    weight += distanceM;
  }
  if (weight <= 0) {
    return track.flatPaceSecPerKm /
        _surfaceFactor(track.scenario.targetSurface, profile);
  }
  return weighted / weight;
}

bool _usable(CalibrationTrack track) {
  return track.movingKm.isFinite &&
      track.movingKm >= pacePredictionMinTrackKm &&
      track.flatPaceSecPerKm.isFinite &&
      track.flatPaceSecPerKm > 0;
}

double _surfaceFactor(SurfaceType? surface, FactorProfile profile) {
  if (surface == null) return 1.0;
  final factor = profile.surface[surface];
  if (factor == null || !factor.isFinite || factor <= 0) return 1.0;
  return factor;
}

/// Время на [targetKm] по Ригелю плюс ультра-поправка.
double? _predictTime({
  required double intercept,
  required double exponent,
  required double targetKm,
  required double maxDataKm,
}) {
  var timeSec = math.exp(intercept + exponent * math.log(targetKm));
  final ultraFromKm = math.max(pacePredictionMarathonKm, maxDataKm);
  if (targetKm > ultraFromKm) {
    timeSec *= math
        .pow(targetKm / ultraFromKm, pacePredictionUltraGamma)
        .toDouble();
  }
  if (!timeSec.isFinite || timeSec <= 0) return null;
  return timeSec;
}

class _Observation {
  const _Observation({
    required this.distanceKm,
    required this.timeSec,
    required this.weight,
    required this.asphalt,
  });

  final double distanceKm;
  final double timeSec;
  final double weight;
  final bool asphalt;
}

class _Fit {
  const _Fit(this.exponent, this.rms);

  final double exponent;
  final double rms;
}

/// Взвешенная log-log регрессия с prior и зажимом.
_Fit _fitExponent(List<_Observation> observations) {
  if (observations.length < 2) {
    return const _Fit(pacePredictionPriorExponent, double.infinity);
  }

  var wSum = 0.0;
  var xSum = 0.0;
  var ySum = 0.0;
  for (final o in observations) {
    wSum += o.weight;
    xSum += o.weight * math.log(o.distanceKm);
    ySum += o.weight * math.log(o.timeSec);
  }
  final xBar = xSum / wSum;
  final yBar = ySum / wSum;

  var sxx = 0.0;
  var sxy = 0.0;
  for (final o in observations) {
    final dx = math.log(o.distanceKm) - xBar;
    final dy = math.log(o.timeSec) - yBar;
    sxx += o.weight * dx * dx;
    sxy += o.weight * dx * dy;
  }

  final raw = sxx > 1e-9 ? sxy / sxx : pacePredictionPriorExponent;
  // Один шумный трек не должен увести показатель в бесконечность.
  final bounded = raw.clamp(1.0, 2.0).toDouble();
  final exponent =
      ((wSum * bounded +
                  pacePredictionPriorWeight * pacePredictionPriorExponent) /
              (wSum + pacePredictionPriorWeight))
          .clamp(pacePredictionMinExponent, pacePredictionMaxExponent)
          .toDouble();

  // Разброс считаем по сырой подгонке, чтобы он показывал шум данных,
  // а не смещение от prior.
  final rawIntercept = yBar - bounded * xBar;
  var ss = 0.0;
  for (final o in observations) {
    final residual =
        math.log(o.timeSec) - (rawIntercept + bounded * math.log(o.distanceKm));
    ss += o.weight * residual * residual;
  }
  return _Fit(exponent, math.sqrt(ss / wSum));
}

/// Свободный член только по асфальтовым точкам: абсолютная скорость — из
/// асфальта, форма — из всех данных.
double? _anchorIntercept(List<_Observation> observations, double exponent) {
  var wSum = 0.0;
  var value = 0.0;
  for (final o in observations) {
    if (!o.asphalt) continue;
    wSum += o.weight;
    value +=
        o.weight * (math.log(o.timeSec) - exponent * math.log(o.distanceKm));
  }
  if (wSum <= 0) return null;
  return value / wSum;
}

PacePredictionQuality _quality({
  required int asphaltCount,
  required int trailCount,
  required double rms,
  required bool extrapolated,
}) {
  if (asphaltCount < 2) return PacePredictionQuality.rough;
  if (extrapolated) return PacePredictionQuality.rough;
  if (trailCount > 0 && rms.isFinite && rms > 0.10) {
    return PacePredictionQuality.rough;
  }
  if (rms.isFinite && rms > 0.15) return PacePredictionQuality.rough;
  return PacePredictionQuality.strong;
}
