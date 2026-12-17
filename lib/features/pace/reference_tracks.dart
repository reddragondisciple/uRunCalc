/// Личная модель темпа по загруженным трекам (вариант C).
///
/// Треки уже приведены к плоскому эквиваленту в `calibration.dart`:
/// Minetti GAP, обувь и, если есть классы, покрытие. Здесь остаётся
/// подобрать личную кривую «дистанция → время» или «km-effort → время»,
/// взвесить треки по свежести и похожести на цель и дать прогноз.
///
/// Чистая логика без Flutter: вход — сводки `CalibrationTrack`, выход —
/// `PacePrediction` или `null`. Экран только показывает результат.
library;

import 'dart:math' as math;

import '../gpx/gpx_parser.dart';
import 'calibration.dart';
import 'endurance_model.dart';
import 'environment_data.dart';
import 'factor_profile.dart';
import 'pace_prediction.dart';

/// Во сколько раз усиливается трек, прошедший ту же трассу (финиш и
/// дистанция ±10%). Такие результаты прямо отвечают на вопрос «как я бегу
/// именно здесь», поэтому перевешивают просто похожие по K треки.
const double pacePredictionSameCourseWeight = 2.5;

/// Насколько медианная ошибка km-effort должна быть меньше плоской, чтобы
/// её выбрали, доля (0.01 = 1 п.п.). Меньшая разница — шум на 8–13 треках.
const double kmSelectionMarginPct = 0.01;

/// Вид личной модели.
enum ReferenceModelKind {
  /// Время на плоском эквиваленте против дистанции. Согласуется с GAP:
  /// прогноз — это плоский темп, который цель разложит по своему рельефу.
  flat,

  /// Фактическое ходовое время против km-effort `D + D+/100`. Ближе к
  /// transfer-модели ITRA, но требует сохранённого ходового времени.
  kmEffort,

  /// Свежий темп по дистанции, умноженный на средний расход очков
  /// выносливости на покрытии, снегу, жаре и уклоне цели.
  endurance,
}

/// Сегмент маршрута цели для усталостной модели.
///
/// Нужен, чтобы запланированные стоянки перед сегментами восстанавливали
/// очки и ускоряли последующие сегменты. Без списка сегментов прогноз
/// использует прежнюю оценку по средней дистанции и среднему GAP.
class ReferenceTargetSegment {
  const ReferenceTargetSegment({
    required this.distanceKm,
    this.restBeforeSec = 0,
  });

  final double distanceKm;

  /// Отдых перед этим сегментом, сек.
  final double restBeforeSec;
}

/// Цель, для которой строится прогноз.
class ReferenceTarget {
  const ReferenceTarget({
    required this.distanceKm,
    this.ascentM,
    this.maxEleM,
    this.surfaceShares = const {},
    this.gapKm,
    this.startLat,
    this.startLon,
    this.finishLat,
    this.finishLon,
    this.routeSegments = const <ReferenceTargetSegment>[],
  });

  final double distanceKm;

  /// Набор высоты цели, м. `null` — рельеф неизвестен, похожесть считаем
  /// только по дистанции.
  final double? ascentM;

  /// Максимальная высота цели, м. `null` — неизвестна.
  final double? maxEleM;

  /// Доли покрытия цели, 0…1. Пусто — покрытие неизвестно.
  final Map<SurfaceType, double> surfaceShares;

  /// Сумма `длина × GAP` без окружения, км ([gapSumKm]). По ней время km-effort
  /// переводится в плоский темп; окружение цели план применяет сам. `null` —
  /// берём [distanceKm].
  final double? gapKm;

  /// Координаты старта цели. Нужны для группировки «эта же трасса».
  final double? startLat;
  final double? startLon;

  /// Координаты финиша цели. Основной признак для группировки трасс.
  final double? finishLat;
  final double? finishLon;

  /// Сегменты плана с отдыхом перед каждым. Пусто — оценка усталости
  /// равномерная по всей дистанции (без распределения стоянок).
  final List<ReferenceTargetSegment> routeSegments;

  double get kmEffort => distanceKm + (ascentM ?? 0) / 100;

  double? get climbPerKm =>
      ascentM == null || distanceKm <= 0 ? null : ascentM! / distanceKm;
}

/// Один трек в личной модели.
class ReferenceSample {
  const ReferenceSample({
    required this.id,
    required this.name,
    required this.date,
    required this.distanceKm,
    required this.ascentM,
    required this.flatPaceSecPerKm,
    this.movingSec,
    this.maxEleM,
    this.surfaceShares = const {},
    this.gapKm = 0,
    this.isAsphalt = false,
    this.startLat,
    this.startLon,
    this.place,
    this.finishLat,
    this.finishLon,
    this.freshFlatPaceSecPerKm,
    this.enduranceFatigueMultiplier,
  });

  final String id;
  final String name;
  final DateTime date;
  final double distanceKm;

  /// Набор высоты, м: модельный ([CalibrationTrack.modelAscentM]), если сводка
  /// его сохранила; иначе сырой.
  final double ascentM;

  /// Плоский эквивалент темпа, сек/км: GAP, обувь и покрытие уже учтены.
  final double flatPaceSecPerKm;

  /// Ходовое время, сек, приведённое к тем же условиям, что и темп трека:
  /// покрытие, погода и обувь уже убраны. Так km-effort и flat сравниваются
  /// на одной величине. `null` — старая сводка без времени.
  final double? movingSec;

  final double? maxEleM;
  final Map<SurfaceType, double> surfaceShares;
  final double gapKm;
  final bool isAsphalt;

