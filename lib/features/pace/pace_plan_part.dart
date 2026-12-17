part of 'pace_view.dart';

extension _PacePlanPart on _PaceViewState {
  String _formatElapsedMinutes(int? minutes) =>
      PaceTableCalculator.formatElapsedMinutes(minutes);

  void _resetPlannedSummary() {
    _plannedPaceOverride = '';
    _plannedTimeOverride = '';
    _plannedSummarySource = PacePlannedSummarySource.none;
  }

  /// Сдвигает плановые времена после отредактированной колонки на ту же
  /// разницу, чтобы сохранить темпы всех последующих сегментов. Обновляет
  /// до последнего сегмента, у которого задан плановый темп.
  /// Возвращает true, если таблица изменилась.
  bool _finalizePlanEdit() {
    final before = _planTimesBeforeEdit;
    final column = _planEditColumn;
    _planTimesBeforeEdit = null;
    _planEditColumn = null;
    if (before == null || column == null) return false;
    if (column <= 0 || column >= _planTimes.length) return false;

    final oldMinutes = _parseTimeBuffer(before[column]);
    final newMinutes = _parseTimeBuffer(_planTimes[column]);
    if (oldMinutes == null || newMinutes == null) return false;

    var delta = newMinutes - oldMinutes;
    if (delta > 12 * 60) delta -= 24 * 60;
    if (delta < -12 * 60) delta += 24 * 60;
    if (delta == 0) return false;

    var lastPaced = -1;
    for (var index = column + 1; index < _columns; index++) {
      final hasPace =
          _planPaces[index].isNotEmpty || _plannedPace(index) != null;
      if (hasPace) lastPaced = index;
    }
    if (lastPaced < 0) return false;

    for (var index = column + 1; index <= lastPaced; index++) {
      final time = _parseTimeBuffer(_planTimes[index]);
      if (time == null) continue;
      _planTimes[index] = _timeBufferFromMinutes(time + delta);
    }
    _planDays = _computeDays(_planTimes);
    return true;
  }

  /// Диалог «плоские / с поправкой» (§7.3). Нужен только при горном режиме
  /// и загруженном треке с высотами; иначе возвращает `null` — ввод идёт
  /// по-старому.
  Future<PlanInputChoice?> _askPlanInputMode({
    required bool byTime,
    required double value,
  }) async {
    if (!_mountainEnabled) return null;
    final parsed = _loadedTrack;
    if (parsed == null || !parsed.track.hasElevation) return null;
    final segments = _planSegments();
    if (segments.isEmpty) return null;
    final targetKm = totalDistanceKm(segments);
    final selection = await _ensurePersonalModelSelection();
    final options = await _predictPaceOptionsFromTracks(
      targetKm,
      targetAscentM: _loadedTrack?.modelAscentM,
      targetGapKm: _gapSumKmForSegments(segments),
    );
    if (!mounted) return null;
    final prediction = _pickPrediction(options, selection);
    final stopsMin = _totalStopsMinutes;
    final stopsSec = stopsMin * 60.0;
    final pace = byTime ? (value - stopsSec) / targetKm : value;
    return showPlanInputDialog(
      context,
      routeKm: targetKm,
      prediction: prediction,
      standardPrediction: options.standard,
      endurancePrediction: options.endurance,
      modelSelection: selection,
      onModelSelectionChanged: (value) =>
          unawaited(_setPersonalModelSelection(value)),
      draft: PlanInputDraft(
        mode: PlanInputMode.flatData,
        distanceKm: targetKm,
        paceSecPerKm: pace > 0 ? pace : null,
        adjustedByTime: byTime,
        adjustedTimeSec: byTime ? value : null,
        stopsMin: stopsMin,
      ),
      previewFor: (choice) =>
          _previewPlanInput(choice) ?? AppStrings.paceInputPreviewUnavailable,
    );
  }

  Future<PersonalModelSelection> _ensurePersonalModelSelection() async {
    final cached = _personalModelSelection;
    if (cached != null) return cached;
    final loaded = await CalibrationTrackStore().loadPersonalModelSelection();
    _personalModelSelection = loaded;
    return loaded;
  }

  Future<void> _setPersonalModelSelection(PersonalModelSelection value) async {
    _personalModelSelection = value;
    await CalibrationTrackStore().savePersonalModelSelection(value);
  }

  PacePrediction? _pickPrediction(
    ({PacePrediction? standard, PacePrediction? endurance}) options,
    PersonalModelSelection selection,
  ) => selection == PersonalModelSelection.endurance
      ? (options.endurance ?? options.standard)
      : (options.standard ?? options.endurance);

  /// Суммарные стоянки по промежуточным ПП, минуты (округлённо).
  int get _totalStopsMinutes =>
      (sumIntermediateStops(_stopsSecList(), _columns) / 60).round();

