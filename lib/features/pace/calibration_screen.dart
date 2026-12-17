import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../core/time_math.dart';
import '../../theme/app_colors.dart';
import '../gpx/track_parse.dart';
import '../gpx/track_parse_async.dart';
import 'calibration.dart';
import 'calibration_store.dart';
import 'weather_summary.dart';
import 'elevation_chart_view.dart' show surfaceTypeLabel;
import 'environment_data.dart';
import 'environment_service.dart';
import 'factor_profile.dart';
import 'pace_gpx_import_ui.dart';
import 'snow_curve_chart.dart';
import 'pace_prediction.dart';
import 'track_location_provider.dart';

/// Полноэкранный инструмент калибровки по личным трекам.
///
/// Пользователь раскладывает треки по разделам-сценариям, приложение считает
/// ровный темп и предлагает поправки. Профиль не меняется, пока не нажато
/// «Применить выбранные»; результат возвращается вызывающему экрану.
class CalibrationScreen extends StatefulWidget {
  const CalibrationScreen({
    super.key,
    required this.profile,
    this.environmentService,
    this.placeProvider,
  });

  final FactorProfile profile;

  /// Подменяемые сервисы для тестов; в приложении — сетевые провайдеры.
  final EnvironmentService? environmentService;
  final TrackPlaceProvider? placeProvider;

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  final CalibrationTrackStore _store = CalibrationTrackStore();
  late final EnvironmentService _service =
      widget.environmentService ?? EnvironmentService.withDefaultRasters();
  late final TrackPlaceProvider _places =
      widget.placeProvider ?? NominatimPlaceProvider();
  final ScrollController _scroll = ScrollController();