  /// Координаты старта и место. Нужны для группировки «эта же трасса».
  final double? startLat;
  final double? startLon;
  final String? place;

  /// Координаты финиша — основной признак группировки.
  final double? finishLat;
  final double? finishLon;

  /// Свежий плоский темп: средний темп трека, делённый на средний
  /// множитель усталости его сегментов. `null` — у старой сводки нет
  /// сегментов, модель очков для неё неприменима.
  final double? freshFlatPaceSecPerKm;

  /// Средний множитель усталости сегментов трека (для проверки модели).
  final double? enduranceFatigueMultiplier;

  double get flatSec => flatPaceSecPerKm * distanceKm;
  double get kmEffort => distanceKm + ascentM / 100;
  double get climbPerKm => distanceKm > 0 ? ascentM / distanceKm : 0;
}

/// Подобранная личная кривая.
class ReferenceFit {
  const ReferenceFit({
    required this.kind,
    required this.a,
    required this.b,
    required this.used,
    required this.rms,
    required this.looError,
    required this.maxDistanceKm,
    required this.maxKmEffort,
    required this.extrapolated,
    required this.quality,
    this.bandError,
    this.enduranceMultiplier = 1.0,
  });

  final ReferenceModelKind kind;

  /// Свободный член в логарифмах.
  final double a;

  /// Показатель наклона в логарифмах.
  final double b;

  final int used;

  /// Остаточный разброс в логарифмах.
  final double rms;

  /// Медианная относительная ошибка leave-one-out, доля.
  final double looError;

  final double maxDistanceKm;
  final double maxKmEffort;
  final bool extrapolated;
  final PacePredictionQuality quality;

  /// Ошибка, которую честно показывать как диапазон: 80-й перцентиль
  /// leave-one-out, доля. `null` — не посчитана, берём [looError].
  final double? bandError;

  /// Средний множитель усталости цели для модели [ReferenceModelKind.endurance].
  final double enduranceMultiplier;

  /// Плоский темп для цели, сек/км.
  double predictedFlatPace(ReferenceTarget target) {
    final gapKm = target.gapKm ?? target.distanceKm;
    if (gapKm <= 0) return 0;
    if (kind == ReferenceModelKind.kmEffort) {
      final sec = math.exp(a + b * math.log(target.kmEffort));
      return sec / gapKm;
    }
    if (kind == ReferenceModelKind.endurance) {
      if (!(target.distanceKm > 0)) return 0;
      final sec = math.exp(a + b * math.log(target.distanceKm));
      return sec / target.distanceKm * enduranceMultiplier;
    }
    final sec = math.exp(a + b * math.log(target.distanceKm));
    return sec / target.distanceKm;
  }
}

/// Какую личную модель выбрал пользователь.
///
/// [standard] — прежняя модель: плоская кривая или km-effort по
/// leave-one-out. [endurance] — свежий темп с расходом очков выносливости.
enum PersonalModelSelection { standard, endurance }

/// Рекомендуемая личная модель для текущих треков и цели.
///
/// Сравнивает медианную относительную ошибку leave-one-out: меньше — лучше.
/// Недоступная модель не может быть рекомендована; если доступна только одна,
/// рекомендуется она. При равенстве ошибок предпочтение отдаётся обычной
/// модели. `null` — нет ни одной доступной модели или ошибки неизвестны.
PersonalModelSelection? recommendedPersonalModel({
  required bool standardAvailable,
  required bool enduranceAvailable,
  double? standardError,
  double? enduranceError,
}) {
  if (!standardAvailable && !enduranceAvailable) return null;
  if (!enduranceAvailable) return PersonalModelSelection.standard;
  if (!standardAvailable) return PersonalModelSelection.endurance;
  final s = standardError;
  final e = enduranceError;
  final sOk = s != null && s.isFinite;
  final eOk = e != null && e.isFinite;
  if (!sOk && !eOk) return null;
  if (!eOk) return PersonalModelSelection.standard;
  if (!sOk) return PersonalModelSelection.endurance;
  return e < s
      ? PersonalModelSelection.endurance
      : PersonalModelSelection.standard;
}

/// Один вариант личной модели: подобранная кривая и прогноз для цели.
class ReferenceModelVariant {
  const ReferenceModelVariant({required this.fit, required this.prediction});

  final ReferenceFit fit;
  final PacePrediction prediction;
}

/// Итог подбора: выбранная модель, альтернатива и готовый прогноз.
///
/// Содержит оба варианта для сравнения в диалоге: [standard] (обычная
/// модель) и [endurance] (очки выносливости; `null` — нет сегментов).
class ReferenceModelResult {
  const ReferenceModelResult({
    required this.fit,
    required this.alternative,
    required this.prediction,
    required this.standard,
    required this.endurance,
    this.selection = PersonalModelSelection.standard,
  });

  final ReferenceFit fit;
  final ReferenceFit? alternative;
  final PacePrediction prediction;
  final ReferenceModelVariant? standard;
  final ReferenceModelVariant? endurance;
  final PersonalModelSelection selection;

  /// Выбранная модель очков недоступна и сработал откат на обычную.
  bool get enduranceUnavailable =>
      selection == PersonalModelSelection.endurance &&
      endurance == null &&
      standard != null;
}

