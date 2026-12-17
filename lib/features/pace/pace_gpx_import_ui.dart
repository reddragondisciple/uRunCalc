import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../core/time_math.dart';
import '../gpx/checkpoint_matching.dart';
import '../gpx/gpx_import.dart';
import '../gpx/gpx_parser.dart';
import '../gpx/plan_math.dart';
import '../gpx/track_parse.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_controller.dart';
import 'pace_calculations.dart';
import 'pace_prediction.dart';
import 'personal_model_selector.dart';
import 'reference_tracks.dart';

/// Ошибка выбора/чтения файла трека. Текст уже готов для показа пользователю.
class TrackFilePickException implements Exception {
  const TrackFilePickException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Проверяет размер файла до чтения. `null` — размер допустим.
String? trackFileTooLargeError(int bytes) {
  if (bytes <= gpxMaxBytes) return null;
  return AppStrings.paceTrackFileTooLarge;
}

/// Выбор файла через системный диалог (`file_selector`).
///
/// Фильтр по расширению `.gpx` на iOS и Android ненадёжен, поэтому разрешаем
/// любой файл: содержимое проверяет парсер и выдаёт понятную ошибку.
class TrackFilePicker {
  TrackFilePicker._();

  /// Возвращает `null`, если пользователь отменил выбор.
  ///
  /// Бросает [TrackFilePickException] с готовым текстом, если системный диалог
  /// не открылся, файл не читается или превышает лимит парсера.
  static Future<PickedTrackFile?> pick() async {
    final XFile? file;
    try {
      file = await openFile(confirmButtonText: AppStrings.paceTrackImportTitle);
    } catch (error) {
      debugPrint('uRunCalc: файловый диалог недоступен: $error');
      throw const TrackFilePickException(AppStrings.paceTrackReadError);
    }
    if (file == null) return null;
    return _read(file);
  }

  /// Выбирает несколько GPX за один системный диалог.
  ///
  /// Пустой список — пользователь отменил выбор. Если не удалось прочитать
  /// конкретный файл, бросает [TrackFilePickException] с его именем.
  static Future<List<PickedTrackFile>> pickMany() async {
    List<XFile> files;
    try {
      files = await openFiles(
        confirmButtonText: AppStrings.paceTrackImportTitle,
      );
    } catch (error) {
      debugPrint('uRunCalc: файловый диалог недоступен: $error');
      throw const TrackFilePickException(AppStrings.paceTrackReadError);
    }
    final result = <PickedTrackFile>[];
    for (final file in files) {
      result.add(await _read(file));
    }
    return result;
  }

  static Future<PickedTrackFile> _read(XFile file) async {
    try {
      // Размер проверяем до чтения, чтобы не тянуть в память гигантский файл.
      final bytes = await file.length();
      final sizeError = trackFileTooLargeError(bytes);
      if (sizeError != null) throw TrackFilePickException(sizeError);

      final content = await file.readAsString();
      // Не все платформы знают длину заранее: проверяем и саму строку.
      final contentError = trackFileTooLargeError(content.length);
      if (contentError != null) throw TrackFilePickException(contentError);

      return PickedTrackFile(name: file.name, content: content);
    } on TrackFilePickException {
      rethrow;
    } catch (error) {
      debugPrint('uRunCalc: не удалось прочитать выбранный файл: $error');
      throw const TrackFilePickException(AppStrings.paceTrackReadError);
    }
  }
}

/// Выбор режима импорта: только финиш или финиш с чекпойнтами.
Future<GpxImportMode?> showImportModeDialog(BuildContext context) {
  return showDialog<GpxImportMode>(
    context: context,
    builder: (dialogContext) {
      return SimpleDialog(
        title: const Text(AppStrings.paceTrackImportModeTitle),
        children: [
          SimpleDialogOption(
            key: const ValueKey('gpx-mode-finish'),
            onPressed: () =>
                Navigator.pop(dialogContext, GpxImportMode.finishOnly),
            child: const Text(AppStrings.paceTrackImportFinishOnly),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(AppStrings.paceTrackImportFinishOnlyHint),
          ),
          SimpleDialogOption(
            key: const ValueKey('gpx-mode-checkpoints'),
            onPressed: () =>
                Navigator.pop(dialogContext, GpxImportMode.checkpoints),
            child: const Text(AppStrings.paceTrackImportCheckpoints),
          ),
        ],
      );
    },
  );
}

/// Подтверждение замены трека в занятом слоте.
Future<bool> confirmTrackOverwrite(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text(AppStrings.paceTrackImportOverwriteTitle),
        content: const Text(AppStrings.paceTrackImportOverwriteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.paceTrackImportReplace),
          ),
        ],
      );
    },
  );
  return result == true;
}

