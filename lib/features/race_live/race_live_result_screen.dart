/// Полноэкранные итоги гонки после финиша.
///
/// Показывает результат RaceResult (чип/выстрел, места, статистику),
/// предлагает загрузить GPX-трек в «Личные треки», строит график
/// усталости, стоянки, сплиты, план-факт, бэктест личной модели и личную
/// историю. Кнопка обновления перечитывает данные RaceResult: после финиша
/// протокол может ещё уточняться.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart'
    show CameraFit, LatLngBounds, MapController, TileProvider;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../../core/time_math.dart' show formatPaceSeconds;
import '../../theme/app_colors.dart';
import '../gpx/track_parse.dart' show PickedTrackFile;
import '../map/map_basemap.dart';
import '../pace/calibration.dart';
import '../pace/calibration_store.dart';
import '../pace/elevation_chart_models.dart' show surfaceTypeLabel;
import '../pace/environment_data.dart';
import '../pace/factor_profile.dart';
import '../pace/pace_gpx_import_ui.dart'
    show TrackFilePicker, TrackFilePickException;
import '../pace/reference_tracks.dart'
    show PersonalModelSelection, ReferenceModelKind;
import '../pace/weather_summary.dart';
import 'race_live_analysis.dart';
import 'race_live_board.dart';
import 'race_live_controller.dart';
import 'race_live_fatigue_chart.dart';
import 'race_live_models.dart';
import 'race_live_time.dart';
import 'race_live_track_import.dart';
import 'race_live_track_record.dart';
import 'poster/poster_data.dart';
import 'poster/poster_editor_screen.dart';
import 'poster/poster_map_background.dart';
import 'poster/poster_photo_picker.dart';
import 'poster/poster_track.dart';
import 'poster/poster_track_loader.dart';
import 'poster/race_live_summary_frame.dart';

class RaceLiveResultScreen extends StatefulWidget {
  const RaceLiveResultScreen({
    super.key,
    required this.controller,
    required this.eventName,
    required this.distanceName,
    this.planReference,
    this.importer,
    this.trackStore,
    this.recordStore,
    this.profile,
    this.pickTrackFile,
    this.posterTrackLoader,
    this.pickPosterPhoto,
    this.posterTileProviderBuilder,
  });

  final RaceLiveController controller;
  final String eventName;
  final String distanceName;
  final RaceLivePlanReference? planReference;
  final RaceLiveTrackImporter? importer;
  final CalibrationTrackStore? trackStore;
  final RaceLiveTrackRecordStore? recordStore;
  final FactorProfile? profile;

  /// Тестовая подмена выбора GPX-файла.
  final Future<PickedTrackFile?> Function()? pickTrackFile;

  /// Тестовые подмены для экрана итогов на фоне.
  final PosterTrackLoader? posterTrackLoader;
  final PosterPhotoPick? pickPosterPhoto;
  final PosterTileProviderBuilder? posterTileProviderBuilder;

  @override
  State<RaceLiveResultScreen> createState() => _RaceLiveResultScreenState();
}

