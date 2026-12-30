part of 'track_map_screen.dart';

extension _TrackMapLivePart on _TrackMapScreenState {
  // Сервис локации.

  LatLng? get _liveStartPoint => liveStartPoint(_primaryTrack);

  double get _liveStartZoneDisplayRadiusM =>
      _liveStartZoneRadiusM ?? liveStartZoneMinRadiusM;

  /// Круг старта виден, пока live-режим включён и старт ещё не зафиксирован.
  bool get _showLiveStartZone =>
      _liveEnabled && _liveStartAnchor == null && _liveStartPoint != null;

  Future<void> _initLiveState() async {
    await Future.wait([_liveStore.load(), _liveHistoryStore.load()]);
    if (!mounted) return;
    _liveStateLoaded = true;
    final state = _liveStore.stateFor(_liveTrackId);
    _manualLiveMarkerKey = state.manualMarkerKey;
    _liveStartAnchor = state.startAnchor;
    _liveStartZoneRadiusM = state.startZoneRadiusM;
    _restoreLiveHistory();
    if (!state.enabled || !_positionSource.isSupported) {
      _refreshLiveTarget();
      return;
    }
    final permission = await _positionSource.ensurePermission(request: false);
    if (!mounted) return;
    if (permission != LiveLocationPermission.granted) {
      _liveEnabled = false;
      _persistLiveState();
      _refreshLiveTarget();
      return;
    }
    await _startLive(requestPermission: false);
  }

  /// Регистрирует системную геозону старта, как только известен её радиус.
  Future<void> _ensureStartZoneMonitorStarted() async {
    if (_liveStartZoneMonitorStarted ||
        !_liveEnabled ||
        _liveStartAnchor != null) {
      return;
    }
    final center = _liveStartPoint;
    final radius = _liveStartZoneRadiusM;
    if (center == null || radius == null) return;
    _liveStartZoneMonitorStarted = true;
    await _startZoneMonitor.start(
      center: center,
      radiusM: radius,
      notBefore: _raceStartDateTime(),
      initiallyInside: _liveStartZoneInside,
    );
  }

  /// Забирает якорь, сохранённый фоновой геозоной, когда приложение вернулось.
  Future<void> _applyPendingStartAnchor() async {
    if (!_liveEnabled || _liveStartAnchor != null) return;
    final pending = await _startZoneMonitor.takePendingAnchor();
    if (!mounted || pending == null || !_liveEnabled) return;
    if (_liveStartAnchor != null) return;
    if (pending.time.isBefore(_raceStartDateTime())) return;
    _fixStartAnchor(pending);
  }

  /// Фиксирует старт и начинает считать темп гонки от этой точки.
  void _fixStartAnchor(LiveStartAnchor anchor) {
    if (_liveStartAnchor != null) return;
    _liveStartAnchor = anchor;
    _liveHistory.clear();
    _liveHistorySavedAt = null;
    _liveHistoryStore.clear(_liveTrackId);
    _liveStartZoneMonitorStarted = false;
    unawaited(_startZoneMonitor.stop());
    _persistLiveState();
    if (mounted) _rebuild(() {});
    _liveModel.notify();
  }

  /// Поднимает сохранённую историю темпа и обрезает её по окну.
  void _restoreLiveHistory() {
    _liveHistory
      ..clear()
      ..addAll(_liveHistoryStore.historyFor(_liveTrackId));
    _pruneLiveHistory();
  }

  Future<void> _toggleLive() async {
    if (_liveStarting) return;
    if (_liveEnabled) {
      await _stopLive();
    } else {
      await _startLive();
    }
  }