/// Подтверждение разблокировки таблицы перед импортом.
Future<bool> confirmUnlockForImport(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        content: const Text(AppStrings.paceTrackImportNeedsUnlock),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.paceTrackImportUnlockAction),
          ),
        ],
      );
    },
  );
  return result == true;
}

/// Сравнительная таблица: колонка, сейчас, по треку, Δ и флажок.
///
/// Возвращает выбор колонок, которые применить, или `null` при отмене.
Future<List<ColumnChoice>?> showCheckpointCompareDialog(
  BuildContext context, {
  required List<String> labels,
  required List<double> currentKm,
  required List<ColumnSuggestion> suggestions,
  List<CheckpointCandidate> allCandidates = const [],
}) {
  final checked = [for (final s in suggestions) s.checked];
  // Все точки внешнего файла: пользователь выбирает, какую именно проходку
  // применить к колонке. Для обычного импорта список пуст — UI не меняется.
  final options = <_CandidateOption>[
    for (final cand in allCandidates)
      for (final pass in cand.passes)
        _CandidateOption(candidate: cand, pass: pass),
  ]..sort((a, b) => a.pass.distanceM.compareTo(b.pass.distanceM));
  final selected = List<int>.generate(suggestions.length, (column) {
    final pass = suggestions[column].pass;
    if (pass == null) return -1;
    return options.indexWhere((option) => identical(option.pass, pass));
  });

  ColumnSuggestion? chosenSuggestion(int column) {
    if (selected[column] < 0 || selected[column] >= options.length) {
      return null;
    }
    final option = options[selected[column]];
    return ColumnSuggestion(
      column: column,
      candidate: option.candidate,
      pass: option.pass,
      checked: true,
    );
  }

  return showDialog<List<ColumnChoice>>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          return Dialog.fullscreen(
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        AppStrings.paceTrackCompareTitle,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          for (var i = 0; i < suggestions.length; i++)
                            _CompareRow(
                              label: labels[i],
                              currentKm: currentKm[i],
                              suggestion: suggestions[i],
                              checked: checked[i],
                              options: options.isEmpty ? null : options,
                              selected: selected[i],
                              onChanged: options.isEmpty
                                  ? (suggestions[i].pass == null
                                        ? null
                                        : (value) => setState(
                                            () => checked[i] = value,
                                          ))
                                  : (value) => setState(() {
                                      checked[i] = value;
                                      if (value && selected[i] < 0) {
                                        selected[i] = 0;
                                      }
                                    }),
                              onSelected: options.isEmpty
                                  ? null
                                  : (value) => setState(() {
                                      selected[i] = value;
                                      if (value >= 0) checked[i] = true;
                                    }),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text(AppStrings.cancel),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            Navigator.pop(dialogContext, [
                              for (var i = 0; i < suggestions.length; i++)
                                ColumnChoice(
                                  column: i,
                                  pass: options.isEmpty
                                      ? (checked[i] ? suggestions[i] : null)
                                      : (checked[i]
                                            ? chosenSuggestion(i)
                                            : null),
                                ),
                            ]);
                          },
                          child: const Text(AppStrings.paceTrackCompareApply),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Один выбор точки во внешнем GPX: имя + проходка по треку.
class _CandidateOption {
  const _CandidateOption({required this.candidate, required this.pass});

  final CheckpointCandidate candidate;
  final TrackPass pass;

  String get label =>
      '${formatKm(pass.distanceM / 1000)} км · '
      '${candidate.rawName.trim().isEmpty ? AppStrings.trackMapWaypoint : candidate.rawName.trim()}';
}

class _CompareRow extends StatelessWidget {
  const _CompareRow({
    required this.label,
    required this.currentKm,
    required this.suggestion,
    required this.checked,
    required this.onChanged,
    this.options,
    this.selected = -1,
    this.onSelected,
  });

  final String label;
  final double currentKm;
  final ColumnSuggestion suggestion;
  final bool checked;
  final ValueChanged<bool>? onChanged;
  final List<_CandidateOption>? options;
  final int selected;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    final pass = suggestion.pass;
    final trackKm = pass == null ? null : pass.distanceM / 1000;
    final delta = trackKm == null ? null : trackKm - currentKm;
    final subtitle = trackKm == null
        ? AppStrings.paceTrackCompareNoMatch
        : '${suggestion.candidate?.rawName ?? ''}: '
              '${trackKm.toStringAsFixed(2)} км'
              '  Δ ${delta! >= 0 ? '+' : ''}${delta.toStringAsFixed(2)}';
    final choice = options == null
        ? null
        : DropdownButton<int>(
            key: ValueKey('gpx-compare-choice-$label'),
            isExpanded: true,
            value: selected >= 0 && selected < options!.length
                ? selected
                : null,
            hint: const Text(AppStrings.paceTrackCompareNoMatch),
            items: [
              const DropdownMenuItem<int>(
                value: -1,
                child: Text(AppStrings.paceTrackCompareNoMatch),
              ),
              for (var i = 0; i < options!.length; i++)
                DropdownMenuItem<int>(
                  value: i,
                  child: Text(
                    options![i].label,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: onSelected == null
                ? null
                : (value) => onSelected!(value ?? -1),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CheckboxListTile(
          key: ValueKey('gpx-compare-$label'),
          dense: true,
          value: options == null
              ? checked && pass != null
              : checked && selected >= 0,
          onChanged: onChanged == null ? null : (v) => onChanged!(v ?? false),
          title: Text('$label  ${currentKm.toStringAsFixed(2)} км'),
          subtitle: options == null ? Text(subtitle) : null,
        ),
        if (choice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: choice,
          ),
      ],
    );
  }
}

/// Что считать стартом, если начало трека далеко от точки Start.
enum TrackStartChoice { nearestPoint, trackAsIs }

/// Вопрос о старте трека, если расстояние Start → начало трека больше 200 м.
Future<TrackStartChoice?> askTrackStart(BuildContext context) {
  return showDialog<TrackStartChoice>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text(AppStrings.paceTrackStartPromptTitle),
        content: const Text(AppStrings.paceTrackStartPromptBody),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, TrackStartChoice.trackAsIs),
            child: const Text(AppStrings.paceTrackStartAsIs),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, TrackStartChoice.nearestPoint),
            child: const Text(AppStrings.paceTrackStartAtPoint),
          ),
        ],
      );
    },
  );
}