/// Подбирает личную модель по трекам и прогноз для цели.
///
/// В обычной модели [PersonalModelSelection.standard] km-effort выбирается,
/// только если на тех же треках её leave-one-out медианно лучше плоской
/// больше чем на [kmSelectionMarginPct] и лучше хотя бы на двух третях
/// треков; иначе берётся [ReferenceModelKind.flat]. Выбранная пользователем
/// [PersonalModelSelection.endurance] использует модель очков выносливости,
/// если для неё есть треки с сегментами; иначе возвращается обычная с
/// [ReferenceModelResult.enduranceUnavailable]. `null` — нет ни одного
/// пригодного трека.
ReferenceModelResult? fitReferenceModel({
  required List<ReferenceSample> samples,
  required ReferenceTarget target,
  DateTime? now,
  int excludedNoWeather = 0,
  FactorProfile? profile,
  EnduranceParameters endurance = const EnduranceParameters(),
  PersonalModelSelection selection = PersonalModelSelection.standard,
}) {
  if (!(target.distanceKm > 0)) return null;
  final stamp = now ?? DateTime.now();
  final factorProfile = profile ?? FactorProfile.defaults();
  final usable = [
    for (final sample in samples)
      if (_usable(sample)) sample,
  ];
  if (usable.isEmpty) return null;

  final targetEndurance = _estimateTargetEnduranceFatigue(
    target: target,
    profile: factorProfile,
    parameters: endurance,
  );
  final flat = _fitModel(usable, target, stamp, ReferenceModelKind.flat);
  final kmSamples = [
    for (final sample in usable)
      if (sample.movingSec != null && sample.movingSec! > 0) sample,
  ];
  final km = target.ascentM != null && kmSamples.length >= 2
      ? _fitModel(kmSamples, target, stamp, ReferenceModelKind.kmEffort)
      : null;
  final enduranceSamples = [
    for (final sample in usable)
      if (sample.freshFlatPaceSecPerKm != null &&
          sample.freshFlatPaceSecPerKm! > 0 &&
          sample.enduranceFatigueMultiplier != null &&
          sample.enduranceFatigueMultiplier! > 0)
        sample,
  ];
  final enduranceFit = enduranceSamples.length >= 2
      ? _fitModel(
          enduranceSamples,
          target,
          stamp,
          ReferenceModelKind.endurance,
          enduranceMultiplier: targetEndurance.multiplier,
        )
      : null;

  ReferenceFit? standardFit = flat ?? km;
  if (flat != null && km != null && _kmBeatsFlat(kmSamples, stamp)) {
    standardFit = km;
  }

  ReferenceModelVariant? buildVariant(
    ReferenceFit? fit,
    List<ReferenceSample> modelSamples,
  ) {
    if (fit == null) return null;
    final pace = fit.predictedFlatPace(target);
    if (!pace.isFinite || pace <= 0) return null;
    final activeSamples = identical(fit, km)
        ? kmSamples
        : identical(fit, enduranceFit)
        ? enduranceSamples
        : modelSamples;
    final isEndurance = fit.kind == ReferenceModelKind.endurance;
    final freshPace = isEndurance && fit.enduranceMultiplier > 0
        ? pace / fit.enduranceMultiplier
        : null;
    return ReferenceModelVariant(
      fit: fit,
      prediction: _prediction(
        fit,
        activeSamples,
        target,
        pace,
        excludedNoWeather: excludedNoWeather,
        enduranceFreshPaceSecPerKm: freshPace,
        enduranceCostPerKm: isEndurance ? targetEndurance.costPerKm : null,
      ),
    );
  }

  final standardVariant = buildVariant(standardFit, usable);
  final enduranceVariant = buildVariant(enduranceFit, enduranceSamples);
  final active = selection == PersonalModelSelection.endurance
      ? (enduranceVariant ?? standardVariant)
      : (standardVariant ?? enduranceVariant);
  if (active == null) return null;

  final standardActive = active.fit;
  return ReferenceModelResult(
    fit: active.fit,
    alternative: identical(standardActive, flat) ? km : flat,
    prediction: active.prediction,
    standard: standardVariant,
    endurance: enduranceVariant,
    selection: selection,
  );
}

/// Оценка среднего множителя усталости цели по сводке маршрута.
///
/// Точный расход по сегментам известен только после загрузки трека и
/// окружения; здесь используются доли покрытия, средний GAP (`gapKm / D`) и
/// профиль коэффициентов. Снег и жара цели в сводку не входят — их
/// мгновенное замедление план применяет отдельно.
///
/// Если переданы [ReferenceTarget.routeSegments], учитывается отдых перед
/// каждым сегментом (`restBeforeSec`): стоянки возвращают часть очков и
/// снижают усталость последующих сегментов. Без сегментов остаётся
/// равномерная оценка по дистанции.
({double multiplier, double costPerKm}) _estimateTargetEnduranceFatigue({
  required ReferenceTarget target,
  required FactorProfile profile,
  required EnduranceParameters parameters,
}) {
  if (!(target.distanceKm > 0)) return (multiplier: 1.0, costPerKm: 0.0);
  var surfaceFactor = 1.0;
  if (target.surfaceShares.isNotEmpty) {
    var sum = 0.0;
    var weight = 0.0;
    for (final entry in target.surfaceShares.entries) {
      final share = entry.value;
      if (!(share > 0) || !share.isFinite) continue;
      final factor = profile.surface[entry.key];
      if (factor == null || !factor.isFinite || factor <= 0) continue;
      sum += share * factor;
      weight += share;
    }
    if (weight > 0) surfaceFactor = sum / weight;
  }
  var gapFactor = 1.0;
  final gapKm = target.gapKm;
  if (gapKm != null && gapKm.isFinite && gapKm > 0) {
    gapFactor = gapKm / target.distanceKm;
  }
  final costPerKm = enduranceCostPerKm(
    surfaceFactor: surfaceFactor,
    gapFactor: gapFactor,
    parameters: parameters,
  );
  final routeSegments = target.routeSegments;
  if (routeSegments.isNotEmpty) {
    final multipliers = fatigueMultipliersBySegments(
      distancesKm: [for (final segment in routeSegments) segment.distanceKm],
      costPerKm: costPerKm,
      restBeforeSec: [
        for (final segment in routeSegments) segment.restBeforeSec,
      ],
      parameters: parameters,
    );
    var weighted = 0.0;
    var distance = 0.0;
    for (var i = 0; i < routeSegments.length; i++) {
      final km = routeSegments[i].distanceKm;
      final multiplier = multipliers[i];
      if (!(km > 0) || !multiplier.isFinite) continue;
      weighted += km * multiplier;
      distance += km;
    }
    if (distance > 0) {
      return (multiplier: weighted / distance, costPerKm: costPerKm);
    }
  }
  return (
    multiplier: averageFatigueMultiplierForUniformDistance(
      distanceKm: target.distanceKm,
      costPerKm: costPerKm,
      parameters: parameters,
    ),
    costPerKm: costPerKm,
  );
}

