/// Экран сравнения прогнозов источников для одной точки трека.
///
/// Точка по умолчанию — начало трека. Пользователь может задать километр
/// маршрута или коснуться карты; время берётся из плана, если он есть.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../../core/app_strings.dart';
import '../../theme/app_colors.dart';
import '../gpx/parsed_track.dart';
import '../map/track_map_data.dart';
import '../map/track_map_screen.dart';
import 'environment_data.dart';
import 'environment_sampling.dart';
import 'factor_profile.dart';
import 'met_no_provider.dart';
import 'meteoblue_provider.dart';
import 'weather_chart.dart';
import 'weather_comparison.dart';
import 'race_time.dart';
import 'weather_provider.dart';
import 'weather_settings_store.dart';

/// Где сравнивать погоду.
enum WeatherComparisonPlace { start, kilometer, map }

/// Таблица сравнения прогнозов Open-Meteo, Visual Crossing, MET Norway
/// и meteoblue.
class WeatherComparisonScreen extends StatefulWidget {
  const WeatherComparisonScreen({
    super.key,
    required this.parsed,
    required this.profile,
    required this.startUtc,
    this.startOffsetMinutes,
    this.startZoneId,
    this.arrivalSecAt,
    this.loader,
  });

  final ParsedTrack parsed;
  final FactorProfile profile;

  /// Время старта в UTC: от него считается время прибытия в точку.
  final DateTime startUtc;

  /// Смещение пояса старта. `null` — пояс устройства.
  final int? startOffsetMinutes;

  /// IANA-имя пояса старта: учитывает переход на летнее время.
  final String? startZoneId;

  /// Секунды от старта до расстояния по треку. `null` — плоский темп
  /// 6:00/км.
  final double Function(double distanceM)? arrivalSecAt;

  /// Тестовая подмена опроса источников. `null` — реальные провайдеры.
  final WeatherComparisonLoader? loader;

  @override
  State<WeatherComparisonScreen> createState() =>
      _WeatherComparisonScreenState();
}

class _WeatherComparisonScreenState extends State<WeatherComparisonScreen> {
  static const double _fallbackPaceSecPerKm = 360;

  late final WeatherComparisonLoader _loader =
      widget.loader ??
      WeatherComparisonService(
        openMeteo: OpenMeteoProvider(),
        visualCrossing: VisualCrossingProvider(
          apiKeyProvider: WeatherApiKeyStore().read,
          quotaSink: WeatherQuotaStore(),
        ),
        metNorway: MetNoProvider(),
        meteoblue: MeteoblueProvider(
          apiKeyProvider: WeatherApiKeyStore(
            storageKey: WeatherApiKeyStore.meteoblueStorageKey,
          ).read,
          quotaSink: MeteoblueQuotaStore(),
        ),
      );

