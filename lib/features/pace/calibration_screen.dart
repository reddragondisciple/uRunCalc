import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../core/time_math.dart';
import '../../theme/app_colors.dart';
import 'calibration.dart';
import 'calibration_store.dart';
import 'environment_data.dart';
import 'factor_profile.dart';
import 'elevation_chart_view.dart' show formatSurfacePercent, surfaceTypeLabel;
import 'snow_curve_chart.dart';

/// Экран «Калибровка коэффициентов окружения».
///
/// Показывает загруженные личные треки: асфальтовый эталон и для каждого
/// найденного разбором покрытия — треки, которые можно отметить и учесть.
/// Профиль не меняется, пока не нажато «Применить выбранные»; результат
/// возвращается вызывающему экрану.
class CalibrationScreen extends StatefulWidget {
  const CalibrationScreen({super.key, required this.profile});

  final FactorProfile profile;

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  final CalibrationTrackStore _store = CalibrationTrackStore();
  final ScrollController _scroll = ScrollController();

  List<CalibrationTrack> _tracks = [];
  CalibrationReport? _report;
  final Set<SurfaceType> _selectedFactors = {};
  bool _snowSelected = false;

  final Set<String> _baselineSelected = {};
  final Map<SurfaceType, Set<String>> _surfaceSelected = {};
  final Set<String> _snowTracksSelected = {};