/// Текст ошибки применения импорта для пользователя.
String importErrorText(GpxImportError error) {
  switch (error) {
    case GpxImportError.finishBeforeLastCheckpoint:
      return AppStrings.paceTrackImportFinishBeforeLast;
    case GpxImportError.nonMonotonicDistances:
      return AppStrings.paceTrackImportNonMonotonic;
  }
}

/// Начальные значения диалога плана.
class PlanInputDraft {
  const PlanInputDraft({
    this.mode = PlanInputMode.withAdjustment,
    this.distanceKm,
    this.paceSecPerKm,
    this.adjustedTimeSec,
    this.riegel = true,
    this.useTracks = false,
    this.adjustedByTime = false,
    this.stopsMin = 0,
  });

  final PlanInputMode mode;

  /// Опорная дистанция для «плоских данных». `null` — дистанция маршрута.
  final double? distanceKm;

  /// Начальный темп: плоский для [PlanInputMode.flatData] и ходовой для
  /// [PlanInputMode.withAdjustment].
  final double? paceSecPerKm;

  /// Итоговое время режима «с поправкой», сек. Нужно, когда последним
  /// правили время: из него восстанавливается ходовой темп.
  final double? adjustedTimeSec;

  final bool riegel;
  final bool useTracks;

  /// В режиме «с поправкой» последним правили время, а не темп.
  final bool adjustedByTime;
  final int stopsMin;
}

/// Результат диалога «плоские / с поправкой».
class PlanInputChoice {
  const PlanInputChoice({
    required this.mode,
    required this.stopsMin,
    this.reference,
    this.byTime = false,
    this.value = 0,
    this.personalPrediction,
  });

  final PlanInputMode mode;
  final int stopsMin;

  /// Опорный забег для [PlanInputMode.flatData].
  final PlanReference? reference;

  /// Для [PlanInputMode.withAdjustment]: введено время (`true`) или темп.
  final bool byTime;
  final double value;

  /// Прогноз личной модели, если поля заполнены включённой опцией
  /// «Использовать личную модель по трекам». Нужен, чтобы после
  /// «Пересчитать» подпись плана знала модель и не теряла личный источник.
  final PacePrediction? personalPrediction;
}

/// Строит текст предпросмотра по текущему выбору диалога.
typedef PlanPreviewBuilder = String Function(PlanInputChoice choice);

