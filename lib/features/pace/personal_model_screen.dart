/// Экран личной модели по трекам.
///
/// Показывает, какие треки попали в модель, их `K`, дату, темп и
/// похожесть на цель. Галочка исключает трек из прогноза, но не удаляет
/// сводку. Изменения сохраняются кнопкой «Сохранить».
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../core/time_math.dart';
import 'calibration.dart';
import 'calibration_store.dart';
import 'environment_data.dart';
import 'factor_profile.dart';
import 'personal_model_selector.dart';
import 'reference_tracks.dart';

class PersonalModelScreen extends StatefulWidget {
  const PersonalModelScreen({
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
  State<PersonalModelScreen> createState() => _PersonalModelScreenState();
}

class _PersonalModelScreenState extends State<PersonalModelScreen> {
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

  void _toggleDnf(CalibrationTrack track) {
    final index = _tracks.indexWhere((item) => item.id == track.id);
    if (index < 0) return;
    setState(() {
      final next = !_tracks[index].isDnf;
      var updated = _tracks[index].withDnf(next);
      if (next) updated = updated.withModelEnabled(false);
      _tracks[index] = updated;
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
      includeDnf: true,
    );
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.personalModelTitle)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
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
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_trackLine(info), style: theme.textTheme.bodySmall),
                      TextButton(
                        key: ValueKey('personal-model-dnf-${info.track.id}'),
                        onPressed: () => _toggleDnf(info.track),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(fontSize: 12),
                          foregroundColor: info.track.isDnf
                              ? theme.colorScheme.error
                              : null,
                        ),
                        child: Text(
                          info.track.isDnf
                              ? AppStrings.calibrationDnfOn
                              : AppStrings.calibrationDnfOff,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          key: const ValueKey('personal-model-apply'),
          onPressed: _apply,
          child: const Text(AppStrings.personalModelApply),
        ),
      ),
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