  bool _loaded = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final tracks = await _store.load();
    if (!mounted) return;
    setState(() {
      _tracks = tracks;
      _baselineSelected
        ..clear()
        ..addAll([
          for (final track in tracks)
            if (track.isAsphalt) track.id,
        ]);
      final candidates = _surfaceCandidates();
      _surfaceSelected.clear();
      for (final entry in candidates.entries) {
        _surfaceSelected[entry.key] = {
          for (final track in entry.value) track.id,
        };
      }
      _snowTracksSelected
        ..clear()
        ..addAll([for (final track in _snowCandidates()) track.id]);
      _loaded = true;
    });
  }

  List<CalibrationTrack> get _baselineTracks => [
    for (final track in _tracks)
      if (track.isAsphalt) track,
  ];

  Map<SurfaceType, List<CalibrationTrack>> _surfaceCandidates() {
    final result = <SurfaceType, List<CalibrationTrack>>{};
    for (final track in _tracks) {
      if (track.isAsphalt || track.referenceOnly) continue;
      for (final entry in track.classes.entries) {
        if (!isCalibratableSurface(entry.key)) continue;
        if (entry.value.distanceM < calibrationMinClassM ||
            entry.value.flatPaceSecPerKm <= 0) {
          continue;
        }
        result.putIfAbsent(entry.key, () => <CalibrationTrack>[]).add(track);
      }
    }
    return result;
  }

  List<CalibrationTrack> _snowCandidates() => [
    for (final track in _tracks)
      if (!track.referenceOnly && track.snowBins.isNotEmpty) track,
  ];

  Set<SurfaceType> get _selectedSurfaces => {
    for (final entry in _surfaceSelected.entries)
      if (entry.value.isNotEmpty) entry.key,
  };

  bool get _canCalculate =>
      !_busy &&
      _baselineSelected.isNotEmpty &&
      (_selectedSurfaces.isNotEmpty || _snowTracksSelected.isNotEmpty);

  Future<void> _calculate() async {
    if (!_canCalculate) return;
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final report = CalibrationEngine.fit(
      _tracks,
      profile: widget.profile,
      selection: CalibrationTrackSelection(
        baselineIds: Set<String>.of(_baselineSelected),
        surfaceIds: {
          for (final entry in _surfaceSelected.entries)
            entry.key: Set<String>.of(entry.value),
        },
        snowIds: Set<String>.of(_snowTracksSelected),
      ),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _report = report;
      _selectedFactors
        ..clear()
        ..addAll([
          for (final factor in report.factors)
            if (factor.applicable) factor.surface,
        ]);
      _snowSelected = report.snowCurve?.applicable == true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _apply() async {
    final report = _report;
    if (report == null) return;
    final selected = [
      for (final factor in report.factors)
        if (_selectedFactors.contains(factor.surface) && factor.applicable)
          factor,
    ];
    final snow = _snowSelected && report.snowCurve?.applicable == true
        ? report.snowCurve
        : null;
    if (selected.isEmpty && snow == null) return;

    final changes = <SurfaceType, double>{
      for (final factor in selected)
        factor.surface: factor.factor
            .clamp(widget.profile.clampMin, widget.profile.clampMax)
            .toDouble(),
    };
    final lines = <String>[
      for (final factor in selected)
        '${surfaceTypeLabel(factor.surface)}: '
            '${_currentValue(factor.surface).toStringAsFixed(2)} → '
            '${changes[factor.surface]!.toStringAsFixed(2)}',
      if (snow != null && snow.knots.any((knot) => knot.changed)) ...[
        '${AppStrings.calibrationSnowCurveTitle}:',
        for (final knot in snow.knots)
          if (knot.changed)
            AppStrings.calibrationSnowCurveApplyLine(
              _signedTemp(knot.tempC),
              knot.before.toStringAsFixed(2),
              knot.after.toStringAsFixed(2),
              smoothed: !knot.calibrated,
            ),
      ],
    ];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.calibrationApplyTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(AppStrings.calibrationApplyBody),
            const SizedBox(height: 12),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(line),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.apply),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    var updated = widget.profile.withSurfaceFactors(changes);
    if (snow != null) {
      updated = updated.withSnowTempCoeff(snow.proposed);
    }
    Navigator.of(context).pop(updated);
  }

  static String _signedTemp(double value) {
    if (value.abs() < 0.5) return '0';
    final text = value.abs().toStringAsFixed(value.abs() % 1 == 0 ? 0 : 1);
    return value > 0 ? '+$text' : '-$text';
  }

  double _currentValue(SurfaceType surface) =>
      widget.profile.surface[surface] ?? 1.0;

  @override
  Widget build(BuildContext context) {
    final candidates = _surfaceCandidates();
    final snowCandidates = _snowCandidates();
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.calibrationTitle)),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_busy) const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      const _IntroCard(),
                      _BaselineCard(
                        tracks: _baselineTracks,
                        selected: _baselineSelected,
                        onToggle: (id, value) {
                          setState(() {
                            if (value) {
                              _baselineSelected.add(id);
                            } else {
                              _baselineSelected.remove(id);
                            }
                            _report = null;
                          });
                        },
                      ),
                      if (candidates.isEmpty && snowCandidates.isEmpty)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: Text(
                            AppStrings.calibrationNoSurfaces,
                            style: TextStyle(color: Colors.grey),
                          ),
                        ),
                      for (final entry in candidates.entries)
                        _SurfaceCard(
                          surface: entry.key,
                          tracks: entry.value,
                          selected: _surfaceSelected[entry.key] ?? const {},
                          onToggle: (id, value) {
                            setState(() {
                              final set = _surfaceSelected.putIfAbsent(
                                entry.key,
                                () => <String>{},
                              );
                              if (value) {
                                set.add(id);
                              } else {
                                set.remove(id);
                              }
                              _report = null;
                            });
                          },
                        ),
                      if (snowCandidates.isNotEmpty)
                        _SnowSelectionCard(
                          tracks: snowCandidates,
                          selected: _snowTracksSelected,
                          onToggle: (id, value) {
                            setState(() {
                              if (value) {
                                _snowTracksSelected.add(id);
                              } else {
                                _snowTracksSelected.remove(id);
                              }
                              _report = null;
                            });
                          },
                        ),
                      if (_report != null)
                        _ResultsCard(
                          report: _report!,
                          profile: widget.profile,
                          selected: _selectedFactors,
                          snowSelected: _snowSelected,
                          onToggle: (surface, value) {
                            setState(() {
                              if (value) {
                                _selectedFactors.add(surface);
                              } else {
                                _selectedFactors.remove(surface);
                              }
                            });
                          },
                          onToggleSnow: (value) {
                            setState(() => _snowSelected = value);
                          },
                          onApply: _apply,
                        ),
                    ],
                  ),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          key: const ValueKey('calibration-calculate'),
          onPressed: _canCalculate ? _calculate : null,
          icon: const Icon(Icons.calculate_outlined),
          label: const Text(AppStrings.calibrationCalculate),
        ),
      ),
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Text(
          AppStrings.calibrationIntro,
          style: const TextStyle(fontSize: 13, height: 1.35),
        ),
      ),
    );
  }
}