/// Диалог ввода итога (§7.3): режим, опорный забег, треки, стоянки.
///
/// [routeKm] — дистанция маршрута: к ней приводится опорный забег и в ней
/// измеряется темп режима «с поправкой». [prediction] — прогноз по личным
/// трекам; если он есть, его можно подставить в поля одним переключателем.
Future<PlanInputChoice?> showPlanInputDialog(
  BuildContext context, {
  required double routeKm,
  required PlanPreviewBuilder previewFor,
  PacePrediction? prediction,
  PacePrediction? standardPrediction,
  PacePrediction? endurancePrediction,
  PersonalModelSelection modelSelection = PersonalModelSelection.standard,
  ValueChanged<PersonalModelSelection>? onModelSelectionChanged,
  PlanInputDraft draft = const PlanInputDraft(),
  UltraTourController? tour,
}) {
  return showDialog<PlanInputChoice>(
    context: context,
    builder: (dialogContext) {
      return _PlanInputDialog(
        routeKm: routeKm,
        previewFor: previewFor,
        prediction: prediction,
        standardPrediction: standardPrediction,
        endurancePrediction: endurancePrediction,
        modelSelection: modelSelection,
        onModelSelectionChanged: onModelSelectionChanged,
        draft: draft,
        tour: tour,
      );
    },
  );
}

class _PlanInputDialog extends StatefulWidget {
  const _PlanInputDialog({
    required this.routeKm,
    required this.previewFor,
    required this.prediction,
    this.standardPrediction,
    this.endurancePrediction,
    this.modelSelection = PersonalModelSelection.standard,
    this.onModelSelectionChanged,
    required this.draft,
    this.tour,
  });

  final double routeKm;
  final PlanPreviewBuilder previewFor;
  final PacePrediction? prediction;
  final PacePrediction? standardPrediction;
  final PacePrediction? endurancePrediction;
  final PersonalModelSelection modelSelection;
  final ValueChanged<PersonalModelSelection>? onModelSelectionChanged;
  final PlanInputDraft draft;

  /// Обучающий тур: кнопка «Далее» применяет диалог.
  final UltraTourController? tour;

  @override
  State<_PlanInputDialog> createState() => _PlanInputDialogState();
}

class _PlanInputDialogState extends State<_PlanInputDialog> {
  late PlanInputMode _mode;
  final _stopsController = TextEditingController();
  final _flatDistance = TextEditingController();
  final _flatPace = TextEditingController();
  final _flatTime = TextEditingController();
  final _adjustedPace = TextEditingController();
  final _adjustedTime = TextEditingController();
  late bool _riegel;
  late bool _useTracks;
  late PersonalModelSelection _modelSelection;
  bool _adjustedByTime = false;

  double get _routeKm => widget.routeKm > 0 ? widget.routeKm : 1;

  PacePrediction? get _standardPrediction =>
      widget.standardPrediction ?? widget.prediction;

  PacePrediction? get _endurancePrediction => widget.endurancePrediction;

  PacePrediction? get _activePrediction =>
      _modelSelection == PersonalModelSelection.endurance
      ? (_endurancePrediction ?? _standardPrediction)
      : (_standardPrediction ?? _endurancePrediction);

  bool get _usesPersonalModel => _activePrediction?.samplesUsed != null;

  /// Рекомендуемая из двух личных моделей: доступная и с меньшей ошибкой
  /// leave-one-out. Если личного прогноза нет, корону не показываем.
  PersonalModelSelection? get _recommendedModel {
    final standard = _standardPrediction;
    final endurance = _endurancePrediction;
    final standardAvailable = standard != null && standard.samplesUsed != null;
    final enduranceAvailable =
        endurance != null &&
        endurance.samplesUsed != null &&
        !endurance.enduranceFallback &&
        endurance.model == PacePredictionModel.endurance;
    return recommendedPersonalModel(
      standardAvailable: standardAvailable,
      enduranceAvailable: enduranceAvailable,
      standardError: standard?.looErrorPct,
      enduranceError: endurance?.looErrorPct,
    );
  }

  double get _exponent => _useTracks
      ? (_activePrediction?.exponent ?? pacePredictionPriorExponent)
      : pacePredictionPriorExponent;

  int get _stopsMin => int.tryParse(_stopsController.text.trim()) ?? 0;

  int get _stopsSec => _stopsMin * 60;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    _mode = draft.mode;
    _riegel = draft.riegel;
    _modelSelection = widget.modelSelection;
    _useTracks = draft.useTracks && widget.prediction != null;
    _adjustedByTime = draft.adjustedByTime;
    _stopsController.text = '${draft.stopsMin}';

    final distance = draft.distanceKm ?? _routeKm;
    final pace = draft.paceSecPerKm;
    final time = pace == null ? null : pace * distance;
    _flatDistance.text = PaceTableCalculator.formatDistanceValue(distance);
    _flatPace.text = pace == null ? '' : formatPaceSeconds(pace.round());
    _flatTime.text = time == null ? '' : formatTimeInput(time.round());

