part of 'track_map_screen.dart';

/// Старт и финиш ближе этого расстояния сливаются в одну подпись.
const double _startFinishMergeMeters = 200;

/// Чекпойнты второстепенных треков ближе этого расстояния попадают во флаг.
const double _secondaryFlagMeters = 100;

extension _TrackMapMarkersPart on _TrackMapScreenState {
  List<Polyline> _staticPolylines(
    TrackMapTrack? primary,
    List<TrackMapTrack> secondary,
  ) {
    final cached = _polylinesCache;
    if (cached != null) return cached;
    final polylines = <Polyline>[
      // Второстепенные треки — тоньше основного, но полностью непрозрачные.
      for (final track in secondary)
        ...buildTrackPolylines(
          track,
          display: MainTrackDisplay.color,
          strokeWidth: secondaryTrackWidth,
          color: Color(track.colorValue),
        ),
      if (primary != null)
        ...buildOverlapHalos(primary: primary, secondary: secondary),
      if (primary != null)
        ...buildTrackPolylines(
          primary,
          display: _display,
          strokeWidth: primaryTrackWidth,
        ),
      ..._manualSectionPolylines(primary),
      if (_rulerLine.length >= 2 && _rulerDistanceM != null)
        Polyline(
          points: _rulerLine,
          strokeWidth: 3,
          color: _rulerColor.withValues(alpha: 0.9),
        ),
    ];
    return _polylinesCache = List<Polyline>.unmodifiable(polylines);
  }

  /// Прямая от текущей позиции до целевого ПП: тонкая пунктирная линия.
  /// Живёт отдельно от статических слоёв и обновляется на каждое измерение.
  Polyline? _liveTargetPolyline() {
    final position = _livePosition;
    final target = _liveTargetMarker();
    if (position == null || target == null) return null;
    return Polyline(
      points: [position.point, target.point],
      strokeWidth: 2,
      color: AppColors.accent.withValues(alpha: 0.9),
      pattern: StrokePattern.dashed(segments: [8, 8]),
    );
  }

  /// Участки ручных меток — поверх трека, цветом типа покрытия.
  List<Polyline> _manualSectionPolylines(TrackMapTrack? primary) {
    if (primary == null) return const [];
    final result = <Polyline>[];
    for (final mark in _manualMarks) {
      if (!mark.isSection || !mark.isValid) continue;
      final from = mark.fromDistanceM;
      final to = mark.toDistanceM;
      if (from == null || to == null) continue;
      final points = primary.pointsBetween(from, to);
      if (points.length < 2) continue;
      result.add(
        Polyline(
          points: points,
          strokeWidth: primaryTrackWidth + 3,
          color: _markKindColor(mark.kind).withValues(alpha: 0.55),
        ),
      );
    }
    return result;
  }

  /// Круг стартовой зоны: выход из него засчитывается как старт гонки.
  Widget _buildLiveStartZoneCircle() {
    final start = _liveStartPoint;
    if (start == null) return const SizedBox.shrink();
    final radius = _liveStartZoneDisplayRadiusM;
    return CircleLayer(
      key: const ValueKey('track-map-start-zone'),
      circles: [
        CircleMarker(
          point: start,
          radius: radius,
          useRadiusInMeter: true,
          color: AppColors.accent.withValues(alpha: 0.08),
          borderColor: AppColors.accent.withValues(alpha: 0.65),
          borderStrokeWidth: 2,
        ),
      ],
    );
  }

  Widget _buildAccuracyCircle() {
    final position = _livePosition;
    final accuracy = position?.accuracyM;
    if (position == null || accuracy == null || !accuracy.isFinite) {
      return const SizedBox.shrink();
    }
    return CircleLayer(
      circles: [
        CircleMarker(
          point: position.point,
          radius: accuracy.clamp(5, 500),
          useRadiusInMeter: true,
          color: Colors.lightBlue.withValues(alpha: 0.12),
          borderColor: Colors.lightBlue.withValues(alpha: 0.45),
          borderStrokeWidth: 1,
        ),
      ],
    );
  }