  /// Отдых перед сегментами маршрута: индекс сегмента совпадает с индексом
  /// колонки старта; стоянка на старте не учитывается.
  List<double> _stopsBeforeSegments(List<double> stopsSec, int count) {
    return [
      for (var index = 0; index < count; index++)
        index == 0 ? 0.0 : (index < stopsSec.length ? stopsSec[index] : 0.0),
    ];
  }

  /// Сегменты цели для усталостной модели: дистанция и отдых перед ним.
  List<ReferenceTargetSegment> _enduranceTargetSegments(
    List<PlanSegment> segments,
    List<double> stopsSec,
  ) {
    final rests = _stopsBeforeSegments(stopsSec, segments.length);
    return [
      for (var index = 0; index < segments.length; index++)
        ReferenceTargetSegment(
          distanceKm: segments[index].distanceKm,
          restBeforeSec: rests[index],
        ),
    ];
  }

  /// Ходовые времена сегментов плана для модели очков выносливости.
  ///
  /// Учитывает запланированные стоянки перед сегментами: отдых возвращает
  /// очки и снижает усталость последующих сегментов.
  ({List<double> movingSec, double averageFlatPaceSecPerKm})?
  _endurancePlanFromParts({
    required double freshPaceSecPerKm,
    required double costPerKm,
    required List<PlanSegment> segments,
    required List<double> stopsSec,
  }) {
    if (segments.isEmpty) return null;
    return enduranceMovingForPlan(
      freshPaceSecPerKm: freshPaceSecPerKm,
      costPerKm: costPerKm,
      distancesKm: [for (final segment in segments) segment.distanceKm],
      gapFactors: [for (final segment in segments) segment.gapFactor],
      environmentFactors: [
        for (final segment in segments) segment.environmentFactor,
      ],
      restBeforeSec: _stopsBeforeSegments(stopsSec, segments.length),
    );
  }

  ({List<double> movingSec, double averageFlatPaceSecPerKm})?
  _endurancePlanFromPrediction(
    PacePrediction? prediction,
    List<PlanSegment> segments,
    List<double> stopsSec,
  ) {
    if (prediction == null ||
        prediction.model != PacePredictionModel.endurance) {
      return null;
    }
    final fresh = prediction.enduranceFreshPaceSecPerKm;
    final cost = prediction.enduranceCostPerKm;
    if (fresh == null || cost == null) return null;
    return _endurancePlanFromParts(
      freshPaceSecPerKm: fresh,
      costPerKm: cost,
      segments: segments,
      stopsSec: stopsSec,
    );
  }

  ({List<double> movingSec, double averageFlatPaceSecPerKm})?
  _endurancePlanFromAnchor(
    PlanAnchor anchor,
    List<PlanSegment> segments,
    List<double> stopsSec,
  ) {
    final fresh = anchor.enduranceFreshPaceSec;
    final cost = anchor.enduranceCostPerKm;
    if (fresh == null || cost == null) return null;
    return _endurancePlanFromParts(
      freshPaceSecPerKm: fresh,
      costPerKm: cost,
      segments: segments,
      stopsSec: stopsSec,
    );
  }

  /// Пишет в таблицу результат плана с учётом стоянок и усталости.
  bool _writePlanResult(PlanResult plan, List<PlanSegment> segments) {
    final start =
        _parseTimeBuffer(_planTimes[0]) ?? _parseTimeBuffer(_tableTimes[0]);
    if (start == null) return false;
    for (var index = 1; index < _columns; index++) {
      final segmentIndex = index - 1;
      final distance = segmentIndex < segments.length
          ? segments[segmentIndex].distanceKm
          : 0.0;
      final moving = index < plan.movingSec.length
          ? plan.movingSec[index]
          : 0.0;
      final pace = distance > 0 ? moving / distance : 0.0;
      _planPaces[index] = pace > 0 ? _paceBufferFromSeconds(pace.round()) : '';
      _planTimes[index] = _timeBufferFromMinutes(
        start + (plan.arrivalSec[index] / 60).round(),
      );
    }
    _planDays = _computeDays(_planTimes);
    return true;
  }

  /// Опора для сохранённого прогноза: endurance хранит свежий темп и
  /// стоимость км, чтобы пересчитывать сегменты после смены стоянок.
  PlanAnchor _anchorForPrediction(PacePrediction prediction) {
    final fresh = prediction.enduranceFreshPaceSecPerKm;
    final cost = prediction.enduranceCostPerKm;
    if (prediction.model == PacePredictionModel.endurance &&
        fresh != null &&
        fresh.isFinite &&
        fresh > 0 &&
        cost != null &&
        cost.isFinite &&
        cost > 0) {
      return PlanAnchor.endurance(
        freshPaceSecPerKm: fresh,
        costPerKm: cost,
        averageFlatPaceSecPerKm: prediction.flatPaceSecPerKm,
      );
    }
    return PlanAnchor.flat(prediction.flatPaceSecPerKm);
  }

