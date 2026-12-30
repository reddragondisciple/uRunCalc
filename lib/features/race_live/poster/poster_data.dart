/// Данные и показатели для экрана итогов, который пользователь снимает
/// скриншотом. Логика чистая: значения берутся из уже готовых расчётов
/// экрана «Итоги гонки».
library;

import '../../../core/app_strings.dart';
import '../../../core/time_math.dart' show formatPaceSeconds;
import '../../pace/calibration.dart';
import '../race_live_analysis.dart';
import '../race_live_board.dart';
import '../race_live_models.dart';
import '../race_live_time.dart';

/// Группа показателей в списке чекбоксов.
enum PosterFieldGroup { result, track }

/// Показатель, который можно вывести на фон.
enum PosterField {
  chipTime(PosterFieldGroup.result),
  gunTime(PosterFieldGroup.result),
  placeOverall(PosterFieldGroup.result),
  placeGender(PosterFieldGroup.result),
  placeCategory(PosterFieldGroup.result),
  gapWinner(PosterFieldGroup.result),
  gapCategory(PosterFieldGroup.result),
  bib(PosterFieldGroup.result),
  status(PosterFieldGroup.result),
  started(PosterFieldGroup.result),
  finished(PosterFieldGroup.result),
  dnf(PosterFieldGroup.result),
  dsq(PosterFieldGroup.result),
  pace(PosterFieldGroup.track),
  hrAvg(PosterFieldGroup.track),
  hrMax(PosterFieldGroup.track),
  hrDrift(PosterFieldGroup.track),
  movingTime(PosterFieldGroup.track),
  stopsTotal(PosterFieldGroup.track),
  stopsCount(PosterFieldGroup.track),
  longestStop(PosterFieldGroup.track),
  fastestKm(PosterFieldGroup.track),
  slowestKm(PosterFieldGroup.track),
  firstHalf(PosterFieldGroup.track),
  secondHalf(PosterFieldGroup.track),
  fade(PosterFieldGroup.track),
  ascent(PosterFieldGroup.track),
  descent(PosterFieldGroup.track),
  personalRecord(PosterFieldGroup.track),
  previousBest(PosterFieldGroup.track),
  deltaPreviousBest(PosterFieldGroup.track);

  const PosterField(this.group);

  final PosterFieldGroup group;
}

/// Максимум показателей: больше не помещается на открытке читаемо.
const int posterMaxFields = 8;

/// Всё, что нужно для подписей и значений на фоне.
class PosterData {
  const PosterData({
    required this.eventName,
    required this.distanceName,
    required this.board,
    this.analysis,
    this.history,
    this.linkedTrack,
  });

  final String eventName;
  final String distanceName;
  final RaceLiveBoard board;
  final RaceLiveTrackAnalysis? analysis;
  final RaceLiveHistorySummary? history;

  /// Личный трек в библиотеке; `null` — трек не привязан.
  final CalibrationTrack? linkedTrack;

  RaceLiveEntry get user => board.user;
}

String posterFieldGroupLabel(PosterFieldGroup group) => switch (group) {
  PosterFieldGroup.result => AppStrings.raceLivePosterGroupResult,
  PosterFieldGroup.track => AppStrings.raceLivePosterGroupTrack,
};

String posterFieldLabel(PosterField field) => switch (field) {
  PosterField.chipTime => AppStrings.raceLivePosterFieldChipTime,
  PosterField.gunTime => AppStrings.raceLivePosterFieldGunTime,
  PosterField.placeOverall => AppStrings.raceLivePosterFieldPlaceOverall,
  PosterField.placeGender => AppStrings.raceLivePosterFieldPlaceGender,
  PosterField.placeCategory => AppStrings.raceLivePosterFieldPlaceCategory,
  PosterField.gapWinner => AppStrings.raceLivePosterFieldGapWinner,
  PosterField.gapCategory => AppStrings.raceLivePosterFieldGapCategory,
  PosterField.bib => AppStrings.raceLivePosterFieldBib,
  PosterField.status => AppStrings.raceLivePosterFieldStatus,
  PosterField.started => AppStrings.raceLivePosterFieldStarted,
  PosterField.finished => AppStrings.raceLivePosterFieldFinished,
  PosterField.dnf => AppStrings.raceLivePosterFieldDnf,
  PosterField.dsq => AppStrings.raceLivePosterFieldDsq,
  PosterField.pace => AppStrings.raceLivePosterFieldPace,
  PosterField.hrAvg => AppStrings.raceLivePosterFieldHrAvg,
  PosterField.hrMax => AppStrings.raceLivePosterFieldHrMax,
  PosterField.hrDrift => AppStrings.raceLivePosterFieldHrDrift,
  PosterField.movingTime => AppStrings.raceLivePosterFieldMovingTime,
  PosterField.stopsTotal => AppStrings.raceLivePosterFieldStopsTotal,
  PosterField.stopsCount => AppStrings.raceLivePosterFieldStopsCount,
  PosterField.longestStop => AppStrings.raceLivePosterFieldLongestStop,
  PosterField.fastestKm => AppStrings.raceLivePosterFieldFastestKm,
  PosterField.slowestKm => AppStrings.raceLivePosterFieldSlowestKm,
  PosterField.firstHalf => AppStrings.raceLivePosterFieldFirstHalf,
  PosterField.secondHalf => AppStrings.raceLivePosterFieldSecondHalf,
  PosterField.fade => AppStrings.raceLivePosterFieldFade,
  PosterField.ascent => AppStrings.raceLivePosterFieldAscent,
  PosterField.descent => AppStrings.raceLivePosterFieldDescent,
  PosterField.personalRecord => AppStrings.raceLivePosterFieldPersonalRecord,
  PosterField.previousBest => AppStrings.raceLivePosterFieldPreviousBest,
  PosterField.deltaPreviousBest =>
    AppStrings.raceLivePosterFieldDeltaPreviousBest,
};