  final TextEditingController _kmController = TextEditingController();
  late DateTime _date;
  WeatherComparisonPlace _place = WeatherComparisonPlace.start;
  WeatherSamplePoint? _point;
  WeatherComparisonResult? _result;
  bool _loading = true;
  String? _requestError;
  String? _kmError;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    final startLocal = raceLocalFromUtc(
      widget.startUtc,
      widget.startOffsetMinutes,
      zoneId: widget.startZoneId,
    );
    _date = DateTime(startLocal.year, startLocal.month, startLocal.day);
    _point = weatherPointAtDistance(widget.parsed, 0);
    _syncKmField();
    _load();
  }

  @override
  void dispose() {
    _kmController.dispose();
    super.dispose();
  }

  DateTime _timeFor(WeatherSamplePoint point) {
    final seconds =
        widget.arrivalSecAt?.call(point.distanceM) ??
        point.distanceM / 1000 * _fallbackPaceSecPerKm;
    final startLocal = raceLocalFromUtc(
      widget.startUtc,
      widget.startOffsetMinutes,
      zoneId: widget.startZoneId,
    );
    final startWall = DateTime(
      _date.year,
      _date.month,
      _date.day,
      startLocal.hour,
      startLocal.minute,
    ).add(Duration(seconds: seconds.round()));
    return raceUtcFromWallAtZone(startWall, widget.startZoneId) ??
        raceUtcFromLocal(
          startWall,
          widget.startOffsetMinutes ?? startWall.timeZoneOffset.inMinutes,
        );
  }

  Future<void> _load() async {
    final point = _point;
    if (point == null) {
      setState(() => _loading = false);
      return;
    }
    final request = ++_requestId;
    setState(() {
      _loading = true;
      _requestError = null;
    });
    try {
      final result = await _loader.compare(
        point: point,
        timeUtc: _timeFor(point),
        profile: widget.profile,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _result = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _result = null;
        _requestError = '$error';
        _loading = false;
      });
    }
  }

  void _applyPoint(WeatherSamplePoint? point) {
    if (point == null) return;
    setState(() {
      _point = point;
      _kmError = null;
    });
    _syncKmField();
    _load();
  }

  void _selectPlace(WeatherComparisonPlace place) {
    setState(() => _place = place);
    if (place == WeatherComparisonPlace.start) {
      _applyPoint(weatherPointAtDistance(widget.parsed, 0));
    }
  }

  /// Меняет только дату сравнения. Дата и время гонки не затрагиваются.
  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _date = DateTime(picked.year, picked.month, picked.day);
    });
    _load();
  }

  void _applyKm() {
    final raw = _kmController.text.trim().replaceAll(',', '.');
    final km = double.tryParse(raw);
    final maxKm = widget.parsed.lengthKm;
    if (km == null || !km.isFinite || km < 0 || km > maxKm + 0.001) {
      setState(() => _kmError = AppStrings.weatherComparisonKmInvalid);
      return;
    }
    _applyPoint(weatherPointAtDistance(widget.parsed, km * 1000));
  }

  Future<void> _pickOnMap() async {
    final track = TrackMapTrack(
      id: 'weather-comparison',
      label: AppStrings.weatherComparisonMapTrack,
      colorValue: 0xFFFF9800,
      vertices: simplifyTrackVertices(widget.parsed),
      lengthM: widget.parsed.metrics.totalDistance2d,
      isPrimary: true,
    );
    final picked = await showTrackPointPicker(
      context,
      data: TrackMapData(
        title: AppStrings.weatherComparisonMapTitle,
        tracks: [track],
      ),
      snapResolver: (point) {
        final snapped = nearestTrackLatLng(
          widget.parsed,
          point.latitude,
          point.longitude,
        );
        return snapped == null ? point : LatLng(snapped.lat, snapped.lon);
      },
    );
    if (!mounted || picked == null) return;
    final samplePoint = weatherPointAtLatLng(
      widget.parsed,
      picked.latitude,
      picked.longitude,
    );
    if (samplePoint == null) return;
    setState(() {
      _place = WeatherComparisonPlace.map;
      _point = samplePoint;
      _kmError = null;
    });
    _syncKmField();
    _load();
  }

  void _syncKmField() {
    final km = (_point?.distanceM ?? 0) / 1000;
    _kmController.text = _formatKm(km);
  }

  @override
  Widget build(BuildContext context) {
    final point = _point;
    final result = _result;
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.weatherComparisonTitle),
        actions: [
          IconButton(
            key: const ValueKey('weather-comparison-refresh'),
            tooltip: AppStrings.weatherComparisonRefresh,
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          ListTile(
            key: const ValueKey('weather-comparison-date'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: const Text(AppStrings.weatherComparisonDate),
            subtitle: Text(_dateText(context)),
            trailing: const Icon(Icons.edit_calendar_outlined),
            onTap: _pickDate,
          ),
          Text(
            AppStrings.weatherComparisonDateHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          const Text(AppStrings.weatherComparisonHint),
          const SizedBox(height: 16),
          Text(
            AppStrings.weatherComparisonPlace,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<WeatherComparisonPlace>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: WeatherComparisonPlace.start,
                  label: Text(AppStrings.weatherComparisonPlaceStart),
                ),
                ButtonSegment(
                  value: WeatherComparisonPlace.kilometer,
                  label: Text(AppStrings.weatherComparisonPlaceKm),
                ),
                ButtonSegment(
                  value: WeatherComparisonPlace.map,
                  label: Text(AppStrings.weatherComparisonPlaceMap),
                ),
              ],
              selected: {_place},
              onSelectionChanged: (selection) => _selectPlace(selection.first),
            ),
          ),
          if (_place == WeatherComparisonPlace.kilometer) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('weather-comparison-km'),
                    controller: _kmController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    decoration: InputDecoration(
                      labelText: AppStrings.weatherComparisonKm,
                      hintText: AppStrings.weatherComparisonKmHint,
                      errorText: _kmError,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) {
                      if (_kmError != null) {
                        setState(() => _kmError = null);
                      }
                    },
                    onSubmitted: (_) => _applyKm(),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: FilledButton(
                    key: const ValueKey('weather-comparison-km-apply'),
                    onPressed: _applyKm,
                    child: const Text(AppStrings.weatherComparisonApplyKm),
                  ),
                ),
              ],
            ),
          ],
          if (_place == WeatherComparisonPlace.map) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const ValueKey('weather-comparison-pick-map'),
              onPressed: _pickOnMap,
              icon: const Icon(Icons.map_outlined),
              label: const Text(AppStrings.weatherComparisonPickPoint),
            ),
          ],
          if (point != null) ...[
            const SizedBox(height: 16),
            Text(
              _summary(context, point),
              key: const ValueKey('weather-comparison-summary'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 16),
          if (_loading) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            const Text(AppStrings.weatherComparisonLoading),
          ] else if (result != null) ...[
            _ComparisonTable(result: result),
            const SizedBox(height: 12),
            for (final column in result.columns)
              if (column.error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber_outlined, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          AppStrings.weatherComparisonError(
                            _sourceLabel(column.source),
                            column.error!,
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
            if (!result.hasAnyData)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  AppStrings.weatherComparisonNoData,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ] else if (_requestError != null)
            Text(
              _requestError!,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.danger),
            ),
        ],
      ),
    );
  }

  String _dateText(BuildContext context) =>
      MaterialLocalizations.of(context).formatMediumDate(_date);

  String _summary(BuildContext context, WeatherSamplePoint point) {
    final time = raceLocalFromUtc(_timeFor(point), widget.startOffsetMinutes);
    final material = MaterialLocalizations.of(context);
    final timeText = material.formatTimeOfDay(
      TimeOfDay.fromDateTime(time),
      alwaysUse24HourFormat: true,
    );
    final dateText = material.formatMediumDate(time);
    final km = _formatKm(point.distanceM / 1000);
    final coords =
        '${point.lat.toStringAsFixed(4)}, ${point.lon.toStringAsFixed(4)}';
    return AppStrings.weatherComparisonSummary(
      '$dateText, $timeText',
      km,
      coords,
    );
  }
}