  /// Пункт шестерёнки «Рассчитать план»: тот же диалог, что и при вводе
  /// итогового времени или темпа.
  Future<void> _showPlanCalculationDialog({bool tourMode = false}) async {
    final targetKm = _totalTableDistance;
    if (targetKm == null || targetKm <= 0) {
      _showMessage(AppStrings.paceFillDistance);
      return;
    }
    if (_planStartMinutes == null) {
      _showMessage(AppStrings.paceFillStartTime);
      return;
    }
    _hideKeyboard();
    final selection = await _ensurePersonalModelSelection();
    final options = await _predictPaceOptionsFromTracks(
      targetKm,
      targetAscentM: _loadedTrack?.modelAscentM,
      targetGapKm: _gapSumKmForSegments(_planSegments()),
    );
    if (!mounted) return;
    if (tourMode && _tourPhase != _TourPhase.menuPlan) return;
    final prediction = _pickPrediction(options, selection);
    final currentPace =
        _planAnchor?.flatPaceSec ?? _overallPlannedPaceSeconds?.toDouble();
    final tour = UltraTourController.instance;
    final future = showPlanInputDialog(
      context,
      routeKm: targetKm,
      prediction: prediction,
      standardPrediction: options.standard,
      endurancePrediction: options.endurance,
      modelSelection: selection,
      onModelSelectionChanged: (value) =>
          unawaited(_setPersonalModelSelection(value)),
      tour: tourMode ? tour : null,
      draft: PlanInputDraft(
        mode: PlanInputMode.flatData,
        distanceKm: targetKm,
        // Тур показывает ввод своего темпа «как по асфальту».
        paceSecPerKm: tourMode ? 360 : currentPace,
        stopsMin: _totalStopsMinutes,
      ),
      previewFor: (choice) =>
          _previewPlanInput(choice) ?? AppStrings.paceInputPreviewUnavailable,
    );
    if (tourMode) _enterTourPhase(_TourPhase.planDialog);
    final choice = await future;
    if (choice == null || !mounted) return;
    _update(() {
      if (_parseTimeBuffer(_planTimes[0]) == null) {
        _planTimes[0] = _tableTimes[0];
      }
    });
    _applyPlanChoice(choice);
    if (tourMode) _enterTourPhase(_TourPhase.planRows);
  }

  /// Прогноз плоского темпа по личным трекам.
  ///
  /// Сначала личная модель по всем трекам с временем (в том числе без
  /// асфальта), затем старая асфальтовая. Треки и профиль читаются один
  /// раз и кэшируются в состоянии.
  Future<PacePrediction?> _predictPaceFromTracks(
    double targetKm, {
    double? targetAscentM,
    double? targetGapKm,
  }) async {
    if (!targetKm.isFinite || targetKm <= 0) return null;
    final selection = await _ensurePersonalModelSelection();
    if (!mounted) return null;
    final options = await _predictPaceOptionsFromTracks(
      targetKm,
      targetAscentM: targetAscentM,
      targetGapKm: targetGapKm,
    );
    if (!mounted) return null;
    return _pickPrediction(options, selection);
  }

  /// Прогнозы обеих личных моделей для переключателя в диалоге плана.
  Future<({PacePrediction? standard, PacePrediction? endurance})>
  _predictPaceOptionsFromTracks(
    double targetKm, {
    double? targetAscentM,
    double? targetGapKm,
  }) async {
    if (!targetKm.isFinite || targetKm <= 0) {
      return (standard: null, endurance: null);
    }
    final profile = _factorProfile ??= await FactorProfileStore().load();
    if (!mounted) return (standard: null, endurance: null);
    final tracks = await _calibrationTracksWithWeather(profile);
    if (!mounted) return (standard: null, endurance: null);
    final requireWeather = _environment.weatherEnabled;
    final planSegments = _planSegments();
    final planDistance = totalDistanceKm(planSegments);
    final targetSegments =
        planSegments.isNotEmpty &&
            planDistance > 0 &&
            (planDistance - targetKm).abs() <= 0.05
        ? _enduranceTargetSegments(planSegments, _stopsSecList())
        : const <ReferenceTargetSegment>[];
    PacePrediction? forSelection(PersonalModelSelection selection) {
      final personal = predictPersonalPace(
        tracks: tracks,
        profile: profile,
        targetKm: targetKm,
        targetAscentM: targetAscentM,
        targetMaxEleM: _targetMaxEleM,
        targetSurfaceShares: _targetSurfaceShares,
        targetGapKm: targetGapKm,
        targetSegments: targetSegments,
        targetStartLat: _targetStartLat,
        targetStartLon: _targetStartLon,
        targetFinishLat: _targetFinishLat,
        targetFinishLon: _targetFinishLon,
        requireWeather: requireWeather,
        modelSelection: selection,
      );
      if (personal != null) return personal;
      return predictAsphaltPace(
        tracks: requireWeather
            ? [
                for (final track in tracks)
                  if (hasWeatherForModel(track)) track,
              ]
            : tracks,
        profile: profile,
        targetKm: targetKm,
      );
    }

    final standard = forSelection(PersonalModelSelection.standard);
    final endurance = forSelection(PersonalModelSelection.endurance);
    if (standard == null && endurance == null) {
      return (standard: null, endurance: null);
    }
    return (standard: standard, endurance: endurance);
  }