/// Отформатированное значение или `null`, если для показателя нет данных.
String? posterFieldValue(PosterField field, PosterData data) {
  final user = data.user;
  final stats = data.board.stats;
  final analysis = data.analysis;
  final history = data.history;
  switch (field) {
    case PosterField.chipTime:
      return formatRaceLiveClock(user.chipSeconds);
    case PosterField.gunTime:
      return formatRaceLiveClock(user.gunSeconds);
    case PosterField.placeOverall:
      return _placeValue(user.place, user.placeRaw);
    case PosterField.placeGender:
      return _placeValue(user.genderPlace, user.genderRankRaw);
    case PosterField.placeCategory:
      return _placeValue(
        user.categoryPlace,
        user.categoryRaw,
        detail: user.categoryName,
      );
    case PosterField.gapWinner:
      return formatRaceLiveDifference(data.board.gapToWinnerSeconds);
    case PosterField.gapCategory:
      return formatRaceLiveDifference(data.board.gapToCategoryWinnerSeconds);
    case PosterField.bib:
      return user.displayBib.trim().isEmpty ? null : user.displayBib;
    case PosterField.status:
      return switch (raceLiveEntryStatus(user)) {
        RaceLiveEntryStatus.finished => AppStrings.raceLiveStatusFinish,
        RaceLiveEntryStatus.dnf => AppStrings.raceLiveDnf,
        RaceLiveEntryStatus.dsq => AppStrings.raceLiveDsq,
        RaceLiveEntryStatus.other => AppStrings.raceLiveStatusOther,
      };
    case PosterField.started:
      return stats.started > 0 ? '${stats.started}' : null;
    case PosterField.finished:
      return stats.started > 0 ? '${stats.finished}' : null;
    case PosterField.dnf:
      return stats.started > 0 ? '${stats.dnf}' : null;
    case PosterField.dsq:
      return stats.started > 0 ? '${stats.dsq}' : null;
    case PosterField.pace:
      final pace = user.paceSecondsPerKm;
      return pace == null
          ? null
          : '${formatPaceSeconds(pace)} /${AppStrings.paceHintKm}';
    case PosterField.hrAvg:
      final avg =
          analysis?.track.avgHeartRate ?? data.linkedTrack?.avgHeartRate;
      return avg == null || avg <= 0
          ? null
          : AppStrings.raceLiveHrValue('${avg.round()}');
    case PosterField.hrMax:
      final hr = analysis?.hrMax;
      return hr == null ? null : AppStrings.raceLiveHrValue('$hr');
    case PosterField.hrDrift:
      final drift = analysis?.hrDriftPct;
      if (drift == null) return null;
      return AppStrings.raceLiveDriftValue(
        '${drift >= 0 ? '+' : ''}${drift.toStringAsFixed(1)}',
      );
    case PosterField.movingTime:
      final seconds = analysis?.movingSeconds;
      return seconds == null ? null : formatRaceLiveClock(seconds);
    case PosterField.stopsTotal:
      final analysis = data.analysis;
      if (analysis == null || analysis.totalStopSeconds <= 0) return null;
      return formatRaceLiveClock(analysis.totalStopSeconds);
    case PosterField.stopsCount:
      final analysis = data.analysis;
      if (analysis == null || analysis.stops.isEmpty) return null;
      return '${analysis.stops.length}';
    case PosterField.longestStop:
      final analysis = data.analysis;
      if (analysis == null || analysis.stops.isEmpty) return null;
      return formatRaceLiveClock(analysis.longestStopSeconds);
    case PosterField.fastestKm:
      final split = analysis?.fastestKm;
      return split == null ? null : _kmSplitValue(split);
    case PosterField.slowestKm:
      final split = analysis?.slowestKm;
      return split == null ? null : _kmSplitValue(split);
    case PosterField.firstHalf:
      final seconds = analysis?.firstHalfSeconds;
      return seconds == null ? null : formatRaceLiveClock(seconds);
    case PosterField.secondHalf:
      final seconds = analysis?.secondHalfSeconds;
      return seconds == null ? null : formatRaceLiveClock(seconds);
    case PosterField.fade:
      final fade = analysis?.fadePct;
      if (fade == null) return null;
      return '${fade >= 0 ? '+' : ''}${fade.toStringAsFixed(1)}%';
    case PosterField.ascent:
      final track = data.linkedTrack;
      if (track == null) return null;
      return AppStrings.raceLivePosterMeters(track.ascentM.round());
    case PosterField.descent:
      final descent = data.linkedTrack?.descentM;
      return descent == null
          ? null
          : AppStrings.raceLivePosterMeters(descent.round());
    case PosterField.personalRecord:
      if (history == null ||
          history.previousFinishes <= 0 ||
          !history.isPersonalBest) {
        return null;
      }
      return formatRaceLiveClock(user.chipSeconds) ??
          user.chipSeconds?.toString();
    case PosterField.previousBest:
      if (history == null || history.previousFinishes <= 0) return null;
      return formatRaceLiveClock(history.previousBestSeconds);
    case PosterField.deltaPreviousBest:
      if (history == null || history.previousFinishes <= 0) return null;
      return formatRaceLiveDifference(history.deltaToPreviousBestSeconds);
  }
}