String _dateText(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.'
    '${date.month.toString().padLeft(2, '0')}.${date.year}';

String _trackBaseLine(CalibrationTrack track) =>
    '${_dateText(track.createdAt)} · '
    '${track.movingKm.toStringAsFixed(1)} км · '
    '${formatPaceSeconds(track.flatPaceSecPerKm.round())}/км';

class _BaselineCard extends StatelessWidget {
  const _BaselineCard({
    required this.tracks,
    required this.selected,
    required this.onToggle,
  });

  final List<CalibrationTrack> tracks;
  final Set<String> selected;
  final void Function(String id, bool value) onToggle;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              AppStrings.calibrationBaselineTitle,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              AppStrings.calibrationBaselineHint,
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          if (tracks.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                AppStrings.calibrationNoBaseline,
                style: TextStyle(color: AppColors.warning, fontSize: 12),
              ),
            )
          else
            for (final track in tracks)
              CheckboxListTile(
                key: ValueKey('calibration-baseline-${track.id}'),
                value: selected.contains(track.id),
                onChanged: (value) => onToggle(track.id, value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                title: Text(
                  track.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  _trackBaseLine(track),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
        ],
      ),
    );
  }
}

class _SurfaceCard extends StatelessWidget {
  const _SurfaceCard({
    required this.surface,
    required this.tracks,
    required this.selected,
    required this.onToggle,
  });