class _RaceLiveResultScreenState extends State<RaceLiveResultScreen> {
  late final CalibrationTrackStore _trackStore =
      widget.trackStore ?? CalibrationTrackStore();
  late final RaceLiveTrackRecordStore _recordStore =
      widget.recordStore ?? RaceLiveTrackRecordStore();
  late final PosterTrackLoader _posterLoader =
      widget.posterTrackLoader ?? PosterTrackLoader();
  final MapController _summaryMapController = MapController();
  final Map<MapBasemap, TileProvider> _summaryTileProviders = {};
  final MapBasemap _summaryBasemap = MapBasemap.cyclOsm;
  PosterTrackSource? _summaryTrack;
  int _summaryTrackToken = 0;
  bool _scrolled = false;
  RaceLiveTrackImporter? _createdImporter;
  FactorProfile? _profile;
  PersonalModelSelection _selection = PersonalModelSelection.standard;
  List<CalibrationTrack> _tracks = [];
  RaceLiveTrackRecord? _record;
  CalibrationTrack? _linkedTrack;
  bool _loaded = false;
  bool _busy = false;
  String? _importError;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _createdImporter?.dispose();
    for (final provider in _summaryTileProviders.values) {
      provider.dispose();
    }
    _summaryMapController.dispose();
    if (widget.recordStore == null) {
      _recordStore.dispose();
    }
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final tracks = await _trackStore.load();
    await _recordStore.load();
    final profile = widget.profile ?? await FactorProfileStore().load();
    final selection = await _trackStore.loadPersonalModelSelection();
    if (!mounted) return;
    setState(() {
      _tracks = tracks;
      _profile = profile;
      _selection = selection;
      _resolveLinked();
      _loaded = true;
    });
    unawaited(_reloadSummaryTrack());
  }

  Future<void> _reloadSummaryTrack() async {
    final token = ++_summaryTrackToken;
    PosterTrackSource? source;
    try {
      source = await _posterLoader.load(
        personalTrackId: _linkedTrack?.id,
        eventName: widget.eventName,
        distanceName: widget.distanceName,
      );
    } catch (_) {
      source = null;
    }
    if (!mounted || token != _summaryTrackToken) return;
    setState(() => _summaryTrack = source);
    if (source != null) _fitSummaryMap();
  }

  void _resolveLinked() {
    final link = widget.controller.link;
    final bib = widget.controller.bib;
    final record = _recordStore.forRace(
      eventName: widget.eventName,
      distanceName: widget.distanceName,
      bib: bib,
      eventId: link?.eventId,
      contestId: link?.contestId,
    );
    if (record == null) {
      _record = null;
      _linkedTrack = null;
      return;
    }
    final track = _firstWhereOrNull(
      _tracks,
      (item) => item.id == record.trackId,
    );
    if (track == null) {
      _recordStore.removeRecord(record.trackId);
      _record = null;
      _linkedTrack = null;
      return;
    }
    _record = record;
    _linkedTrack = track;
  }

  Future<void> _refreshData() async {
    if (widget.controller.loading) return;
    await widget.controller.refresh(force: true);
    if (!mounted) return;
    await _syncRecordWithBoard();
  }

  Future<void> _syncRecordWithBoard() async {
    final record = _record;
    final board = widget.controller.board;
    if (record == null || board == null) return;
    final updated = _recordFromBoard(record, board);
    _recordStore.saveRecord(updated);
    await _recordStore.flush();
    if (!mounted) return;
    setState(() => _record = updated);
  }

  RaceLiveTrackRecord _recordFromBoard(
    RaceLiveTrackRecord base,
    RaceLiveBoard board,
  ) {
    final user = board.user;
    final stats = board.stats;
    final status = switch (raceLiveEntryStatus(user)) {
      RaceLiveEntryStatus.finished => 'finish',
      RaceLiveEntryStatus.dnf => 'dnf',
      RaceLiveEntryStatus.dsq => 'dsq',
      RaceLiveEntryStatus.other => 'other',
    };
    return RaceLiveTrackRecord(
      trackId: base.trackId,
      eventName: base.eventName,
      distanceName: base.distanceName,
      bib: base.bib,
      savedAt: base.savedAt,
      eventId: base.eventId,
      contestId: base.contestId,
      chipSeconds: user.chipSeconds,
      gunSeconds: user.gunSeconds,
      status: status,
      placeOverall: user.place,
      placeGender: user.genderPlace,
      placeCategory: user.categoryPlace,
      categoryName: user.categoryName,
      started: stats.started,
      finished: stats.finished,
      dnf: stats.dnf,
      dsq: stats.dsq,
      hrMax: base.hrMax,
      hrDriftPct: base.hrDriftPct,
    );
  }

  Future<void> _importTrack() async {
    if (_busy) return;
    final shoeChoice = await _pickShoe();
    if (shoeChoice == null || !mounted) return;
    PickedTrackFile? file;
    try {
      file = await (widget.pickTrackFile ?? TrackFilePicker.pick)();
    } on TrackFilePickException catch (error) {
      if (mounted) setState(() => _importError = error.message);
      return;
    } catch (_) {
      if (mounted) {
        setState(() => _importError = AppStrings.raceLiveTrackImportFailed);
      }
      return;
    }
    if (file == null || !mounted) return;
    setState(() {
      _busy = true;
      _importError = null;
    });
    final profile = _profile ?? await FactorProfileStore().load();
    if (!mounted) return;
    final importer =
        widget.importer ??
        (_createdImporter ??= RaceLiveTrackImporter(profile: profile));
    try {
      final result = await importer.importFile(
        file: file,
        shoe: shoeChoice.unspecified ? null : shoeChoice.shoe,
        id: 'race-${DateTime.now().microsecondsSinceEpoch}',
      );
      final tracks = List<CalibrationTrack>.of(_tracks);
      final previous = _record;
      if (previous != null) {
        tracks.removeWhere((track) => track.id == previous.trackId);
        _recordStore.removeRecord(previous.trackId);
      }
      tracks.add(result.track);
      await _trackStore.save(tracks);
      final board = widget.controller.board;
      final link = widget.controller.link;
      final now = DateTime.now();
      final base = RaceLiveTrackRecord(
        trackId: result.track.id,
        eventName: widget.eventName,
        distanceName: widget.distanceName,
        bib: widget.controller.bib,
        savedAt: now,
        eventId: link?.eventId,
        contestId: link?.contestId,
        hrMax: result.hrMax,
        hrDriftPct: result.hrDriftPct,
      );
      final record = board == null ? base : _recordFromBoard(base, board);
      _recordStore.saveRecord(record);
      await _recordStore.flush();
      if (!mounted) return;
      setState(() {
        _tracks = tracks;
        _record = record;
        _linkedTrack = result.track;
        _profile = profile;
        _busy = false;
        _importError = null;
      });
      unawaited(_reloadSummaryTrack());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _importError = error is RaceLiveTrackImportException
            ? error.message
            : '$error';
      });
    }
  }

  Future<({bool unspecified, ShoeKind? shoe})?> _pickShoe() {
    return showDialog<({bool unspecified, ShoeKind? shoe})>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text(AppStrings.calibrationShoesTitle),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(AppStrings.calibrationShoesHint),
          ),
          SimpleDialogOption(
            key: const ValueKey('race-result-shoe-unspecified'),
            onPressed: () =>
                Navigator.pop(dialogContext, (unspecified: true, shoe: null)),
            child: const Text(AppStrings.calibrationShoeUnknown),
          ),
          for (final kind in ShoeKind.values)
            SimpleDialogOption(
              key: ValueKey('race-result-shoe-${kind.name}'),
              onPressed: () => Navigator.pop(dialogContext, (
                unspecified: false,
                shoe: kind,
              )),
              child: Text(_shoeLabel(kind)),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.cancel),
            ),
          ),
        ],
      ),
    );
  }

  void _openPoster(RaceLiveBoard board) {
    final track = _linkedTrack;
    final analysis = track == null
        ? null
        : buildRaceLiveTrackAnalysis(
            track: track,
            plan: widget.planReference,
            record: _record,
          );
    final history = track == null
        ? null
        : buildRaceLiveHistorySummary(
            records: _recordStore.records,
            currentTrackId: track.id,
            distanceName: widget.distanceName,
            currentChipSeconds: _record?.chipSeconds ?? board.user.chipSeconds,
          );
    final data = PosterData(
      eventName: widget.eventName,
      distanceName: widget.distanceName,
      board: board,
      analysis: analysis,
      history: history,
      linkedTrack: track,
    );
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => PosterEditorScreen(
            data: data,
            personalTrackId: track?.id,
            trackLoader: _posterLoader,
            pickPhoto: widget.pickPosterPhoto,
            tileProviderBuilder: widget.posterTileProviderBuilder,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final board = controller.board;
    final hasSummary = _loaded && board != null;
    final transparentAppBar = hasSummary && !_scrolled;
    final screenHeight = MediaQuery.sizeOf(context).height;
    return Scaffold(
      extendBodyBehindAppBar: hasSummary,
      appBar: AppBar(
        backgroundColor: transparentAppBar ? Colors.transparent : null,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text(AppStrings.raceLiveResultTitle),
        actions: [
          IconButton(
            key: const ValueKey('race-result-poster'),
            onPressed: board == null ? null : () => _openPoster(board),
            tooltip: AppStrings.raceLivePosterOpen,
            icon: const Icon(Icons.photo_camera_outlined),
          ),
          IconButton(
            key: const ValueKey('race-result-refresh-icon'),
            onPressed: controller.loading ? null : _refreshData,
            tooltip: AppStrings.raceLiveRefreshData,
            icon: controller.loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : board == null
          ? _buildNoData(context)
          : NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                final scrolled = notification.metrics.pixels > 24;
                if (scrolled != _scrolled) {
                  setState(() => _scrolled = scrolled);
                }
                return false;
              },
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      key: const ValueKey('race-summary-frame'),
                      height: screenHeight,
                      child: _buildSummaryFrame(context, board),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTrackSection(context, board),
                          if (_linkedTrack != null)
                            ..._buildTrackAnalysis(context, board),
                          if (board.friendResults.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            _buildFriendsSection(context, board),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildNoData(BuildContext context) {
    final controller = widget.controller;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (controller.error != null)
            Text(
              controller.error!,
              style: const TextStyle(color: AppColors.danger),
            )
          else
            const Text(AppStrings.raceLiveResultNoData),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('race-result-refresh'),
            onPressed: controller.loading ? null : _refreshData,
            icon: const Icon(Icons.refresh),
            label: const Text(AppStrings.raceLiveRefreshData),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryFrame(BuildContext context, RaceLiveBoard board) {
    final track = _linkedTrack;
    final analysis = track == null
        ? null
        : buildRaceLiveTrackAnalysis(
            track: track,
            plan: widget.planReference,
            record: _record,
          );
    final history = track == null
        ? null
        : buildRaceLiveHistorySummary(
            records: _recordStore.records,
            currentTrackId: track.id,
            distanceName: widget.distanceName,
            currentChipSeconds: _record?.chipSeconds ?? board.user.chipSeconds,
          );
    final data = PosterData(
      eventName: widget.eventName,
      distanceName: widget.distanceName,
      board: board,
      analysis: analysis,
      history: history,
      linkedTrack: track,
    );
    final screen = MediaQuery.sizeOf(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final source = _summaryTrack;
    Widget background;
    var attribution = '';
    if (source != null) {
      background = Stack(
        fit: StackFit.expand,
        children: [
          PosterMapBackground(
            geometry: source.geometry,
            mapController: _summaryMapController,
            basemap: _summaryBasemap,
            tileProvider: _summaryTileProviderFor(_summaryBasemap),
            interactive: false,
            initialFitPadding: _summaryMapPadding(screen),
            tileColorFilter: posterMapMuteFilter,
          ),
          const IgnorePointer(child: ColoredBox(color: Color(0x26000000))),
        ],
      );
      attribution = _summaryBasemap.hasTiles ? _summaryBasemap.attribution : '';
    } else {
      background = const _SummaryFallbackBackground();
    }
    final updated = widget.controller.updatedAt;
    return RaceLiveSummaryFrame(
      data: data,
      background: background,
      safeInsets: EdgeInsets.only(
        top: viewPadding.top + kToolbarHeight + 6,
        bottom: viewPadding.bottom + 6,
      ),
      attribution: attribution,
      updatedText: updated == null
          ? null
          : AppStrings.raceLiveUpdated(_formatTime(updated)),
      errorText: widget.controller.error,
    );
  }

  EdgeInsets _summaryMapPadding(Size screen) {
    final horizontal = screen.width * 0.08;
    return EdgeInsets.fromLTRB(
      horizontal,
      screen.height * 0.14,
      horizontal,
      screen.height * 0.42,
    );
  }

  TileProvider? _summaryTileProviderFor(MapBasemap basemap) {
    if (!basemap.hasTiles) return null;
    return _summaryTileProviders.putIfAbsent(basemap, () {
      final builder = widget.posterTileProviderBuilder;
      if (builder != null) return builder(basemap);
      return createPosterNetworkTileProvider();
    });
  }

  void _fitSummaryMap() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final bounds = _summaryTrack?.geometry.bounds;
      if (bounds == null || !bounds.isValid) return;
      final screen = MediaQuery.sizeOf(context);
      try {
        if (bounds.hasArea) {
          _summaryMapController.fitCamera(
            CameraFit.bounds(
              bounds: LatLngBounds(
                LatLng(bounds.south, bounds.west),
                LatLng(bounds.north, bounds.east),
              ),
              padding: _summaryMapPadding(screen),
              maxZoom: 16,
            ),
          );
        } else {
          _summaryMapController.move(
            LatLng(bounds.centerLat, bounds.centerLon),
            14,
          );
        }
      } catch (_) {
        // Карта ещё не готова — останется начальный вид из MapOptions.
      }
    });
  }

  Widget _buildTrackSection(BuildContext context, RaceLiveBoard board) {
    final track = _linkedTrack;
    final webBlocked = kIsWeb && widget.pickTrackFile == null;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AppStrings.raceLiveTrackTitle),
          const SizedBox(height: 6),
          if (track != null) ...[
            Text(
              AppStrings.raceLiveTrackSaved,
              key: const ValueKey('race-result-track-saved'),
              style: const TextStyle(color: AppColors.focus),
            ),
            const SizedBox(height: 2),
            Text(
              AppStrings.raceLiveSavedTrackName(track.name),
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const ValueKey('race-result-import-track'),
                onPressed: _busy || webBlocked ? null : _importTrack,
                child: const Text(AppStrings.raceLiveTrackReplace),
              ),
            ),
          ] else ...[
            const Text(
              AppStrings.raceLiveTrackPrompt,
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 8),
            if (webBlocked)
              const Text(
                AppStrings.raceLiveTrackWebUnavailable,
                style: TextStyle(fontSize: 12, color: Colors.white70),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  key: const ValueKey('race-result-import-track'),
                  onPressed: _busy ? null : _importTrack,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file),
                  label: Text(
                    _busy
                        ? AppStrings.raceLiveTrackImporting
                        : AppStrings.raceLiveTrackImport,
                  ),
                ),
              ),
          ],
          if (_importError != null) ...[
            const SizedBox(height: 8),
            Text(
              AppStrings.raceLiveTrackImportError(_importError!),
              key: const ValueKey('race-result-import-error'),
              style: const TextStyle(color: AppColors.danger, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildTrackAnalysis(BuildContext context, RaceLiveBoard board) {
    final track = _linkedTrack!;
    final analysis = buildRaceLiveTrackAnalysis(
      track: track,
      plan: widget.planReference,
      record: _record,
    );
    final backtest = _profile == null
        ? null
        : buildRaceLivePersonalBacktest(
            library: _tracks,
            current: track,
            profile: _profile!,
            selection: _selection,
            actualChipSeconds: _record?.chipSeconds,
          );
    final history = buildRaceLiveHistorySummary(
      records: _recordStore.records,
      currentTrackId: track.id,
      distanceName: widget.distanceName,
      currentChipSeconds: _record?.chipSeconds ?? board.user.chipSeconds,
    );
    return [
      const SizedBox(height: 12),
      _buildFatigueSection(analysis),
      const SizedBox(height: 12),
      _buildStopsSection(analysis),
      const SizedBox(height: 12),
      _buildSplitsSection(analysis),
      const SizedBox(height: 12),
      _buildPlanSection(analysis),
      const SizedBox(height: 12),
      _buildBacktestSection(backtest),
      const SizedBox(height: 12),
      _buildHistorySection(history),
      const SizedBox(height: 12),
      _buildConditionsSection(track),
    ];
  }

  Widget _buildFatigueSection(RaceLiveTrackAnalysis analysis) {
    final track = analysis.track;
    final fatiguePct = track.fatiguePct;
    final startPace = track.fatigueStartPaceSecPerKm;
    final endPace = track.fatigueEndPaceSecPerKm;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AppStrings.raceLiveFatigueTitle),
          const SizedBox(height: 4),
          const Text(
            AppStrings.raceLiveFatigueHint,
            style: TextStyle(fontSize: 12, color: Colors.white70),
          ),
          const SizedBox(height: 8),
          if (analysis.fatigueCurve.isEmpty)
            const Text(
              AppStrings.raceLiveFatigueEmpty,
              style: TextStyle(fontSize: 12, color: Colors.white70),
            )
          else ...[
            RaceLiveFatigueChart(points: analysis.fatigueCurve),
            if (fatiguePct != null && startPace != null && endPace != null) ...[
              const SizedBox(height: 6),
              Text(
                AppStrings.calibrationFatigue(
                  formatPaceSeconds(startPace.round()),
                  formatPaceSeconds(endPace.round()),
                  '${fatiguePct >= 0 ? '+' : ''}${fatiguePct.toStringAsFixed(1)}%',
                ),
                key: const ValueKey('race-result-fatigue-summary'),
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildStopsSection(RaceLiveTrackAnalysis analysis) {
    final stops = analysis.stops;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AppStrings.raceLiveStopsTitle),
          const SizedBox(height: 6),
          if (stops.isEmpty)
            const Text(
              AppStrings.raceLiveStopsNone,
              style: TextStyle(fontSize: 12, color: Colors.white70),
            )
          else ...[
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _Metric(
                  label: AppStrings.raceLiveStopsTotal,
                  value: _formatDuration(analysis.totalStopSeconds),
                  valueKey: const ValueKey('race-result-stops-total'),
                ),
                _Metric(
                  label: AppStrings.raceLiveStopsCount,
                  value: '${stops.length}',
                ),
                _Metric(
                  label: AppStrings.raceLiveStopsLongest,
                  value: _formatDuration(analysis.longestStopSeconds),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final stop in stops.take(20))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Text(
                  '${formatRaceLiveKm(stop.km)} ${AppStrings.paceHintKm} · '
                  '${_formatDuration(stop.seconds)}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              _Metric(
                label: AppStrings.raceLiveMovingTime,
                value: _formatDuration(analysis.movingSeconds),
                valueKey: const ValueKey('race-result-moving'),
              ),
              _Metric(
                label: AppStrings.raceLiveElapsedTime,
                value: _formatDuration(analysis.elapsedSeconds),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSplitsSection(RaceLiveTrackAnalysis analysis) {
    final parts = <Widget>[];
    if (analysis.fastestKm != null) {
      parts.add(
        _Metric(
          label: AppStrings.raceLiveFastestKm,
          value: _kmSplitValue(analysis.fastestKm!),
        ),
      );
    }
    if (analysis.slowestKm != null) {
      parts.add(
        _Metric(
          label: AppStrings.raceLiveSlowestKm,
          value: _kmSplitValue(analysis.slowestKm!),
        ),
      );
    }
    if (analysis.firstHalfSeconds != null) {
      parts.add(
        _Metric(
          label: AppStrings.raceLiveFirstHalf,
          value: _formatDuration(analysis.firstHalfSeconds),
        ),
      );
    }
    if (analysis.secondHalfSeconds != null) {
      parts.add(
        _Metric(
          label: AppStrings.raceLiveSecondHalf,
          value: _formatDuration(analysis.secondHalfSeconds),
        ),
      );
    }
    if (analysis.fadePct != null) {
      parts.add(
        _Metric(
          label: AppStrings.raceLiveFade,
          value:
              '${analysis.fadePct! >= 0 ? '+' : ''}'
              '${analysis.fadePct!.toStringAsFixed(1)}%',
        ),
      );
    }
    if (parts.isEmpty && analysis.hrMax == null) {
      return const SizedBox.shrink();
    }
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AppStrings.raceLiveSplitsTitle),
          if (parts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 16, runSpacing: 6, children: parts),
          ],
          if (analysis.hrMax != null || analysis.hrDriftPct != null) ...[
            const SizedBox(height: 10),
            _SectionTitle(AppStrings.raceLiveHrTitle),
            const SizedBox(height: 4),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                if (analysis.hrMax != null)
                  _Metric(
                    label: AppStrings.raceLiveHrMax,
                    value: AppStrings.raceLiveHrValue('${analysis.hrMax}'),
                  ),
                if (analysis.hrDriftPct != null)
                  _Metric(
                    label: AppStrings.raceLiveHrDrift,
                    value: AppStrings.raceLiveDriftValue(
                      '${analysis.hrDriftPct! >= 0 ? '+' : ''}'
                      '${analysis.hrDriftPct!.toStringAsFixed(1)}',
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPlanSection(RaceLiveTrackAnalysis analysis) {
    final comparison = analysis.planComparison;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AppStrings.raceLivePlanBacktestTitle),
          const SizedBox(height: 6),
          if (comparison.isEmpty)
            const Text(
              AppStrings.raceLivePlanEmpty,
              style: TextStyle(fontSize: 12, color: Colors.white70),
            )
          else ...[
            _PlanTable(comparison: comparison),
          ],
        ],
      ),
    );
  }

  Widget _buildBacktestSection(RaceLivePersonalBacktest? backtest) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AppStrings.raceLivePersonalBacktestTitle),
          const SizedBox(height: 4),
          const Text(
            AppStrings.raceLivePersonalBacktestHint,
            style: TextStyle(fontSize: 12, color: Colors.white70),
          ),
          const SizedBox(height: 8),
          if (backtest == null)
            const Text(
              AppStrings.raceLivePersonalBacktestEmpty,
              style: TextStyle(fontSize: 12, color: Colors.white70),
            )
          else ...[
            Text(
              '${_modelKindLabel(backtest.modelKind)} · '
              '${backtest.usedTracks} трек(ов)',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _Metric(
                  label: AppStrings.raceLivePersonalBacktestPace,
                  value:
                      '${formatPaceSeconds(backtest.predictedFlatPaceSecPerKm.round())}'
                      ' / ${formatPaceSeconds(backtest.actualFlatPaceSecPerKm.round())}',
                  valueKey: const ValueKey('race-result-backtest-pace'),
                ),
                _Metric(
                  label: AppStrings.raceLivePersonalBacktestError,
                  value:
                      '${backtest.flatErrorPct >= 0 ? '+' : ''}'
                      '${backtest.flatErrorPct.toStringAsFixed(1)}%',
                  valueKey: const ValueKey('race-result-backtest-error'),
                ),
                _Metric(
                  label: AppStrings.raceLivePersonalBacktestFinish,
                  value:
                      '${_formatDuration(backtest.predictedFinishSeconds)}'
                      ' / ${_formatDuration(backtest.actualFinishSeconds)}',
                  valueKey: const ValueKey('race-result-backtest-finish'),
                ),
              ],
            ),
            if (backtest.finishErrorSeconds != null) ...[
              const SizedBox(height: 6),
              Text(
                '${AppStrings.raceLivePersonalBacktestFinish}: '
                '${_formatDiff(backtest.finishErrorSeconds)}',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildHistorySection(RaceLiveHistorySummary history) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AppStrings.raceLiveHistoryTitle),
          const SizedBox(height: 6),
          if (history.previousFinishes == 0)
            const Text(
              AppStrings.raceLiveHistoryNoPrevious,
              style: TextStyle(fontSize: 12),
            )
          else ...[
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _Metric(
                  label: AppStrings.raceLiveHistoryFinishes,
                  value: '${history.previousFinishes}',
                ),
                _Metric(
                  label: AppStrings.raceLiveHistoryPreviousBest,
                  value: _formatClock(history.previousBestSeconds),
                ),
                if (history.deltaToPreviousBestSeconds != null)
                  _Metric(
                    label: AppStrings.raceLiveDiffColumn,
                    value: _formatDiff(history.deltaToPreviousBestSeconds),
                  ),
              ],
            ),
            if (history.isPersonalBest) ...[
              const SizedBox(height: 6),
              const Text(
                AppStrings.raceLiveHistoryPersonalBest,
                style: TextStyle(color: AppColors.focus, fontSize: 12),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildConditionsSection(CalibrationTrack track) {
    final surface = track.surfaceShares;
    final surfaceEntries = surface.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final surfaceText = surfaceEntries.isEmpty
        ? AppStrings.raceLiveSurfaceUnknown
        : surfaceEntries
              .take(3)
              .map(
                (entry) =>
                    '${surfaceTypeLabel(entry.key)} '
                    '${(entry.value * 100).round()}%',
              )
              .join(' · ');
    final weather = track.weather;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AppStrings.raceLiveConditionsTitle),
          const SizedBox(height: 6),
          _Metric(
            label: AppStrings.raceLiveShoes,
            value: _shoeText(track.shoe),
          ),
          const SizedBox(height: 6),
          _Metric(label: AppStrings.raceLiveSurface, value: surfaceText),
          if (weather != null) ...[
            const SizedBox(height: 6),
            _Metric(
              label: AppStrings.raceLiveWeather,
              value: _weatherText(weather),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFriendsSection(BuildContext context, RaceLiveBoard board) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(AppStrings.raceLiveFriendsTitle),
          const SizedBox(height: 4),
          for (final standing in board.friendResults)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: Text(
                      _placeValue(
                        standing.entry.place,
                        standing.entry.placeRaw,
                      ),
                    ),
                  ),
                  SizedBox(width: 70, child: Text(standing.entry.displayBib)),
                  Expanded(
                    child: Text(
                      '${_checkpointText(standing.entry)} · '
                      '${_kmText(standing.entry, finishKm: board.finishDistanceKm)} · '
                      '${_formatClock(standing.entry.chipSeconds)}',
                    ),
                  ),
                  Text(_formatDiff(standing.timeDifferenceSeconds)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryFallbackBackground extends StatelessWidget {
  const _SummaryFallbackBackground();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B2A36), Color(0xFF10171F), Color(0xFF07090C)],
          stops: [0, 0.46, 1],
        ),
      ),
    );
  }
}

class _PlanTable extends StatelessWidget {
  const _PlanTable({required this.comparison});

  final RaceLivePlanComparison comparison;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox(
              width: 58,
              child: Text(AppStrings.raceLivePlanPoint, style: style),
            ),
            Expanded(
              child: Text(
                AppStrings.raceLivePlanColumn,
                textAlign: TextAlign.right,
                style: style,
              ),
            ),
            Expanded(
              child: Text(
                AppStrings.raceLiveFactColumn,
                textAlign: TextAlign.right,
                style: style,
              ),
            ),
            Expanded(
              child: Text(
                AppStrings.raceLivePlanDelta,
                textAlign: TextAlign.right,
                style: style,
              ),
            ),
            if (comparison.hasLimit)
              Expanded(
                child: Text(
                  AppStrings.raceLiveLimitColumn,
                  textAlign: TextAlign.right,
                  style: style,
                ),
              ),
          ],
        ),
        const Divider(height: 8),
        for (final row in comparison.rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                SizedBox(
                  width: 58,
                  child: Text(
                    '${formatRaceLiveKm(row.km)} ${AppStrings.paceHintKm}',
                    style: style,
                  ),
                ),
                Expanded(
                  child: Text(
                    _formatDuration(row.planSeconds),
                    textAlign: TextAlign.right,
                    style: style,
                  ),
                ),
                Expanded(
                  child: Text(
                    _formatDuration(row.actualSeconds),
                    textAlign: TextAlign.right,
                    style: style,
                  ),
                ),
                Expanded(
                  child: Text(
                    _formatDiff(row.deltaPlanSeconds),
                    textAlign: TextAlign.right,
                    style: style,
                  ),
                ),
                if (comparison.hasLimit)
                  Expanded(
                    child: Text(
                      row.limitSeconds == null
                          ? AppStrings.raceLiveNoValue
                          : _formatDuration(row.limitSeconds),
                      textAlign: TextAlign.right,
                      style: style,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white12),
      ),
      child: child,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.valueKey});

  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.white60),
        ),
        Text(
          value,
          key: valueKey,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

String _formatClock(int? seconds) =>
    formatRaceLiveClock(seconds) ?? AppStrings.raceLiveNoValue;

String _formatDuration(int? seconds) =>
    formatRaceLiveClock(seconds) ?? AppStrings.raceLiveNoValue;

String _formatDiff(int? seconds) =>
    formatRaceLiveDifference(seconds) ?? AppStrings.raceLiveNoValue;

String _formatTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

String _placeValue(int? place, String raw) {
  if (place != null) return '$place';
  final text = raw.trim();
  if (text.isEmpty) return AppStrings.raceLiveNoValue;
  final upper = text.toUpperCase();
  if (upper.startsWith('DNF')) return AppStrings.raceLiveDnf;
  if (upper.startsWith('DSQ')) return AppStrings.raceLiveDsq;
  return text;
}

String _checkpointText(RaceLiveEntry entry) {
  if (entry.isFinish) return AppStrings.raceLiveFinish;
  final number = entry.checkpointNumber;
  return number == null
      ? AppStrings.raceLiveNoValue
      : AppStrings.raceLiveCp(number);
}

String _kmText(RaceLiveEntry entry, {double? finishKm}) =>
    formatRaceLiveKm(
      entry.checkpointKm ?? (entry.isFinish ? finishKm : null),
    ) ??
    AppStrings.raceLiveNoValue;

String _kmSplitValue(RaceLiveKmSplit split) =>
    '${split.km} ${AppStrings.paceHintKm} · '
    '${formatPaceSeconds(split.paceSeconds)}';

String _modelKindLabel(ReferenceModelKind kind) => switch (kind) {
  ReferenceModelKind.flat => AppStrings.pacePredictionModelFlat,
  ReferenceModelKind.kmEffort => AppStrings.pacePredictionModelKm,
  ReferenceModelKind.endurance => AppStrings.pacePredictionModelEndurance,
};

String _shoeLabel(ShoeKind kind) => switch (kind) {
  ShoeKind.road => AppStrings.shoeRoad,
  ShoeKind.trail => AppStrings.shoeTrail,
  ShoeKind.spikes => AppStrings.shoeSpikes,
};

String _shoeText(ShoeKind? shoe) =>
    shoe == null ? AppStrings.calibrationShoeUnknown : _shoeLabel(shoe);

String _weatherText(WeatherSummary weather) {
  final parts = <String>[];
  if (weather.hasTemperature) {
    parts.add('${weather.tempMinC!.round()}…${weather.tempMaxC!.round()} °C');
  }
  if (weather.hasPrecipitation) {
    parts.add('${weather.precipMm!.round()} мм');
  }
  if (parts.isEmpty) return AppStrings.raceLiveNoValue;
  return parts.join(' · ');
}

T? _firstWhereOrNull<T>(Iterable<T> items, bool Function(T) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}