/// Может ли сводка войти в личную модель, когда погода цели учитывается.
///
/// Тренировка с классами покрытия входит только с нормированным временем:
/// иначе погода цели умножилась бы поверх погоды, уже вшитой в её темп.
/// Ручной результат и трек без классов нормировать нечего.
bool hasWeatherForModel(CalibrationTrack track) {
  return track.referenceOnly ||
      track.classes.isEmpty ||
      track.hasWeatherNormalization;
}

/// Готовый прогноз по личным трекам.
PacePrediction? predictPersonalPace({
  required List<CalibrationTrack> tracks,
  required FactorProfile profile,
  required double targetKm,
  double? targetAscentM,
  double? targetMaxEleM,
  Map<SurfaceType, double> targetSurfaceShares = const {},
  double? targetGapKm,
  List<ReferenceTargetSegment> targetSegments = const [],
  double? targetStartLat,
  double? targetStartLon,
  double? targetFinishLat,
  double? targetFinishLon,
  DateTime? now,
  bool requireWeather = false,
  EnduranceParameters endurance = const EnduranceParameters(),
  PersonalModelSelection modelSelection = PersonalModelSelection.standard,
}) {
  if (!(targetKm > 0)) return null;
  final usable = requireWeather
      ? [
          for (final track in tracks)
            if (hasWeatherForModel(track)) track,
        ]
      : tracks;
  final excluded = requireWeather
      ? [
          for (final track in tracks)
            if (track.modelEnabled &&
                !track.isDnf &&
                !hasWeatherForModel(track))
              track,
        ].length
      : 0;
  final samples = referenceSamplesFromTracks(
    usable,
    profile,
    endurance: endurance,
  );
  final result = fitReferenceModel(
    excludedNoWeather: excluded,
    samples: samples,
    target: ReferenceTarget(
      distanceKm: targetKm,
      ascentM: targetAscentM,
      maxEleM: targetMaxEleM,
      surfaceShares: targetSurfaceShares,
      gapKm: targetGapKm,
      routeSegments: targetSegments,
      startLat: targetStartLat,
      startLon: targetStartLon,
      finishLat: targetFinishLat,
      finishLon: targetFinishLon,
    ),
    now: now,
    profile: profile,
    endurance: endurance,
    selection: modelSelection,
  );
  if (result == null) return null;
  return result.enduranceUnavailable
      ? result.prediction.withEnduranceFallback()
      : result.prediction;
}

/// Превращает сохранённые сводки в наблюдения личной модели.
List<ReferenceSample> referenceSamplesFromTracks(
  List<CalibrationTrack> tracks,
  FactorProfile profile, {
  EnduranceParameters endurance = const EnduranceParameters(),
}) {
  final result = <ReferenceSample>[];
  for (final track in tracks) {
    if (!track.modelEnabled || track.isDnf) continue;
    final sample = referenceSampleFromTrack(
      track,
      profile,
      endurance: endurance,
    );
    if (sample != null) result.add(sample);
  }
  return result;
}

/// Один трек как наблюдение модели. `null` — трек непригоден.
ReferenceSample? referenceSampleFromTrack(
  CalibrationTrack track,
  FactorProfile profile, {
  EnduranceParameters endurance = const EnduranceParameters(),
}) {
  if (!track.movingKm.isFinite || track.movingKm < 1) return null;
  if (!track.flatPaceSecPerKm.isFinite || track.flatPaceSecPerKm <= 0) {
    return null;
  }
  final pace = track.referenceOnly
      ? track.flatPaceSecPerKm
      : asphaltEquivalentFlatPace(track, profile);
  if (!pace.isFinite || pace <= 0) return null;

  double? freshPace;
  double? fatigueMultiplier;
  if (!track.referenceOnly && track.segments.isNotEmpty) {
    final segments = [
      for (final segment in track.segments)
        EnduranceSegment.fromCalibration(segment),
    ];
    final average = averageFatigueMultiplier(
      segments: segments,
      parameters: endurance,
    );
    if (average.isFinite && average > 0) {
      fatigueMultiplier = average;
      final fresh = pace / average;
      if (fresh.isFinite && fresh > 0) freshPace = fresh;
    }
  }

  final shares = <SurfaceType, double>{};
  if (!track.referenceOnly) {
    var total = 0.0;
    for (final entry in track.classes.entries) {
      total += entry.value.distanceM;
    }
    if (total > 0) {
      for (final entry in track.classes.entries) {
        shares[entry.key] = entry.value.distanceM / total;
      }
    } else {
      final surface = track.scenario.targetSurface;
      if (surface != null) shares[surface] = 1;
    }
  }

  // Время приводим тем же множителем, что и темп: покрытие, погода и обувь.
  // Иначе km-effort учит «сырые» часы, а flat — нормированный темп, и их
  // ошибки нельзя сравнивать. Для ручного результата множитель равен 1.
  final timeScale =
      pace / (_shoeIncludedFlatPace(track, profile) ?? track.flatPaceSecPerKm);
  final movingSec = track.movingSec;

  return ReferenceSample(
    id: track.id,
    name: track.name,
    date: track.createdAt,
    distanceKm: track.movingKm,
    ascentM: track.modelAscentM ?? track.ascentM,
    flatPaceSecPerKm: pace,
    movingSec: movingSec == null ? null : movingSec * timeScale,
    maxEleM: track.maxEleM,
    surfaceShares: shares,
    gapKm: track.gapKm,
    isAsphalt: track.scenario == CalibrationScenario.city,
    startLat: track.startLat,
    startLon: track.startLon,
    place: track.city ?? track.region,
    finishLat: track.finishLat,
    finishLon: track.finishLon,
    freshFlatPaceSecPerKm: freshPace,
    enduranceFatigueMultiplier: fatigueMultiplier,
  );
}