  /// Сохранённые сводки с догруженной архивной погодой.
  ///
  /// Сводки без окружения догружаются архивом по времени и месту старта. Они
  /// сохраняются в хранилище, поэтому в следующий раз сеть не нужна. Неудачи
  /// запоминаются до перезапуска экрана.
  Future<List<CalibrationTrack>> _calibrationTracksWithWeather(
    FactorProfile profile,
  ) async {
    final current = _calibrationTracks ??= await CalibrationTrackStore().load();
    final provider = _historicalWeather ??= historicalWeatherProvider();
    final result = await backfillTrackWeather(
      tracks: current,
      provider: provider,
      profile: profile,
      skipIds: _weatherFailedIds,
    );
    _weatherFailedIds.addAll(result.failedIds);
    if (result.updated > 0) {
      _calibrationTracks = result.tracks;
      await CalibrationTrackStore().save(result.tracks);
    }
    return _calibrationTracks ?? result.tracks;
  }

  /// Сумма `длина × GAP` без окружения, км: по ней прогноз km-effort
  /// переводится в плоский темп. Окружение план применяет сам по сегментам,
  /// поэтому итог учитывает погоду и покрытие цели независимо от порядка
  /// загрузки окружения.
  double? _gapSumKmForSegments(List<PlanSegment> segments) {
    if (segments.isEmpty) return null;
    final sum = gapSumKm(segments);
    return sum > 0 ? sum : null;
  }

  /// Максимальная высота целевого трека, м. `null` — высот нет.
  double? get _targetMaxEleM {
    final track = _loadedTrack?.track;
    if (track == null || !track.hasElevation) return null;
    var maxEle = double.negativeInfinity;
    for (final ele in track.eles) {
      if (ele.isFinite && ele > maxEle) maxEle = ele;
    }
    return maxEle.isFinite ? maxEle : null;
  }

  /// Координаты старта целевого трека. `null` — трека нет.
  double? get _targetStartLat {
    final track = _loadedTrack?.track;
    if (track == null || track.lats.isEmpty) return null;
    return track.lats.first;
  }

  double? get _targetStartLon {
    final track = _loadedTrack?.track;
    if (track == null || track.lons.isEmpty) return null;
    return track.lons.first;
  }

  double? get _targetFinishLat {
    final track = _loadedTrack?.track;
    if (track == null || track.lats.isEmpty) return null;
    return track.lats.last;
  }

  double? get _targetFinishLon {
    final track = _loadedTrack?.track;
    if (track == null || track.lons.isEmpty) return null;
    return track.lons.last;
  }

  /// Доли покрытия целевого маршрута по длине, 0…1. Пусто — данных нет.
  Map<SurfaceType, double> get _targetSurfaceShares {
    final runs = _environmentData?.surface ?? const <SurfaceRun>[];
    if (runs.isEmpty) return const {};
    final lengths = <SurfaceType, double>{};
    var total = 0.0;
    for (final run in runs) {
      final length = run.endM - run.startM;
      if (length <= 0) continue;
      lengths[run.type] = (lengths[run.type] ?? 0) + length;
      total += length;
    }
    if (total <= 0) return const {};
    return {
      for (final entry in lengths.entries) entry.key: entry.value / total,
    };
  }

  /// Сегменты для плана. Кэш тот же, что и у D+/D−: один проход по треку на
  /// изменение дистанций, а не на каждую клетку и не на каждый предпросмотр.
  List<PlanSegment> _planSegments() {
    final parsed = _loadedTrack;
    final environment = _environmentData;
    if (identical(parsed, _cachedPlanTrack) &&
        identical(environment, _cachedPlanEnvironment) &&
        identical(_manualMarks, _cachedPlanMarks) &&
        _cachedPlanColumns == _columns &&
        listEquals(_cachedPlanDistances, _tableDistances) &&
        _cachedPlanSegments != null) {
      return _cachedPlanSegments!;
    }
    final base = planSegmentsForColumns(
      parsed: parsed,
      columnDistancesKm: [
        for (final value in _tableDistances) parseDecimal(value) ?? 0,
      ],
    );
    final segments = environment == null
        ? base
        : [
            for (var index = 0; index < base.length; index++)
              PlanSegment(
                distanceKm: base[index].distanceKm,
                gapFactor: base[index].gapFactor,
                environmentFactor: _environmentFactorForSegment(index),
              ),
          ];
    _cachedPlanTrack = parsed;
    _cachedPlanEnvironment = environment;
    _cachedPlanMarks = _manualMarks;
    _cachedPlanColumns = _columns;
    _cachedPlanDistances = List<String>.of(_tableDistances);
    _cachedPlanSegments = segments;
    return segments;
  }

