import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../core/time_math.dart';
import '../../theme/app_colors.dart';
import '../gpx/track_parse.dart';
import '../gpx/track_parse_async.dart';
import 'calibration.dart';
import 'calibration_screen.dart';
import 'calibration_store.dart';
import 'elevation_chart_view.dart' show formatSurfacePercent, surfaceTypeLabel;
import 'environment_data.dart';
import 'environment_service.dart';
import 'factor_profile.dart';
import 'pace_gpx_import_ui.dart';
import 'pace_prediction.dart';
import 'personal_model_screen.dart';
import 'reference_tracks.dart';
import 'personal_track_source_store.dart';
import 'track_location_provider.dart';
import 'track_weather_backfill.dart';
import 'weather_provider.dart';
import 'weather_summary.dart';

/// Экран «Личные треки»: загрузка, разбор и представление треков.
///
/// Сверху — переходы к калибровке коэффициентов окружения и личной модели.
/// Ниже два раздела: «Асфальт» (ручной ввод или GPX) и «Трейл» (GPX с
/// разбором покрытия OSM/WorldCover).
class PersonalTracksScreen extends StatefulWidget {
  const PersonalTracksScreen({
    super.key,
    required this.profile,
    this.requireWeather = false,
    this.targetKm,
    this.targetAscentM,
    this.targetMaxEleM,
    this.targetSurfaceShares = const {},
    this.targetStartLat,
    this.targetStartLon,
    this.targetFinishLat,
    this.targetFinishLon,
    this.selection = PersonalModelSelection.standard,
    this.environmentService,
    this.placeProvider,
    this.sourceStore,
    this.historicalWeather,
  });

  final FactorProfile profile;

  /// Погода цели учитывается: сводки без окружения в модель не входят.
  final bool requireWeather;
  final double? targetKm;
  final double? targetAscentM;
  final double? targetMaxEleM;
  final Map<SurfaceType, double> targetSurfaceShares;
  final double? targetStartLat;
  final double? targetStartLon;
  final double? targetFinishLat;
  final double? targetFinishLon;
  final PersonalModelSelection selection;

  /// Подменяемые сервисы для тестов.
  final EnvironmentService? environmentService;
  final TrackPlaceProvider? placeProvider;
  final PersonalTrackSourceStore? sourceStore;
  final WeatherProvider? historicalWeather;

  @override
  State<PersonalTracksScreen> createState() => _PersonalTracksScreenState();
}

class _PersonalTracksScreenState extends State<PersonalTracksScreen> {
  final CalibrationTrackStore _store = CalibrationTrackStore();
  late final EnvironmentService _service =
      widget.environmentService ?? EnvironmentService.withDefaultRasters();
  late final TrackPlaceProvider _places =
      widget.placeProvider ?? NominatimPlaceProvider();
  late PersonalModelSelection _selection = widget.selection;

