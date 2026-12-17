/// Диалог личной модели по трекам.
///
/// Показывает, какие треки попали в модель, их `K`, дату, темп и
/// похожесть на цель. Галочка исключает трек из прогноза, но не удаляет
/// сводку. Изменения сохраняются кнопкой «Сохранить».
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../core/time_math.dart';
import '../gpx/gap_model.dart';
import 'calibration.dart';
import 'calibration_store.dart';
import 'environment_data.dart';
import 'factor_profile.dart';
import 'pace_gpx_import_ui.dart';
import 'personal_model_selector.dart';
import 'reference_tracks.dart';

class PersonalModelDialog extends StatefulWidget {
  const PersonalModelDialog({
    super.key,
    required this.tracks,
    required this.profile,
    this.targetKm,
    this.targetAscentM,
    this.targetMaxEleM,
    this.targetSurfaceShares = const {},
    this.targetStartLat,
    this.targetStartLon,
    this.targetFinishLat,
    this.targetFinishLon,
    this.requireWeather = false,
    this.selection = PersonalModelSelection.standard,
  });

  final List<CalibrationTrack> tracks;
  final FactorProfile profile;

  /// Погода цели учитывается: сводки без окружения в модель не входят.
  final bool requireWeather;

  /// Какая из двух личных моделей выбрана в настройках.
  final PersonalModelSelection selection;

  /// Дистанция цели для примера. `null` — берём самый длинный трек.
  final double? targetKm;

  /// `D+` цели, м. `null` — km-effort модель в примере не включается.
  final double? targetAscentM;

  /// Максимальная высота цели, м.
  final double? targetMaxEleM;

  /// Доли покрытия цели.
  final Map<SurfaceType, double> targetSurfaceShares;

  /// Координаты старта цели.
  final double? targetStartLat;
  final double? targetStartLon;

  /// Координаты финиша цели.
  final double? targetFinishLat;
  final double? targetFinishLon;

  @override
  State<PersonalModelDialog> createState() => _PersonalModelDialogState();
}

class _PersonalModelDialogState extends State<PersonalModelDialog> {
  late List<CalibrationTrack> _tracks;
  late ReferenceTarget _target;
  late PersonalModelSelection _selection;
  ReferenceModelResult? _result;

  @override
  void initState() {
    super.initState();
    _tracks = List<CalibrationTrack>.of(widget.tracks);
    _selection = widget.selection;
    _target = ReferenceTarget(
      distanceKm: _displayKm,
      ascentM: widget.targetAscentM,
      maxEleM: widget.targetMaxEleM,
      surfaceShares: widget.targetSurfaceShares,
      startLat: widget.targetStartLat,
      startLon: widget.targetStartLon,
      finishLat: widget.targetFinishLat,
      finishLon: widget.targetFinishLon,
    );
    _recompute();
  }

  double get _displayKm {
    final target = widget.targetKm;
    if (target != null && target.isFinite && target > 0) return target;
    var maxKm = 0.0;
    for (final track in _tracks) {
      if (track.movingKm.isFinite && track.movingKm > maxKm) {
        maxKm = track.movingKm;
      }
    }
    return math.max(10, maxKm);
  }

  void _recompute() {
    final modelTracks = widget.requireWeather
        ? [
            for (final track in _tracks)
              if (hasWeatherForModel(track)) track,
          ]
        : _tracks;
    final samples = referenceSamplesFromTracks(modelTracks, widget.profile);
    _result = fitReferenceModel(
      samples: samples,
      target: _target,
      profile: widget.profile,
      selection: _selection,
    );
  }

  void _selectModel(PersonalModelSelection selection) {
    if (_selection == selection) return;
    setState(() {
      _selection = selection;
      _recompute();
    });
  }

  /// Рекомендуемая модель по текущему сравнению leave-one-out.
  PersonalModelSelection? get _recommendedModel {
    final result = _result;
    return recommendedPersonalModel(
      standardAvailable: result?.standard != null,
      enduranceAvailable: result?.endurance != null,
      standardError: result?.standard?.fit.looError,
      enduranceError: result?.endurance?.fit.looError,
    );
  }

  void _toggle(CalibrationTrack track, bool enabled) {
    final index = _tracks.indexWhere((item) => item.id == track.id);
    if (index < 0 || _tracks[index].modelEnabled == enabled) return;
    setState(() {
      _tracks[index] = _tracks[index].withModelEnabled(enabled);
      _recompute();
    });
  }