  /// Средний множитель окружения на сегменте `index → index+1`.
  ///
  /// Ручные метки-участки меняют покрытие: метка болота, песка, грязи,
  /// курумника, реки или льда перекрывает автоматическую догадку на своём
  /// отрезке.
  double _environmentFactorForSegment(int index) {
    final environment = _environmentData;
    if (environment == null || index + 1 >= _tableDistances.length) return 1.0;
    final startKm = parseDecimal(_tableDistances[index]) ?? 0;
    final endKm = parseDecimal(_tableDistances[index + 1]) ?? 0;
    if (endKm <= startKm) return 1.0;
    final runs = _manualMarks.isEmpty
        ? environment.surface
        : _coverageRunsWithMarks();
    return factorBetweenRuns(runs, startKm * 1000, endKm * 1000);
  }

  /// Текст предпросмотра «Плоский 6:00 → расчётный 6:38, итог 12:34 (со
  /// стоянками 45 мин)». Стоянки — суммарные минуты, распределяются по ПП.
  String? _previewPlanInput(PlanInputChoice choice) {
    final segments = _planSegments();
    final totalStopsSec = choice.stopsMin * 60.0;
    final stops = distributeStops(
      columns: _columns,
      totalSec: totalStopsSec,
      current: _stopsSecList(),
    );
    if (choice.mode == PlanInputMode.flatData) {
      final endurance = _endurancePlanFromPrediction(
        choice.personalPrediction,
        segments,
        stops,
      );
      if (endurance != null) {
        final plan = planForMoving(
          moving: endurance.movingSec,
          stopsSec: stops,
        );
        if (plan == null) return null;
        final distance = totalDistanceKm(segments);
        final moving = distance > 0
            ? formatPaceSeconds((plan.movingTotalSec / distance).round())
            : '';
        final flat = formatPaceSeconds(
          endurance.averageFlatPaceSecPerKm.round(),
        );
        final total = _hmText(plan.totalSec.round());
        return '${AppStrings.paceInputPreviewFlat} $flat → '
            '${AppStrings.paceInputPreviewCalc} $moving, '
            '${AppStrings.paceInputPreviewTotal} $total '
            '(${AppStrings.paceInputPreviewStops} ${choice.stopsMin} '
            '${AppStrings.paceInputMinutesShort})';
      }
    }
    final r = planFromInput(
      mode: choice.mode,
      reference: choice.reference,
      byTime: choice.byTime,
      value: choice.value,
      segments: segments,
      stopsSec: stops,
      totalStopsSec: totalStopsSec,
    );
    if (r == null) return null;
    final p = r.preview;
    final total = p.totalSec == null ? '' : _hmText(p.totalSec!.round());
    final moving = p.movingPaceSec == null
        ? ''
        : formatPaceSeconds(p.movingPaceSec!.round());
    if (p.flatPaceSec != null) {
      return '${AppStrings.paceInputPreviewFlat} '
          '${formatPaceSeconds(p.flatPaceSec!.round())} → '
          '${AppStrings.paceInputPreviewCalc} $moving, '
          '${AppStrings.paceInputPreviewTotal} $total '
          '(${AppStrings.paceInputPreviewStops} ${choice.stopsMin} '
          '${AppStrings.paceInputMinutesShort})';
    }
    return '${AppStrings.paceInputPreviewCalc} $moving, '
        '${AppStrings.paceInputPreviewTotal} $total '
        '(${AppStrings.paceInputPreviewStops} ${choice.stopsMin} '
        '${AppStrings.paceInputMinutesShort})';
  }

  String _hmText(int seconds) {
    final parts = splitSeconds(seconds);
    final h = parts.days * 24 + parts.hours;
    return '$h:${parts.minutes.toString().padLeft(2, '0')}';
  }

  Future<bool> _confirmAndApplyPlannedTime() async {
    final duration = _parseTimeBuffer(_plannedTimeOverride);
    final distance = _totalTableDistance;
    final start = _planStartMinutes;
    if (duration == null || duration <= 0) {
      _showMessage(AppStrings.paceEnterPlannedTime);
      return false;
    }
    if (distance == null || distance <= 0) {
      _showMessage(AppStrings.paceFillDistance);
      return false;
    }
    if (start == null) {
      _showMessage(AppStrings.paceFillStartTime);
      return false;
    }

    final planStartFilled = _parseTimeBuffer(_planTimes[0]) != null;
    final confirmed = await _confirmPlanRecalculation(
      planStartFilled
          ? AppStrings.pacePlanRewriteKeepStart
          : AppStrings.pacePlanRewriteUseLimit,
    );
    if (!confirmed) return false;

    final choice = await _askPlanInputMode(
      byTime: true,
      value: duration * 60.0,
    );
    if (!mounted) return false;

    _update(() {
      if (!planStartFilled) _planTimes[0] = _tableTimes[0];
      final paceSeconds = (duration * 60 / distance).round();
      _applyPlanSchedule(paceSeconds, totalMinutes: duration);
      _setFlatAnchorFromTime(duration * 60.0);
      _planSource = PlanSource.flat(paceSeconds.toDouble());
      _resetPlannedSummary();
    });
    if (choice != null) _applyPlanChoice(choice);
    return true;
  }