    if (draft.adjustedByTime) {
      final sec = draft.adjustedTimeSec;
      _adjustedTime.text = sec == null ? '' : formatTimeInput(sec.round());
      _adjustedPace.text = sec == null
          ? ''
          : formatPaceSeconds(((sec - _stopsSec) / _routeKm).round());
    } else {
      _adjustedPace.text = pace == null ? '' : formatPaceSeconds(pace.round());
      _adjustedTime.text = pace == null
          ? ''
          : formatTimeInput((pace * _routeKm + _stopsSec).round());
    }

    if (_useTracks) _fillFromPrediction();
  }

  @override
  void dispose() {
    _stopsController.dispose();
    _flatDistance.dispose();
    _flatPace.dispose();
    _flatTime.dispose();
    _adjustedPace.dispose();
    _adjustedTime.dispose();
    super.dispose();
  }

  bool get _flatValid {
    final km = parseDecimal(_flatDistance.text);
    final pace = parsePaceInput(_flatPace.text);
    final time = parseTimeInput(_flatTime.text);
    return km != null && km > 0 && pace != null && pace > 0 && time != null;
  }

  bool get _adjustedValid {
    if (_adjustedByTime) {
      final time = parseTimeInput(_adjustedTime.text);
      return time != null && time > _stopsSec;
    }
    final pace = parsePaceInput(_adjustedPace.text);
    return pace != null && pace > 0;
  }

  bool get _canConfirm =>
      _mode == PlanInputMode.flatData ? _flatValid : _adjustedValid;

  PlanInputChoice _buildChoice() {
    if (_mode == PlanInputMode.flatData) {
      final km = parseDecimal(_flatDistance.text) ?? 0;
      final time = parseTimeInput(_flatTime.text) ?? 0;
      final personal = _useTracks && _usesPersonalModel
          ? _activePrediction
          : null;
      return PlanInputChoice(
        mode: _mode,
        stopsMin: _stopsMin,
        reference: km > 0 && time > 0
            ? PlanReference(
                distanceKm: km,
                timeSec: time.toDouble(),
                // Личная модель уже даёт темп на дистанцию маршрута и
                // учитывает падение темпа; Ригель к ней не применяем.
                riegel: personal == null ? _riegel : false,
                exponent: _exponent,
              )
            : null,
        personalPrediction: personal,
      );
    }
    return PlanInputChoice(
      mode: _mode,
      stopsMin: _stopsMin,
      byTime: _adjustedByTime,
      value: _adjustedByTime
          ? (parseTimeInput(_adjustedTime.text) ?? 0).toDouble()
          : (parsePaceInput(_adjustedPace.text) ?? 0).toDouble(),
    );
  }

  void _setText(TextEditingController controller, String text) {
    if (controller.text == text) return;
    controller.text = text;
  }

  /// Подставляет опорный забег из прогноза по трекам.
  void _fillFromPrediction() {
    final prediction = _activePrediction;
    if (prediction == null) return;
    final km = prediction.referenceKm;
    final pace = prediction.referenceFlatPaceSecPerKm.round();
    if (km <= 0 || pace <= 0) return;
    _setText(_flatDistance, PaceTableCalculator.formatDistanceValue(km));
    _setText(_flatPace, formatPaceSeconds(pace));
    _setText(_flatTime, formatTimeInput((km * pace).round()));
    _riegel = !_usesPersonalModel;
  }

  void _selectModel(PersonalModelSelection selection) {
    if (_modelSelection == selection) return;
    setState(() {
      _modelSelection = selection;
      if (_useTracks) _fillFromPrediction();
    });
    widget.onModelSelectionChanged?.call(selection);
  }

  void _onFlatDistanceChanged(String value) {
    final km = parseDecimal(value);
    final pace = parsePaceInput(_flatPace.text);
    if (km != null && km > 0 && pace != null && pace > 0) {
      _setText(_flatTime, formatTimeInput((km * pace).round()));
    }
    setState(() {});
  }

  void _onFlatPaceChanged(String value) {
    final km = parseDecimal(_flatDistance.text);
    final pace = parsePaceInput(value);
    if (km != null && km > 0 && pace != null && pace > 0) {
      _setText(_flatTime, formatTimeInput((km * pace).round()));
    }
    setState(() {});
  }

  void _onFlatTimeChanged(String value) {
    final km = parseDecimal(_flatDistance.text);
    final time = parseTimeInput(value);
    if (km != null && km > 0 && time != null && time > 0) {
      _setText(_flatPace, formatPaceSeconds((time / km).round()));
    }
    setState(() {});
  }

  void _onAdjustedPaceChanged(String value) {
    _adjustedByTime = false;
    final pace = parsePaceInput(value);
    if (pace != null && pace > 0) {
      _setText(
        _adjustedTime,
        formatTimeInput((pace * _routeKm + _stopsSec).round()),
      );
    }
    setState(() {});
  }

  void _onAdjustedTimeChanged(String value) {
    _adjustedByTime = true;
    final time = parseTimeInput(value);
    final moving = time == null ? null : time - _stopsSec;
    if (moving != null && moving > 0) {
      _setText(_adjustedPace, formatPaceSeconds((moving / _routeKm).round()));
    }
    setState(() {});
  }

  void _onStopsChanged(String value) {
    if (!_adjustedByTime) {
      final pace = parsePaceInput(_adjustedPace.text);
      if (pace != null && pace > 0) {
        _setText(
          _adjustedTime,
          formatTimeInput((pace * _routeKm + _stopsSec).round()),
        );
      }
    }
    setState(() {});
  }

  void _applyDistancePreset(String value) {
    _setText(_flatDistance, value);
    _onFlatDistanceChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final choice = _buildChoice();
    final prediction = widget.prediction;
    final tour = widget.tour;
    if (tour != null) {
      tour.bindAdvance(() => Navigator.pop(context, choice));
    }
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: const Text(AppStrings.paceInputModeTitle),
          leading: IconButton(
            tooltip: AppStrings.cancel,
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _modeButtons(),
              const SizedBox(height: 16),
              if (_mode == PlanInputMode.flatData) ...[
                _flatFields(),
                const SizedBox(height: 4),
                SwitchListTile(
                  key: const ValueKey('plan-input-use-tracks'),
                  value: _useTracks,
                  onChanged: prediction == null
                      ? null
                      : (enabled) {
                          setState(() {
                            _useTracks = enabled;
                            if (enabled) _fillFromPrediction();
                          });
                        },
                  title: const Text(AppStrings.paceInputUseTracks),
                  subtitle: Text(
                    prediction == null
                        ? AppStrings.pacePredictionUnavailable
                        : AppStrings.paceInputUseTracksHint,
                  ),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                if (_useTracks && _activePrediction != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 8, bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppStrings.personalModelChoiceTitle,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 4),
                        PersonalModelSelector(
                          key: const ValueKey('plan-input-model-selection'),
                          selection: _modelSelection,
                          recommended: _recommendedModel,
                          crownKeyPrefix: 'plan-input-model',
                          onChanged: _selectModel,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          AppStrings.paceInputModelSwitchHint,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (_modelSelection ==
                                PersonalModelSelection.endurance &&
                            (_endurancePrediction == null ||
                                _endurancePrediction!.enduranceFallback)) ...[
                          const SizedBox(height: 4),
                          Text(
                            AppStrings.personalModelEnduranceFallback,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          _predictionText(_activePrediction!),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
                CheckboxListTile(
                  key: const ValueKey('plan-input-riegel'),
                  value: _useTracks && _usesPersonalModel ? false : _riegel,
                  onChanged: _useTracks && _usesPersonalModel
                      ? null
                      : (value) => setState(() => _riegel = value ?? false),
                  title: const Text(AppStrings.paceInputRiegel),
                  subtitle: Text(
                    _useTracks && _usesPersonalModel
                        ? AppStrings.paceInputRiegelPersonalHint
                        : AppStrings.paceInputRiegelHint,
                  ),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ] else ...[
                _adjustedFields(),
              ],
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('plan-input-stops'),
                controller: _stopsController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: AppStrings.paceInputStopsLabel,
                  isDense: true,
                ),
                onChanged: _onStopsChanged,
              ),
              const SizedBox(height: 12),
              Text(
                widget.previewFor(choice),
                key: const ValueKey('plan-input-preview'),
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(AppStrings.cancel),
                ),
                FilledButton(
                  key: const ValueKey('plan-input-apply'),
                  onPressed: !_canConfirm
                      ? null
                      : () => Navigator.pop(context, _buildChoice()),
                  child: const Text(AppStrings.paceRecalcAction),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Переключатель режимов: подпись всегда видна целиком.
  ///
  /// Кнопки идут во всю ширину: при нехватке места текст переносится на
  /// второй ряд, и кнопка растёт по высоте, а не обрезает подпись.
  Widget _modeButtons() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('plan-input-mode'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final mode in PlanInputMode.values) ...[
          if (mode != PlanInputMode.values.first) const SizedBox(height: 8),
          Semantics(
            selected: _mode == mode,
            child: OutlinedButton(
              key: ValueKey('plan-input-mode-${mode.name}'),
              onPressed: () => setState(() {
                _mode = mode;
                if (mode != PlanInputMode.flatData) _useTracks = false;
              }),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                backgroundColor: _mode == mode
                    ? scheme.secondaryContainer
                    : null,
                foregroundColor: _mode == mode
                    ? scheme.onSecondaryContainer
                    : scheme.onSurface,
                side: BorderSide(
                  color: _mode == mode ? scheme.primary : scheme.outlineVariant,
                ),
                shape: const StadiumBorder(),
              ),
              child: Text(
                _modeLabel(mode),
                textAlign: TextAlign.center,
                softWrap: true,
              ),
            ),
          ),
        ],
      ],
    );
  }

  String _modeLabel(PlanInputMode mode) => switch (mode) {
    PlanInputMode.flatData => AppStrings.paceInputModeFlat,
    PlanInputMode.withAdjustment => AppStrings.paceInputModeAdjusted,
  };

  Widget _flatFields() {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('plan-input-flat-distance'),
                controller: _flatDistance,
                enabled: !_useTracks,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: AppStrings.paceInputDistance,
                  isDense: true,
                ),
                onChanged: _onFlatDistanceChanged,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 2, top: 2),
              child: _distancePresetButton(),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TourAnchor(
          id: 'plan-input-flat-pace',
          child: TextField(
            key: const ValueKey('plan-input-flat-pace'),
            controller: _flatPace,
            enabled: !_useTracks,
            keyboardType: TextInputType.datetime,
            decoration: const InputDecoration(
              labelText: AppStrings.paceInputPace,
              isDense: true,
            ),
            onChanged: _onFlatPaceChanged,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('plan-input-flat-time'),
          controller: _flatTime,
          enabled: !_useTracks,
          keyboardType: TextInputType.datetime,
          decoration: const InputDecoration(
            labelText: AppStrings.paceInputTime,
            isDense: true,
          ),
          onChanged: _onFlatTimeChanged,
        ),
      ],
    );
  }

  Widget _adjustedFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${AppStrings.paceInputRouteDistance}: '
          '${PaceTableCalculator.formatDistanceValue(_routeKm)} '
          '${AppStrings.paceHintKm}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('plan-input-adjusted-pace'),
          controller: _adjustedPace,
          keyboardType: TextInputType.datetime,
          decoration: const InputDecoration(
            labelText: AppStrings.paceInputAdjustedPace,
            isDense: true,
          ),
          onChanged: _onAdjustedPaceChanged,
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('plan-input-adjusted-time'),
          controller: _adjustedTime,
          keyboardType: TextInputType.datetime,
          decoration: const InputDecoration(
            labelText: AppStrings.paceInputAdjustedTime,
            isDense: true,
          ),
          onChanged: _onAdjustedTimeChanged,
        ),
      ],
    );
  }

  /// Готовые дистанции, как в режиме Pace: марафон, полумарафон, 10 и 5 км.
  Widget _distancePresetButton() {
    return PopupMenuButton<String>(
      key: const ValueKey('plan-input-distance-presets'),
      tooltip: AppStrings.paceDistancePresets,
      padding: EdgeInsets.zero,
      enabled: !_useTracks,
      onSelected: _applyDistancePreset,
      itemBuilder: (context) => [
        for (final value in const ['42.195', '21.097', '10', '5'])
          PopupMenuItem<String>(
            key: ValueKey('plan-input-distance-preset-$value'),
            value: value,
            child: Text(switch (value) {
              '42.195' => '$value — ${AppStrings.paceMarathon}',
              '21.097' => '$value — ${AppStrings.paceHalfMarathon}',
              _ => '$value ${AppStrings.paceHintKm}',
            }),
          ),
      ],
      child: Container(
        width: 34,
        height: 40,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Icon(Icons.arrow_drop_down, size: 20),
      ),
    );
  }

  String _predictionText(PacePrediction prediction) {
    final pace = formatPaceSeconds(prediction.flatPaceSecPerKm.round());
    final parts = <String>['${AppStrings.pacePredictionSummary}: $pace /км'];
    final samples = prediction.samplesUsed;
    if (samples != null) {
      parts.add('${AppStrings.pacePredictionTracksBasis}: $samples');
      switch (prediction.model) {
        case PacePredictionModel.flat:
          parts.add(AppStrings.pacePredictionModelFlat);
        case PacePredictionModel.kmEffort:
          parts.add(AppStrings.pacePredictionModelKm);
        case PacePredictionModel.endurance:
          parts.add(AppStrings.pacePredictionModelEndurance);
        case null:
          break;
      }
      final error = prediction.looErrorPct;
      if (error != null) {
        parts.add(
          '${AppStrings.pacePredictionError} ≈ ${(error * 100).round()}%',
        );
        final band = prediction.bandErrorPct ?? error;
        final paceSec = prediction.flatPaceSecPerKm;
        if (band > 0 && paceSec.isFinite && paceSec > 0) {
          final low = formatPaceSeconds((paceSec * (1 - band)).round());
          final high = formatPaceSeconds((paceSec * (1 + band)).round());
          parts.add('${AppStrings.pacePredictionRange} $low–$high');
        }
      }
    } else {
      parts.add(
        '${AppStrings.pacePredictionAsphaltBasis}: ${prediction.asphaltTracks}',
      );
      if (prediction.trailTracks > 0) {
        parts.add(
          '${AppStrings.pacePredictionTrailBasis}: ${prediction.trailTracks}',
        );
      }
    }
    if (prediction.quality == PacePredictionQuality.rough) {
      parts.add(AppStrings.pacePredictionRough);
    }
    if (prediction.extrapolated) {
      parts.add(AppStrings.pacePredictionExtrapolated);
    }
    if (prediction.excludedNoWeather > 0) {
      parts.add(
        '${AppStrings.pacePredictionNoWeather}: ${prediction.excludedNoWeather}',
      );
    }
    return parts.join(' · ');
  }
}