  Future<void> _startLive({bool requestPermission = true}) async {
    if (_liveStarting || _liveEnabled) return;
    final source = _positionSource;
    if (!source.isSupported) {
      if (requestPermission) {
        _showMessage(AppStrings.trackMapLiveUnsupported);
      }
      return;
    }

    _rebuild(() => _liveStarting = true);
    final permission = await source.ensurePermission(
      request: requestPermission,
    );
    if (!mounted) return;
    if (permission != LiveLocationPermission.granted) {
      _rebuild(() => _liveStarting = false);
      if (requestPermission) {
        _showMessage(_livePermissionMessage(permission));
      }
      return;
    }

    await _liveStore.load();
    if (!mounted) return;
    _liveStateLoaded = true;
    final saved = _liveStore.stateFor(_liveTrackId);
    _liveStartAnchor ??= saved.startAnchor;
    _liveStartZoneRadiusM ??= saved.startZoneRadiusM;
    if (_liveHistory.isEmpty) _restoreLiveHistory();
    _rebuild(() {
      _liveEnabled = true;
      _liveStarting = false;
      _liveFollow = true;
      _livePaused = false;
    });
    _invalidateLayers();
    _persistLiveState();
    if (requestPermission) {
      unawaited(_startZoneMonitor.requestBackgroundPermission());
    }
    await _applyPendingStartAnchor();
    if (!mounted || !_liveEnabled) return;

    final last = await source.lastKnownPosition();
    if (!mounted) return;
    if (last != null) {
      _handleLivePosition(last, allowStartLogic: _isFreshForStart(last));
    }

    await _subscribePositions();
    await _ensureStartZoneMonitorStarted();
    _refreshLiveTarget(fit: true);
    _startRaceLivePolling();
  }

  Future<void> _stopLive() async {
    _stopRaceLivePolling();
    _liveStaleTimer?.cancel();
    _liveStaleTimer = null;
    final subscription = _liveSubscription;
    _liveSubscription = null;
    await subscription?.cancel();
    _liveHistory.clear();
    _liveHistorySavedAt = null;
    _liveHistoryStore.clear(_liveTrackId);
    _liveStartZoneMonitorStarted = false;
    unawaited(_startZoneMonitor.stop());
    if (!mounted) return;
    _rebuild(() {
      _liveEnabled = false;
      _liveStarting = false;
      _liveStartAnchor = null;
      _liveStartZoneRadiusM = null;
      _liveStartZoneInside = false;
      _livePosition = null;
      _liveDistanceM = null;
      _liveOffTrackM = null;
      _liveShownAt = null;
      _liveTargetIndex = null;
      _liveFollow = true;
      _livePaused = false;
    });
    _invalidateLayers();
    _liveModel.notify();
    _persistLiveState();
  }

  /// Подписка на поток измерений. Отдельный метод, чтобы запуск и возврат из
  /// фона не дублировали обработку ошибок.
  Future<void> _subscribePositions() async {
    await _liveSubscription?.cancel();
    if (!mounted) return;
    _liveSubscription = _positionSource.positions.listen(
      _handleLivePosition,
      onError: (Object error) {
        debugPrint('uRunCalc: поток GPS прерван: $error');
        if (mounted) _showMessage(AppStrings.trackMapLiveNoSignal);
      },
    );
  }

  Future<void> _pauseLive() async {
    if (!_liveEnabled || _livePaused) return;
    _raceLive?.pause();
    _livePaused = true;
    _liveStaleTimer?.cancel();
    _liveStaleTimer = null;
    unawaited(_ensureStartZoneMonitorStarted());
    final subscription = _liveSubscription;
    _liveSubscription = null;
    await subscription?.cancel();
    _persistLiveHistory(force: true);
    _persistLiveState();
    await _liveHistoryStore.flush();
  }

  /// Возврат на экран: поток поднимается заново, история остаётся.
  Future<void> _resumeLive() async {
    if (!_liveEnabled || !_livePaused) return;
    _raceLive?.resume();
    _livePaused = false;
    final permission = await _positionSource.ensurePermission(request: false);
    if (!mounted || !_liveEnabled || _livePaused) return;
    if (permission != LiveLocationPermission.granted) {
      await _stopLive();
      return;
    }
    await _applyPendingStartAnchor();
    if (!mounted || !_liveEnabled || _livePaused) return;
    final last = await _positionSource.lastKnownPosition();
    if (!mounted || !_liveEnabled) return;
    if (last != null) {
      _handleLivePosition(last, allowStartLogic: _isFreshForStart(last));
    }
    await _subscribePositions();
    await _ensureStartZoneMonitorStarted();
  }

  /// Старая последняя точка не должна выбирать радиус зоны и фиксировать старт.
  bool _isFreshForStart(LivePosition position) {
    final age = _now().difference(position.time);
    return age <= const Duration(minutes: 2);
  }

  void _persistLiveState() {
    if (!_liveStateLoaded) return;
    _liveStore.save(
      _liveTrackId,
      LiveLocationState(
        enabled: _liveEnabled,
        manualMarkerKey: _manualLiveMarkerKey,
        startAnchor: _liveStartAnchor,
        startZoneRadiusM: _liveStartZoneRadiusM,
      ),
    );
  }

