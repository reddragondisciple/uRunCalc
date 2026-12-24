part of 'track_map_screen.dart';

extension _TrackMapLayersPart on _TrackMapScreenState {
  Future<void> _pruneTileCacheIfDue(MapTileCacheManager cache) async {
    if (!cache.isSupported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final last = prefs.getInt(_TrackMapScreenState._lastTilePruneKey) ?? 0;
      if (now - last < _TrackMapScreenState._tilePruneInterval.inMilliseconds) {
        return;
      }
      await cache.prune();
      await prefs.setInt(_TrackMapScreenState._lastTilePruneKey, now);
    } catch (error) {
      debugPrint('uRunCalc: кэш тайлов не очищен: $error');
    }
  }

  Future<void> _recordTilePrune() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        _TrackMapScreenState._lastTilePruneKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (error) {
      debugPrint('uRunCalc: отметка очистки кэша не сохранена: $error');
    }
  }

  TileProvider _buildTileProvider(MapBasemap basemap) {
    final builder = widget.tileProviderBuilder;
    if (builder != null) {
      final provider = builder(basemap);
      _providers.add(provider);
      return provider;
    }
    if (!basemap.hasTiles) {
      final provider = NetworkTileProvider(
        headers: _TrackMapScreenState._tileHeaders(),
      );
      _providers.add(provider);
      return provider;
    }
    final root = _cacheRootPath;
    final cache = _cache;
    if (root != null && (cache?.isSupported ?? false)) {
      final provider = createCachedTileProvider(
        rootPath: root,
        sourceId: basemap.id,
        headers: _TrackMapScreenState._tileHeaders(),
      );
      _providers.add(provider);
      return provider;
    }
    final provider = NetworkTileProvider(
      headers: _TrackMapScreenState._tileHeaders(),
    );
    _providers.add(provider);
    return provider;
  }

  void _setBasemap(MapBasemap basemap) {
    if (basemap.id == _basemap.id) return;
    _rebuild(() {
      _basemap = basemap;
      _tileProvider = _buildTileProvider(basemap);
    });
    unawaited(_basemapStore.save(basemap));
  }

  /// Догружает треки мероприятия в фоне: по их длине считаются цвета, а в
  /// «Слоях карты» появляются чекбоксы.
  Future<void> _loadOtherTracks() async {
    final loader = widget.allTracksLoader;
    if (loader == null || _tracksRequested) return;
    _tracksRequested = true;
    if (!mounted) return;
    _rebuild(() => _loadingTracks = true);
    try {
      final tracks = await loader();
      if (!mounted) return;
      final colored = _applyLengthColors(tracks);
      _rebuild(() {
        _secondary = colored;
        // Слои знаковых мест включаем сразу: иначе их маркеры не видны.
        _selectedTrackIds.addAll([
          for (final track in colored)
            if (track.isWaypointLayer) track.id,
        ]);
        _loadingTracks = false;
      });
      _invalidateLayers();
    } catch (error) {
      debugPrint('uRunCalc: не удалось загрузить треки мероприятия: $error');
      if (!mounted) return;
      _rebuild(() => _loadingTracks = false);
      _showMessage(AppStrings.trackMapLoadError);
    }
  }

  /// Красит треки по длине: основной — самый длинный или по своему месту.
  List<TrackMapTrack> _applyLengthColors(List<TrackMapTrack> others) {
    final primary = _primaryTrack;
    if (primary == null) return others;
    // Слои точек не дистанции: их нулевая длина не должна сдвигать шкалу.
    final ranked = [
      for (final track in others)
        if (!track.isWaypointLayer) track,
    ];
    final lengths = <double>[
      primary.lengthM,
      for (final track in ranked) track.lengthM,
    ];
    final colors = trackColorsByLength(lengths);
    _primaryColorValue = colors.isEmpty ? null : colors.first;
    return [
      for (final track in others)
        if (track.isWaypointLayer)
          track.copyWith(colorValue: Colors.grey.shade400.toARGB32())
        else
          track.copyWith(
            colorValue: colors.length > ranked.indexOf(track) + 1
                ? colors[ranked.indexOf(track) + 1]
                : track.colorValue,
          ),
    ];
  }

  TrackMapTrack? get _primaryTrack {
    for (final track in widget.data.tracks) {
      if (!track.isEmpty) return track;
    }
    return widget.data.tracks.isEmpty ? null : widget.data.tracks.first;
  }

  TrackMapTrack? get _primaryWithColor {
    final primary = _primaryTrack;
    if (primary == null) return null;
    final color = _primaryColorValue;
    return color == null ? primary : primary.copyWith(colorValue: color);
  }

  List<TrackMapTrack> get _visibleTracks => [
    ?_primaryWithColor,
    for (final track in _secondary)
      if (_selectedTrackIds.contains(track.id)) track,
  ];

  TrackMapBounds? get _visibleBounds {
    TrackMapBounds? bounds;
    for (final track in _visibleTracks) {
      final trackBounds = track.bounds;
      if (trackBounds == null) continue;
      bounds = bounds == null ? trackBounds : bounds.union(trackBounds);
    }
    for (final mark in _manualMarks) {
      if (!mark.isValid) continue;
      final markBounds = TrackMapBounds.tryFromPoints([
        LatLng(mark.lat, mark.lon),
        if (mark.isSection) LatLng(mark.endLat!, mark.endLon!),
      ]);
      if (markBounds == null) continue;
      bounds = bounds == null ? markBounds : bounds.union(markBounds);
    }
    return bounds;
  }

  LatLngBounds _latLngBounds(TrackMapBounds bounds) => LatLngBounds(
    LatLng(bounds.south, bounds.west),
    LatLng(bounds.north, bounds.east),
  );

  bool _hasArea(TrackMapBounds bounds) =>
      (bounds.north - bounds.south).abs() > 1e-9 ||
      (bounds.east - bounds.west).abs() > 1e-9;

  void _fitVisibleTracks() {
    final bounds = _visibleBounds;
    if (bounds == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_hasArea(bounds)) {
        // Одна точка: CameraFit.bounds на вырожденном прямоугольнике даёт NaN.
        _mapController.move(bounds.center, 14);
        return;
      }
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: _latLngBounds(bounds),
          padding: const EdgeInsets.fromLTRB(28, 90, 28, 90),
          maxZoom: 16,
        ),
      );
    });
  }

  Future<void> _saveRegion() async {
    final cache = _cache;
    final tour = widget.tourMode;
    // В туре сохранение — демонстрация шага. Даже если кэш или тайлы ещё не
    // готовы, сценарий не должен застрять: показываем результат и идём дальше.
    if (!tour && (cache == null || !cache.isSupported)) {
      _showMessage(AppStrings.trackMapCacheUnavailable);
      return;
    }

    final visible = _mapController.camera.visibleBounds;
    // Защищаем не только текущий кадр, но и весь район трека: иначе
    // сохранение на крупном зуме оставило бы обзорные тайлы без защиты.
    // Район общий для всех подложек, поэтому выбор подложки не важен.
    final trackBounds = _visibleBounds;
    var south = trackBounds == null
        ? visible.south
        : math.min(visible.south, trackBounds.south);
    var west = trackBounds == null
        ? visible.west
        : math.min(visible.west, trackBounds.west);
    var north = trackBounds == null
        ? visible.north
        : math.max(visible.north, trackBounds.north);
    var east = trackBounds == null
        ? visible.east
        : math.max(visible.east, trackBounds.east);

    // Ручные метки тоже должны попасть в защищённый район.
    for (final mark in _manualMarks) {
      if (!mark.isValid) continue;
      south = math.min(south, mark.lat);
      west = math.min(west, mark.lon);
      north = math.max(north, mark.lat);
      east = math.max(east, mark.lon);
    }

    final region = PinnedMapRegion(
      south: south,
      west: west,
      north: north,
      east: east,
      savedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    final previous = await cache?.loadPinnedRegion();
    if (!mounted) return;
    if (previous != null && !tour) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text(AppStrings.trackMapSaveTitle),
            content: const Text(AppStrings.trackMapSaveWarning),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                key: const ValueKey('track-map-save-confirm'),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text(AppStrings.save),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !mounted) return;
    }

    await cache?.savePinnedRegion(region);
    await cache?.prune();
    unawaited(_recordTilePrune());
    final cachedTiles = tour ? 0 : await cache?.countCachedTiles(region) ?? 0;
    if (!mounted) return;
    _showMessage(
      tour
          ? AppStrings.trackMapSavedTour
          : AppStrings.trackMapSaved(cachedTiles),
      highlight: tour,
    );
    if (tour) widget.onTourSaved?.call();
  }

  // Слои карты.

  Future<void> _showLayersSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            void refresh(VoidCallback action) {
              _invalidateLayers();
              setSheetState(action);
              if (mounted) _rebuild(action);
            }

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppStrings.trackMapLayers,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const _SectionLabel(AppStrings.trackMapBasemap),
                    for (final basemap in MapBasemap.values)
                      RadioListTile<MapBasemap>(
                        key: ValueKey('track-map-basemap-${basemap.id}'),
                        value: basemap,
                        // ignore: deprecated_member_use
                        groupValue: _basemap,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(basemap.label),
                        // ignore: deprecated_member_use
                        onChanged: (value) {
                          if (value == null) return;
                          refresh(() => _setBasemap(value));
                        },
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 8),
                      child: Text(
                        AppStrings.trackMapCacheHint,
                        key: const ValueKey('track-map-cache-hint'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const Divider(),
                    const _SectionLabel(AppStrings.trackMapLayersTracks),
                    if (_loadingTracks)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(AppStrings.trackMapLayersLoading),
                            ),
                          ],
                        ),
                      )
                    else if (_secondary.every((track) => track.isWaypointLayer))
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(AppStrings.trackMapLayersNoTracks),
                      )
                    else
                      for (final track in _secondary)
                        if (!track.isWaypointLayer)
                          CheckboxListTile(
                            key: ValueKey('track-map-track-${track.id}'),
                            value: _selectedTrackIds.contains(track.id),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            secondary: _TrackColorDot(
                              color: Color(track.colorValue),
                            ),
                            title: Text(track.label),
                            onChanged: (value) {
                              refresh(() {
                                if (value ?? false) {
                                  _selectedTrackIds.add(track.id);
                                } else {
                                  _selectedTrackIds.remove(track.id);
                                }
                              });
                              if (value ?? false) _fitVisibleTracks();
                            },
                          ),
                    if (_secondary.any((track) => track.isWaypointLayer))
                      const _SectionLabel(AppStrings.pacePlacesLayerLabel),
                    for (final layer in _secondary)
                      if (layer.isWaypointLayer)
                        CheckboxListTile(
                          key: ValueKey('track-map-place-${layer.id}'),
                          value: _selectedTrackIds.contains(layer.id),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          secondary: const Icon(Icons.place_outlined),
                          title: Text(layer.label),
                          onChanged: (value) {
                            refresh(() {
                              if (value ?? false) {
                                _selectedTrackIds.add(layer.id);
                              } else {
                                _selectedTrackIds.remove(layer.id);
                              }
                            });
                            if (value ?? false) _fitVisibleTracks();
                          },
                        ),
                    const Divider(),
                    const _SectionLabel(AppStrings.trackMapLayersMainTrack),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final mode in MainTrackDisplay.values)
                          ChoiceChip(
                            key: ValueKey('track-map-display-${mode.name}'),
                            label: Text(_displayLabel(mode)),
                            selected: _display == mode,
                            onSelected: (_) => refresh(() => _display = mode),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _displayLabel(MainTrackDisplay mode) => switch (mode) {
    MainTrackDisplay.color => AppStrings.trackMapDisplayColor,
    MainTrackDisplay.elevation => AppStrings.trackMapDisplayElevation,
    MainTrackDisplay.coverage => AppStrings.trackMapDisplayCoverage,
  };
}

class _TrackColorDot extends StatelessWidget {
  const _TrackColorDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
