part of 'track_map_screen.dart';

extension _TrackMapInteractionPart on _TrackMapScreenState {
  void _notifyMarksChanged() {
    widget.onManualMarksChanged?.call(
      List<ManualCoverageMark>.unmodifiable(_manualMarks),
    );
  }

  // Ручные метки.

  Future<void> _startMarkPlacement() async {
    if (widget.onManualMarksChanged == null) return;
    final result = await _showMarkDialog(
      title: AppStrings.trackMapMarkTypeTitle,
      initialKind: ManualCoverageKind.ford,
    );
    if (result == null || !mounted) return;
    _rebuild(() {
      _rulerActive = false;
      _rulerStart = null;
      _rulerEnd = null;
      _rulerDistanceM = null;
      _rulerLine = const <LatLng>[];
      _pointInfo = null;
      _pointInfoPoint = null;
      _pendingKind = result.kind;
      _pendingComment = result.comment;
      _sectionStart = null;
      _sectionStartM = null;
    });
    _invalidateLayers();
  }

  void _cancelPlacement() {
    _rebuild(() {
      _pendingKind = null;
      _pendingComment = '';
      _sectionStart = null;
      _sectionStartM = null;
    });
  }

  void _handleMapTap(LatLng point) {
    final onPicked = widget.onPointPicked;
    if (onPicked != null && !_rulerActive && _pendingKind == null) {
      onPicked(widget.snapResolver?.call(point) ?? point);
      return;
    }
    if (_rulerActive) {
      _handleRulerTap(point);
      return;
    }
    final kind = _pendingKind;
    if (kind == null) {
      final info = widget.pointInfoResolver?.call(point);
      final snapped = widget.snapResolver?.call(point) ?? point;
      _rebuild(() {
        _pointInfo = info;
        _pointInfoPoint = info == null ? null : snapped;
      });
      _invalidateLayers(markers: true);
      return;
    }
    final snapped = widget.snapResolver?.call(point) ?? point;
    final distance = widget.distanceResolver?.call(snapped);

    if (!kind.isSection) {
      final mark = ManualCoverageMark(
        lat: snapped.latitude,
        lon: snapped.longitude,
        kind: kind,
        comment: _pendingComment,
        distanceM: distance,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      _rebuild(() {
        _manualMarks = [..._manualMarks, mark];
        _pendingKind = null;
        _pendingComment = '';
      });
      _invalidateLayers();
      _notifyMarksChanged();
      _showMessage(AppStrings.trackMapMarkAdded);
      return;
    }

    if (_sectionStart == null) {
      _rebuild(() {
        _sectionStart = snapped;
        _sectionStartM = distance;
      });
      return;
    }

    final startM = _sectionStartM;
    final endM = distance;
    if (startM == null || endM == null) {
      // Без километража участок не построить: трек не загружен.
      _showMessage(AppStrings.trackMapMarkOffTrack);
      return;
    }
    if ((endM - startM).abs() < 20) {
      _showMessage(AppStrings.trackMapMarkTooShort);
      return;
    }

    final start = _sectionStart!;
    final startDistance = math.min(startM, endM);
    final endDistance = math.max(startM, endM);
    final startPoint = startM <= endM ? start : snapped;
    final endPoint = startM <= endM ? snapped : start;
    final mark = ManualCoverageMark(
      lat: startPoint.latitude,
      lon: startPoint.longitude,
      distanceM: startDistance,
      endLat: endPoint.latitude,
      endLon: endPoint.longitude,
      endDistanceM: endDistance,
      kind: kind,
      comment: _pendingComment,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _rebuild(() {
      _manualMarks = [..._manualMarks, mark];
      _pendingKind = null;
      _pendingComment = '';
      _sectionStart = null;
      _sectionStartM = null;
    });
    _invalidateLayers();
    _notifyMarksChanged();
    _showMessage(AppStrings.trackMapMarkSectionAdded);
  }

  // Линейка.

  void _toggleRuler() {
    _rebuild(() {
      _rulerActive = !_rulerActive;
      _rulerStart = null;
      _rulerEnd = null;
      _rulerDistanceM = null;
      _rulerLine = const <LatLng>[];
      _pointInfo = null;
      _pointInfoPoint = null;
      if (_rulerActive) _pendingKind = null;
    });
    _invalidateLayers();
  }

  void _clearRuler() {
    _rebuild(() {
      _rulerStart = null;
      _rulerEnd = null;
      _rulerDistanceM = null;
      _rulerLine = const <LatLng>[];
    });
    _invalidateLayers();
  }

  void _handleRulerTap(LatLng point) {
    final start = _rulerStart;
    if (start == null) {
      _rebuild(() {
        _rulerStart = point;
        _rulerEnd = null;
        _rulerDistanceM = null;
        _rulerLine = const <LatLng>[];
      });
      _invalidateLayers();
      return;
    }

    final snappedStart = widget.snapResolver?.call(start) ?? start;
    final snappedEnd = widget.snapResolver?.call(point) ?? point;
    final offStart = haversineMeters(
      start.latitude,
      start.longitude,
      snappedStart.latitude,
      snappedStart.longitude,
    );
    final offEnd = haversineMeters(
      point.latitude,
      point.longitude,
      snappedEnd.latitude,
      snappedEnd.longitude,
    );
    final alongTrack =
        offStart <= _TrackMapScreenState._rulerOnTrackMeters &&
        offEnd <= _TrackMapScreenState._rulerOnTrackMeters &&
        widget.distanceResolver != null;

    late final double distance;
    late final List<LatLng> line;
    if (alongTrack) {
      final from = widget.distanceResolver!(snappedStart);
      final to = widget.distanceResolver!(snappedEnd);
      distance = (to - from).abs();
      final trackPoints = _primaryWithColor?.pointsBetween(from, to) ?? [];
      line = trackPoints.length >= 2 ? trackPoints : [start, point];
    } else {
      distance = haversineMeters(
        start.latitude,
        start.longitude,
        point.latitude,
        point.longitude,
      );
      line = [start, point];
    }

    _rebuild(() {
      _rulerEnd = point;
      _rulerDistanceM = distance;
      _rulerLine = line;
    });
    _invalidateLayers();
  }

  Future<void> _editMarkAt(int index) async {
    if (widget.onManualMarksChanged == null) return;
    if (index < 0 || index >= _manualMarks.length) return;
    final mark = _manualMarks[index];
    final result = await _showMarkDialog(
      title: AppStrings.trackMapEditMark,
      initialKind: mark.kind,
      initialComment: mark.comment,
      allowDelete: true,
    );
    if (result == null || !mounted) return;

    _rebuild(() {
      final next = List<ManualCoverageMark>.of(_manualMarks);
      if (result.delete) {
        next.removeAt(index);
      } else {
        next[index] = mark.copyWith(kind: result.kind, comment: result.comment);
      }
      _manualMarks = next;
    });
    _invalidateLayers();
    _notifyMarksChanged();
    _showMessage(
      result.delete
          ? AppStrings.trackMapMarkDeleted
          : AppStrings.trackMapMarkSaved,
    );
  }

  Future<({ManualCoverageKind kind, String comment, bool delete})?>
  _showMarkDialog({
    required String title,
    required ManualCoverageKind initialKind,
    String initialComment = '',
    bool allowDelete = false,
  }) {
    var kind = initialKind;
    var comment = initialComment;
    return showDialog<({ManualCoverageKind kind, String comment, bool delete})>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final option in ManualCoverageKind.values)
                      ListTile(
                        key: ValueKey('track-map-mark-kind-${option.name}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _markKindIcon(option),
                          color: _markKindColor(option),
                        ),
                        title: Text(_markKindLabel(option)),
                        subtitle: option.isSection
                            ? const Text(AppStrings.trackMapMarkEndHint)
                            : null,
                        trailing: kind == option
                            ? const Icon(Icons.check, color: AppColors.accent)
                            : null,
                        onTap: () => setDialogState(() => kind = option),
                      ),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const ValueKey('track-map-mark-comment'),
                      initialValue: initialComment,
                      maxLength: 120,
                      decoration: const InputDecoration(
                        labelText: AppStrings.trackMapMarkComment,
                      ),
                      onChanged: (value) => comment = value,
                    ),
                  ],
                ),
              ),
              actions: [
                if (allowDelete)
                  TextButton(
                    key: const ValueKey('track-map-mark-delete'),
                    onPressed: () => Navigator.pop(dialogContext, (
                      kind: kind,
                      comment: comment.trim(),
                      delete: true,
                    )),
                    child: const Text(AppStrings.trackMapMarkDelete),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text(AppStrings.cancel),
                ),
                FilledButton(
                  key: const ValueKey('track-map-mark-confirm'),
                  onPressed: () => Navigator.pop(dialogContext, (
                    kind: kind,
                    comment: comment.trim(),
                    delete: false,
                  )),
                  child: const Text(AppStrings.save),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _markKindLabel(ManualCoverageKind kind) => kind.label;

  IconData _markKindIcon(ManualCoverageKind kind) => kind.icon;

  Color _markKindColor(ManualCoverageKind kind) => kind.color;

  List<Marker> _rulerMarkers() {
    final midpoint = _rulerLine.isEmpty
        ? _rulerEnd!
        : _rulerLine[(_rulerLine.length - 1) ~/ 2];
    final text = formatLiveDistance(_rulerDistanceM);
    return [
      Marker(
        point: midpoint,
        width: 140,
        height: 26,
        child: Center(
          child: Material(
            color: AppColors.surface.withValues(alpha: 0.9),
            borderRadius: const BorderRadius.all(Radius.circular(6)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                text,
                key: const ValueKey('track-map-ruler-distance'),
                style: const TextStyle(fontSize: 11, color: Colors.white),
              ),
            ),
          ),
        ),
      ),
      Marker(
        point: _rulerEnd!,
        width: 28,
        height: 28,
        child: IconButton(
          key: const ValueKey('track-map-ruler-clear'),
          icon: const Icon(Icons.close, size: 18),
          color: AppColors.danger,
          tooltip: AppStrings.cancel,
          onPressed: _clearRuler,
        ),
      ),
    ];
  }
}