/// Таблица «показатель + источники».
class _ComparisonTable extends StatelessWidget {
  const _ComparisonTable({required this.result});

  final WeatherComparisonResult result;

  @override
  Widget build(BuildContext context) {
    final columns = result.columns;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 18,
        horizontalMargin: 4,
        headingRowHeight: 44,
        dataRowMinHeight: 30,
        dataRowMaxHeight: 40,
        columns: [
          const DataColumn(label: Text(AppStrings.weatherComparisonMetric)),
          for (final column in columns)
            DataColumn(label: Text(_sourceLabel(column.source))),
        ],
        rows: [
          for (final row in _rows(columns))
            DataRow(
              cells: [
                DataCell(Text(row.label)),
                for (final value in row.values) DataCell(Text(value)),
              ],
            ),
        ],
      ),
    );
  }
}

class _ComparisonRow {
  const _ComparisonRow(this.label, this.values);

  final String label;
  final List<String> values;
}

List<_ComparisonRow> _rows(List<WeatherComparisonColumn> columns) {
  List<String> values(
    String? Function(WeatherSample sample) read, {
    bool skipSupplemented = false,
  }) {
    return [
      for (final column in columns)
        if (column.sample == null ||
            (skipSupplemented && _needsSupplement(column.source)))
          AppStrings.weatherComparisonNoValue
        else
          read(column.sample!) ?? AppStrings.weatherComparisonNoValue,
    ];
  }

  return [
    _ComparisonRow(
      AppStrings.weatherComparisonTemperature,
      values((sample) => _formatSigned(sample.tempC)),
    ),
    _ComparisonRow(
      AppStrings.weatherComparisonApparent,
      values((sample) => _formatSigned(sample.apparentC)),
    ),
    _ComparisonRow(
      AppStrings.weatherComparisonHumidity,
      values((sample) => _formatNumber(sample.humidityPct)),
    ),
    _ComparisonRow(
      AppStrings.weatherComparisonPrecip,
      values((sample) => _formatNumber(sample.precipMm, 1)),
    ),
    _ComparisonRow(
      AppStrings.weatherComparisonWind,
      values((sample) => _formatNumber(sample.windKmh / 3.6, 1)),
    ),
    _ComparisonRow(
      AppStrings.weatherComparisonWindDirection,
      values((sample) => _windDirection(sample.windDirectionDeg)),
    ),
    _ComparisonRow(
      AppStrings.weatherComparisonSnow,
      values(_snowCm, skipSupplemented: true),
    ),
    _ComparisonRow(
      AppStrings.weatherComparisonSoil,
      values(
        (sample) => '${(sample.soilMoistureEff * 100).round()}',
        skipSupplemented: true,
      ),
    ),
    _ComparisonRow(AppStrings.weatherComparisonConditions, values(_condition)),
    _ComparisonRow(AppStrings.weatherComparisonMode, values(_mode)),
  ];
}