  late FactorProfile _profile = widget.profile;
  List<CalibrationTrack> _tracks = [];
  bool _loaded = false;
  bool _busy = false;
  String _busyLabel = '';
  bool _changed = false;
  PersonalTrackSourceStore? _sourceStore;
  WeatherProvider? _weather;
  final Set<String> _weatherFailedIds = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tracks = await _store.load();
    if (!mounted) return;
    setState(() {
      _tracks = tracks;
      _loaded = true;
    });
  }

  Future<PersonalTrackSourceStore> _sources() async {
    final injected = widget.sourceStore;
    if (injected != null) return injected;
    final existing = _sourceStore;
    if (existing != null) return existing;
    try {
      final opened = await openPersonalTrackSourceStore();
      _sourceStore = opened;
      return opened;
    } catch (_) {
      final memory = MemoryPersonalTrackSourceStore();
      _sourceStore = memory;
      return memory;
    }
  }

  Future<void> _save() => _store.save(_tracks);

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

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
    if (_busy) return;
    final choice = await _pickShoe(
      initial: track.shoe,
      unspecifiedInitial: track.shoe == null,
    );
    if (choice == null || !mounted) return;
    final next = choice.unspecified ? null : choice.shoe;
    if (next == track.shoe) return;
    final index = _tracks.indexWhere((item) => item.id == track.id);
    if (index < 0) return;
    setState(() {
      _tracks[index] = _tracks[index].withShoe(next, _profile);
    });
    await _save();
  }

  Future<void> _removeTrack(CalibrationTrack track) async {
    if (_busy) return;
    setState(() {
      _tracks.removeWhere((item) => item.id == track.id);
    });
    await _save();
    try {
      final sources = await _sources();
      await sources.delete(track.id);
    } catch (_) {
      // Исходник мог не сохраняться: удаление сводки уже прошло.
    }
  }

  Future<void> _addAsphaltGpx() async {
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
      _busyLabel = AppStrings.personalTracksBusyFiles;
    });
    final errors = <String>[];
    for (var index = 0; index < files.length; index++) {
      final file = files[index];
      if (!mounted) return;
      setState(() {
        _busyLabel = AppStrings.personalTracksBusyFile(
          index + 1,
          files.length,
          file.name,
        );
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
      final id = '${DateTime.now().microsecondsSinceEpoch}-$index';
      final distanceM = track.deviceTotalDistanceM;
      final timeSec = track.deviceTotalTimeSec;
      final CalibrationBuildResult built;
      if (distanceM != null && timeSec != null) {
        built = buildCalibrationReference(
          id: id,
          name: file.name,
          distanceKm: distanceM / 1000,
          timeSec: timeSec,
          shoe: shoe,
          profile: _profile,
          createdAt: startUtc,
          avgHeartRate: track.averageHeartRate,
        );
      } else {
        built = buildCalibrationTrack(
          id: id,
          name: file.name,
          kind: CalibrationTrackKind.asphalt,
          parsed: parsed.parsed!,
          shoe: shoe,
          profile: _profile,
          createdAt: startUtc,
        );
      }
      if (built.track == null) {
        errors.add('${file.name}: ${built.error}');
        continue;
      }
      _tracks.add(built.track!);
    }
    await _save();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = '';
    });
    if (errors.isNotEmpty) await _showImportErrors(errors);
  }

  Future<void> _addTrailGpx() async {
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
      _busyLabel = AppStrings.personalTracksBusyFiles;
    });
    final errors = <String>[];
    for (var index = 0; index < files.length; index++) {
      final file = files[index];
      if (!mounted) return;
      setState(() {
        _busyLabel = AppStrings.personalTracksBusyFile(
          index + 1,
          files.length,
          file.name,
        );
      });
      final parsed = await parseTrackFileAsync(file, withCandidates: false);
      if (!mounted) return;
      if (parsed.parsed == null) {
        errors.add('${file.name}: ${parsed.error}');
        continue;
      }
      final startSec = parsed.parsed!.track.timesSec.first;
      final startUtc = startSec.isFinite
          ? DateTime.fromMillisecondsSinceEpoch(
              (startSec * 1000).round(),
              isUtc: true,
            )
          : null;
      setState(() {
        _busyLabel = AppStrings.personalTracksBusyAnalyze(
          index + 1,
          files.length,
          file.name,
        );
      });
      final track = parsed.parsed!.track;
      final placeFuture = _places.lookup(
        lat: track.lats.first,
        lon: track.lons.first,
      );
      var runs = const <SurfaceRun>[];
      WeatherSummary? weather;
      if (startUtc != null) {
        try {
          final data = await _service.compute(
            parsed: parsed.parsed!,
            settings: EnvironmentSettings(
              surfaceEnabled: true,
              weatherEnabled: true,
              startUtc: startUtc,
            ),
            profile: _profile,
            flatPaceSecPerKm: 360,
            movingSecAt: (distanceM) =>
                calibrationElapsedSecAt(parsed.parsed!, distanceM),
          );
          runs = data.surface;
          weather = WeatherSummary.fromSamples(data.weather);
        } catch (_) {
          // Сеть недоступна: трек сохранится неразобранным, исходник
          // останется для кнопки «Разобрать ещё раз».
          runs = const <SurfaceRun>[];
          weather = null;
        }
        if (!mounted) return;
      }
      final place = await placeFuture;
      final built = buildCalibrationTrack(
        id: '${DateTime.now().microsecondsSinceEpoch}-$index',
        name: file.name,
        kind: CalibrationTrackKind.trail,
        parsed: parsed.parsed!,
        surfaceRuns: runs,
        snowRuns: runs,
        city: place?.city,
        region: place?.region,
        weather: weather,
        shoe: shoe,
        profile: _profile,
        createdAt: startUtc,
      );
      if (built.track == null) {
        errors.add('${file.name}: ${built.error}');
        continue;
      }
      final added = built.track!;
      _tracks.add(added);
      if (!added.hasAutoSurface) {
        try {
          await (await _sources()).write(added.id, file.content);
        } catch (_) {
          // Не смогли сохранить исходник: трек всё равно остаётся в списке.
        }
      }
    }
    await _save();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = '';
    });
    if (errors.isNotEmpty) await _showImportErrors(errors);
  }

  Future<void> _reanalyze(CalibrationTrack track) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = AppStrings.personalTracksReanalyzing(track.name);
    });
    try {
      final sources = await _sources();
      final content = await sources.read(track.id);
      if (content == null) {
        _showMessage(AppStrings.personalTracksSourceMissing);
        return;
      }
      final parsed = parseTrackFile(
        PickedTrackFile(name: track.name, content: content),
        withCandidates: false,
      );
      if (parsed.parsed == null) {
        _showMessage(AppStrings.personalTracksReanalysisFailed);
        return;
      }
      final startUtc = track.createdAt.toUtc();
      final rawTrack = parsed.parsed!.track;
      final placeFuture = rawTrack.lats.isNotEmpty
          ? _places.lookup(lat: rawTrack.lats.first, lon: rawTrack.lons.first)
          : Future<TrackPlace?>.value(null);
      var runs = const <SurfaceRun>[];
      WeatherSummary? weather;
      try {
        final data = await _service.compute(
          parsed: parsed.parsed!,
          settings: EnvironmentSettings(
            surfaceEnabled: true,
            weatherEnabled: true,
            startUtc: startUtc,
          ),
          profile: _profile,
          flatPaceSecPerKm: 360,
          movingSecAt: (distanceM) =>
              calibrationElapsedSecAt(parsed.parsed!, distanceM),
        );
        runs = data.surface;
        weather = WeatherSummary.fromSamples(data.weather);
      } catch (_) {
        _showMessage(AppStrings.personalTracksReanalysisFailed);
        return;
      }
      if (!mounted) return;
      final place = await placeFuture;
      final built = buildCalibrationTrack(
        id: track.id,
        name: track.name,
        kind: CalibrationTrackKind.trail,
        parsed: parsed.parsed!,
        surfaceRuns: runs,
        snowRuns: runs,
        city: place?.city,
        region: place?.region,
        weather: weather,
        shoe: track.shoe,
        profile: _profile,
        createdAt: track.createdAt,
        modelEnabled: track.modelEnabled,
        isDnf: track.isDnf,
      );
      if (built.track == null || !built.track!.hasAutoSurface) {
        _showMessage(AppStrings.personalTracksReanalysisFailed);
        return;
      }
      final index = _tracks.indexWhere((item) => item.id == track.id);
      if (index < 0) return;
      setState(() {
        _tracks[index] = built.track!;
      });
      await _save();
      await sources.delete(track.id);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = '';
        });
      }
    }
  }

  Future<void> _addManualAsphalt() async {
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
      profile: _profile,
      createdAt: value.date,
    );
    if (built.track == null) {
      _showMessage(built.error!);
      return;
    }
    setState(() {
      _tracks.add(built.track!);
    });
    await _save();
  }

  Future<void> _openCalibration() async {
    if (_busy) return;
    final updated = await Navigator.of(context).push<FactorProfile>(
      MaterialPageRoute(builder: (_) => CalibrationScreen(profile: _profile)),
    );
    if (updated == null || !mounted) return;
    await FactorProfileStore().save(updated);
    if (!mounted) return;
    final tracks = await _store.load();
    if (!mounted) return;
    setState(() {
      _profile = updated;
      _tracks = tracks;
      _changed = true;
    });
    _showMessage(AppStrings.calibrationApplied);
  }

  Future<void> _openModel() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = AppStrings.personalTracksBusyFiles;
    });
    final provider =
        widget.historicalWeather ?? (_weather ??= historicalWeatherProvider());
    final result = await backfillTrackWeather(
      tracks: _tracks,
      provider: provider,
      profile: _profile,
      skipIds: _weatherFailedIds,
    );
    _weatherFailedIds.addAll(result.failedIds);
    _tracks = result.tracks;
    if (result.updated > 0) await _save();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = '';
    });
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PersonalModelScreen(
          tracks: _tracks,
          profile: _profile,
          requireWeather: widget.requireWeather,
          selection: _selection,
          targetKm: widget.targetKm,
          targetAscentM: widget.targetAscentM,
          targetMaxEleM: widget.targetMaxEleM,
          targetSurfaceShares: widget.targetSurfaceShares,
          targetStartLat: widget.targetStartLat,
          targetStartLon: widget.targetStartLon,
          targetFinishLat: widget.targetFinishLat,
          targetFinishLon: widget.targetFinishLon,
        ),
      ),
    );
    if (changed == true && mounted) {
      final tracks = await _store.load();
      final selection = await _store.loadPersonalModelSelection();
      if (!mounted) return;
      setState(() {
        _tracks = tracks;
        _selection = selection;
        _changed = true;
      });
      _showMessage(AppStrings.personalModelApplied);
    }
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

  @override
  Widget build(BuildContext context) {
    final asphalt = [
      for (final track in _tracks)
        if (track.isAsphalt) track,
    ];
    final trail = [
      for (final track in _tracks)
        if (track.isTrail) track,
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text(AppStrings.personalTracksTitle)),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_busy) const LinearProgressIndicator(minHeight: 2),
                  if (_busy)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _busyLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.grey,
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        _NavigationCard(
                          onCalibration: _busy ? null : _openCalibration,
                          onModel: _busy ? null : _openModel,
                        ),
                        _TracksSection(
                          key: const ValueKey('personal-tracks-asphalt'),
                          title: AppStrings.personalTracksAsphaltTitle,
                          hint: AppStrings.personalTracksAsphaltHint,
                          emptyText: AppStrings.personalTracksNoAsphalt,
                          tracks: asphalt,
                          profile: _profile,
                          enabled: !_busy,
                          onAddGpx: _addAsphaltGpx,
                          onAddManual: _addManualAsphalt,
                          onEditShoe: _editShoe,
                          onRemove: _removeTrack,
                          onReanalyze: null,
                        ),
                        _TracksSection(
                          key: const ValueKey('personal-tracks-trail'),
                          title: AppStrings.personalTracksTrailTitle,
                          hint: AppStrings.personalTracksTrailHint,
                          emptyText: AppStrings.personalTracksNoTrail,
                          tracks: trail,
                          profile: _profile,
                          enabled: !_busy,
                          onAddGpx: _addTrailGpx,
                          onAddManual: null,
                          onEditShoe: _editShoe,
                          onRemove: _removeTrack,
                          onReanalyze: _reanalyze,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _NavigationCard extends StatelessWidget {
  const _NavigationCard({required this.onCalibration, required this.onModel});

  final VoidCallback? onCalibration;
  final VoidCallback? onModel;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Column(
        children: [
          ListTile(
            key: const ValueKey('personal-tracks-calibration'),
            leading: const Icon(Icons.tune_outlined),
            title: const Text(AppStrings.calibrationTitle),
            subtitle: const Text(AppStrings.personalTracksCalibrationHint),
            trailing: const Icon(Icons.chevron_right),
            onTap: onCalibration,
          ),
          const Divider(height: 1),
          ListTile(
            key: const ValueKey('personal-tracks-model'),
            leading: const Icon(Icons.insights_outlined),
            title: const Text(AppStrings.personalModelTitle),
            subtitle: const Text(AppStrings.personalTracksModelHint),
            trailing: const Icon(Icons.chevron_right),
            onTap: onModel,
          ),
        ],
      ),
    );
  }
}