  Future<bool> _confirmAndApplyPlannedPace() async {
    final pace = _parsePaceBuffer(_plannedPaceOverride);
    final distance = _totalTableDistance;
    final start = _planStartMinutes;
    if (pace == null || pace <= 0) {
      _showMessage(AppStrings.paceEnterPlannedPace);
      return false;
    }
    if (distance == null || distance <= 0) {
      _showMessage(AppStrings.paceFillDistance);
      return false;
    }
    if (start == null) {
      _showMessage(AppStrings.paceFillStartTime);
      return false;
    }

    final planStartFilled = _parseTimeBuffer(_planTimes[0]) != null;
    final confirmed = await _confirmPlanRecalculation(
      planStartFilled
          ? AppStrings.pacePlanRewriteKeepStartPace
          : AppStrings.pacePlanRewriteUseLimitPace,
    );
    if (!confirmed) return false;

    final choice = await _askPlanInputMode(
      byTime: false,
      value: pace.toDouble(),
    );
    if (!mounted) return false;

    _update(() {
      if (!planStartFilled) _planTimes[0] = _tableTimes[0];
      _applyPlanSchedule(pace);
      _setFlatAnchor(pace.toDouble());
      _planSource = PlanSource.flat(pace.toDouble());
      _resetPlannedSummary();
    });
    if (choice != null) _applyPlanChoice(choice);
    return true;
  }