/// Провайдеры, которым снег и влажность почвы подставляет Open-Meteo.
bool _needsSupplement(WeatherSource source) =>
    source == WeatherSource.metNorway || source == WeatherSource.meteoblue;

String? _snowCm(WeatherSample sample) =>
    _formatNumber(sample.snowDepthM * 100, 1);

String? _windDirection(double? degrees) {
  if (degrees == null || !degrees.isFinite) return null;
  return '${AppStrings.weatherWindDirection(degrees)} ${degrees.round()}°';
}

String? _condition(WeatherSample sample) {
  final symbol = sampleSymbol(sample);
  if (symbol == null) return null;
  return switch (symbol) {
    WeatherSymbol.clear => AppStrings.weatherConditionClear,
    WeatherSymbol.partly => AppStrings.weatherConditionPartly,
    WeatherSymbol.cloudy => AppStrings.weatherConditionCloudy,
    WeatherSymbol.fog => AppStrings.weatherConditionFog,
    WeatherSymbol.drizzle => AppStrings.weatherConditionDrizzle,
    WeatherSymbol.rain => AppStrings.weatherConditionRain,
    WeatherSymbol.snow => AppStrings.weatherConditionSnow,
    WeatherSymbol.thunder => AppStrings.weatherConditionThunder,
  };
}

String? _mode(WeatherSample sample) => switch (sample.mode) {
  WeatherMode.forecast => AppStrings.weatherComparisonModeForecast,
  WeatherMode.normals => AppStrings.weatherComparisonModeNormals,
  WeatherMode.historical => AppStrings.weatherComparisonModeHistorical,
};

String _sourceLabel(WeatherSource source) => switch (source) {
  WeatherSource.openMeteo => AppStrings.environmentWeatherSourceOpenMeteo,
  WeatherSource.visualCrossing =>
    AppStrings.environmentWeatherSourceVisualCrossing,
  WeatherSource.metNorway => AppStrings.environmentWeatherSourceMetNorway,
  WeatherSource.meteoblue => AppStrings.environmentWeatherSourceMeteoblue,
};

String _formatKm(double km) {
  final text = km.toStringAsFixed(1);
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

String _formatNumber(double value, [int decimals = 0]) {
  if (!value.isFinite) return AppStrings.weatherComparisonNoValue;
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

String _formatSigned(double value) {
  final text = _formatNumber(value, 1);
  return value > 0 ? '+$text' : text;
}