/// Трек и его похожесть на цель — для списка в диалоге модели.
class ReferenceTrackInfo {
  const ReferenceTrackInfo({
    required this.track,
    required this.sample,
    required this.similarity,
    this.finishKey,
    this.sameFinishCount = 1,
    this.sameFinishMinKm = 0,
    this.sameFinishMaxKm = 0,
    this.sameCourseCount = 1,
    this.sameCourseAsTarget = false,
    this.sameFinishAsTarget = false,
  });

  final CalibrationTrack track;
  final ReferenceSample sample;

  /// 0.15…1: насколько трек похож на цель по K, крутизне, покрытию и
  /// высоте. Не зависит от свежести — она считается отдельно.
  final double similarity;

  /// Ключ группы по финишу (или месту старта, если координат финиша нет).
  final String? finishKey;

  /// Сколько треков в истории финишируют в той же точке.
  final int sameFinishCount;

  /// Диапазон дистанций в группе с тем же финишем, км.
  final double sameFinishMinKm;
  final double sameFinishMaxKm;

  /// Сколько треков в группе имеют ещё и ту же дистанцию (±10%).
  final int sameCourseCount;

  /// Совпадает ли трасса с целью по финишу и дистанции.
  final bool sameCourseAsTarget;

  /// Совпадает ли хотя бы финиш с целью.
  final bool sameFinishAsTarget;

  ReferenceTrackInfo withCounts({
    required int finishCount,
    required double minKm,
    required double maxKm,
    required int courseCount,
  }) {
    return ReferenceTrackInfo(
      track: track,
      sample: sample,
      similarity: similarity,
      finishKey: finishKey,
      sameFinishCount: finishCount,
      sameFinishMinKm: minKm,
      sameFinishMaxKm: maxKm,
      sameCourseCount: courseCount,
      sameCourseAsTarget: sameCourseAsTarget,
      sameFinishAsTarget: sameFinishAsTarget,
    );
  }
}

/// Список треков, отсортированный по похожести на цель.
///
/// Включает и выключенные из модели треки: диалог показывает их, чтобы
/// пользователь мог вернуть галочку.
List<ReferenceTrackInfo> referenceTrackInfos({
  required List<CalibrationTrack> tracks,
  required FactorProfile profile,
  required ReferenceTarget target,
}) {
  final infos = <ReferenceTrackInfo>[];
  for (final track in tracks) {
    if (track.isDnf) continue;
    final sample = referenceSampleFromTrack(track, profile);
    if (sample == null) continue;
    infos.add(
      ReferenceTrackInfo(
        track: track,
        sample: sample,
        similarity: _similarityWeight(sample, target),
        finishKey: _finishKey(sample),
        sameCourseAsTarget: _isTargetCourse(sample, target),
        sameFinishAsTarget: _isTargetFinish(sample, target),
      ),
    );
  }

  final grouped = <String, List<ReferenceTrackInfo>>{};
  for (final info in infos) {
    final key = info.finishKey;
    if (key != null) grouped.putIfAbsent(key, () => []).add(info);
  }

  final result = <ReferenceTrackInfo>[];
  for (final info in infos) {
    final key = info.finishKey;
    final group = key == null ? null : grouped[key];
    if (group == null || group.length <= 1) {
      result.add(info);
      continue;
    }
    var minKm = double.infinity;
    var maxKm = 0.0;
    var courseCount = 0;
    for (final other in group) {
      final km = other.sample.distanceKm;
      if (km < minKm) minKm = km;
      if (km > maxKm) maxKm = km;
      if (_similarDistance(km, info.sample.distanceKm)) courseCount++;
    }
    result.add(
      info.withCounts(
        finishCount: group.length,
        minKm: minKm,
        maxKm: maxKm,
        courseCount: courseCount,
      ),
    );
  }
  result.sort((a, b) => b.similarity.compareTo(a.similarity));
  return result;
}

/// Ключ группы — точка финиша. Без координат финиша остаётся место
/// старта: это приблизительно, но лучше, чем не группировать старые
/// сводки вовсе.
String? _finishKey(ReferenceSample sample) {
  final lat = sample.finishLat;
  final lon = sample.finishLon;
  if (lat != null && lon != null && lat.isFinite && lon.isFinite) {
    return 'f:${(lat * 100).round()}:${(lon * 100).round()}';
  }
  final place = sample.place?.trim().toLowerCase();
  if (place != null && place.isNotEmpty) return 'p:$place';
  return null;
}

