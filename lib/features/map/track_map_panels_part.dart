part of 'track_map_screen.dart';

extension _TrackMapPanelsPart on _TrackMapScreenState {
  Widget _buildTopBar() {
    return Material(
      key: const ValueKey('track-map-panel'),
      color: AppColors.surface.withValues(alpha: 0.9),
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _closeButton(),
              _liveButton(),
              Expanded(
                child: Text(
                  widget.data.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (widget.onManualMarksChanged != null) _addMarkButton(),
              _layersButton(),
              _saveButton(),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: _liveEnabled
                ? (_liveExpanded ? _buildLivePanel() : _buildMinimizedPanel())
                : const SizedBox(height: 0),
          ),
        ],
      ),
    );
  }

  /// Вертикальная панель для горизонтального режима.
  ///
  /// В свёрнутом виде — узкая полоса с повёрнутым заголовком. При включённом
  /// сервисе локации расширяется вправо и показывает те же данные, что и
  /// верхняя панель в портрете.
  Widget _buildSideBar() {
    return Material(
      key: const ValueKey('track-map-panel'),
      color: AppColors.surface.withValues(alpha: 0.9),
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.topLeft,
        child: _liveEnabled
            ? SizedBox(
                width: _liveExpanded ? 300 : 240,
                child: _buildExpandedSideBar(),
              )
            : SizedBox(width: 52, child: _buildCollapsedSideBar()),
      ),
    );
  }

  Widget _buildCollapsedSideBar() {
    return Column(
      children: [
        _closeButton(),
        _liveButton(),
        Expanded(
          child: RotatedBox(
            quarterTurns: 3,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  widget.data.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
        if (widget.onManualMarksChanged != null) _addMarkButton(),
        _layersButton(),
        _saveButton(),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _buildExpandedSideBar() {
    return Column(
      children: [
        Row(
          children: [
            _closeButton(),
            _liveButton(),
            Expanded(
              child: Text(
                widget.data.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            child: _liveExpanded ? _buildLivePanel() : _buildMinimizedPanel(),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            if (widget.onManualMarksChanged != null) _addMarkButton(),
            _layersButton(),
            _saveButton(),
          ],
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _buildLivePanel() {
    return ListenableBuilder(
      listenable: _liveModel,
      builder: (context, _) {
        final data = _buildLivePanelData();
        final previous = data.hasData
            ? _livePreviousIndex(data.targetIndex)
            : null;
        final next = data.hasData ? _liveNextIndex(data.targetIndex) : null;
        return LiveLocationPanel(
          data: data,
          onSelect: _selectLiveTarget,
          onPrevious: previous == null
              ? null
              : () => _selectLiveTarget(previous),
          onNext: next == null ? null : () => _selectLiveTarget(next),
          onAuto: _selectLiveAuto,
          onRecenter: _fitLiveToTarget,
          onMinimize: () => _rebuild(() => _liveExpanded = false),
        );
      },
    );
  }

  Widget _buildMinimizedPanel() {
    return ListenableBuilder(
      listenable: _liveModel,
      builder: (context, _) {
        return LiveLocationMinimizedPanel(
          data: _buildLivePanelData(),
          onExpand: () => _rebuild(() => _liveExpanded = true),
        );
      },
    );
  }

  Widget _liveButton() {
    if (!_positionSource.isSupported) return const SizedBox.shrink();
    if (_liveStarting) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return IconButton(
      key: const ValueKey('track-map-live-toggle'),
      tooltip: AppStrings.trackMapLive,
      icon: Icon(
        _liveEnabled ? Icons.pause_circle_filled : Icons.play_circle_outline,
      ),
      color: _liveEnabled ? AppColors.accent : null,
      onPressed: _toggleLive,
    );
  }

  Widget _closeButton() {
    return IconButton(
      key: const ValueKey('track-map-close'),
      tooltip: AppStrings.elevationChartClose,
      icon: const Icon(Icons.close),
      onPressed: () => Navigator.of(context).maybePop(),
    );
  }

  Widget _addMarkButton() {
    return IconButton(
      key: const ValueKey('track-map-add-mark'),
      tooltip: AppStrings.trackMapAddMark,
      icon: Icon(
        _pendingKind != null
            ? Icons.add_location_alt
            : Icons.add_location_alt_outlined,
      ),
      color: _pendingKind != null ? AppColors.accent : null,
      onPressed: _pendingKind != null ? _cancelPlacement : _startMarkPlacement,
    );
  }

  /// Нижние кнопки карты: линейка, под ней — SOS.
  Widget _buildBottomControls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [_rulerButton(), const SizedBox(height: 4), _sosButton()],
    );
  }

  Widget _rulerButton() {
    return IconButton(
      key: const ValueKey('track-map-ruler'),
      tooltip: AppStrings.trackMapRuler,
      icon: Icon(_rulerActive ? Icons.straighten : Icons.straighten_outlined),
      color: _rulerActive ? AppColors.accent : null,
      onPressed: _toggleRuler,
    );
  }

  Widget _sosButton() {
    return Tooltip(
      message: AppStrings.trackMapSos,
      child: Material(
        color: Colors.transparent,
        elevation: 0,
        shape: const CircleBorder(
          side: BorderSide(color: AppColors.danger, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('track-map-sos'),
          customBorder: const CircleBorder(),
          onTap: _sosLoading ? null : _openSos,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: _sosLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.danger,
                      ),
                    )
                  : const Text(
                      AppStrings.trackMapSos,
                      style: TextStyle(
                        color: AppColors.danger,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRulerHint() {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.straighten, size: 20, color: AppColors.accent),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                AppStrings.trackMapRulerHint,
                style: TextStyle(fontSize: 13),
              ),
            ),
            TextButton(
              key: const ValueKey('track-map-ruler-cancel'),
              onPressed: _toggleRuler,
              child: const Text(AppStrings.cancel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPointInfoPanel() {
    final info = _pointInfo!;
    return Material(
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.place_outlined,
                  size: 16,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 6),
                Text(
                  '${info.km.toStringAsFixed(2)} км',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                  key: const ValueKey('track-map-point-km'),
                ),
                const Spacer(),
                IconButton(
                  key: const ValueKey('track-map-point-close'),
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    _rebuild(() {
                      _pointInfo = null;
                      _pointInfoPoint = null;
                    });
                    _invalidateLayers(markers: true);
                  },
                ),
              ],
            ),
            if (info.nextCheckpoint != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${AppStrings.trackMapPointNext}: ${info.nextCheckpoint}',
                  key: const ValueKey('track-map-point-next'),
                ),
              ),
            for (final row in info.rows)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '${row.label}: '),
                      windHighlightSpan(row.value, row.windKmh, null),
                    ],
                  ),
                  key: ValueKey('track-map-point-${row.label}'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _layersButton() {
    return IconButton(
      key: const ValueKey('track-map-basemap'),
      tooltip: AppStrings.trackMapLayers,
      icon: const Icon(Icons.layers_outlined),
      onPressed: _showLayersSheet,
    );
  }

  Widget _saveButton() {
    return TourAnchor(
      id: 'track-map-save',
      child: IconButton(
        key: const ValueKey('track-map-save'),
        tooltip: AppStrings.trackMapSave,
        icon: const Icon(Icons.download_for_offline_outlined),
        onPressed: _saveRegion,
      ),
    );
  }

  Widget _buildAddMarkHint() {
    final kind = _pendingKind!;
    final text = !kind.isSection
        ? AppStrings.trackMapMarkPointHint
        : _sectionStart == null
        ? AppStrings.trackMapMarkStartHint
        : AppStrings.trackMapMarkEndHint;
    return Material(
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(_markKindIcon(kind), size: 20, color: _markKindColor(kind)),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
            TextButton(
              key: const ValueKey('track-map-add-mark-cancel'),
              onPressed: _cancelPlacement,
              child: const Text(AppStrings.cancel),
            ),
          ],
        ),
      ),
    );
  }

  /// Подсказка режима выбора точки для сравнения погоды.
  Widget _buildPickPointHint() {
    return Material(
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.touch_app_outlined, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                AppStrings.weatherComparisonMapHint,
                style: TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Подсказка про стартовую зону: пока старт не зафиксирован, круг на
  /// карте объясняет, когда начнётся отсчёт темпа.
  Widget _buildLiveStartZoneHint() {
    final radius = _liveStartZoneDisplayRadiusM.round();
    return Material(
      key: const ValueKey('track-map-live-start-hint'),
      color: AppColors.surface.withValues(alpha: 0.94),
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.flag_outlined, size: 20, color: AppColors.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppStrings.trackMapLiveStartZoneHint(radius),
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Подпись к режиму «подъём» и «покрытие»: без неё цвета не читаются.
  Widget _buildProjectionLegend() {
    if (_display == MainTrackDisplay.color) return const SizedBox.shrink();
    const labels = <(String, Color)>[
      ('ровно', Color(0xFF4CAF50)),
      ('3%', Color(0xFFCDDC39)),
      ('6%', Color(0xFFFF9800)),
      ('10%', Color(0xFFF44336)),
      ('15%+', Color(0xFFB71C1C)),
    ];
    final items = _display == MainTrackDisplay.elevation
        ? labels
        : const <(String, Color)>[
            ('асфальт', Color(0xFFB0BEC5)),
            ('грунт', Color(0xFF8D6E63)),
            ('трава', Color(0xFF66BB6A)),
            ('песок', Color(0xFFE6C86E)),
            ('грязь', Color(0xFF4E342E)),
          ];
    return Material(
      key: const ValueKey('track-map-legend'),
      color: AppColors.surface.withValues(alpha: 0.82),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 10, height: 4, color: item.$2),
                    const SizedBox(width: 4),
                    Text(item.$1, style: const TextStyle(fontSize: 10)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: AppColors.result),
      ),
    );
  }
}