class _TracksSection extends StatelessWidget {
  const _TracksSection({
    super.key,
    required this.title,
    required this.hint,
    required this.emptyText,
    required this.tracks,
    required this.profile,
    required this.enabled,
    required this.onAddGpx,
    required this.onAddManual,
    required this.onEditShoe,
    required this.onRemove,
    required this.onReanalyze,
  });

  final String title;
  final String hint;
  final String emptyText;
  final List<CalibrationTrack> tracks;
  final FactorProfile profile;
  final bool enabled;
  final VoidCallback onAddGpx;
  final VoidCallback? onAddManual;
  final ValueChanged<CalibrationTrack> onEditShoe;
  final ValueChanged<CalibrationTrack> onRemove;
  final ValueChanged<CalibrationTrack>? onReanalyze;

  @override
  Widget build(BuildContext context) {
    final isAsphalt = onAddManual != null;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
            child: Text(
              hint,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          if (tracks.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                emptyText,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            )
          else
            for (final track in tracks)
              _TrackTile(
                track: track,
                profile: profile,
                enabled: enabled,
                onEditShoe: onEditShoe,
                onRemove: onRemove,
                onReanalyze: onReanalyze,
              ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  key: ValueKey(
                    isAsphalt
                        ? 'personal-tracks-add-asphalt-gpx'
                        : 'personal-tracks-add-trail-gpx',
                  ),
                  onPressed: enabled ? onAddGpx : null,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(
                    isAsphalt
                        ? AppStrings.personalTracksAddAsphaltGpx
                        : AppStrings.personalTracksAddTrailGpx,
                  ),
                ),
                if (onAddManual != null)
                  TextButton.icon(
                    key: const ValueKey('personal-tracks-add-asphalt-manual'),
                    onPressed: enabled ? onAddManual : null,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text(
                      AppStrings.personalTracksAddAsphaltManual,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.track,
    required this.profile,
    required this.enabled,
    required this.onEditShoe,
    required this.onRemove,
    required this.onReanalyze,
  });

  final CalibrationTrack track;
  final FactorProfile profile;
  final bool enabled;
  final ValueChanged<CalibrationTrack> onEditShoe;
  final ValueChanged<CalibrationTrack> onRemove;
  final ValueChanged<CalibrationTrack>? onReanalyze;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final analyzed = track.isAnalyzed;
    final shares = track.surfaceShares.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ListTile(
      key: ValueKey('personal-track-${track.id}'),
      dense: true,
      title: Text(track.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_trackSubtitle(track, profile)),
          if (track.isTrail)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                analyzed && shares.isNotEmpty
                    ? AppStrings.personalTrackBreakdownLine([
                        for (final entry in shares)
                          '${surfaceTypeLabel(entry.key)} '
                              '${formatSurfacePercent(entry.value * 100)}',
                      ])
                    : AppStrings.personalTrackNotAnalyzed,
                key: ValueKey('personal-track-breakdown-${track.id}'),
                style: TextStyle(
                  fontSize: 12,
                  color: analyzed && shares.isNotEmpty
                      ? theme.colorScheme.onSurfaceVariant
                      : AppColors.warning,
                ),
              ),
            ),
          if (track.hasTimeGaps)
            Text(
              AppStrings.calibrationTrackGapWarning(
                track.movingKm.toStringAsFixed(1),
                track.pathKm.toStringAsFixed(1),
              ),
              style: const TextStyle(color: AppColors.warning, fontSize: 12),
            ),
          if (!track.isAsphalt && track.hasAutoSurface == false)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey('personal-track-reanalyze-${track.id}'),
                onPressed: enabled && onReanalyze != null
                    ? () => onReanalyze!(track)
                    : null,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text(AppStrings.personalTrackReanalyze),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          if (_trackMeta(track).isNotEmpty)
            Text(_trackMeta(track), style: theme.textTheme.bodySmall),
          TextButton(
            key: ValueKey('personal-track-shoe-${track.id}'),
            onPressed: enabled ? () => onEditShoe(track) : null,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(fontSize: 12),
            ),
            child: Text(
              '${_shoeText(track.shoe)} · ${AppStrings.calibrationShoeEdit}',
            ),
          ),
        ],
      ),
      trailing: IconButton(
        key: ValueKey('personal-track-delete-${track.id}'),
        tooltip: AppStrings.personalTrackDelete,
        onPressed: enabled ? () => onRemove(track) : null,
        icon: const Icon(Icons.close, size: 18),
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
    required this.date,
  });

  final String name;
  final double distanceKm;
  final int timeSec;
  final ShoeKind shoe;
  final DateTime date;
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
  final TextEditingController _date = TextEditingController(
    text: _dateText(DateTime.now()),
  );
  final TextEditingController _distance = TextEditingController();
  final TextEditingController _time = TextEditingController();
  ShoeKind _shoe = ShoeKind.trail;
  String? _error;

  static String _dateText(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _name.dispose();
    _date.dispose();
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
    final dateText = _date.text.trim();
    final parsedDate = DateTime.tryParse(dateText);
    if (parsedDate == null) {
      setState(() => _error = AppStrings.personalTracksManualInvalidDate);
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
        date: DateTime.utc(parsedDate.year, parsedDate.month, parsedDate.day),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(AppStrings.personalTracksManualTitle),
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
              key: const ValueKey('manual-reference-date'),
              controller: _date,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(
                labelText: AppStrings.personalTracksManualDate,
                hintText: '2026-01-15',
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

String _trackSubtitle(CalibrationTrack track, FactorProfile profile) {
  final flatPace = asphaltEquivalentFlatPace(track, profile);
  final flat = formatPaceSeconds(flatPace.round());
  final actual = track.actualPaceSecPerKm(profile);
  final normalized = track.shoe != null && track.shoe != ShoeKind.trail;
  final parts = <String>[
    '${track.movingKm.toStringAsFixed(1)} км',
    if (track.isAsphalt) AppStrings.calibrationReference,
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
  ];
  return parts.join(' · ');
}

String _trackMeta(CalibrationTrack track) {
  final date = track.createdAt.toLocal();
  final parts = <String>[
    '${date.day.toString().padLeft(2, '0')}.'
        '${date.month.toString().padLeft(2, '0')}.${date.year}',
    if (track.place != null) track.place!,
    if (track.avgHeartRate != null) 'ср. пульс ${track.avgHeartRate!.round()}',
    if (track.weather != null) _weatherText(track.weather!),
  ];
  return parts.join(' · ');
}

String _weatherText(WeatherSummary weather) {
  final parts = <String>[];
  if (weather.hasTemperature) {
    parts.add('${_number(weather.tempMinC!)}…${_signed(weather.tempMaxC!)} °C');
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

String _number(double value, [int decimals = 0]) {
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

String _signed(double value, [int decimals = 0]) {
  final text = _number(value, decimals);
  return value > 0 ? '+$text' : text;
}