bool _similarDistance(double a, double b) {
  if (a <= 0 || b <= 0) return false;
  return (a - b).abs() / math.max(a, b) <= 0.10;
}

bool _isTargetFinish(ReferenceSample sample, ReferenceTarget target) {
  final tLat = target.finishLat;
  final tLon = target.finishLon;
  final sLat = sample.finishLat;
  final sLon = sample.finishLon;
  if (tLat == null || tLon == null || sLat == null || sLon == null) {
    return false;
  }
  return haversineMeters(tLat, tLon, sLat, sLon) <= 1500;
}

bool _isTargetCourse(ReferenceSample sample, ReferenceTarget target) {
  if (!(target.distanceKm > 0)) return false;
  if (!_isTargetFinish(sample, target)) return false;
  return _similarDistance(sample.distanceKm, target.distanceKm);
}

/// Ровный темп трека в реальных условиях записи: обувь уже учтена, покрытие и
/// погода — нет. Отношение нормированного темпа к нему даёт множитель
/// окружения и обуви, которым приводится время. `null` — классов нет.
double? _shoeIncludedFlatPace(CalibrationTrack track, FactorProfile profile) {
  var seconds = 0.0;
  var distance = 0.0;
  for (final entry in track.classes.entries) {
    final aggregate = entry.value;
    if (aggregate.distanceM <= 0 || aggregate.flatSec <= 0) continue;
    final divisor = calibrationShoeFactor(
      shoe: track.shoe,
      scenario: track.scenario,
      surface: entry.key,
      profile: profile,
    );
    seconds += aggregate.flatSec * divisor;
    distance += aggregate.distanceM;
  }
  return distance > 0 ? seconds / distance * 1000 : null;
}

bool _usable(ReferenceSample sample) {
  return sample.distanceKm.isFinite &&
      sample.distanceKm >= 1 &&
      sample.flatPaceSecPerKm.isFinite &&
      sample.flatPaceSecPerKm > 0;
}

ReferenceFit? _fitModel(
  List<ReferenceSample> samples,
  ReferenceTarget target,
  DateTime now,
  ReferenceModelKind kind, {
  double enduranceMultiplier = 1.0,
}) {
  final core = _fitCore(samples, target, now, kind);
  if (core == null) return null;

  final errors = [for (final error in _looErrors(samples, now, kind)) ?error];
  final loo = errors.isEmpty ? 0.15 : _median(errors);
  final band = errors.isEmpty ? 0.15 : _quantile(errors, 0.8);
  final maxDistance = samples
      .map((sample) => sample.distanceKm)
      .reduce(math.max);
  final maxKmEffort = samples.map((sample) => sample.kmEffort).reduce(math.max);
  final extrapolated =
      target.distanceKm > maxDistance * 1.25 ||
      target.kmEffort > maxKmEffort * 1.25;
  final quality = core.n >= 4 && loo <= 0.10 && !extrapolated
      ? PacePredictionQuality.strong
      : PacePredictionQuality.rough;

  return ReferenceFit(
    kind: kind,
    a: core.a,
    b: core.b,
    used: core.n,
    rms: core.rms,
    looError: loo,
    maxDistanceKm: maxDistance,
    maxKmEffort: maxKmEffort,
    extrapolated: extrapolated,
    quality: quality,
    bandError: band,
    enduranceMultiplier: kind == ReferenceModelKind.endurance
        ? enduranceMultiplier
        : 1.0,
  );
}

class _LogFit {
  const _LogFit({
    required this.a,
    required this.b,
    required this.rms,
    required this.n,
  });

  final double a;
  final double b;
  final double rms;
  final int n;
}

/// Взвешенная робастная лог-лог регрессия.
_LogFit? _fitCore(
  List<ReferenceSample> samples,
  ReferenceTarget target,
  DateTime now,
  ReferenceModelKind kind,
) {
  final xs = <double>[];
  final ys = <double>[];
  final base = <double>[];
  final asphalt = <bool>[];
  for (final sample in samples) {
    final double x;
    final double? y;
    switch (kind) {
      case ReferenceModelKind.flat:
        x = sample.distanceKm;
        y = sample.flatSec;
      case ReferenceModelKind.kmEffort:
        x = sample.kmEffort;
        y = sample.movingSec;
      case ReferenceModelKind.endurance:
        x = sample.distanceKm;
        final fresh = sample.freshFlatPaceSecPerKm;
        y = fresh == null || !fresh.isFinite || fresh <= 0
            ? null
            : fresh * sample.distanceKm;
    }
    if (!x.isFinite || x <= 0) continue;
    if (y == null || !y.isFinite || y <= 0) continue;
    xs.add(x);
    ys.add(y);
    base.add(_baseWeight(sample, target, now));
    asphalt.add(sample.isAsphalt);
  }
  if (xs.isEmpty) return null;

  // Форма кривой — по всем трекам, а абсолютный уровень — по асфальту:
  // иначе длинные зимние треки перевешивают быстрый асфальтовый эталон.
  // Если асфальта нет, якорем становится вся выборка.
  final hasAsphalt = asphalt.any((value) => value);
  final anchor = hasAsphalt ? asphalt : List<bool>.filled(asphalt.length, true);

  final distanceLike =
      kind == ReferenceModelKind.flat || kind == ReferenceModelKind.endurance;
  final prior = distanceLike ? 1.06 : 1.0;
  final priorWeight = distanceLike ? 1.5 : 0.5;
  final minB = distanceLike ? 1.06 : 0.70;
  final maxB = distanceLike ? 1.30 : 1.60;

  var weights = List<double>.of(base);
  _LogFit? fit;
  for (var iteration = 0; iteration < 3; iteration++) {
    fit = _fitLog(
      xs,
      ys,
      weights,
      anchor: anchor,
      prior: prior,
      priorWeight: priorWeight,
      minB: minB,
      maxB: maxB,
    );
    if (fit == null) return null;
    if (iteration == 2) break;
    final current = fit;
    final residuals = [
      for (var i = 0; i < xs.length; i++)
        (math.log(ys[i]) - (current.a + current.b * math.log(xs[i]))).abs(),
    ];
    final mad = _median(residuals);
    if (!(mad > 1e-9)) break;
    weights = [
      for (var i = 0; i < xs.length; i++)
        base[i] / (1 + math.pow(residuals[i] / (2.5 * mad), 2).toDouble()),
    ];
  }
  return fit;
}