/// Разбирает темп: `м:сс`, `мм:сс` или цифры (`430` = 4:30).
///
/// Цифры без двоеточия короче трёх знаков считаются минутами: `45` = 45:00.
int? parsePaceInput(String text) {
  final value = text.trim();
  if (value.isEmpty) return null;
  if (value.contains(':')) {
    final parts = value.split(':');
    if (parts.length != 2) return null;
    final minutes = int.tryParse(parts[0].trim());
    final seconds = int.tryParse(parts[1].trim());
    if (minutes == null || seconds == null) return null;
    if (minutes < 0 || seconds < 0 || seconds > 59) return null;
    return minutes * 60 + seconds;
  }
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;
  if (digits.length <= 2) {
    final minutes = int.tryParse(digits);
    return minutes == null ? null : minutes * 60;
  }
  final buffer = digits.padLeft(4, '0');
  final minutes = int.tryParse(buffer.substring(0, buffer.length - 2));
  final seconds = int.tryParse(buffer.substring(buffer.length - 2));
  if (minutes == null || seconds == null || seconds > 59) return null;
  return minutes * 60 + seconds;
}

/// Разбирает время: `ч:мм:сс`, `ч:мм`, `мм:сс` или минуты.
///
/// Две части с первым числом больше 23 трактуются как минуты и секунды
/// (`45:00` = 45 минут), иначе — как часы и минуты (`4:30` = 4 ч 30 мин).
int? parseTimeInput(String text) {
  final value = text.trim();
  if (value.isEmpty) return null;
  if (value.contains(':')) {
    final parts = value.split(':');
    if (parts.length == 2) {
      final first = int.tryParse(parts[0].trim());
      final second = int.tryParse(parts[1].trim());
      if (first == null || second == null) return null;
      if (first < 0 || second < 0 || second > 59) return null;
      return first > 23 ? first * 60 + second : first * 3600 + second * 60;
    }
    return parseRaceDuration(value);
  }
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;
  final minutes = int.tryParse(digits);
  return minutes == null ? null : minutes * 60;
}