  Future<void> _addManual() async {
    final value = await showDialog<_ManualResultValue>(
      context: context,
      builder: (_) => _ManualResultDialog(
        targetKm: _target.distanceKm,
        targetAscentM: widget.targetAscentM,
      ),
    );
    if (value == null || !mounted) return;
    final track = CalibrationTrack(
      id: 'manual-${DateTime.now().microsecondsSinceEpoch}',
      name: value.name,
      scenario: value.scenario,
      totalKm: value.distanceKm,
      movingKm: value.distanceKm,
      ascentM: value.ascentM,
      flatPaceSecPerKm: value.flatPaceSecPerKm,
      classifiedShare: 0,
      timedPaceSecPerKm: value.actualPaceSecPerKm,
      // Время может быть общим: km-effort для ручного результата
      // не строим, чтобы остановки не попали в ходовой темп.
      movingSec: null,
      maxEleM: widget.targetMaxEleM,
      startLat: widget.targetStartLat,
      startLon: widget.targetStartLon,
      finishLat: widget.targetFinishLat,
      finishLon: widget.targetFinishLon,
      modelEnabled: true,
      isDnf: false,
      referenceOnly: true,
      classes: const {},
      createdAt: value.date,
      shoe: ShoeKind.trail,
    );
    setState(() {
      _tracks.add(track);
      _recompute();
    });
  }

  Future<void> _apply() async {
    final store = CalibrationTrackStore();
    await store.save(_tracks);
    await store.savePersonalModelSelection(_selection);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final infos = referenceTrackInfos(
      tracks: _tracks,
      profile: widget.profile,
      target: _target,
    );
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text(AppStrings.personalModelTitle),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppStrings.personalModelHint,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Text(
                AppStrings.personalModelChoiceTitle,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              PersonalModelSelector(
                key: const ValueKey('personal-model-selection'),
                selection: _selection,
                recommended: _recommendedModel,
                crownKeyPrefix: 'personal-model',
                onChanged: _selectModel,
              ),
              const SizedBox(height: 8),
              _summary(context, infos),
              const SizedBox(height: 8),
              if (infos.isEmpty)
                const Text(AppStrings.personalModelNoTracks)
              else
                for (final info in infos)
                  CheckboxListTile(
                    key: ValueKey('personal-model-track-${info.track.id}'),
                    value: info.track.modelEnabled,
                    onChanged: (value) => _toggle(info.track, value ?? true),
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      info.track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      _trackLine(info),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              const SizedBox(height: 4),
              TextButton.icon(
                key: const ValueKey('personal-model-add-manual'),
                onPressed: _addManual,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text(AppStrings.personalModelAddManual),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text(AppStrings.cancel),
        ),
        FilledButton(
          key: const ValueKey('personal-model-apply'),
          onPressed: _apply,
          child: const Text(AppStrings.personalModelApply),
        ),
      ],
    );
  }