_LogFit? _fitLog(
  List<double> xs,
  List<double> ys,
  List<double> weights, {
  required List<bool> anchor,
  required double prior,
  required double priorWeight,
  required double minB,
  required double maxB,
}) {
  if (xs.length != ys.length ||
      xs.length != weights.length ||
      xs.length != anchor.length) {
    return null;
  }
  if (xs.isEmpty) return null;

  var wSum = 0.0;
  var xSum = 0.0;
  var ySum = 0.0;
  for (var i = 0; i < xs.length; i++) {
    final w = weights[i];
    if (!w.isFinite || w <= 0) continue;
    wSum += w;
    xSum += w * math.log(xs[i]);
    ySum += w * math.log(ys[i]);
  }
  if (wSum <= 0) return null;
  final xBar = xSum / wSum;
  final yBar = ySum / wSum;

  var sxx = 0.0;
  var sxy = 0.0;
  for (var i = 0; i < xs.length; i++) {
    final w = weights[i];
    if (!w.isFinite || w <= 0) continue;
    final dx = math.log(xs[i]) - xBar;
    final dy = math.log(ys[i]) - yBar;
    sxx += w * dx * dx;
    sxy += w * dx * dy;
  }
  final raw = sxx > 1e-12 ? sxy / sxx : prior;
  final bounded = raw.clamp(0.3, 2.5).toDouble();
  final b = ((wSum * bounded + priorWeight * prior) / (wSum + priorWeight))
      .clamp(minB, maxB)
      .toDouble();

  var aSum = 0.0;
  var aWeight = 0.0;
  for (var i = 0; i < xs.length; i++) {
    final w = weights[i];
    if (!anchor[i] || !w.isFinite || w <= 0) continue;
    aSum += w * (math.log(ys[i]) - b * math.log(xs[i]));
    aWeight += w;
  }
  // Асфальт есть, но его вес обнулился (например, очень старый трек):
  // не оставляем прогноз без свободного члена.
  if (aWeight <= 0) {
    for (var i = 0; i < xs.length; i++) {
      final w = weights[i];
      if (!w.isFinite || w <= 0) continue;
      aSum += w * (math.log(ys[i]) - b * math.log(xs[i]));
      aWeight += w;
    }
  }
  final a = aWeight > 0 ? aSum / aWeight : 0.0;

  var ss = 0.0;
  for (var i = 0; i < xs.length; i++) {
    final w = weights[i];
    if (!w.isFinite || w <= 0) continue;
    final residual = math.log(ys[i]) - (a + b * math.log(xs[i]));
    ss += w * residual * residual;
  }
  return _LogFit(a: a, b: b, rms: math.sqrt(ss / wSum), n: xs.length);
}

/// Относительная ошибка leave-one-out по каждому треку, в порядке [samples].
/// `null` — трек не удалось предсказать (нет времени или мало данных).
List<double?> _looErrors(
  List<ReferenceSample> samples,
  DateTime now,
  ReferenceModelKind kind,
) {
  final errors = List<double?>.filled(samples.length, null);
  for (var i = 0; i < samples.length; i++) {
    final held = samples[i];
    final others = [
      for (var j = 0; j < samples.length; j++)
        if (j != i) samples[j],
    ];
    if (others.isEmpty) continue;
    final target = ReferenceTarget(
      distanceKm: held.distanceKm,
      ascentM: held.ascentM,
      maxEleM: held.maxEleM,
      surfaceShares: held.surfaceShares,
    );
    final fit = _fitCore(others, target, now, kind);
    if (fit == null) continue;

    final double predicted;
    final double actual;
    switch (kind) {
      case ReferenceModelKind.flat:
        predicted = math.exp(fit.a + fit.b * math.log(held.distanceKm));
        actual = held.flatSec;
      case ReferenceModelKind.kmEffort:
        final moving = held.movingSec;
        if (moving == null || moving <= 0) continue;
        predicted = math.exp(fit.a + fit.b * math.log(held.kmEffort));
        actual = moving;
      case ReferenceModelKind.endurance:
        final fresh = held.freshFlatPaceSecPerKm;
        final fatigue = held.enduranceFatigueMultiplier;
        if (fresh == null ||
            !fresh.isFinite ||
            fresh <= 0 ||
            fatigue == null ||
            !fatigue.isFinite ||
            fatigue <= 0) {
          continue;
        }
        // Проверяем именно свежую кривую: множитель усталости этого трека
        // считаем известным из его сегментов (как известны условия цели).
        final freshTime = math.exp(fit.a + fit.b * math.log(held.distanceKm));
        predicted = freshTime * fatigue;
        actual = held.flatSec;
    }
    if (!predicted.isFinite || predicted <= 0 || actual <= 0) continue;
    errors[i] = ((predicted - actual) / actual).abs();
  }
  return errors;
}