  String _livePermissionMessage(LiveLocationPermission permission) =>
      switch (permission) {
        LiveLocationPermission.denied => AppStrings.trackMapLiveDenied,
        LiveLocationPermission.deniedForever =>
          AppStrings.trackMapLiveDeniedForever,
        LiveLocationPermission.servicesDisabled =>
          AppStrings.trackMapLiveServicesDisabled,
        LiveLocationPermission.unsupported =>
          AppStrings.trackMapLiveUnsupported,
        LiveLocationPermission.granted => '',
      };

  void _handleLivePosition(
    LivePosition position, {
    bool allowStartLogic = true,
  }) {
    if (!mounted || !_liveEnabled || _livePaused) return;

    final distance = widget.distanceResolver?.call(position.point);
    final snap = widget.snapResolver;
    double? offTrack;
    if (snap != null) {
      final snapped = snap(position.point);
      offTrack = haversineMeters(
        position.point.latitude,
        position.point.longitude,
        snapped.latitude,
        snapped.longitude,
      );
    }

    final accurate = position.accuracyM == null || position.accuracyM! <= 100;
    final anchorAccurate =
        position.accuracyM == null ||
        position.accuracyM! <= _TrackMapScreenState._liveAnchorAccuracyM;
    if (allowStartLogic && _liveStartAnchor == null && accurate) {
      _updateLiveStartZone(position, canAnchor: anchorAccurate);
    }

    if (accurate) {
      final anchor = _liveStartAnchor;
      if (anchor == null || !position.time.isBefore(anchor.time)) {
        _liveHistory.add(position);
        if (_liveHistory.length > 1 &&
            position.time.isBefore(
              _liveHistory[_liveHistory.length - 2].time,
            )) {
          _liveHistory.sort((a, b) => a.time.compareTo(b.time));
        }
        _pruneLiveHistory();
      }
    }

    final show = _shouldShowLive(position);
    final first = _livePosition == null;
    if (show) {
      _livePosition = position;
      _liveDistanceM = distance;
      _liveOffTrackM = offTrack;
      _liveShownAt = position.time;
    }
    _refreshLiveTarget(distanceM: distance);
    _scheduleLiveStaleTimer(position);
    _persistLiveHistory();
    if (!show) return;
    _liveModel.notify();
    if (first) {
      // Первая точка: показываем её вместе с целью, как при включении сервиса.
      _fitLiveToTarget();
    } else {
      _maybeFollowLive(position);
    }
  }

  /// Выбирает радиус стартовой зоны при первом измерении и ловит выход из неё.
  void _updateLiveStartZone(LivePosition position, {required bool canAnchor}) {
    final start = _liveStartPoint;
    if (start == null) return;
    final distance = liveStartZoneDistanceM(
      start: start,
      point: position.point,
    );
    var radius = _liveStartZoneRadiusM;
    if (radius == null) {
      radius = liveStartZoneRadiusForDistance(distance);
      _liveStartZoneRadiusM = radius;
      _persistLiveState();
      if (mounted) _rebuild(() {});
    }

    final wasInside = _liveStartZoneInside;
    final inside = distance <= radius;
    _liveStartZoneInside = inside;
    unawaited(_ensureStartZoneMonitorStarted());

    if (inside || !canAnchor) return;
    final startAt = _raceStartDateTime();
    if (position.time.isBefore(startAt)) return;
    // Выход из зоны после старта либо первое открытие уже далеко на трассе.
    if (wasInside || distance > liveStartZoneMaxRadiusM) {
      _fixStartAnchor(
        LiveStartAnchor(time: position.time, point: position.point),
      );
    }
  }

  /// Ограничивает частоту обновлений интерфейса, не трогая историю темпа.
  bool _shouldShowLive(LivePosition position) {
    final shown = _livePosition;
    final shownAt = _liveShownAt;
    if (shown == null || shownAt == null) return true;
    if (position.time.difference(shownAt) >=
        _TrackMapScreenState._liveUiInterval) {
      return true;
    }
    return haversineMeters(
          position.point.latitude,
          position.point.longitude,
          shown.point.latitude,
          shown.point.longitude,
        ) >=
        _TrackMapScreenState._liveUiMinMeters;
  }