/// Форматирует время для поля: `ч:мм` или `ч:мм:сс`.
String formatTimeInput(int totalSeconds) {
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final tail = minutes.toString().padLeft(2, '0');
  if (seconds == 0) return '$hours:$tail';
  return '$hours:$tail:${seconds.toString().padLeft(2, '0')}';
}

/// Разбирает время забега: `ч:мм`, `ч:мм:сс` или `д:чч:мм:сс`.
///
/// Две части трактуются как часы и минуты — так удобнее для марафона и
/// ультры. Возвращает секунды или `null`, если формат неверный.
int? parseRaceDuration(String text) {
  final parts = text.trim().split(':');
  if (parts.length < 2 || parts.length > 4) return null;

  final values = <int>[];
  for (final part in parts) {
    final value = int.tryParse(part.trim());
    if (value == null || value < 0) return null;
    values.add(value);
  }

  final ok = switch (values.length) {
    2 => values[1] <= 59,
    3 => values[1] <= 59 && values[2] <= 59,
    _ => values[1] <= 23 && values[2] <= 59 && values[3] <= 59,
  };
  if (!ok) return null;

  final padded = <String>['0', '0', '0', '0'];
  if (values.length == 2) {
    padded[1] = values[0].toString();
    padded[2] = values[1].toString();
  } else if (values.length == 3) {
    padded[1] = values[0].toString();
    padded[2] = values[1].toString();
    padded[3] = values[2].toString();
  } else {
    padded[0] = values[0].toString();
    padded[1] = values[1].toString();
    padded[2] = values[2].toString();
    padded[3] = values[3].toString();
  }
  return parseDurationParts(padded);
}