  Widget _summary(BuildContext context, List<ReferenceTrackInfo> infos) {
    final theme = Theme.of(context);
    final result = _result;
    final km = _target.distanceKm.toStringAsFixed(1);
    final ascent = widget.targetAscentM;
    final terrain = ascent == null
        ? AppStrings.personalModelNoTerrain
        : 'D+ ${ascent.round()} м';
    final lines = <String>[
      '${AppStrings.personalModelTarget}: $km км, $terrain',
    ];
    if (infos.any((info) => info.sameCourseAsTarget)) {
      lines.add(AppStrings.personalModelSameCourse);
    } else if (infos.any((info) => info.sameFinishAsTarget)) {
      lines.add(AppStrings.personalModelSameFinishTarget);
    }
    if (result == null) {
      lines.add(AppStrings.personalModelNoTracks);
    } else {
      final fit = result.fit;
      final model = switch (fit.kind) {
        ReferenceModelKind.flat => AppStrings.pacePredictionModelFlat,
        ReferenceModelKind.kmEffort => AppStrings.pacePredictionModelKm,
        ReferenceModelKind.endurance => AppStrings.pacePredictionModelEndurance,
      };
      lines.add(
        AppStrings.personalModelSummary(
          model,
          fit.used,
          '${(fit.looError * 100).round()}%',
          fit.b.toStringAsFixed(2),
        ),
      );
      final pace = result.prediction.flatPaceSecPerKm;
      final error = fit.looError;
      final low = formatPaceSeconds((pace * (1 - error)).round());
      final high = formatPaceSeconds((pace * (1 + error)).round());
      lines.add(
        AppStrings.personalModelPrediction(
          formatPaceSeconds(pace.round()),
          '$low–$high',
        ),
      );
      if (result.enduranceUnavailable) {
        lines.add(AppStrings.personalModelEnduranceFallback);
      }
      lines.add(AppStrings.personalModelComparisonTitle);
      final standard = result.standard;
      if (standard != null) {
        lines.add(
          _comparisonLine(
            _standardLabel(standard.fit.kind),
            standard,
            selected: identical(result.fit, standard.fit),
          ),
        );
      }
      final endurance = result.endurance;
      lines.add(
        endurance == null
            ? '${AppStrings.personalModelChoiceEndurance}: '
                  '${AppStrings.personalModelComparisonUnavailable}'
            : _comparisonLine(
                AppStrings.personalModelChoiceEndurance,
                endurance,
                selected: identical(result.fit, endurance.fit),
              ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(lines.join('\n'), style: theme.textTheme.bodySmall),
    );
  }

  String _standardLabel(ReferenceModelKind kind) =>
      kind == ReferenceModelKind.kmEffort
      ? '${AppStrings.personalModelChoiceStandard} '
            '(${AppStrings.pacePredictionModelKm})'
      : '${AppStrings.personalModelChoiceStandard} '
            '(${AppStrings.pacePredictionModelFlat})';

  String _comparisonLine(
    String label,
    ReferenceModelVariant variant, {
    required bool selected,
  }) {
    final pace = formatPaceSeconds(variant.prediction.flatPaceSecPerKm.round());
    final error = '${(variant.fit.looError * 100).round()}%';
    return AppStrings.personalModelComparisonLine(
      label: label,
      pace: pace,
      error: error,
      selected: selected,
    );
  }

  String _trackLine(ReferenceTrackInfo info) {
    final date = info.track.createdAt;
    final day =
        '${date.day.toString().padLeft(2, '0')}.'
        '${date.month.toString().padLeft(2, '0')}.${date.year}';
    final km = info.sample.distanceKm.toStringAsFixed(1);
    final up = info.track.ascentM.round();
    final effort = info.sample.kmEffort.toStringAsFixed(1);
    final pace = formatPaceSeconds(info.sample.flatPaceSecPerKm.round());
    final group = <String>[];
    if (info.sameCourseCount > 1) {
      group.add(AppStrings.personalModelRepeat(info.sameCourseCount - 1));
    }
    if (info.sameFinishCount > info.sameCourseCount) {
      group.add(
        AppStrings.personalModelSameFinish(
          info.sameFinishCount - info.sameCourseCount,
          info.sameFinishMinKm.toStringAsFixed(1),
          info.sameFinishMaxKm.toStringAsFixed(1),
        ),
      );
    }
    final suffix = group.isEmpty ? '' : ' · ${group.join(' · ')}';
    return '$day · $km км · D+ $up м · K $effort · '
        '$pace/км · ${_similarityLabel(info.similarity)}$suffix';
  }

  String _similarityLabel(double similarity) {
    if (similarity >= 0.75) return AppStrings.personalModelSimilarityHigh;
    if (similarity >= 0.5) return AppStrings.personalModelSimilarityMedium;
    return AppStrings.personalModelSimilarityLow;
  }
}

class _ManualResultValue {
  const _ManualResultValue({
    required this.name,
    required this.scenario,
    required this.distanceKm,
    required this.ascentM,
    required this.flatPaceSecPerKm,
    required this.actualPaceSecPerKm,
    required this.date,
  });

  final String name;
  final CalibrationScenario scenario;
  final double distanceKm;
  final double ascentM;
  final double flatPaceSecPerKm;
  final double actualPaceSecPerKm;
  final DateTime date;
}

class _ManualResultDialog extends StatefulWidget {
  const _ManualResultDialog({
    required this.targetKm,
    required this.targetAscentM,
  });

  final double targetKm;
  final double? targetAscentM;

  @override
  State<_ManualResultDialog> createState() => _ManualResultDialogState();
}

class _ManualResultDialogState extends State<_ManualResultDialog> {
  late final TextEditingController _name = TextEditingController(
    text: AppStrings.personalModelManualDefaultName,
  );
  late final TextEditingController _distance = TextEditingController(
    text: widget.targetKm > 0 ? widget.targetKm.toStringAsFixed(2) : '',
  );
  late final TextEditingController _ascent = TextEditingController(
    text: widget.targetAscentM == null
        ? ''
        : widget.targetAscentM!.round().toString(),
  );
  late final TextEditingController _date = TextEditingController(
    text: _dateText(DateTime.now()),
  );
  final TextEditingController _time = TextEditingController();
  final TextEditingController _flat = TextEditingController();
  CalibrationScenario _scenario = CalibrationScenario.snow;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _distance.dispose();
    _ascent.dispose();
    _date.dispose();
    _time.dispose();
    _flat.dispose();
    super.dispose();
  }

  static String _dateText(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static int? _parsePace(String text) {
    final parts = text.trim().split(':');
    if (parts.length == 2) {
      final minutes = int.tryParse(parts[0].trim());
      final seconds = int.tryParse(parts[1].trim());
      if (minutes == null ||
          seconds == null ||
          minutes < 0 ||
          seconds < 0 ||
          seconds > 59) {
        return null;
      }
      return minutes * 60 + seconds;
    }
    if (parts.length == 3) {
      final hours = int.tryParse(parts[0].trim());
      final minutes = int.tryParse(parts[1].trim());
      final seconds = int.tryParse(parts[2].trim());
      if (hours == null ||
          minutes == null ||
          seconds == null ||
          hours < 0 ||
          minutes < 0 ||
          minutes > 59 ||
          seconds < 0 ||
          seconds > 59) {
        return null;
      }
      return hours * 3600 + minutes * 60 + seconds;
    }
    return null;
  }

  void _submit() {
    final distance = parseDecimal(_distance.text);
    final timeSec = parseRaceDuration(_time.text);
    if (distance == null || distance <= 0) {
      setState(() => _error = AppStrings.personalModelManualInvalidDistance);
      return;
    }
    if (timeSec == null || timeSec <= 0) {
      setState(() => _error = AppStrings.personalModelManualInvalidTime);
      return;
    }

    final ascent = parseDecimal(_ascent.text) ?? widget.targetAscentM ?? 0;
    final dateText = _date.text.trim();
    final date = dateText.isEmpty
        ? DateTime.now()
        : DateTime.tryParse(dateText);
    if (date == null) {
      setState(() => _error = AppStrings.personalModelManualInvalidDate);
      return;
    }

    final actualPace = timeSec / distance;
    final flatText = _flat.text.trim();
    final double flatPace;
    if (flatText.isEmpty) {
      final grade = ascent / (distance * 1000);
      flatPace = actualPace / gapFactor(grade);
    } else {
      final parsed = _parsePace(flatText);
      if (parsed == null || parsed <= 0) {
        setState(() => _error = AppStrings.personalModelManualInvalidFlat);
        return;
      }
      flatPace = parsed.toDouble();
    }

    final name = _name.text.trim();
    Navigator.pop(
      context,
      _ManualResultValue(
        name: name.isEmpty ? AppStrings.personalModelManualDefaultName : name,
        scenario: _scenario,
        distanceKm: distance,
        ascentM: ascent,
        flatPaceSecPerKm: flatPace,
        actualPaceSecPerKm: actualPace,
        date: date,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scenarios = [
      for (final scenario in CalibrationScenario.values)
        if (scenario != CalibrationScenario.city &&
            scenario.targetSurface != null)
          scenario,
    ];
    if (!scenarios.contains(_scenario)) _scenario = scenarios.first;

    return AlertDialog(
      title: const Text(AppStrings.personalModelManualTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppStrings.personalModelManualHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('personal-model-manual-name'),
              controller: _name,
              decoration: const InputDecoration(
                labelText: AppStrings.personalModelManualName,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('personal-model-manual-distance'),
              controller: _distance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: AppStrings.personalModelManualDistance,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('personal-model-manual-time'),
              controller: _time,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(
                labelText: AppStrings.personalModelManualTime,
                hintText: '5:02:52',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('personal-model-manual-ascent'),
              controller: _ascent,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: AppStrings.personalModelManualAscent,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('personal-model-manual-date'),
              controller: _date,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(
                labelText: AppStrings.personalModelManualDate,
                hintText: '2025-12-21',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('personal-model-manual-flat'),
              controller: _flat,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(
                labelText: AppStrings.personalModelManualFlat,
                hintText: '6:17',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<CalibrationScenario>(
              key: const ValueKey('personal-model-manual-section'),
              initialValue: _scenario,
              decoration: const InputDecoration(
                labelText: AppStrings.personalModelManualSection,
              ),
              items: [
                for (final scenario in scenarios)
                  DropdownMenuItem(
                    value: scenario,
                    child: Text(scenario.label),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _scenario = value);
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(
                  color: Colors.orangeAccent,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(AppStrings.cancel),
        ),
        FilledButton(
          key: const ValueKey('personal-model-manual-add'),
          onPressed: _submit,
          child: const Text(AppStrings.add),
        ),
      ],
    );
  }
}