  /// Статические маркеры: ПП, второстепенные точки, ручные метки, линейка.
  /// Live-точка рисуется отдельным слоем и сюда не попадает.
  List<Marker> _staticMarkers() {
    final cached = _markersCache;
    if (cached != null) return cached;
    final markers = <Marker>[];
    final primary = _primaryWithColor;
    final groups = primary == null
        ? const <_CheckpointGroup>[]
        : _markerGroups(primary.markers);
    final target = _liveTargetMarker();

    // Второстепенные метки рядом с основным чекпойнтом не дублируем: они
    // показаны числами во флаге основной метки.
    final hiddenSecondary = <String>{};
    if (primary != null) {
      final color = Color(primary.colorValue);
      final placements = _captionPlacements(groups, primary);
      for (final group in groups) {
        markers.addAll(
          _primaryGroupMarkers(
            group,
            color,
            placements[group] ?? _CaptionPlacement.above,
            isTarget: target != null && identical(group.anchor, target),
          ),
        );
        if (!group.isWaypoint) {
          hiddenSecondary.addAll(_secondaryNear(group));
        }
      }
    }

    for (final track in _secondary) {
      if (!_selectedTrackIds.contains(track.id)) continue;
      for (final marker in track.markers) {
        if (marker.kind == TrackMapMarkerKind.waypoint) {
          // Author waypoints of regular tracks stay hidden on secondary
          // lines; separate place layers exist to show their names.
          if (!track.isWaypointLayer) continue;
          markers.add(_waypointLayerMarker(track, marker));
          continue;
        }
        if (hiddenSecondary.contains(_secondaryMarkerKey(track, marker))) {
          continue;
        }
        markers.add(_secondaryMarker(track, marker));
      }
    }
    final selectedPoint = _pointInfoPoint;
    if (selectedPoint != null) {
      markers.add(
        Marker(
          point: selectedPoint,
          width: 16,
          height: 16,
          child: Container(
            key: const ValueKey('track-map-point-marker'),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent.withValues(alpha: 0.85),
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      );
    }
    markers.addAll(_manualMarkers());
    if (_rulerEnd != null && _rulerDistanceM != null) {
      markers.addAll(_rulerMarkers());
    }
    return _markersCache = List<Marker>.unmodifiable(markers);
  }

  /// Подпись линейки и крестик у её конца для сброса.
  List<_CheckpointGroup> _markerGroups(List<TrackMapMarker> markers) {
    final groups = <_CheckpointGroup>[];
    // Одинаковые названия у нескольких точек (например, много «Бродов» из
    // GPX) не должны давать одинаковые ключи: иначе `Stack` карты путает
    // маркеры и оставляет их старые копии на экране.
    final usedKeys = <String, int>{};
    _CheckpointGroup groupOf(List<TrackMapMarker> list) {
      if (list.length > 1) {
        return _CheckpointGroup(list, stateKey: 'start-finish');
      }
      final anchor = list.first;
      final base = '${anchor.label}-${anchor.kind.name}';
      final count = usedKeys[base] ?? 0;
      usedKeys[base] = count + 1;
      return _CheckpointGroup(
        list,
        stateKey: count == 0 ? base : '$base-#$count',
      );
    }

    TrackMapMarker? start;
    TrackMapMarker? finish;
    for (final marker in markers) {
      if (marker.kind == TrackMapMarkerKind.start && start == null) {
        start = marker;
        continue;
      }
      if (marker.kind == TrackMapMarkerKind.finish && finish == null) {
        finish = marker;
        continue;
      }
      groups.add(groupOf(<TrackMapMarker>[marker]));
    }
    if (start != null &&
        finish != null &&
        _distanceMeters(start.point, finish.point) <= _startFinishMergeMeters) {
      groups.insert(0, groupOf(<TrackMapMarker>[start, finish]));
    } else {
      if (start != null) {
        groups.add(groupOf(<TrackMapMarker>[start]));
      }
      if (finish != null) {
        groups.add(groupOf(<TrackMapMarker>[finish]));
      }
    }
    return groups;
  }

  List<Marker> _primaryGroupMarkers(
    _CheckpointGroup group,
    Color color,
    _CaptionPlacement placement, {
    bool isTarget = false,
  }) {
    final markers = <Marker>[_primaryBadge(group, color, isTarget: isTarget)];
    if (!group.isWaypoint) {
      final parts = _secondaryFlagParts(group);
      if (parts.isNotEmpty) {
        markers.add(_secondaryFlagMarker(group, parts));
      }
    }
    markers.add(_primaryCaption(group, placement));
    return markers;
  }

  /// Метка ровно в точке трека: номер ПП цветом трека крупным шрифтом.
  Marker _primaryBadge(
    _CheckpointGroup group,
    Color color, {
    bool isTarget = false,
  }) {
    final outline = isTarget ? AppColors.warning : color;
    return Marker(
      point: group.anchor.point,
      width: 44,
      height: 44,
      alignment: Alignment.center,
      child: Center(
        child: GestureDetector(
          key: ValueKey(group.markerKey),
          behavior: HitTestBehavior.deferToChild,
          onTap: group.isWaypoint ? null : () => _toggleMarker(group.stateKey),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.78),
              shape: BoxShape.circle,
              border: Border.all(color: outline, width: isTarget ? 3.5 : 2),
              boxShadow: isTarget
                  ? [
                      BoxShadow(
                        color: AppColors.warning.withValues(alpha: 0.55),
                        blurRadius: 8,
                        spreadRadius: 2,
                      ),
                    ]
                  : null,
            ),
            child: SizedBox(
              width: 26,
              height: 26,
              child: Center(child: _badgeContent(group, outline)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _badgeContent(_CheckpointGroup group, Color color) {
    if (group.merged) {
      return Icon(Icons.flag, size: 16, color: color);
    }
    final marker = group.anchor;
    if (marker.kind == TrackMapMarkerKind.waypoint) {
      return Icon(Icons.place, size: 15, color: color);
    }
    final label = marker.number != null
        ? '${marker.number}'
        : marker.kind == TrackMapMarkerKind.start
        ? 'С'
        : 'Ф';
    return Text(
      label,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: color,
        height: 1,
      ),
    );
  }

  /// Подпись рядом с меткой. Положение выбирается по направлению трека и
  /// свободному месту, чтобы соседние подписи не накладывались.
  Marker _primaryCaption(_CheckpointGroup group, _CaptionPlacement placement) {
    final expanded = _expandedMarkerKeys.contains(group.stateKey);
    final detail = expanded ? _markerDetail(group) : null;
    final windKmh = _groupWindKmh(group);
    final title = expanded ? group.label : _captionTitle(group);
    final (alignment, childAlignment, padding) = switch (placement) {
      _CaptionPlacement.above => (
        Alignment.topCenter,
        Alignment.bottomCenter,
        const EdgeInsets.only(bottom: 26),
      ),
      _CaptionPlacement.below => (
        Alignment.bottomCenter,
        Alignment.topCenter,
        const EdgeInsets.only(top: 26),
      ),
      _CaptionPlacement.left => (
        Alignment.centerLeft,
        Alignment.centerRight,
        const EdgeInsets.only(right: 26),
      ),
      _CaptionPlacement.right => (
        Alignment.centerRight,
        Alignment.centerLeft,
        const EdgeInsets.only(left: 26),
      ),
    };
    return Marker(
      key: ValueKey(
        'track-map-caption-placement-${group.stateKey}-${placement.name}',
      ),
      point: group.anchor.point,
      width: 340,
      height: 190,
      alignment: alignment,
      child: Align(
        alignment: childAlignment,
        child: Padding(
          padding: padding,
          child: GestureDetector(
            key: ValueKey('track-map-marker-caption-${group.stateKey}'),
            behavior: HitTestBehavior.deferToChild,
            onTap: group.isWaypoint
                ? null
                : () => _toggleMarker(group.stateKey),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (detail != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text.rich(
                            windHighlightSpan(
                              detail,
                              windKmh,
                              const TextStyle(
                                fontSize: 10,
                                color: Colors.white70,
                                height: 1.2,
                              ),
                            ),
                            key: ValueKey(
                              'track-map-marker-detail-${group.stateKey}',
                            ),
                            maxLines: group.merged ? 8 : 5,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// В свёрнутой подписи номерного ПП показываем километраж, а не название.
  String _captionTitle(_CheckpointGroup group) {
    final marker = group.anchor;
    if (!group.merged && marker.number != null && marker.distanceM != null) {
      return _formatDistance(marker.distanceM!);
    }
    return group.label;
  }

  /// Раскладывает подписи по четырём сторонам метки: сначала предпочтительные
  /// для направления трека, затем остальные. Пересечения с уже занятыми
  /// подписями и метками штрафуются.
  Map<_CheckpointGroup, _CaptionPlacement> _captionPlacements(
    List<_CheckpointGroup> groups,
    TrackMapTrack track,
  ) {
    final result = <_CheckpointGroup, _CaptionPlacement>{};
    if (groups.isEmpty) return result;

    final camera = _tryCamera();
    final screen = <_CheckpointGroup, Offset>{};
    if (camera != null) {
      for (final group in groups) {
        screen[group] = camera.latLngToScreenOffset(group.anchor.point);
      }
    }

    // Бейджи меток тоже занимают место: подпись не должна их перекрывать.
    final occupied = <Rect>[
      for (final point in screen.values)
        Rect.fromCenter(center: point, width: 34, height: 34),
    ];
    // Флаг соседних чекпойнтов стоит справа от метки — подпись туда не ставим.
    for (final group in groups) {
      final point = screen[group];
      if (point == null || group.isWaypoint) continue;
      if (_secondaryFlagParts(group).isEmpty) continue;
      occupied.add(Rect.fromLTWH(point.dx + 16, point.dy - 9, 110, 18));
    }

    final ordered = List<_CheckpointGroup>.of(groups)
      ..sort((a, b) {
        final left = a.anchor.distanceM ?? double.infinity;
        final right = b.anchor.distanceM ?? double.infinity;
        return left.compareTo(right);
      });

    final viewport = camera == null
        ? null
        : Offset.zero & camera.nonRotatedSize;

    for (final group in ordered) {
      final expanded = _expandedMarkerKeys.contains(group.stateKey);
      final size = _captionSize(group, expanded);
      final candidates = _captionCandidates(group, track, camera);
      final point = screen[group];
      if (camera == null || point == null) {
        result[group] = candidates.first;
        continue;
      }

      var best = candidates.first;
      var bestScore = double.infinity;
      for (final candidate in candidates) {
        final rect = _captionRect(point, size, candidate);
        var score = 0.0;
        for (final other in occupied) {
          final overlap = rect.intersect(other);
          if (overlap.width > 0 && overlap.height > 0) {
            score += overlap.width * overlap.height;
          }
        }
        if (viewport != null) {
          final visible = rect.intersect(viewport);
          final visibleArea = visible.width > 0 && visible.height > 0
              ? visible.width * visible.height
              : 0.0;
          // Подпись за краем карты так же плоха, как наложение.
          score += (rect.width * rect.height - visibleArea) * 2;
        }
        if (score < bestScore) {
          best = candidate;
          bestScore = score;
        }
        if (score == 0) break;
      }
      result[group] = best;
      occupied.add(_captionRect(point, size, best));
    }
    return result;
  }

  /// Предпочтительные стороны: у вертикального трека — справа/слева, у
  /// горизонтального — сверху/снизу.
  List<_CaptionPlacement> _captionCandidates(
    _CheckpointGroup group,
    TrackMapTrack track,
    MapCamera? camera,
  ) {
    final direction = _trackDirection(group, track, camera);
    final vertical = direction == null
        ? true
        : direction.dy.abs() >= direction.dx.abs();
    return vertical
        ? const <_CaptionPlacement>[
            _CaptionPlacement.right,
            _CaptionPlacement.left,
            _CaptionPlacement.above,
            _CaptionPlacement.below,
          ]
        : const <_CaptionPlacement>[
            _CaptionPlacement.above,
            _CaptionPlacement.below,
            _CaptionPlacement.right,
            _CaptionPlacement.left,
          ];
  }

  Offset? _trackDirection(
    _CheckpointGroup group,
    TrackMapTrack track,
    MapCamera? camera,
  ) {
    final distance = group.anchor.distanceM;
    if (distance == null) return null;
    const windowM = 150.0;
    final before = track.pointAtDistance(distance - windowM);
    final after = track.pointAtDistance(distance + windowM);
    if (before == null || after == null) return null;
    if (camera != null) {
      return camera.latLngToScreenOffset(after) -
          camera.latLngToScreenOffset(before);
    }
    // Без камеры хватает знака компонент: масштаб по широте и долготе
    // отличается только косинусом широты.
    final lon =
        (after.longitude - before.longitude) *
        math.cos(before.latitude * math.pi / 180);
    return Offset(lon, after.latitude - before.latitude);
  }

  ({double width, double height}) _captionSize(
    _CheckpointGroup group,
    bool expanded,
  ) {
    final title = expanded ? group.label : _captionTitle(group);
    final detail = expanded ? _markerDetail(group) : null;
    final titleWidth = title.length * 6.4 + 16;
    final detailWidth = detail == null ? 0.0 : detail.length * 5.3 + 16;
    final width = math.max(
      56.0,
      math.min(300.0, math.max(titleWidth, detailWidth)),
    );
    final height = detail == null ? 22.0 : 80.0;
    return (width: width, height: height);
  }

  Rect _captionRect(
    Offset point,
    ({double width, double height}) size,
    _CaptionPlacement placement,
  ) {
    const gap = 26.0;
    final w = size.width;
    final h = size.height;
    return switch (placement) {
      _CaptionPlacement.above => Rect.fromLTWH(
        point.dx - w / 2,
        point.dy - gap - h,
        w,
        h,
      ),
      _CaptionPlacement.below => Rect.fromLTWH(
        point.dx - w / 2,
        point.dy + gap,
        w,
        h,
      ),
      _CaptionPlacement.left => Rect.fromLTWH(
        point.dx - gap - w,
        point.dy - h / 2,
        w,
        h,
      ),
      _CaptionPlacement.right => Rect.fromLTWH(
        point.dx + gap,
        point.dy - h / 2,
        w,
        h,
      ),
    };
  }

  MapCamera? _tryCamera() {
    try {
      return _mapController.camera;
    } catch (_) {
      return null;
    }
  }

  void _scheduleCaptionLayout() {
    if (_captionLayoutScheduled) return;
    _captionLayoutScheduled = true;
    _invalidateLayers(markers: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _captionLayoutScheduled = false;
      if (mounted) _rebuild(() {});
    });
  }

  void _onMapPositionChanged(MapCamera camera, bool hasGesture) {
    // Жест пользователя отключает слежение: карта не должна «вырываться»
    // из-под пальца при следующем измерении.
    if (hasGesture) _liveFollow = false;
    final last = _captionZoom;
    if (last != null && (camera.zoom - last).abs() < 0.05) return;
    _captionZoom = camera.zoom;
    _scheduleCaptionLayout();
  }

  /// Максимальная скорость ветра среди совмещённых маркеров группы.
  double? _groupWindKmh(_CheckpointGroup group) {
    double? result;
    for (final marker in group.markers) {
      final wind = marker.weatherWindKmh;
      if (wind == null) continue;
      result = result == null ? wind : math.max(result, wind);
    }
    return result;
  }

  /// Подсказка метки. Для старта и финиша работают те же данные ПП, что и для
  /// обычного чекпойнта. Если старт и финиш совпадают, подсказка одна: сверху
  /// данные старта, ниже — финиша.
  String? _markerDetail(_CheckpointGroup group) {
    final details = <String>[];
    for (final marker in group.markers) {
      final detail = _singleMarkerDetail(marker);
      if (detail == null) continue;
      if (group.merged) {
        final label = switch (marker.kind) {
          TrackMapMarkerKind.start => AppStrings.paceTrackStartLabel,
          TrackMapMarkerKind.finish => AppStrings.paceTrackFinishLabel,
          _ => marker.label,
        };
        details.add('$label: $detail');
      } else {
        details.add(detail);
      }
    }
    return details.isEmpty ? null : details.join(group.merged ? '\n' : ', ');
  }

  String? _singleMarkerDetail(TrackMapMarker marker) {
    if (marker.kind == TrackMapMarkerKind.waypoint) return null;
    final parts = <String>[];
    if (marker.distanceM != null) {
      parts.add(_formatDistance(marker.distanceM!));
    }
    final limitLabel = AppStrings.trackMapCheckpointLimit.toLowerCase();
    if (marker.limitClockMinutes != null) {
      final elapsed = marker.limitMinutes;
      parts.add(
        '$limitLabel ${formatClockMinutes(marker.limitClockMinutes)}'
        '${elapsed == null ? '' : ' (${_formatElapsed(elapsed)})'}',
      );
    } else if (marker.limitMinutes != null) {
      parts.add('$limitLabel ${_formatElapsed(marker.limitMinutes!)}');
    }
    final planLabel = AppStrings.trackMapCheckpointPlan.toLowerCase();
    if (marker.planClockMinutes != null) {
      final elapsed = marker.planMinutes;
      parts.add(
        '$planLabel ${formatClockMinutes(marker.planClockMinutes)}'
        '${elapsed == null ? '' : ' (${_formatElapsed(elapsed)})'}',
      );
    } else if (marker.planMinutes != null) {
      parts.add('$planLabel ${_formatElapsed(marker.planMinutes!)}');
    }
    if (marker.weather != null) {
      final base = parts.join(', ');
      return base.isEmpty ? marker.weather : '$base\n${marker.weather}';
    }
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// Флаг рядом с меткой: номера чекпойнтов второстепенных треков в 100 м.
  Marker _secondaryFlagMarker(
    _CheckpointGroup group,
    List<(String, Color)> parts,
  ) {
    return Marker(
      point: group.anchor.point,
      width: 170,
      height: 26,
      alignment: Alignment.centerRight,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              key: ValueKey('track-map-secondary-flag-${group.stateKey}'),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.flag_outlined,
                      size: 11,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 3),
                    for (var index = 0; index < parts.length; index++) ...[
                      if (index > 0)
                        const Text(
                          ', ',
                          style: TextStyle(fontSize: 10, color: Colors.white70),
                        ),
                      Text(
                        parts[index].$1,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: parts[index].$2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<(String, Color)> _secondaryFlagParts(_CheckpointGroup group) {
    final parts = <(String, Color)>[];
    for (final track in _secondary) {
      if (!_selectedTrackIds.contains(track.id)) continue;
      for (final marker in track.markers) {
        if (marker.kind == TrackMapMarkerKind.waypoint) continue;
        if (_distanceMeters(group.anchor.point, marker.point) >
            _secondaryFlagMeters) {
          continue;
        }
        parts.add((_secondaryFlagLabel(marker), Color(track.colorValue)));
      }
    }
    return parts;
  }

  Set<String> _secondaryNear(_CheckpointGroup group) {
    final keys = <String>{};
    for (final track in _secondary) {
      if (!_selectedTrackIds.contains(track.id)) continue;
      for (final marker in track.markers) {
        if (marker.kind == TrackMapMarkerKind.waypoint) continue;
        if (_distanceMeters(group.anchor.point, marker.point) <=
            _secondaryFlagMeters) {
          keys.add(_secondaryMarkerKey(track, marker));
        }
      }
    }
    return keys;
  }

  String _secondaryFlagLabel(TrackMapMarker marker) {
    if (marker.number != null) return '${marker.number}';
    return switch (marker.kind) {
      TrackMapMarkerKind.start => 'старт',
      TrackMapMarkerKind.finish => 'финиш',
      _ => marker.label,
    };
  }

  String _secondaryMarkerKey(TrackMapTrack track, TrackMapMarker marker) =>
      '${track.id}|${marker.point.latitude}|${marker.point.longitude}'
      '|${marker.kind.name}';

  double _distanceMeters(LatLng a, LatLng b) =>
      haversineMeters(a.latitude, a.longitude, b.latitude, b.longitude);

  void _toggleMarker(String key) {
    _rebuild(() {
      if (!_expandedMarkerKeys.remove(key)) {
        _expandedMarkerKeys.add(key);
      }
    });
    _invalidateLayers(markers: true);
  }

  /// Маркер знакового места на отдельном слое: иконка и название точки.
  Marker _waypointLayerMarker(TrackMapTrack track, TrackMapMarker marker) {
    final color = Color(track.colorValue);
    final distance = widget.distanceResolver?.call(marker.point);
    final label = distance == null
        ? marker.label
        : formatWaypointLabel(distance, marker.label);
    return Marker(
      point: marker.point,
      width: 200,
      height: 30,
      child: Row(
        key: ValueKey('track-map-waypoint-${track.id}-$label'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.place, size: 15, color: color),
          const SizedBox(width: 2),
          Flexible(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: const BorderRadius.all(Radius.circular(4)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: color),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Marker _secondaryMarker(TrackMapTrack track, TrackMapMarker marker) {
    final color = Color(track.colorValue);
    final label = marker.number != null
        ? '${marker.number}'
        : marker.kind == TrackMapMarkerKind.start
        ? 'С'
        : 'Ф';
    return Marker(
      point: marker.point,
      width: 24,
      height: 24,
      child: DecoratedBox(
        key: ValueKey('track-map-secondary-marker-${track.id}-$label'),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.65),
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 1.6),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ),
    );
  }

  List<Marker> _manualMarkers() {
    final markers = <Marker>[];
    for (var index = 0; index < _manualMarks.length; index++) {
      final mark = _manualMarks[index];
      if (!mark.isValid) continue;
      final color = _markKindColor(mark.kind);
      markers.add(
        Marker(
          point: LatLng(mark.lat, mark.lon),
          width: 30,
          height: 30,
          child: Tooltip(
            message: mark.comment.isEmpty
                ? _markKindLabel(mark.kind)
                : '${_markKindLabel(mark.kind)}: ${mark.comment}',
            child: GestureDetector(
              key: ValueKey('track-map-manual-mark-$index'),
              onTap: widget.onManualMarksChanged == null
                  ? null
                  : () => unawaited(_editMarkAt(index)),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 2),
                ),
                child: Icon(_markKindIcon(mark.kind), size: 17, color: color),
              ),
            ),
          ),
        ),
      );
      if (mark.isSection) {
        markers.add(
          Marker(
            point: LatLng(mark.endLat!, mark.endLon!),
            width: 18,
            height: 18,
            child: GestureDetector(
              key: ValueKey('track-map-manual-mark-end-$index'),
              onTap: widget.onManualMarksChanged == null
                  ? null
                  : () => unawaited(_editMarkAt(index)),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.85),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black54, width: 1.5),
                ),
              ),
            ),
          ),
        );
      }
    }
    return markers;
  }
}

/// Сторона метки, с которой стоит подпись.
enum _CaptionPlacement { above, below, left, right }

/// Один чекпойнт основного трека. Может объединять старт и финиш, если они
/// стоят в пределах 200 м друг от друга.
class _CheckpointGroup {
  const _CheckpointGroup(this.markers, {required this.stateKey});

  final List<TrackMapMarker> markers;

  /// Уникальный ключ подписи. Одинаковые названия соседних точек получают
  /// суффикс `-#n`, чтобы ключи не повторялись.
  final String stateKey;

  TrackMapMarker get anchor => markers.first;

  bool get merged => markers.length > 1;

  bool get isWaypoint => anchor.kind == TrackMapMarkerKind.waypoint;

  String get label => merged
      ? '${AppStrings.paceTrackStartLabel} / '
            '${AppStrings.paceTrackFinishLabel}'
      : anchor.label;

  /// Ключ метки. Для одиночных точек сохранён прежний формат.
  String get markerKey => merged
      ? 'track-map-marker-$label-start-finish'
      : 'track-map-marker-$stateKey';
}