  final SurfaceType surface;
  final List<CalibrationTrack> tracks;
  final Set<String> selected;
  final void Function(String id, bool value) onToggle;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: ValueKey('calibration-surface-card-${surface.name}'),
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    surfaceTypeLabel(surface),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
                Text(
                  '${tracks.length}',
                  style: const TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              AppStrings.calibrationSurfacesHint,
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          for (final track in tracks)
            CheckboxListTile(
              key: ValueKey('calibration-surface-${surface.name}-${track.id}'),
              value: selected.contains(track.id),
              onChanged: (value) => onToggle(track.id, value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              title: Text(
                track.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                _surfaceTrackLine(track, surface),
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  static String _surfaceTrackLine(CalibrationTrack track, SurfaceType surface) {
    final aggregate = track.classes[surface];
    final share = (track.surfaceShares[surface] ?? 0) * 100;
    final km = (aggregate?.distanceM ?? 0) / 1000;
    final pace = aggregate?.flatPaceSecPerKm ?? 0;
    return '${_dateText(track.createdAt)} · '
        '${surfaceTypeLabel(surface)} ${km.toStringAsFixed(1)} км · '
        '${formatSurfacePercent(share)} · '
        '${formatPaceSeconds(pace.round())}/км';
  }
}

class _SnowSelectionCard extends StatelessWidget {
  const _SnowSelectionCard({
    required this.tracks,
    required this.selected,
    required this.onToggle,
  });

  final List<CalibrationTrack> tracks;
  final Set<String> selected;
  final void Function(String id, bool value) onToggle;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              AppStrings.calibrationSnowSelectionTitle,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
          ),
          for (final track in tracks)
            CheckboxListTile(
              key: ValueKey('calibration-snow-${track.id}'),
              value: selected.contains(track.id),
              onChanged: (value) => onToggle(track.id, value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              title: Text(
                track.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                _snowTrackLine(track),
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  static String _snowTrackLine(CalibrationTrack track) {
    var snowM = 0.0;
    for (final bin in track.snowBins) {
      snowM += bin.distanceM;
    }
    return '${_dateText(track.createdAt)} · '
        'снега ${(snowM / 1000).toStringAsFixed(1)} км';
  }
}

class _ResultsCard extends StatelessWidget {
  const _ResultsCard({
    required this.report,
    required this.profile,
    required this.selected,
    required this.snowSelected,
    required this.onToggle,
    required this.onToggleSnow,
    required this.onApply,
  });

  final CalibrationReport report;
  final FactorProfile profile;
  final Set<SurfaceType> selected;
  final bool snowSelected;
  final void Function(SurfaceType surface, bool value) onToggle;
  final ValueChanged<bool> onToggleSnow;
  final Future<void> Function() onApply;

  @override
  Widget build(BuildContext context) {
    final snowCurve = report.snowCurve;
    final applicable =
        report.factors.any((factor) => factor.applicable) ||
        (snowCurve?.applicable == true);
    final canApply =
        selected.isNotEmpty || (snowSelected && snowCurve?.applicable == true);
    return Card(
      key: const ValueKey('calibration-results'),
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              AppStrings.calibrationResults,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
          ),
          if (report.warning != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                report.warning!,
                style: const TextStyle(color: AppColors.warning, fontSize: 12),
              ),
            ),
          if (report.factors.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text(
                AppStrings.calibrationFactorHint,
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
          for (final factor in report.factors)
            _FactorTile(
              factor: factor,
              current: profile.surface[factor.surface] ?? 1.0,
              checked: selected.contains(factor.surface),
              onChanged: factor.applicable
                  ? (value) => onToggle(factor.surface, value)
                  : null,
            ),
          if (snowCurve != null)
            SnowCurveCard(
              data: snowCurve,
              profile: profile,
              checked: snowSelected && snowCurve.applicable,
              onChanged: snowCurve.applicable ? onToggleSnow : null,
            ),
          if (applicable)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: const ValueKey('calibration-apply'),
                  onPressed: canApply ? onApply : null,
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text(AppStrings.calibrationApply),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FactorTile extends StatelessWidget {
  const _FactorTile({
    required this.factor,
    required this.current,
    required this.checked,
    required this.onChanged,
  });

  final CalibrationFactor factor;
  final double current;
  final bool checked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final interval = factor.hasInterval
        ? ' [${factor.low!.toStringAsFixed(2)}; '
              '${factor.high!.toStringAsFixed(2)}]'
        : '';
    final method = factor.method == CalibrationMethod.withinTrack
        ? AppStrings.calibrationWithinTrack
        : AppStrings.calibrationBaseline;
    final quality = _qualityLabel(factor.quality);
    final details =
        '$method · ${factor.trackCount} трек(ов) · '
        '${factor.distanceKm.toStringAsFixed(1)} км · $quality';
    final alternative = factor.alternative;
    final alternativeLabel = alternative == null
        ? null
        : alternative.method == CalibrationMethod.withinTrack
        ? AppStrings.calibrationWithinTrack
        : AppStrings.calibrationBaseline;
    final alternativeDetails = alternative == null
        ? null
        : '$alternativeLabel: '
              '${alternative.factor.toStringAsFixed(2)} · '
              '${alternative.trackCount} трек(ов) · '
              '${alternative.distanceKm.toStringAsFixed(1)} км';
    final value =
        '${factor.factor.toStringAsFixed(2)}$interval '
        '(сейчас ${current.toStringAsFixed(2)})';
    final color = _qualityColor(factor.quality);
    return CheckboxListTile(
      key: ValueKey('calibration-factor-${factor.surface.name}'),
      value: checked,
      onChanged: onChanged == null
          ? null
          : (value) => onChanged!(value ?? false),
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(surfaceTypeLabel(factor.surface)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(fontSize: 13)),
          Text(details, style: TextStyle(fontSize: 11, color: color)),
          if (alternativeDetails != null)
            Text(
              alternativeDetails,
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
        ],
      ),
      dense: true,
    );
  }
}

String _qualityLabel(CalibrationQuality quality) => switch (quality) {
  CalibrationQuality.strong => AppStrings.calibrationQualityStrong,
  CalibrationQuality.rough => AppStrings.calibrationQualityRough,
  CalibrationQuality.insufficient => AppStrings.calibrationQualityInsufficient,
};

Color _qualityColor(CalibrationQuality quality) => switch (quality) {
  CalibrationQuality.strong => AppColors.focus,
  CalibrationQuality.rough => AppColors.accent,
  CalibrationQuality.insufficient => Colors.grey,
};