/// Выбирает km-effort, если на одних и тех же треках её медианная ошибка
/// меньше плоской не менее чем на [kmSelectionMarginPct] и она лучше хотя бы
/// на двух третях треков.
///
/// Сравниваем парные разности по каждому треку, а не две медианы: так
/// разница относится к одному и тому же забегу. Требование большинства не
/// даёт одному-двум выбросам переключить модель на 8–13 треках.
bool _kmBeatsFlat(List<ReferenceSample> samples, DateTime now) {
  final flat = _looErrors(samples, now, ReferenceModelKind.flat);
  final km = _looErrors(samples, now, ReferenceModelKind.kmEffort);
  final gains = <double>[];
  for (var i = 0; i < samples.length; i++) {
    final f = flat[i];
    final k = km[i];
    if (f != null && k != null) gains.add(f - k);
  }
  if (gains.length < 2) return false;
  final wins = gains.where((gain) => gain > 0).length;
  return _median(gains) > kmSelectionMarginPct && wins * 3 >= gains.length * 2;
}

/// Квантиль по методу ближайшего ранга: `q = 0.8` — ошибку, которой не
/// превышают 80% треков.
double _quantile(List<double> values, double q) {
  final sorted = List<double>.of(values)..sort();
  final rank = (q * sorted.length).ceil().clamp(1, sorted.length);
  return sorted[rank - 1];
}

PacePrediction _prediction(
  ReferenceFit fit,
  List<ReferenceSample> samples,
  ReferenceTarget target,
  double flatPace, {
  int excludedNoWeather = 0,
  double? enduranceFreshPaceSecPerKm,
  double? enduranceCostPerKm,
}) {
  final asphalt = samples.where((sample) => sample.isAsphalt).length;
  return PacePrediction(
    targetKm: target.distanceKm,
    flatPaceSecPerKm: flatPace,
    exponent: fit.kind == ReferenceModelKind.kmEffort ? 1.06 : fit.b,
    quality: fit.quality,
    asphaltTracks: asphalt,
    trailTracks: samples.length - asphalt,
    maxDataKm: fit.maxDistanceKm,
    extrapolated: fit.extrapolated,
    referenceKm: target.distanceKm,
    referenceFlatPaceSecPerKm: flatPace,
    samplesUsed: fit.used,
    model: switch (fit.kind) {
      ReferenceModelKind.flat => PacePredictionModel.flat,
      ReferenceModelKind.kmEffort => PacePredictionModel.kmEffort,
      ReferenceModelKind.endurance => PacePredictionModel.endurance,
    },
    looErrorPct: fit.looError,
    bandErrorPct: fit.bandError,
    excludedNoWeather: excludedNoWeather,
    enduranceFreshPaceSecPerKm: enduranceFreshPaceSecPerKm,
    enduranceCostPerKm: enduranceCostPerKm,
  );
}

double _baseWeight(
  ReferenceSample sample,
  ReferenceTarget target,
  DateTime now,
) {
  var weight = _recencyWeight(sample.date, now);
  weight *= _similarityWeight(sample, target);
  if (sample.gapKm > 0 && sample.distanceKm > 0) {
    final share = sample.gapKm / (sample.distanceKm + sample.gapKm);
    weight *= 1 / (1 + share * 4);
  }
  if (sample.isAsphalt) weight *= 1.1;
  if (_isTargetCourse(sample, target)) {
    weight *= pacePredictionSameCourseWeight;
  }
  return weight;
}

double _recencyWeight(DateTime date, DateTime now) {
  final days = now.difference(date).inDays.abs();
  return math.max(0.05, math.exp(-days / 730));
}

double _similarityWeight(ReferenceSample sample, ReferenceTarget target) {
  if (!(target.distanceKm > 0) || !(sample.distanceKm > 0)) return 1;

  double course;
  double climb;
  if (target.ascentM != null) {
    course = math.exp(
      -(math.log(target.kmEffort / sample.kmEffort)).abs() / 0.35,
    );
    climb = math.exp(-((target.climbPerKm! - sample.climbPerKm).abs()) / 40);
  } else {
    course = math.exp(
      -(math.log(target.distanceKm / sample.distanceKm)).abs() / 0.35,
    );
    climb = 1;
  }

  var surface = 1.0;
  if (target.surfaceShares.isNotEmpty && sample.surfaceShares.isNotEmpty) {
    var dot = 0.0;
    var a = 0.0;
    var b = 0.0;
    for (final type in SurfaceType.values) {
      final x = target.surfaceShares[type] ?? 0;
      final y = sample.surfaceShares[type] ?? 0;
      dot += x * y;
      a += x * x;
      b += y * y;
    }
    if (a > 0 && b > 0) {
      surface = (dot / math.sqrt(a * b)).clamp(0.0, 1.0).toDouble();
      surface = 0.5 + 0.5 * surface;
    }
  }

  var altitude = 1.0;
  final targetMax = target.maxEleM;
  if (targetMax != null && sample.maxEleM != null) {
    altitude = math.exp(-(targetMax - sample.maxEleM!).abs() / 1000);
  }

  return 0.15 + 0.85 * course * climb * surface * altitude;
}

double _median(List<double> values) {
  if (values.isEmpty) return 0;
  final sorted = List<double>.of(values)..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
}