  List<CalibrationTrack> _tracks = [];
  CalibrationReport? _report;
  final Set<SurfaceType> _selected = {};
  bool _snowSelected = false;
  bool _busy = false;
  String _busyLabel = '';
  bool _autoSurface = true;
  bool _loaded = false;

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
    final autoSurface = await _store.loadAutoSurface();
    if (!mounted) return;
    setState(() {
      _tracks = tracks;
      _autoSurface = autoSurface;
      _loaded = true;
    });
  }

  List<CalibrationTrack> _tracksFor(CalibrationScenario scenario) {
    return [
      for (final track in _tracks)
        if (track.scenario == scenario) track,
    ];
  }

  bool get _canCalculate =>
      !_busy &&
      _tracks.any((track) => track.scenario == CalibrationScenario.city) &&
      _tracks.length > 1;

  /// Выбор обуви для пачки треков. `null` — диалог закрыт без выбора;
  /// `unspecified` — обувь неизвестна (нейтральный эталон).
  Future<({bool unspecified, ShoeKind? shoe})?> _pickShoe({
    ShoeKind? initial,
    bool unspecifiedInitial = false,
  }) {
    var selected = initial ?? ShoeKind.trail;
    var unspecified = unspecifiedInitial;
    return showDialog<({bool unspecified, ShoeKind? shoe})>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text(AppStrings.calibrationShoesTitle),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(AppStrings.calibrationShoesHint),
                    const SizedBox(height: 8),
                    RadioGroup<ShoeKind?>(
                      groupValue: unspecified ? null : selected,
                      onChanged: (value) => setDialogState(() {
                        unspecified = value == null;
                        if (value != null) selected = value;
                      }),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RadioListTile<ShoeKind?>(
                            value: null,
                            title: const Text(
                              AppStrings.calibrationShoeUnknown,
                            ),
                          ),
                          for (final kind in ShoeKind.values)
                            RadioListTile<ShoeKind?>(
                              value: kind,
                              title: Text(_shoeLabel(kind)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text(AppStrings.cancel),
                ),
                TextButton(
                  key: const ValueKey('calibration-shoes-apply'),
                  onPressed: () => Navigator.pop(dialogContext, (
                    unspecified: unspecified,
                    shoe: selected,
                  )),
                  child: const Text(AppStrings.apply),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _editShoe(CalibrationTrack track) async {
    final choice = await _pickShoe(
      initial: track.shoe,
      unspecifiedInitial: track.shoe == null,
    );
    if (choice == null || !mounted) return;
    final next = choice.unspecified ? null : choice.shoe;
    if (next == track.shoe) return;
    setState(() {
      final index = _tracks.indexWhere((item) => item.id == track.id);
      if (index >= 0) {
        _tracks[index] = _tracks[index].withShoe(next, widget.profile);
      }
      _report = null;
      _selected.clear();
      _snowSelected = false;
    });
    await _store.save(_tracks);
  }

  Future<void> _toggleModelTrack(CalibrationTrack track, bool enabled) async {
    final index = _tracks.indexWhere((item) => item.id == track.id);
    if (index < 0 || _tracks[index].modelEnabled == enabled) return;
    setState(() {
      _tracks[index] = _tracks[index].withModelEnabled(enabled);
      _report = null;
      _selected.clear();
      _snowSelected = false;
    });
    await _store.save(_tracks);
  }

  Future<void> _toggleDnf(CalibrationTrack track) async {
    final index = _tracks.indexWhere((item) => item.id == track.id);
    if (index < 0) return;
    final next = !_tracks[index].isDnf;
    setState(() {
      var updated = _tracks[index].withDnf(next);
      if (next) updated = updated.withModelEnabled(false);
      _tracks[index] = updated;
      _report = null;
      _selected.clear();
      _snowSelected = false;
    });
    await _store.save(_tracks);
  }

  Future<void> _addTracks(CalibrationScenario scenario) async {
    if (_busy) return;
    final choice = await _pickShoe();
    if (choice == null || !mounted) return;
    final shoe = choice.unspecified ? null : choice.shoe;
    List<PickedTrackFile> files;
    try {
      files = await TrackFilePicker.pickMany();
    } on TrackFilePickException catch (error) {
      _showMessage(error.message);
      return;
    }
    if (files.isEmpty || !mounted) return;

    setState(() {
      _busy = true;
      _busyLabel = 'Читаю треки…';
    });

    final errors = <String>[];
    for (var index = 0; index < files.length; index++) {
      final file = files[index];
      if (!mounted) return;
      setState(() {
        _busyLabel = '${index + 1} из ${files.length}: ${file.name}';
      });

      final parsed = await parseTrackFileAsync(file, withCandidates: false);
      if (!mounted) return;
      if (parsed.parsed == null) {
        errors.add('${file.name}: ${parsed.error}');
        continue;
      }

      final track = parsed.parsed!.track;
      final startSec = track.timesSec.first;
      final startUtc = startSec.isFinite
          ? DateTime.fromMillisecondsSinceEpoch(
              (startSec * 1000).round(),
              isUtc: true,
            )
          : null;

      // Асфальтовый раздел — эталонный забег, а не трек с покрытиями.
      // Достаточно дистанции и времени; OSM, растр и погода не нужны.
      if (scenario == CalibrationScenario.city) {
        final distanceM = track.deviceTotalDistanceM;
        final timeSec = track.deviceTotalTimeSec;
        final id = '${DateTime.now().microsecondsSinceEpoch}-$index';
        final CalibrationBuildResult built;
        if (distanceM != null && timeSec != null) {
          built = buildCalibrationReference(
            id: id,
            name: file.name,
            distanceKm: distanceM / 1000,
            timeSec: timeSec,
            shoe: shoe,
            profile: widget.profile,
            createdAt: startUtc,
            avgHeartRate: track.averageHeartRate,
          );
        } else {
          // В GPX нет расширений устройства: берём ходовой темп по точкам.
          built = buildCalibrationTrack(
            id: id,
            name: file.name,
            scenario: scenario,
            parsed: parsed.parsed!,
            surfaceRuns: const [],
            createdAt: startUtc,
            shoe: shoe,
            profile: widget.profile,
          );
        }
        if (built.track == null) {
          errors.add('${file.name}: ${built.error}');
          continue;
        }
        _tracks.add(built.track!);
        continue;
      }

      // Место старта не зависит от покрытия: запрашиваем его параллельно,
      // чтобы импорт не ждал два сетевых ответа последовательно.
      final placeFuture = _places.lookup(
        lat: track.lats.first,
        lon: track.lons.first,
      );

      var runs = const <SurfaceRun>[];
      var allRuns = const <SurfaceRun>[];
      WeatherSummary? weather;
      final wantsWeather = startUtc != null;
      if (_autoSurface || wantsWeather) {
        setState(() {
          _busyLabel =
              '${index + 1} из ${files.length}: ${file.name} — '
              '${_autoSurface ? 'покрытие' : 'погода'}';
        });
        try {
          final data = await _service.compute(
            parsed: parsed.parsed!,
            settings: EnvironmentSettings(
              surfaceEnabled: _autoSurface,
              weatherEnabled: wantsWeather,
              startUtc: startUtc,
              // Раздел «Снег и лёд» — это укатанный снег/наст; для него
              // снеговой множитель считаем по укатке.
              groomedSnow: scenario == CalibrationScenario.snow,
            ),
            profile: widget.profile,
            flatPaceSecPerKm: 360,
            movingSecAt: (distanceM) =>
                calibrationElapsedSecAt(parsed.parsed!, distanceM),
          );
          allRuns = data.surface;
          if (_autoSurface) runs = allRuns;
          weather = WeatherSummary.fromSamples(data.weather);
        } catch (error) {
          errors.add('${file.name}: $error');
        }
        if (!mounted) return;
      }

      final place = await placeFuture;
      final built = buildCalibrationTrack(
        id: '${DateTime.now().microsecondsSinceEpoch}-$index',
        name: file.name,
        scenario: scenario,
        parsed: parsed.parsed!,
        surfaceRuns: runs,
        snowRuns: allRuns,
        city: place?.city,
        region: place?.region,
        weather: weather,
        shoe: shoe,
        profile: widget.profile,
      );
      if (built.track == null) {
        errors.add('${file.name}: ${built.error}');
        continue;
      }
      _tracks.add(built.track!);
    }

    await _store.save(_tracks);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = '';
      _report = null;
      _selected.clear();
      _snowSelected = false;
    });
    if (errors.isNotEmpty) await _showImportErrors(errors);
  }

  Future<void> _addManualReference() async {
    if (_busy) return;
    final value = await showDialog<_ManualReferenceValue>(
      context: context,
      builder: (_) => const _ManualReferenceDialog(),
    );
    if (value == null || !mounted) return;

    final built = buildCalibrationReference(
      id: 'manual-${DateTime.now().microsecondsSinceEpoch}',
      name: value.name,
      distanceKm: value.distanceKm,
      timeSec: value.timeSec.toDouble(),
      shoe: value.shoe,
      profile: widget.profile,
    );
    if (built.track == null) {
      _showMessage(built.error!);
      return;
    }
    setState(() {
      _tracks.add(built.track!);
      _report = null;
      _selected.clear();
      _snowSelected = false;
    });
    await _store.save(_tracks);
  }

  Future<void> _removeTrack(CalibrationTrack track) async {
    setState(() {
      _tracks.removeWhere((item) => item.id == track.id);
      _report = null;
      _selected.clear();
      _snowSelected = false;
    });
    await _store.save(_tracks);
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.calibrationClearTitle),
        content: const Text(AppStrings.calibrationClearBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.calibrationClearAll),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _tracks = [];
      _report = null;
      _selected.clear();
      _snowSelected = false;
    });
    await _store.save(_tracks);
  }

  Future<void> _calculate() async {
    setState(() {
      _busy = true;
      _busyLabel = 'Считаю коэффициенты…';
    });
    // Даём кадру показать прогресс: регрессия и бутстрэп синхронные.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final report = CalibrationEngine.fit(_tracks, profile: widget.profile);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = '';
      _report = report;
      _selected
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
        if (_selected.contains(factor.surface) && factor.applicable) factor,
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

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _showImportErrors(List<String> errors) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.calibrationImportErrors),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final error in errors)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('• $error'),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text(AppStrings.ok),
          ),
        ],
      ),
    );
  }

  Future<void> _setAutoSurface(bool value) async {
    setState(() => _autoSurface = value);
    await _store.saveAutoSurface(value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.calibrationTitle),
        actions: [
          IconButton(
            key: const ValueKey('calibration-clear'),
            tooltip: AppStrings.calibrationClearAll,
            onPressed: _tracks.isEmpty || _busy ? null : _clearAll,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_busy) const LinearProgressIndicator(minHeight: 2),
                if (_busy)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      _busyLabel,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      const _IntroCard(),
                      SwitchListTile(
                        key: const ValueKey('calibration-auto-surface'),
                        value: _autoSurface,
                        onChanged: _busy ? null : _setAutoSurface,
                        title: const Text(AppStrings.calibrationAutoSurface),
                        subtitle: const Text(
                          AppStrings.calibrationAutoSurfaceHint,
                        ),
                        dense: true,
                      ),
                      for (final scenario in CalibrationScenario.values)
                        _ScenarioCard(
                          scenario: scenario,
                          tracks: _tracksFor(scenario),
                          profile: widget.profile,
                          enabled: !_busy,
                          onAdd: () => _addTracks(scenario),
                          onAddManual: _addManualReference,
                          onRemove: _removeTrack,
                          onEditShoe: _editShoe,
                          onToggleModel: _toggleModelTrack,
                          onToggleDnf: _toggleDnf,
                        ),
                      if (_report != null)
                        _ResultsCard(
                          report: _report!,
                          profile: widget.profile,
                          selected: _selected,
                          snowSelected: _snowSelected,
                          onToggle: (surface, value) {
                            setState(() {
                              if (value) {
                                _selected.add(surface);
                              } else {
                                _selected.remove(surface);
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

class _ScenarioCard extends StatelessWidget {
  const _ScenarioCard({
    required this.scenario,
    required this.tracks,
    required this.profile,
    required this.enabled,
    required this.onAdd,
    required this.onAddManual,
    required this.onRemove,
    required this.onEditShoe,
    required this.onToggleModel,
    required this.onToggleDnf,
  });

  final CalibrationScenario scenario;
  final List<CalibrationTrack> tracks;
  final FactorProfile profile;
  final bool enabled;
  final VoidCallback onAdd;
  final VoidCallback onAddManual;
  final ValueChanged<CalibrationTrack> onRemove;
  final ValueChanged<CalibrationTrack> onEditShoe;
  final void Function(CalibrationTrack track, bool enabled) onToggleModel;
  final ValueChanged<CalibrationTrack> onToggleDnf;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: ValueKey('calibration-section-${scenario.key}'),
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(
              scenario.label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(scenario.hint),
            trailing: Text(
              '${tracks.length}',
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          if (tracks.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                AppStrings.calibrationNoTracks,
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            )
          else
            for (final track in tracks)
              ListTile(
                key: ValueKey('calibration-track-${track.id}'),
                dense: true,
                title: Text(
                  track.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_trackSubtitle(track, profile)),
                    if (_trackClassLine(track, scenario, profile) != null)
                      Text(
                        _trackClassLine(track, scenario, profile)!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    if (track.hasTimeGaps)
                      Text(
                        AppStrings.calibrationTrackGapWarning(
                          track.movingKm.toStringAsFixed(1),
                          track.pathKm.toStringAsFixed(1),
                        ),
                        key: ValueKey('calibration-track-gap-${track.id}'),
                        style: const TextStyle(
                          color: AppColors.warning,
                          fontSize: 12,
                        ),
                      ),
                    if (!track.modelEnabled)
                      Text(
                        AppStrings.calibrationTrackModelOff,
                        key: ValueKey(
                          'calibration-track-model-off-${track.id}',
                        ),
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 12,
                        ),
                      ),
                    if (_trackMeta(track).isNotEmpty)
                      Text(
                        _trackMeta(track),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    TextButton(
                      key: ValueKey('calibration-track-shoe-${track.id}'),
                      onPressed: enabled ? () => onEditShoe(track) : null,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(fontSize: 12),
                      ),
                      child: Text(
                        '${_shoeText(track.shoe)} · '
                        '${AppStrings.calibrationShoeEdit}',
                      ),
                    ),
                    TextButton(
                      key: ValueKey('calibration-track-dnf-${track.id}'),
                      onPressed: enabled ? () => onToggleDnf(track) : null,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(fontSize: 12),
                      ),
                      child: Text(
                        track.isDnf
                            ? AppStrings.calibrationDnfOn
                            : AppStrings.calibrationDnfOff,
                      ),
                    ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Tooltip(
                      message: AppStrings.calibrationTrackModelTooltip,
                      child: Checkbox(
                        key: ValueKey('calibration-track-model-${track.id}'),
                        value: track.modelEnabled,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: enabled
                            ? (value) => onToggleModel(track, value ?? true)
                            : null,
                      ),
                    ),
                    IconButton(
                      tooltip: AppStrings.calibrationDeleteTrack,
                      onPressed: enabled ? () => onRemove(track) : null,
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
              ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    key: ValueKey('calibration-add-${scenario.key}'),
                    onPressed: enabled ? onAdd : null,
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(
                      scenario == CalibrationScenario.city
                          ? AppStrings.calibrationAddReferenceGpx
                          : AppStrings.calibrationAddTracks,
                    ),
                  ),
                  if (scenario == CalibrationScenario.city)
                    TextButton.icon(
                      key: const ValueKey('calibration-add-city-manual'),
                      onPressed: enabled ? onAddManual : null,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text(
                        AppStrings.calibrationAddManualReference,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _trackSubtitle(CalibrationTrack track, FactorProfile profile) {
    final flatPace = asphaltEquivalentFlatPace(track, profile);
    final flat = formatPaceSeconds(flatPace.round());
    final actual = track.actualPaceSecPerKm(profile);
    final normalized = track.shoe != null && track.shoe != ShoeKind.trail;
    final parts = <String>[
      '${track.movingKm.toStringAsFixed(1)} км',
      if (actual != null)
        AppStrings.calibrationPaceActual(formatPaceSeconds(actual.round())),
      AppStrings.calibrationPaceFlat(flat, trail: normalized),
      if (track.referenceOnly)
        AppStrings.calibrationManualResult
      else if (track.hasWeatherNormalization)
        AppStrings.calibrationWeatherNormalized
      else if (track.weather != null && !track.weather!.isNormals)
        AppStrings.calibrationWeatherNotNormalized,
      if (track.fatiguePct != null &&
          track.fatigueStartPaceSecPerKm != null &&
          track.fatigueEndPaceSecPerKm != null)
        AppStrings.calibrationFatigue(
          formatPaceSeconds(track.fatigueStartPaceSecPerKm!.round()),
          formatPaceSeconds(track.fatigueEndPaceSecPerKm!.round()),
          track.fatiguePct!.abs() < 0.5
              ? '0'
              : '${track.fatiguePct! > 0 ? '+' : ''}'
                    '${track.fatiguePct!.toStringAsFixed(0)}%',
        ),
      if (track.ascentM > 0) '+${track.ascentM.round()} м',
      if (track.hasAutoSurface)
        'OSM ${(track.classifiedShare * 100).round()}%'
      else if (track.scenario == CalibrationScenario.city)
        AppStrings.calibrationReference
      else
        'по разделу',
    ];
    return parts.join(' · ');
  }

  /// Строка целевого класса: показывает, какие именно участки попали в
  /// коэффициент. Нужна, когда OSM/растр разбили трек на несколько классов.
  static String? _trackClassLine(
    CalibrationTrack track,
    CalibrationScenario scenario,
    FactorProfile profile,
  ) {
    if (!track.hasAutoSurface) return null;
    final target = scenario.targetSurface;
    if (target == null) return null;
    final aggregate = track.classes[target];
    if (aggregate == null) return null;
    final actual = track.classActualPaceSecPerKm(target, profile);
    final flat = formatPaceSeconds(aggregate.flatPaceSecPerKm.round());
    final normalized = track.shoe != null && track.shoe != ShoeKind.trail;
    final parts = <String>[
      '${surfaceTypeLabel(target)}: '
          '${(aggregate.distanceM / 1000).toStringAsFixed(1)} км',
      if (actual != null)
        AppStrings.calibrationPaceActual(formatPaceSeconds(actual.round())),
      AppStrings.calibrationPaceFlat(flat, trail: normalized),
    ];
    return parts.join(' · ');
  }

  /// Вторая строка карточки: место, пульс и погода. Пустые данные не
  /// показываем, чтобы летний трек не писал «снег 0 см».
  static String _trackMeta(CalibrationTrack track) {
    final parts = <String>[
      if (track.place != null) track.place!,
      if (track.avgHeartRate != null)
        'ср. пульс ${track.avgHeartRate!.round()}',
      if (track.weather != null) _weatherText(track.weather!),
    ];
    return parts.join(' · ');
  }

  static String _weatherText(WeatherSummary weather) {
    final parts = <String>[];
    if (weather.hasTemperature) {
      parts.add(
        '${_number(weather.tempMinC!)}…${_signed(weather.tempMaxC!)} °C',
      );
    }
    if (weather.hasPrecipitation) {
      parts.add('осадки ${_number(weather.precipMm!)} мм');
    }
    if (weather.hasHumidity) {
      parts.add(
        'влажн. ${_number(weather.humidityMinPct!)}–'
        '${_number(weather.humidityMaxPct!)}%',
      );
    }
    if (weather.hasSoilMoisture) {
      parts.add(
        'почва ${_number(weather.soilMoistureMin!, 2)}–'
        '${_number(weather.soilMoistureMax!, 2)}',
      );
    }
    if (weather.hasSnow) {
      parts.add(
        'снег ${_number(weather.snowDepthMinM! * 100)}–'
        '${_number(weather.snowDepthMaxM! * 100)} см',
      );
    }
    if (parts.isEmpty) return '';
    final prefix = weather.isNormals ? 'нормы' : 'погода';
    return '$prefix: ${parts.join(', ')}';
  }

  static String _number(double value, [int decimals = 0]) {
    final text = value.toStringAsFixed(decimals);
    if (!text.contains('.')) return text;
    var trimmed = text;
    while (trimmed.endsWith('0')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.endsWith('.')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static String _signed(double value, [int decimals = 0]) {
    final text = _number(value, decimals);
    return value > 0 ? '+$text' : text;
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
          for (final check in report.checks) _CheckTile(check: check),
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

class _CheckTile extends StatelessWidget {
  const _CheckTile({required this.check});

  final CalibrationCheck check;

  @override
  Widget build(BuildContext context) {
    final interval = check.low != null && check.high != null
        ? ' [${check.low!.toStringAsFixed(2)}; '
              '${check.high!.toStringAsFixed(2)}]'
        : '';
    return ListTile(
      dense: true,
      leading: const Icon(Icons.terrain_outlined),
      title: Text(check.label),
      subtitle: Text(
        '${check.ratio.toStringAsFixed(2)}$interval относительно города · '
        '${check.trackCount} трек(ов) · '
        '${check.distanceKm.toStringAsFixed(1)} км\n'
        '${AppStrings.calibrationMountainCheck}',
        style: const TextStyle(fontSize: 12),
      ),
    );
  }
}

class _ManualReferenceValue {
  const _ManualReferenceValue({
    required this.name,
    required this.distanceKm,
    required this.timeSec,
    required this.shoe,
  });

  final String name;
  final double distanceKm;
  final int timeSec;
  final ShoeKind shoe;
}

class _ManualReferenceDialog extends StatefulWidget {
  const _ManualReferenceDialog();

  @override
  State<_ManualReferenceDialog> createState() => _ManualReferenceDialogState();
}

class _ManualReferenceDialogState extends State<_ManualReferenceDialog> {
  final TextEditingController _name = TextEditingController(
    text: AppStrings.calibrationManualDefaultName,
  );
  final TextEditingController _distance = TextEditingController();
  final TextEditingController _time = TextEditingController();
  ShoeKind _shoe = ShoeKind.trail;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _distance.dispose();
    _time.dispose();
    super.dispose();
  }

  void _submit() {
    final distance = parseDecimal(_distance.text);
    final time = parseRaceDuration(_time.text);
    if (distance == null || distance <= 0) {
      setState(() => _error = AppStrings.calibrationManualInvalidDistance);
      return;
    }
    if (time == null || time <= 0) {
      setState(() => _error = AppStrings.calibrationManualInvalidTime);
      return;
    }
    final name = _name.text.trim();
    Navigator.pop(
      context,
      _ManualReferenceValue(
        name: name.isEmpty ? AppStrings.calibrationManualDefaultName : name,
        distanceKm: distance,
        timeSec: time,
        shoe: _shoe,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(AppStrings.calibrationManualReferenceTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('manual-reference-name'),
              controller: _name,
              decoration: const InputDecoration(
                labelText: AppStrings.calibrationManualName,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('manual-reference-distance'),
              controller: _distance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: AppStrings.calibrationManualDistance,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('manual-reference-time'),
              controller: _time,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(
                labelText: AppStrings.calibrationManualTime,
                hintText: AppStrings.calibrationManualTimeHint,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<ShoeKind>(
              key: const ValueKey('manual-reference-shoe'),
              initialValue: _shoe,
              decoration: const InputDecoration(
                labelText: AppStrings.calibrationShoesTitle,
              ),
              items: [
                for (final kind in ShoeKind.values)
                  DropdownMenuItem(value: kind, child: Text(_shoeLabel(kind))),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _shoe = value);
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.warning, fontSize: 12),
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
          key: const ValueKey('manual-reference-add'),
          onPressed: _submit,
          child: const Text(AppStrings.add),
        ),
      ],
    );
  }
}

String _shoeLabel(ShoeKind kind) => switch (kind) {
  ShoeKind.road => AppStrings.shoeRoad,
  ShoeKind.trail => AppStrings.shoeTrail,
  ShoeKind.spikes => AppStrings.shoeSpikes,
};

String _shoeText(ShoeKind? shoe) =>
    shoe == null ? AppStrings.calibrationShoeUnknown : _shoeLabel(shoe);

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
