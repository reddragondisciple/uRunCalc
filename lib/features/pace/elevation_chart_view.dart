import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../gpx/elevation_format.dart';
import '../gpx/elevation_profile.dart';
import '../map/manual_coverage_mark.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_controller.dart';
import 'environment_data.dart';
import 'race_time.dart';
import 'weather_graph_view.dart';
import 'weather_source_label.dart';
import 'weather_summary.dart';
import 'weather_wind_style.dart';

/// Маркер на профиле: километраж и подпись.

import 'elevation_chart_models.dart';
import 'elevation_profile_painter.dart';

export 'elevation_chart_models.dart';
export 'elevation_profile_painter.dart';

class ElevationChartData {
  const ElevationChartData({
    required this.profile,
    required this.markers,
    required this.totalAscentM,
    required this.totalDescentM,
    required this.boundariesKm,
    this.boundariesPlanSeconds = const <double?>[],
    this.environment,
    this.surfaceRuns,
    this.manualMarks = const <ManualCoverageMark>[],
    this.flatPaceSecPerKm = 360,
    this.isBackupTrack = false,
    this.hasElevation = true,
    this.onMap,
  });

  final List<ProfilePoint> profile;
  final List<ElevationMarker> markers;
  final double totalAscentM;
  final double totalDescentM;

  /// Километраж колонок ПП от старта, по возрастанию. Используется для
  /// фокуса на сегменте «ПП i → ПП i+1».
  final List<double> boundariesKm;

  /// Плановое время прибытия на границы, секунды от старта. Пустой список —
  /// время по плану неизвестно.
  final List<double?> boundariesPlanSeconds;

  /// Покрытие, мокрость, болота, броды и погода. `null` — слои не рисуются.
  final EnvironmentData? environment;

  /// Участки покрытия с ручными метками. `null` — берём из [environment].
  final List<SurfaceRun>? surfaceRuns;

  /// Ручные метки покрытия: пунктир в профиле.
  final List<ManualCoverageMark> manualMarks;

  /// Плоский темп для перевода процентов погоды в часы и минуты.
  final double flatPaceSecPerKm;

  /// Активен резервный слот трека: на профиле красная метка «Резерв».
  final bool isBackupTrack;

  /// В треке есть настоящие высоты. `false` — профиль условный, ровный.
  final bool hasElevation;

  /// Открыть карту трека. `null` — кнопки карты нет.
  final VoidCallback? onMap;
}

/// Открывает профиль трассы на весь экран. В ландшафте — полупрозрачный
/// слой поверх таблицы, в портрете — обычный экран: погодному графику нужна
/// высота. Закрывается крестиком, свайпом вниз (ландшафт) и системной
/// кнопкой «назад».
Future<void> showElevationChart(
  BuildContext context,
  ElevationChartData data, {
  double? initialFromKm,
  double? initialToKm,
  UltraTourController? tour,
}) {
  final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
  if (landscape) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black54,
        pageBuilder: (_, _, _) => _ElevationChartScaffold(
          data: data,
          landscape: true,
          initialFromKm: initialFromKm,
          initialToKm: initialToKm,
          tour: tour,
        ),
      ),
    );
  }
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _ElevationChartScaffold(
        data: data,
        landscape: false,
        initialFromKm: initialFromKm,
        initialToKm: initialToKm,
        tour: tour,
      ),
    ),
  );
}

class _ElevationChartScaffold extends StatefulWidget {
  const _ElevationChartScaffold({
    required this.data,
    required this.landscape,
    this.initialFromKm,
    this.initialToKm,
    this.tour,
  });

  final ElevationChartData data;
  final bool landscape;

  /// Начальный фокус: сегмент, по клетке которого открыли окно.
  final double? initialFromKm;
  final double? initialToKm;

  /// Обучающий тур: «Далее» закрывает окно профиля.
  final UltraTourController? tour;

  @override
  State<_ElevationChartScaffold> createState() =>
      _ElevationChartScaffoldState();
}