  Future<bool> _confirmPlanRecalculation(String message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(AppStrings.paceRecalcTitle),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text(AppStrings.paceRecalcAction),
            ),
          ],
        );
      },
    );
    return confirmed == true;
  }

  void _applyPlanSchedule(int paceSeconds, {int? totalMinutes}) {
    final start =
        _parseTimeBuffer(_planTimes[0]) ?? _parseTimeBuffer(_tableTimes[0]);
    if (start == null) return;

    final startDistance = parseDecimal(_tableDistances[0]) ?? 0;
    final paceBuffer = _paceBufferFromSeconds(paceSeconds);
    var lastIndex = 0;

    for (var index = 1; index < _columns; index++) {
      _planPaces[index] = paceBuffer;
      final distance = parseDecimal(_tableDistances[index]);
      if (distance == null) {
        _planTimes[index] = '';
        continue;
      }
      final delta = distance - startDistance;
      final minutes = (delta * paceSeconds / 60).round();
      _planTimes[index] = _timeBufferFromMinutes(start + minutes);
      lastIndex = index;
    }

    if (totalMinutes != null && lastIndex > 0) {
      _planTimes[lastIndex] = _timeBufferFromMinutes(start + totalMinutes);
    }
    _planPaces[0] = '';
    _planDays = _computeDays(_planTimes);

    // Recalculate subsequent checkpoint times based on their individual paces
    // if those paces have been manually entered
    for (var index = 1; index < _columns; index++) {
      final paced = _parsePaceBuffer(_planPaces[index]);
      if (paced == null || paced == 0) continue;

      final distance = parseDecimal(_tableDistances[index]);
      final prevDistance = parseDecimal(_tableDistances[index - 1]);
      if (distance == null || prevDistance == null) continue;

      final distanceDelta = distance - prevDistance;
      if (distanceDelta <= 0) continue;

      // Get the previous plan time
      final prevPlanTime = _parseTimeBuffer(_planTimes[index - 1]);
      if (prevPlanTime == null) continue;

      // Calculate time for this segment based on its pace
      final segmentMinutes = (paced * distanceDelta / 60).round();
      _planTimes[index] = _timeBufferFromMinutes(prevPlanTime + segmentMinutes);
    }
  }

  /// Применяет выбор диалога: опора по режиму, стоянки — суммарные минуты,
  /// распределённые по ПП. Возвращает false, если данных недостаточно.
  bool _applyPlanChoice(PlanInputChoice choice) {
    final totalStopsSec = choice.stopsMin * 60.0;
    final stops = distributeStops(
      columns: _columns,
      totalSec: totalStopsSec,
      current: _stopsSecList(),
    );
    final segments = _planSegments();
    if (choice.mode == PlanInputMode.flatData) {
      final personal = choice.personalPrediction;
      final endurance = _endurancePlanFromPrediction(personal, segments, stops);
      if (personal != null && endurance != null) {
        final plan = planForMoving(
          moving: endurance.movingSec,
          stopsSec: stops,
        );
        if (plan == null) return false;
        final source = _sourceFromChoice(
          choice,
          endurance.averageFlatPaceSecPerKm,
        );
        _update(() {
          _setStopsSecList(stops);
          _planSource = source;
          _planAnchor = PlanAnchor.endurance(
            freshPaceSecPerKm: personal.enduranceFreshPaceSecPerKm!,
            costPerKm: personal.enduranceCostPerKm!,
            averageFlatPaceSecPerKm: endurance.averageFlatPaceSecPerKm,
          );
          _writePlanResult(plan, segments);
        });
        _refreshEnvironmentForPlan();
        return true;
      }
    }
    final r = planFromInput(
      mode: choice.mode,
      reference: choice.reference,
      byTime: choice.byTime,
      value: choice.value,
      segments: segments,
      stopsSec: stops,
      totalStopsSec: totalStopsSec,
    );
    if (r == null) return false;
    final movingPace = r.preview.movingPaceSec;
    final source = switch (choice.mode) {
      PlanInputMode.flatData => _sourceFromChoice(
        choice,
        r.preview.flatPaceSec,
      ),
      PlanInputMode.withAdjustment =>
        movingPace == null
            ? const PlanSource.none()
            : PlanSource.adjusted(movingPace),
    };
    _update(() {
      _setStopsSecList(stops);
      _planSource = source;
      if (_mountainEnabled) {
        _planAnchor = _toPlanAnchor(r.anchor);
        if (!_recomputeMountainPlan()) {
          _planSource = const PlanSource.none();
        }
        return;
      }
      // Без горного режима опора не нужна: раскладываем ровным темпом.
      if (movingPace == null || movingPace <= 0) return;
      final totalMinutes = r.preview.totalSec == null
          ? null
          : (r.preview.totalSec! / 60).round();
      _applyPlanSchedule(movingPace.round(), totalMinutes: totalMinutes);
    });
    // Погода запрашивалась на прежнее время прибытия — после нового плана
    // её нужно пересчитать (или восстановить из кэша по новым временам).
    _refreshEnvironmentForPlan();
    return true;
  }

  /// Источник для подписи «План» по введённому опорному забегу.
  PlanSource _sourceFromChoice(PlanInputChoice choice, double? flatPaceSec) {
    final personal = choice.personalPrediction;
    if (personal != null) {
      return PlanSource.personal(
        paceSec: flatPaceSec ?? personal.flatPaceSecPerKm,
        tracks: personal.samplesUsed ?? 0,
        kmEffort: personal.model == PacePredictionModel.kmEffort,
        endurance: personal.model == PacePredictionModel.endurance,
      );
    }
    final reference = choice.reference;
    if (reference == null) return const PlanSource.none();
    return PlanSource.reference(
      km: reference.distanceKm,
      sec: reference.timeSec,
      riegel: reference.riegel,
      paceSec: flatPaceSec,
    );
  }

  /// Источник для автозаполнения: самый длинный асфальтовый трек и Ригель.
  PlanSource _sourceFromPrediction(PacePrediction prediction) {
    final samples = prediction.samplesUsed;
    final usesPersonal =
        samples != null &&
        (prediction.trailTracks > 0 ||
            prediction.model == PacePredictionModel.kmEffort ||
            prediction.model == PacePredictionModel.endurance);
    if (usesPersonal) {
      return PlanSource.personal(
        paceSec: prediction.flatPaceSecPerKm,
        tracks: samples,
        kmEffort: prediction.model == PacePredictionModel.kmEffort,
        endurance: prediction.model == PacePredictionModel.endurance,
      );
    }
    return PlanSource.reference(
      km: prediction.referenceKm,
      sec: prediction.referenceKm * prediction.referenceFlatPaceSecPerKm,
      riegel: true,
      paceSec: prediction.flatPaceSecPerKm,
    );
  }

  PlanAnchor _toPlanAnchor(PlanInputAnchor a) => switch (a.mode) {
    PlanAnchorMode.flat => PlanAnchor.flat(a.value),
    PlanAnchorMode.targetTime => PlanAnchor.targetTime(a.value.round()),
    PlanAnchorMode.targetPace => PlanAnchor.targetPace(a.value),
    PlanAnchorMode.manual => const PlanAnchor.manual(),
  };

  /// Опора «плоский темп» — только при включённом горном режиме: без него
  /// план считается как раньше и опора не нужна.
  void _setFlatAnchor(double paceSec) {
    if (!_mountainEnabled || paceSec <= 0) return;
    _planAnchor = PlanAnchor.flat(paceSec);
  }

  /// Итог по времени «плоские данные»: `p0 = (T − стоянки) / D` (§7.3).
  /// Стоянок в UI пока нет, поэтому учитываем сохранённые.
  void _setFlatAnchorFromTime(double totalSec) {
    if (!_mountainEnabled) return;
    final distance = _totalTableDistance;
    if (distance == null || distance <= 0) return;
    final stops = _stopsSecList();
    final moving = totalSec - sumIntermediateStops(stops, _columns);
    if (moving <= 0) return;
    _setFlatAnchor(moving / distance);
  }

  /// Пересчёт плана по опоре при изменении дистанций (§7.5). Работает только
  /// в горном режиме и при заданной опоре; иначе план не трогаем.
  /// Возвращает true, если план изменился.
  bool _recomputeMountainPlan() {
    final anchor = _planAnchor;
    if (!_mountainEnabled || anchor == null) return false;
    // Ручная правка времени или темпа: значения пользователя не пересчитываем.
    if (anchor.kind == PlanAnchorKind.manual) return false;
    final segments = _planSegments();
    if (segments.isEmpty) return false;
    final start =
        _parseTimeBuffer(_planTimes[0]) ?? _parseTimeBuffer(_tableTimes[0]);
    if (start == null) return false;
    if (anchor.kind == PlanAnchorKind.endurance) {
      final stops = _stopsSecList();
      final endurance = _endurancePlanFromAnchor(anchor, segments, stops);
      if (endurance == null) return false;
      final plan = planForMoving(moving: endurance.movingSec, stopsSec: stops);
      if (plan == null) return false;
      return _writePlanResult(plan, segments);
    }
    final plan = recomputePlan(
      anchor: switch (anchor.kind) {
        PlanAnchorKind.flat => PlanAnchorMode.flat,
        PlanAnchorKind.targetTime => PlanAnchorMode.targetTime,
        PlanAnchorKind.targetPace => PlanAnchorMode.targetPace,
        PlanAnchorKind.manual ||
        PlanAnchorKind.endurance => PlanAnchorMode.manual,
      },
      segments: segments,
      stopsSec: _stopsSecList(),
      flatPaceSec: anchor.flatPaceSec,
      targetTotalSec: anchor.targetTotalSec?.toDouble(),
      targetPaceSec: anchor.targetPaceSec,
    );
    if (plan == null) return false;

    for (var index = 1; index < _columns; index++) {
      final pace = plan.paceSec[index];
      _planPaces[index] = pace > 0 ? _paceBufferFromSeconds(pace.round()) : '';
      _planTimes[index] = _timeBufferFromMinutes(
        start + (plan.arrivalSec[index] / 60).round(),
      );
    }
    _planDays = _computeDays(_planTimes);
    return true;
  }

  /// Ручная правка сегмента переводит опору в `manual` (§7.2).
  void _markManualAnchor() {
    _planSource = const PlanSource.none();
    if (!_mountainEnabled) return;
    _planAnchor = const PlanAnchor.manual();
  }

  List<double> _stopsSecList() {
    return [
      for (var i = 0; i < _columns; i++)
        i < _stopsSec.length ? _stopsSec[i].toDouble() : 0,
    ];
  }

  void _setStopsSecList(List<double> stops) {
    _stopsSec = [for (final value in stops) value.round()];
  }

  /// Минуты стоянки на колонке (целые, внутренне — секунды). Пусто = 0.
  int _stopMinutes(int column) {
    if (column <= 0 || column >= _stopsSec.length) return 0;
    return _stopsSec[column] ~/ 60;
  }

  String _stopBufferText(int column) {
    final minutes = _stopMinutes(column);
    return minutes == 0 ? '' : minutes.toString();
  }

  /// Записывает стоянку колонки и сдвигает прибытия последующих колонок
  /// (дельта, §7.4). Для обычной опоры темпы сегментов не меняются; для
  /// модели очков выносливости последующие сегменты пересчитываются с
  /// восстановлением после стоянки.
  void _setStopMinutes(int column, int minutes) {
    if (column <= 0 || column >= _columns - 1) return;
    final before = _stopsSec.length > column ? _stopsSec[column] : 0;
    final stops = _stopsSecList();
    stops[column] = minutes * 60.0;
    _setStopsSecList(stops);
    final anchor = _planAnchor;
    if (anchor != null && anchor.kind == PlanAnchorKind.endurance) {
      final segments = _planSegments();
      final endurance = _endurancePlanFromAnchor(anchor, segments, stops);
      if (endurance != null) {
        final plan = planForMoving(
          moving: endurance.movingSec,
          stopsSec: stops,
        );
        if (plan != null && _writePlanResult(plan, segments)) return;
      }
    }
    final deltaMin = (stops[column] - before) ~/ 60;
    if (deltaMin == 0) return;
    for (var index = column + 1; index < _columns; index++) {
      final time = _parseTimeBuffer(_planTimes[index]);
      if (time == null) continue;
      _planTimes[index] = _timeBufferFromMinutes(time + deltaMin);
    }
    _planDays = _computeDays(_planTimes);
  }

  void _applyPlanPace(int column) {
    if (column <= 0) return;

    final pace = _parsePaceBuffer(_planPaces[column]);
    if (pace == null) return;

    final previousTime = _parseTimeBuffer(_planTimes[column - 1]) ?? 0;
    final previousDistance = parseDecimal(_tableDistances[column - 1]);
    final distance = parseDecimal(_tableDistances[column]);
    if (previousDistance == null || distance == null) return;

    final distanceDelta = distance - previousDistance;
    if (distanceDelta <= 0) return;

    final minutes = (pace * distanceDelta / 60).round();
    _planTimes[column] = _timeBufferFromMinutes(previousTime + minutes);
  }
}