  /// Одноразовый таймер: в простое не пересобирает карту, а только сообщает
  /// панели, что данные устарели.
  void _scheduleLiveStaleTimer(LivePosition position) {
    _liveStaleTimer?.cancel();
    final deadline = position.time.add(
      const Duration(seconds: _TrackMapScreenState._liveStaleSeconds + 1),
    );
    final delay = deadline.difference(_now());
    _liveStaleTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      if (mounted) _liveModel.notify();
    });
  }

  void _pruneLiveHistory() {
    if (_liveHistory.isEmpty) return;
    final end = _liveHistory.last.time;
    final cutoff = end.subtract(_TrackMapScreenState._liveHistoryWindow);
    _liveHistory.removeWhere((sample) => sample.time.isBefore(cutoff));
    if (_liveHistory.length > _TrackMapScreenState._liveHistoryLimit) {
      _liveHistory.removeRange(
        0,
        _liveHistory.length - _TrackMapScreenState._liveHistoryLimit,
      );
    }
  }

  void _persistLiveHistory({bool force = false}) {
    if (!_liveStateLoaded || _liveHistory.isEmpty) return;
    final now = _now();
    final savedAt = _liveHistorySavedAt;
    if (!force &&
        savedAt != null &&
        now.difference(savedAt) <
            _TrackMapScreenState._liveHistorySaveInterval) {
      return;
    }
    _liveHistorySavedAt = now;
    _liveHistoryStore.save(_liveTrackId, List<LivePosition>.of(_liveHistory));
  }

  /// Ведёт камеру за точкой, только когда та вышла из «мёртвой зоны».
  void _maybeFollowLive(LivePosition position) {
    if (!_liveFollow || !_liveEnabled) return;
    final camera = _tryCamera();
    if (camera == null) return;
    final size = camera.nonRotatedSize;
    if (size.width <= 0 || size.height <= 0) return;
    final offset = camera.latLngToScreenOffset(position.point);
    final dx = (offset.dx - size.width / 2).abs();
    final dy = (offset.dy - size.height / 2).abs();
    if (dx <= size.width * 0.35 && dy <= size.height * 0.35) return;
    _mapController.move(position.point, camera.zoom);
  }

  List<LiveCheckpoint> _liveCheckpoints() {
    final primary = _primaryTrack;
    if (primary == null) return const <LiveCheckpoint>[];
    return buildLiveCheckpoints(primary, _raceStartDateTime());
  }

  DateTime _raceStartDateTime() {
    final provided = widget.raceStart;
    if (provided != null) return provided;
    final now = _now();
    final clock = _firstLiveClock();
    final date = DateTime(now.year, now.month, now.day);
    return clock == null ? date : date.add(Duration(minutes: clock));
  }

  int? _firstLiveClock() {
    final primary = _primaryTrack;
    if (primary == null) return null;
    for (final marker in primary.markers) {
      if (marker.limitClockMinutes != null) return marker.limitClockMinutes;
      if (marker.planClockMinutes != null) return marker.planClockMinutes;
    }
    return null;
  }

  void _refreshLiveTarget({bool fit = false, double? distanceM}) {
    final checkpoints = _liveCheckpoints();
    final previous = _liveTargetIndex;
    final current = distanceM ?? _liveDistanceM;
    int? next;
    if (checkpoints.isNotEmpty) {
      final manualKey = _manualLiveMarkerKey;
      if (manualKey != null) {
        final index = checkpoints.indexWhere(
          (checkpoint) => liveMarkerKey(checkpoint.marker) == manualKey,
        );
        if (index >= 0) {
          next = index;
        } else {
          _manualLiveMarkerKey = null;
          _persistLiveState();
        }
      }
      next ??= autoLiveCheckpointIndex(checkpoints, current);
    }

    if (previous != next) {
      _rebuild(() => _liveTargetIndex = next);
      _invalidateLayers(markers: true);
    }
    if (fit || (previous != next && _liveFollow && _livePosition != null)) {
      _fitLiveToTarget();
    }
  }

  TrackMapMarker? _liveTargetMarker() {
    if (!_liveEnabled) return null;
    final checkpoints = _liveCheckpoints();
    final index = _liveTargetIndex;
    if (index == null || index < 0 || index >= checkpoints.length) return null;
    return checkpoints[index].marker;
  }

  void _selectLiveTarget(int index) {
    final checkpoints = _liveCheckpoints();
    if (index < 0 || index >= checkpoints.length) return;
    _rebuild(() {
      _liveTargetIndex = index;
      _manualLiveMarkerKey = liveMarkerKey(checkpoints[index].marker);
    });
    _invalidateLayers(markers: true);
    _persistLiveState();
    _fitLiveToTarget();
  }

  void _selectLiveAuto() {
    _rebuild(() => _manualLiveMarkerKey = null);
    _persistLiveState();
    _refreshLiveTarget(fit: true);
  }

  int? _livePreviousIndex(int index) {
    final checkpoints = _liveCheckpoints();
    for (var candidate = index - 1; candidate >= 0; candidate--) {
      if (!checkpoints[candidate].isStart) return candidate;
    }
    return null;
  }

  int? _liveNextIndex(int index) {
    final checkpoints = _liveCheckpoints();
    return index + 1 < checkpoints.length ? index + 1 : null;
  }

  void _fitLiveToTarget() {
    _liveFollow = true;
    final position = _livePosition;
    if (position == null) return;
    final target = _liveTargetMarker();
    final bounds = TrackMapBounds.tryFromPoints([
      position.point,
      if (target != null) target.point,
    ]);
    if (bounds == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_hasArea(bounds)) {
        _mapController.move(bounds.center, 16);
        return;
      }
      final landscape =
          MediaQuery.orientationOf(context) == Orientation.landscape;
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: _latLngBounds(bounds),
          padding: EdgeInsets.fromLTRB(
            landscape ? (!_liveEnabled ? 68 : (_liveExpanded ? 320 : 260)) : 40,
            landscape ? 90 : (_liveEnabled && _liveExpanded ? 230 : 90),
            40,
            90,
          ),
          maxZoom: 16,
        ),
      );
    });
  }

  LiveLocationPanelData _buildLivePanelData() {
    final checkpoints = _liveCheckpoints();
    final index = _liveTargetIndex;
    if (checkpoints.isEmpty ||
        index == null ||
        index < 0 ||
        index >= checkpoints.length) {
      return LiveLocationPanelData.empty();
    }

    final now = _now();
    final target = checkpoints[index];
    final marker = target.marker;
    final currentM = _liveDistanceM ?? (_livePosition == null ? 0.0 : null);
    final remaining = currentM == null ? null : marker.distanceM! - currentM;
    final planPace = requiredPaceSecPerKm(
      now: now,
      targetAt: target.planAt,
      remainingM: remaining,
    );
    final limitPace = requiredPaceSecPerKm(
      now: now,
      targetAt: target.limitAt,
      remainingM: remaining,
    );
    final anchor = _liveStartAnchor;
    final awaitingStart = anchor == null;
    final overallPace = awaitingStart
        ? null
        : racePaceSecPerKm(
            now: now,
            anchorTime: anchor.time,
            anchorDistanceM: widget.distanceResolver?.call(anchor.point),
            currentDistanceM: _liveDistanceM,
          );
    final currentPace = awaitingStart
        ? null
        : actualPaceSecPerKm(
            history: _liveHistory,
            distanceResolver: widget.distanceResolver,
            since: anchor.time,
          );
    final etaPace = currentPace ?? overallPace;
    final eta = estimatedArrival(
      now: now,
      remainingM: remaining,
      paceSecPerKm: etaPace,
    );
    final status = _liveStatus(now);

    final planDiff = target.planAt?.difference(now);
    final limitDiff = target.limitAt?.difference(now);
    final planExpired = planDiff != null && planDiff.isNegative;
    final limitExpired = limitDiff != null && limitDiff.isNegative;
    String paceText(int? pace) =>
        pace == null || pace < 0 ? '—' : formatPace(pace);

    final badge = _liveBadge(marker);

    return LiveLocationPanelData(
      targetLabel: _liveTargetLabel(marker),
      targetBadgeText: badge.$1,
      targetBadgeIcon: badge.$2,
      targetIndex: index,
      options: [
        for (final checkpoint in checkpoints)
          _liveTargetLabel(checkpoint.marker),
      ],
      autoMode: _manualLiveMarkerKey == null,
      raceDayLabel:
          '${AppStrings.trackMapLiveRaceDay} '
          '${raceDayNumber(_raceStartDateTime(), now)}',
      trackRemaining: formatLiveDistance(
        remaining == null ? null : math.max(0, remaining),
      ),
      directRemaining: formatLiveDistance(
        directDistanceM(target, _livePosition?.point),
      ),
      planClock: formatClockMinutes(marker.planClockMinutes),
      planElapsed: marker.planMinutes == null
          ? '—'
          : _formatElapsed(marker.planMinutes!),
      limitClock: formatClockMinutes(marker.limitClockMinutes),
      limitElapsed: marker.limitMinutes == null
          ? '—'
          : _formatElapsed(marker.limitMinutes!),
      planPace: paceText(planPace),
      limitPace: paceText(limitPace),
      planCountdown: formatCountdown(planDiff),
      limitCountdown: formatCountdown(limitDiff),
      planExpired: planExpired,
      limitExpired: limitExpired,
      overallPace: formatPace(overallPace),
      actualPace: formatPace(currentPace),
      eta: formatArrivalClock(eta, relativeTo: now),
      awaitingStart: awaitingStart,
      gpsStatus: status.$1,
      gpsWarning: status.$2,
      hasData: true,
    );
  }

  /// Значок цели в свёрнутой панели: как на карте — номер ПП, `С`/`Ф`, а для
  /// совпадающих старта и финиша — флаг.
  (String?, IconData?) _liveBadge(TrackMapMarker marker) {
    final primary = _primaryTrack;
    TrackMapMarker? start;
    TrackMapMarker? finish;
    if (primary != null) {
      for (final candidate in primary.markers) {
        if (candidate.kind == TrackMapMarkerKind.start && start == null) {
          start = candidate;
        }
        if (candidate.kind == TrackMapMarkerKind.finish && finish == null) {
          finish = candidate;
        }
      }
    }
    final merged =
        start != null &&
        finish != null &&
        _distanceMeters(start.point, finish.point) <= _startFinishMergeMeters;
    if (merged &&
        (marker.kind == TrackMapMarkerKind.start ||
            marker.kind == TrackMapMarkerKind.finish)) {
      return (null, Icons.flag);
    }
    return (liveBadgeText(marker), null);
  }

  String _liveTargetLabel(TrackMapMarker marker) {
    if (marker.kind == TrackMapMarkerKind.start) {
      return AppStrings.paceTrackStartLabel;
    }
    if (marker.kind == TrackMapMarkerKind.finish) {
      return AppStrings.paceTrackFinishLabel;
    }
    final label = marker.label.trim();
    final number = marker.number;
    if (number == null) return label;
    final prefix = 'ПП $number';
    if (label.isEmpty || label == prefix) return prefix;
    return '$prefix · $label';
  }

  (String, bool) _liveStatus(DateTime now) {
    final position = _livePosition;
    if (position == null) {
      return (AppStrings.trackMapLiveWaiting, false);
    }
    final age = now.difference(position.time).inSeconds;
    if (age > 60) return (AppStrings.trackMapLiveStale, true);

    final offTrack = _liveOffTrackM;
    if (offTrack != null && offTrack > 250) {
      return (
        '${AppStrings.trackMapLiveOffTrack} ${formatLiveDistance(offTrack)}',
        true,
      );
    }

    final accuracy = position.accuracyM;
    if (accuracy == null) return ('GPS', false);
    final rounded = accuracy.round();
    if (accuracy > 50) return (AppStrings.trackMapLiveBad, true);
    return ('±$rounded м', false);
  }

  Marker _livePositionMarker() {
    final position = _livePosition!;
    return Marker(
      key: const ValueKey('track-map-live-position'),
      point: position.point,
      width: 30,
      height: 30,
      child: Semantics(
        label: AppStrings.trackMapLiveMe,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.lightBlue,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [
              BoxShadow(color: Colors.black54, blurRadius: 6, spreadRadius: 1),
            ],
          ),
          child: const Center(
            child: SizedBox(
              width: 7,
              height: 7,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Группирует маркеры основного трека. Совпадающие старт и финиш дают одну
  /// подпись «Старт / Финиш».
}

/// Живое состояние карты: точка, километраж и отметка устаревания.
///
/// Вынесено в отдельный [ChangeNotifier], чтобы GPS-измерения перерисовывали
/// только live-слой и панель, а не всю карту со статическими треками.
class _LiveLocationModel extends ChangeNotifier {
  void notify() => notifyListeners();
}
