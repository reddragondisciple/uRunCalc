part of 'track_map_screen.dart';

extension _TrackMapRaceLivePart on _TrackMapScreenState {
  /// Создаёт контроллер RaceResult для текущего мероприятия и дистанции.
  ///
  /// Пока карта в live-режиме, окно онлайн-результатов опрашивает RaceResult
  /// в том же live-ритме; при выключении live опрос останавливается.
  Future<void> _initRaceLiveResults() async {
    var controller = widget.raceLiveController;
    if (controller == null) {
      final eventName = widget.raceLiveEventName?.trim() ?? '';
      if (eventName.isEmpty) return;
      final distanceName =
          widget.raceLiveDistanceName?.trim() ?? widget.data.title;
      final trackKm = widget.data.tracks.isEmpty
          ? null
          : widget.data.tracks.first.lengthM / 1000;
      controller = RaceLiveController(
        eventName: eventName,
        distanceName: distanceName,
        finishDistanceKm:
            widget.raceLiveFinishKm ??
            (trackKm != null && trackKm > 0 ? trackKm : null),
      );
      _ownsRaceLive = true;
    }
    _raceLive = controller;
    await controller.initialize();
    if (!mounted) return;
    if (_liveEnabled && !_livePaused) {
      _startRaceLivePolling();
    }
    _rebuild(() {});
  }

  /// Включает автоматический опрос, если в сохранённой привязке есть
  /// ссылка и номер участника.
  void _startRaceLivePolling() {
    final controller = _raceLive;
    if (controller == null || !_liveEnabled || _livePaused) return;
    if (!controller.supportsLive) return;
    if (controller.link == null || controller.bib.trim().isEmpty) return;
    if (!controller.live) controller.setLive(true);
  }

  void _stopRaceLivePolling() {
    final controller = _raceLive;
    if (controller == null) return;
    if (controller.live) controller.setLive(false);
  }

  void _disposeRaceLiveResults() {
    final controller = _raceLive;
    _raceLive = null;
    if (controller == null) return;
    if (controller.live) controller.setLive(false);
    if (_ownsRaceLive) controller.dispose();
  }

  double _raceLiveWindowMaxWidth(BuildContext context, bool landscape) {
    final width = MediaQuery.sizeOf(context).width;
    if (landscape) return math.min(320.0, math.max(220.0, width - 340.0));
    return math.min(300.0, math.max(200.0, width - 84.0));
  }
}