/// Смысловой блок показателей: поля блока всегда стоят рядом — одной
/// строкой или одной колонкой.
class PosterBlock {
  const PosterBlock(this.title, this.fields, {this.column = false});

  final String title;
  final List<PosterField> fields;
  final bool column;
}

/// Порядок блоков и распределение показателей по ним.
const List<PosterBlock> posterBlocks = [
  PosterBlock(AppStrings.raceLivePosterBlockPlaces, [
    PosterField.placeOverall,
    PosterField.placeGender,
    PosterField.placeCategory,
  ]),
  PosterBlock(AppStrings.raceLivePosterBlockGaps, [
    PosterField.gapWinner,
    PosterField.gapCategory,
  ], column: true),
  PosterBlock(AppStrings.raceLivePosterBlockField, [
    PosterField.started,
    PosterField.finished,
    PosterField.dnf,
    PosterField.dsq,
  ]),
  PosterBlock(AppStrings.raceLivePosterBlockPace, [
    PosterField.pace,
    PosterField.fastestKm,
    PosterField.slowestKm,
  ]),
  PosterBlock(AppStrings.raceLivePosterBlockPulse, [
    PosterField.hrAvg,
    PosterField.hrMax,
    PosterField.hrDrift,
  ]),
  PosterBlock(AppStrings.raceLivePosterBlockTrackTime, [
    PosterField.movingTime,
    PosterField.stopsTotal,
  ]),
  PosterBlock(AppStrings.raceLivePosterBlockStops, [
    PosterField.stopsCount,
    PosterField.longestStop,
  ]),
  PosterBlock(AppStrings.raceLivePosterBlockHalves, [
    PosterField.firstHalf,
    PosterField.secondHalf,
    PosterField.fade,
  ]),
  PosterBlock(AppStrings.raceLivePosterBlockElevation, [
    PosterField.ascent,
    PosterField.descent,
  ]),
  PosterBlock(AppStrings.raceLivePosterBlockHistory, [
    PosterField.personalRecord,
    PosterField.previousBest,
    PosterField.deltaPreviousBest,
  ]),
];

/// Доступные поля каждого блока для [data]; пустые блоки не возвращаются.
List<({PosterBlock block, List<PosterField> fields})> posterAvailableBlocks(
  PosterData data,
) {
  final result = <({PosterBlock block, List<PosterField> fields})>[];
  for (final block in posterBlocks) {
    final fields = [
      for (final field in block.fields)
        if (posterFieldValue(field, data) != null) field,
    ];
    if (fields.isNotEmpty) result.add((block: block, fields: fields));
  }
  return result;
}

/// Показатели по умолчанию: главное из результата и темпа.
List<PosterField> posterDefaultFields(PosterData data) {
  const preferred = [
    PosterField.chipTime,
    PosterField.placeOverall,
    PosterField.placeCategory,
    PosterField.pace,
  ];
  final selected = [
    for (final field in preferred)
      if (posterFieldValue(field, data) != null) field,
  ];
  if (selected.isNotEmpty) return selected;
  return [
    for (final field in PosterField.values)
      if (posterFieldValue(field, data) != null) field,
  ].take(3).toList();
}

/// Показатели в порядке приоритета: первый выбранный становится главным.
List<PosterField> posterAvailableFields(
  PosterData data,
  Set<PosterField> selected,
) {
  return [
    for (final field in PosterField.values)
      if (selected.contains(field) && posterFieldValue(field, data) != null)
        field,
  ];
}

String? _placeValue(int? place, String raw, {String? detail}) {
  String? value;
  if (place != null) {
    value = '$place';
  } else {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final upper = text.toUpperCase();
    if (upper.startsWith('DNF')) {
      value = AppStrings.raceLiveDnf;
    } else if (upper.startsWith('DSQ')) {
      value = AppStrings.raceLiveDsq;
    } else {
      value = text;
    }
  }
  final extra = detail?.trim() ?? '';
  return extra.isEmpty ? value : '$value · $extra';
}

String _kmSplitValue(RaceLiveKmSplit split) {
  final km = formatRaceLiveKm(split.km.toDouble()) ?? split.km.toString();
  return '$km ${AppStrings.paceHintKm} · '
      '${formatPaceSeconds(split.paceSeconds)}';
}