class _ElevationChartScaffoldState extends State<_ElevationChartScaffold> {
  static final ButtonStyle _compactButton = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(0, 36),
  );

  /// Текущее окно по километрам. По умолчанию — весь трек.
  late double _fromKm;
  late double _toKm;
  double? _touchKm;

  /// Второй вид погодного блока: график по трассе вместо текста по дням.
  /// Доступен только в портретном окне: в ландшафте не хватает высоты.
  bool _graphMode = false;

  double get _wholeFrom =>
      widget.data.profile.isEmpty ? 0 : widget.data.profile.first.km;
  double get _wholeTo =>
      widget.data.profile.isEmpty ? 0 : widget.data.profile.last.km;

  bool get _focused => _fromKm > _wholeFrom || _toKm < _wholeTo;

  @override
  void initState() {
    super.initState();
    final tour = widget.tour;
    if (tour != null) {
      // «Далее» на шаге профиля закрывает окно.
      tour.bindAdvance(() {
        if (mounted) Navigator.of(context).pop();
      });
    }
    final wholeFrom = _wholeFrom;
    final wholeTo = _wholeTo;
    final from = widget.initialFromKm;
    final to = widget.initialToKm;
    if (from != null && to != null && to > from && wholeTo > wholeFrom) {
      final clampedFrom = math.max(wholeFrom, from);
      final clampedTo = math.min(wholeTo, to);
      if (clampedTo > clampedFrom) {
        _fromKm = clampedFrom;
        _toKm = clampedTo;
        return;
      }
    }
    _fromKm = wholeFrom;
    _toKm = wholeTo;
  }

  void _focusSegment(double km) {
    final bounds = widget.data.boundariesKm;
    if (bounds.length < 2) return;
    // Сегмент, в который попал тап: между соседними колонками ПП.
    for (var i = 0; i + 1 < bounds.length; i++) {
      if (km >= bounds[i] && km <= bounds[i + 1]) {
        setState(() {
          _fromKm = bounds[i];
          _toKm = bounds[i + 1];
          _touchKm = null;
        });
        return;
      }
    }
  }

  void _resetFocus() {
    setState(() {
      _fromKm = _wholeFrom;
      _toKm = _wholeTo;
      _touchKm = null;
    });
  }

  /// Индекс открытого сегмента или `null`, если показан весь трек.
  int? _currentSegmentIndex() {
    final bounds = widget.data.boundariesKm;
    if (bounds.length < 2) return null;
    for (var i = 0; i + 1 < bounds.length; i++) {
      if ((_fromKm - bounds[i]).abs() < 1e-6 &&
          (_toKm - bounds[i + 1]).abs() < 1e-6) {
        return i;
      }
    }
    return null;
  }

  String _addedSuffix(double percent) {
    final formatted = formatAddedPercent(percent);
    return formatted.isEmpty ? '' : ' ($formatted)';
  }

  /// Листает сегменты. `direction = 1` — следующий (свайп влево).
  void _pageSegment(int direction) {
    final bounds = widget.data.boundariesKm;
    if (bounds.length < 2) return;
    final current = _currentSegmentIndex();
    final int next;
    if (current == null) {
      next = direction > 0 ? 0 : bounds.length - 2;
    } else {
      next = current + direction;
    }
    if (next < 0 || next + 1 >= bounds.length) return;
    setState(() {
      _fromKm = bounds[next];
      _toKm = bounds[next + 1];
      _touchKm = null;
    });
  }

  double _kmAt(Offset local, double width) {
    final ratio = (local.dx / width).clamp(0.0, 1.0);
    return _fromKm + ratio * (_toKm - _fromKm);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final theme = Theme.of(context);
    final hasData = data.profile.isNotEmpty;

    final touch = _touchKm == null
        ? null
        : nearestProfilePoint(data.profile, _touchKm!);
    final touchRun = touch == null
        ? null
        : data.environment?.runAt(touch.km * 1000);
    final shares = surfaceShares(
      data.environment,
      fromKm: _fromKm,
      toKm: _toKm,
      runs: data.surfaceRuns,
    );
    final snow = snowShare(data.environment, fromKm: _fromKm, toKm: _toKm);
    final weather = weatherContribution(
      data.environment,
      fromKm: _fromKm,
      toKm: _toKm,
      flatPaceSecPerKm: data.flatPaceSecPerKm,
    );
    final weatherSource = data.environment == null
        ? null
        : data.environment!.weatherSourceLabel ??
              weatherSourceLabel(data.environment!.settings.weatherSource);

    final samples = data.environment?.weather ?? const <WeatherSample>[];
    final hasWeather = samples.isNotEmpty;
    final showGraph = _graphMode && !widget.landscape && hasWeather;
    final fromM = _fromKm * 1000;
    final toM = _toKm * 1000;
    final rangeSamples = [
      for (final sample in samples)
        if (sample.distanceM >= fromM && sample.distanceM <= toM) sample,
    ];
    final rangeReading = rangeSamples.isEmpty
        ? weatherAtDistance(samples, (fromM + toM) / 2)
        : null;
    final weatherSummary = WeatherSummary.fromSamples(rangeSamples);
    final rangePeriod = weatherSummary != null
        ? weatherPeriodFromSummary(weatherSummary)
        : (rangeReading == null
              ? null
              : weatherPeriodFromReading(rangeReading));

    final segmentIndex = _currentSegmentIndex();
    DateTime? rangeStartLocal;
    DateTime? rangeEndLocal;
    final startUtc = data.environment?.settings.startUtc;
    final offsetMinutes = data.environment?.settings.startOffsetMinutes;
    final zoneId = data.environment?.settings.startZoneId;
    if (startUtc != null &&
        segmentIndex != null &&
        segmentIndex + 1 < data.boundariesPlanSeconds.length) {
      final fromSeconds = data.boundariesPlanSeconds[segmentIndex];
      final toSeconds = data.boundariesPlanSeconds[segmentIndex + 1];
      if (fromSeconds != null &&
          toSeconds != null &&
          toSeconds >= fromSeconds) {
        rangeStartLocal = raceLocalFromUtc(
          startUtc.add(Duration(milliseconds: (fromSeconds * 1000).round())),
          offsetMinutes,
          zoneId: zoneId,
        );
        rangeEndLocal = raceLocalFromUtc(
          startUtc.add(Duration(milliseconds: (toSeconds * 1000).round())),
          offsetMinutes,
          zoneId: zoneId,
        );
      }
    }

    final kmLabel =
        '${_fromKm.toStringAsFixed(1)}–${_toKm.toStringAsFixed(1)} км';
    final segmentTimeText = rangeStartLocal == null || rangeEndLocal == null
        ? null
        : AppStrings.weatherTimeRange(rangeStartLocal, rangeEndLocal);
    final segmentHour =
        rangeStartLocal?.hour ??
        (rangeReading?.timeUtc == null
            ? null
            : raceLocalFromUtc(
                rangeReading!.timeUtc!,
                offsetMinutes,
                zoneId: zoneId,
              ).hour) ??
        (rangeSamples.isEmpty
            ? null
            : raceLocalFromUtc(rangeSamples.first.timeUtc, offsetMinutes).hour);
    final segmentLine = rangePeriod == null
        ? ''
        : weatherSegmentLine(
            period: rangePeriod,
            km: kmLabel,
            time: segmentTimeText,
            day: segmentHour == null || isDayHour(segmentHour),
          );

    final outlook = data.environment?.outlook;
    final ice = data.environment?.ice;
    final startDate = startUtc == null
        ? null
        : raceLocalFromUtc(startUtc, offsetMinutes, zoneId: zoneId);
    final previousDayLines = [
      for (final day in outlook?.previousDays ?? const <WeatherDaySummary>[])
        (text: weatherPreviousDayLine(day), windKmh: day.summary.windMaxKmh),
    ];
    final startDayLine = weatherStartDayLine(outlook, startDate);
    final startDayWindKmh = maxWindKmh(outlook?.startDay, outlook?.startNight);
    final rawPeriods = data.environment?.hasForecast == true
        ? sampleWeatherPeriods(samples)
        : const <WeatherSamplePeriod>[];
    final samplePeriods = [
      for (final period in rawPeriods)
        if (!(sameCalendarDate(period.date, startDate) &&
            ((period.isDay && outlook?.startDay != null) ||
                (!period.isDay && outlook?.startNight != null))))
          period,
    ];
    final planDayLines = weatherPlanDayLines(
      samplePeriods,
      startDate: startDate,
    );

    final detailStyle = theme.textTheme.bodySmall?.copyWith(fontSize: 13);

    Widget weatherLine(
      String text, {
      Key? key,
      bool bold = false,
      bool singleLine = false,
      double? fontSize,
      double? windKmh,
    }) {
      final style = detailStyle?.copyWith(
        fontSize: fontSize,
        fontWeight: bold ? FontWeight.bold : null,
      );
      final textWidget = Text.rich(
        windHighlightSpan(text, windKmh, style),
        key: key,
        maxLines: singleLine ? 1 : null,
        softWrap: !singleLine,
        overflow: singleLine ? TextOverflow.ellipsis : null,
      );
      final child = singleLine
          ? SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: textWidget,
              ),
            )
          : textWidget;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
        child: Align(alignment: Alignment.centerLeft, child: child),
      );
    }

    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  showGraph
                      ? AppStrings.weatherGraphHeader
                      : AppStrings.elevationChartTitle,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (hasData && data.boundariesKm.length >= 2)
                Flexible(
                  child: TextButton(
                    key: const ValueKey('elevation-chart-segment'),
                    style: _compactButton,
                    onPressed: _touchKm == null
                        ? null
                        : () => _focusSegment(_touchKm!),
                    child: const Text(
                      AppStrings.elevationChartSegmentFocus,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              if (_focused)
                Flexible(
                  child: TextButton(
                    key: const ValueKey('elevation-chart-reset'),
                    style: _compactButton,
                    onPressed: _resetFocus,
                    child: const Text(
                      AppStrings.elevationChartWholeDistance,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              if (hasWeather && !widget.landscape)
                IconButton(
                  key: const ValueKey('elevation-chart-weather-mode'),
                  tooltip: showGraph
                      ? AppStrings.weatherGraphToText
                      : AppStrings.weatherGraphToGraph,
                  icon: Icon(showGraph ? Icons.notes : Icons.show_chart),
                  onPressed: () => setState(() => _graphMode = !_graphMode),
                ),
              if (data.onMap != null)
                IconButton(
                  key: const ValueKey('elevation-chart-map'),
                  tooltip: AppStrings.trackMapTitle,
                  icon: const Icon(Icons.map_outlined),
                  onPressed: data.onMap,
                ),
              IconButton(
                key: const ValueKey('elevation-chart-close'),
                tooltip: AppStrings.elevationChartClose,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
        if (hasData && !data.hasElevation)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                AppStrings.elevationChartNoElevationNote,
                key: const ValueKey('elevation-chart-no-elevation'),
                style: detailStyle?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        if (weather != null && !showGraph)
          weatherLine(
            AppStrings.elevationChartWeather(
              time: formatAddedDuration(weather.addedSeconds),
              percent: formatAddedPercent(weather.percent).isEmpty
                  ? '+0%'
                  : formatAddedPercent(weather.percent),
              source: weatherSource,
            ),
            key: const ValueKey('elevation-chart-weather'),
          ),
        if (!showGraph && hasWeather)
          GestureDetector(
            key: const ValueKey('elevation-chart-weather-block'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0).abs() > 200) {
                setState(() => _graphMode = true);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_focused) ...[
                  if (segmentLine.isNotEmpty)
                    weatherLine(
                      segmentLine,
                      key: const ValueKey('elevation-chart-weather-details'),
                      windKmh: rangePeriod?.windMaxKmh,
                    ),
                ] else ...[
                  for (var index = 0; index < previousDayLines.length; index++)
                    weatherLine(
                      previousDayLines[index].text,
                      key: ValueKey('elevation-chart-weather-outlook-$index'),
                      singleLine: true,
                      fontSize: 12,
                      windKmh: previousDayLines[index].windKmh,
                    ),
                  if (startDayLine != null)
                    weatherLine(
                      startDayLine,
                      key: const ValueKey('elevation-chart-weather-start-day'),
                      bold: true,
                      windKmh: startDayWindKmh,
                    ),
                  for (var index = 0; index < planDayLines.length; index++)
                    weatherLine(
                      planDayLines[index].text,
                      key: ValueKey('elevation-chart-weather-plan-$index'),
                      bold: planDayLines[index].bold,
                      windKmh: planDayLines[index].windKmh,
                    ),
                  if (ice != null)
                    weatherLine(
                      AppStrings.weatherIceEstimate(
                        '${ice.thicknessMinCm.round()}–'
                        '${ice.thicknessMaxCm.round()}',
                        snowCm: ice.snowCm?.toStringAsFixed(0),
                        forecast: ice.isForecast,
                      ),
                      key: const ValueKey('elevation-chart-weather-ice'),
                      singleLine: true,
                      fontSize: 12,
                    ),
                ],
              ],
            ),
          ),
        if (!showGraph && hasWeather && !widget.landscape)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                AppStrings.weatherGraphSwipeToGraph,
                key: const ValueKey('elevation-chart-weather-swipe-hint'),
                style: detailStyle?.copyWith(
                  fontSize: 10,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        if (!showGraph)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                data.hasElevation
                    ? AppStrings.elevationChartSummary(
                        ascent: formatElevationMeters(data.totalAscentM),
                        descent: formatElevationMeters(data.totalDescentM),
                      )
                    : AppStrings.elevationChartSummaryNoElevation,
                key: const ValueKey('elevation-chart-summary'),
                style: detailStyle,
              ),
            ),
          ),
        if ((shares.isNotEmpty || snow != null) && !showGraph)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TourAnchor(
                id: 'elevation-chart-surface-legend',
                child: Wrap(
                  key: const ValueKey('elevation-chart-surface-legend'),
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    for (final share in shares)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: surfaceOverlayColor(share.type),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${surfaceTypeLabel(share.type)} '
                            '${formatSurfacePercent(share.percent)}'
                            '${_addedSuffix(share.addedPercent)}',
                            style: detailStyle,
                          ),
                        ],
                      ),
                    if (snow != null)
                      Row(
                        key: const ValueKey('elevation-chart-snow-factor'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: surfaceOverlayColor(
                                SurfaceType.snowPacked,
                              ),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${AppStrings.elevationChartSnowFactor} '
                            '${formatSurfacePercent(snow.percent)}'
                            '${_addedSuffix(snow.addedPercent)}',
                            style: detailStyle,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (showGraph)
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxGraph = math.max(150.0, constraints.maxHeight - 90);
                final graphHeight = math.min(
                  constraints.maxHeight * 0.70,
                  maxGraph,
                );
                final climbBand = data.hasElevation
                    ? dominantClimbBand(
                        data.profile,
                        fromKm: _fromKm,
                        toKm: _toKm,
                      )
                    : null;
                return Column(
                  children: [
                    SizedBox(
                      height: graphHeight,
                      child: WeatherGraph(
                        environment: data.environment,
                        sourceLabel: weatherSource,
                        fromKm: _fromKm,
                        toKm: _toKm,
                        checkpoints: [
                          for (final marker in data.markers)
                            if (marker.isCheckpoint && marker.label.isNotEmpty)
                              WeatherGraphCheckpoint(
                                km: marker.km,
                                label: marker.label,
                              ),
                        ],
                        touchKm: _touchKm,
                        onTouchKm: (km) => setState(() => _touchKm = km),
                        onSwipeBack: () => setState(() => _graphMode = false),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                        child: LayoutBuilder(
                          builder: (context, strip) {
                            final size = Size(strip.maxWidth, strip.maxHeight);
                            return GestureDetector(
                              key: const ValueKey(
                                'elevation-chart-graph-profile',
                              ),
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (d) => setState(
                                () => _touchKm = _kmAt(
                                  d.localPosition,
                                  size.width,
                                ),
                              ),
                              child: CustomPaint(
                                size: size,
                                painter: ElevationProfilePainter(
                                  profile: data.profile,
                                  fromKm: _fromKm,
                                  toKm: _toKm,
                                  markers: data.markers,
                                  showAuxiliaryLabels: false,
                                  touchKm: _touchKm,
                                  environment: data.environment,
                                  surfaceRuns: data.surfaceRuns,
                                  manualMarks: data.manualMarks,
                                  fillColor: climbBand == null
                                      ? null
                                      : gradeColor(climbBand),
                                  showWeatherBand: false,
                                  showDistanceLabels: false,
                                  showBackupBadge: data.isBackupTrack,
                                  hasElevation: data.hasElevation,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    WeatherTimeAxis(
                      samples: samples,
                      fromKm: _fromKm,
                      toKm: _toKm,
                      offsetMinutes:
                          data.environment?.settings.startOffsetMinutes,
                      zoneId: data.environment?.settings.startZoneId,
                    ),
                  ],
                );
              },
            ),
          )
        else
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: !hasData
                  ? Center(child: Text(AppStrings.elevationChartNoData))
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final size = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        return GestureDetector(
                          key: const ValueKey('elevation-chart-canvas'),
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) => setState(
                            () => _touchKm = _kmAt(d.localPosition, size.width),
                          ),
                          onDoubleTapDown: (d) {
                            final km = _kmAt(d.localPosition, size.width);
                            setState(() => _touchKm = km);
                            _focusSegment(km);
                          },
                          onHorizontalDragEnd: (d) {
                            final velocity = d.primaryVelocity ?? 0;
                            if (velocity < -200) {
                              _pageSegment(1);
                            } else if (velocity > 200) {
                              _pageSegment(-1);
                            }
                          },
                          child: CustomPaint(
                            size: size,
                            painter: ElevationProfilePainter(
                              profile: data.profile,
                              fromKm: _fromKm,
                              toKm: _toKm,
                              markers: data.markers,
                              showAuxiliaryLabels: _focused,
                              touchKm: _touchKm,
                              environment: data.environment,
                              surfaceRuns: data.surfaceRuns,
                              manualMarks: data.manualMarks,
                              showBackupBadge: data.isBackupTrack,
                              hasElevation: data.hasElevation,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        if (!showGraph)
          if (touch != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  data.hasElevation
                      ? AppStrings.elevationChartPoint(
                          km: touch.km.toStringAsFixed(2),
                          ele: touch.eleM.round().toString(),
                          grade:
                              '${(touch.gradeFraction * 100).toStringAsFixed(1)}%',
                          surface: touchRun == null
                              ? null
                              : surfaceTypeLabel(touchRun.type),
                        )
                      : AppStrings.elevationChartPointNoElevation(
                          km: touch.km.toStringAsFixed(2),
                          surface: touchRun == null
                              ? null
                              : surfaceTypeLabel(touchRun.type),
                        ),
                  key: const ValueKey('elevation-chart-touch'),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                AppStrings.elevationChartHint,
                style: theme.textTheme.bodySmall,
              ),
            ),
      ],
    );

    return PopScope(
      canPop: true,
      child: widget.landscape
          ? Material(
              color: Colors.black.withValues(alpha: 0.85),
              child: SafeArea(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragEnd: (d) {
                    if ((d.primaryVelocity ?? 0) > 300) {
                      Navigator.of(context).maybePop();
                    }
                  },
                  child: content,
                ),
              ),
            )
          : Material(
              color: theme.scaffoldBackgroundColor,
              child: SafeArea(child: content),
            ),
    );
  }
}
