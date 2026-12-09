import 'package:material_ui/material_ui.dart';

import '../../core/app_strings.dart';
import '../gpx/parsed_track.dart';
import 'elevation_chart_view.dart' show surfaceTypeLabel;
import 'environment_data.dart';
import 'environment_service.dart';
import 'factor_profile.dart';
import 'raster_comparison.dart';
import 'raster_sources.dart';

/// Отдельный экран сравнения растровых источников на реальном треке.
///
/// Считает покрытие по каждому источнику, расхождения между WorldCover и
/// IO LULC, а также воду JRC. Результат не меняет таблицу и не влияет на
/// темп: это диагностика, по которой видно, какому растру доверять.
class RasterComparisonScreen extends StatefulWidget {
  const RasterComparisonScreen({
    super.key,
    required this.parsed,
    required this.settings,
    required this.profile,
    required this.service,
  });

  final ParsedTrack parsed;
  final EnvironmentSettings settings;
  final FactorProfile profile;
  final EnvironmentService service;

  @override
  State<RasterComparisonScreen> createState() => _RasterComparisonScreenState();
}

class _RasterComparisonScreenState extends State<RasterComparisonScreen> {
  RasterComparison? _result;
  String? _error;
  String _progress = AppStrings.rasterComparisonLoading;
  bool _loading = true;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _progress = AppStrings.rasterComparisonLoading;
    });

    try {
      final selected = widget.settings.surfaceRaster;
      final sources = [
        for (final source in SurfaceRasterSource.values)
          if (source != SurfaceRasterSource.copernicusLc1002019 ||
              source == selected)
            source,
      ];
      final result = await widget.service.compareSources(
        parsed: widget.parsed,
        settings: widget.settings,
        profile: widget.profile,
        sources: sources,
        onSourceStart: (source) {
          if (!mounted || request != _request) return;
          setState(() => _progress = '${source.label}: читаем растр…');
        },
      );
      if (!mounted || request != _request) return;
      setState(() {
        _result = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = environmentErrorReason(error);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.rasterComparisonTitle),
        actions: [
          IconButton(
            key: const ValueKey('raster-comparison-refresh'),
            tooltip: AppStrings.rasterComparisonRefresh,
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(_progress, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _load,
                child: const Text(AppStrings.rasterComparisonRefresh),
              ),
            ],
          ),
        ),
      );
    }

    final result = _result;
    if (result == null) {
      return const Center(child: Text(AppStrings.rasterComparisonNoTrack));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _summaryCard(context, result),
        for (final stats in result.sources) ...[
          const SizedBox(height: 12),
          _sourceCard(context, stats),
        ],
        if (result.disagreements.isNotEmpty) ...[
          const SizedBox(height: 12),
          _disagreementsCard(context, result),
        ],
        if (result.water != null) ...[
          const SizedBox(height: 12),
          _waterCard(context, result.water!),
        ],
        if (result.warning != null) ...[
          const SizedBox(height: 12),
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                result.warning!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          AppStrings.rasterComparisonNote,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _summaryCard(BuildContext context, RasterComparison result) {
    final osm = result.osm;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Трек ${_distance(result.totalM)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              '${AppStrings.environmentSurfaceSource}: '
              '${widget.settings.surfaceRaster.label}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (osm != null) ...[
              const SizedBox(height: 8),
              Text(
                '${AppStrings.rasterComparisonOsm}: '
                '${_percent(osm.coverage)}',
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final entry in _sortedShares(osm.shares))
                    _ShareChip(
                      label: surfaceTypeLabel(entry.key),
                      value: entry.value,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sourceCard(BuildContext context, RasterSourceStats stats) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    stats.source.label,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  _percent(stats.coverage),
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${stats.source.shortLabel} · ${stats.source.license} · '
              '${AppStrings.rasterComparisonCoverage}',
              style: theme.textTheme.bodySmall,
            ),
            if (stats.failed) ...[
              const SizedBox(height: 8),
              Text(
                stats.warning ?? 'Источник недоступен',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ] else ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _MetricChip(
                    label: AppStrings.rasterComparisonWetland,
                    value: _percent(stats.wetlandShare),
                  ),
                  _MetricChip(
                    label: AppStrings.rasterComparisonWater,
                    value: _percent(stats.waterShare),
                  ),
                  _MetricChip(
                    label: AppStrings.rasterComparisonNoData,
                    value: _percent(stats.noDataShare),
                  ),
                  if (stats.agreement != null)
                    _MetricChip(
                      label: AppStrings.rasterComparisonAgreement,
                      value: _percent(stats.agreement!),
                    ),
                ],
              ),
              if (stats.shares.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final entry in _sortedShares(stats.shares))
                      _ShareChip(
                        label: surfaceTypeLabel(entry.key),
                        value: entry.value,
                      ),
                  ],
                ),
              ],
              if (stats.warning != null) ...[
                const SizedBox(height: 8),
                Text(
                  stats.warning!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
            ],
            const SizedBox(height: 8),
            Text(stats.source.attribution, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _disagreementsCard(BuildContext context, RasterComparison result) {
    final items = [...result.disagreements]
      ..sort((a, b) => b.lengthM.compareTo(a.lengthM));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${AppStrings.rasterComparisonDisagreements} '
              '(${items.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final item in items.take(12))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${_distance(item.startM)}–${_distance(item.endM)}: '
                  '${surfaceTypeLabel(item.left)} → '
                  '${surfaceTypeLabel(item.right)}',
                ),
              ),
            if (items.length > 12)
              Text(
                '… ещё ${items.length - 12}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }

  Widget _waterCard(BuildContext context, WaterStats water) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppStrings.rasterComparisonWaterLayer,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                _MetricChip(
                  label: AppStrings.rasterComparisonWater,
                  value: _percent(water.waterShare),
                ),
                _MetricChip(
                  label: AppStrings.rasterComparisonPermanent,
                  value: _percent(water.permanentShare),
                ),
                _MetricChip(
                  label: AppStrings.rasterComparisonSeasonal,
                  value: _percent(water.seasonalShare),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (water.crossings.isEmpty)
              const Text(AppStrings.rasterComparisonNoWater)
            else
              for (final crossing in water.crossings.take(12))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '${_distance(crossing.startM)}–'
                    '${_distance(crossing.endM)}'
                    '${crossing.possibleFord ? ' · ${AppStrings.rasterComparisonPossibleFord}' : ''}'
                    ' · ${crossing.maxOccurrence}% · '
                    '${crossing.maxSeasonality} мес.',
                  ),
                ),
            if (water.crossings.length > 12)
              Text(
                '… ещё ${water.crossings.length - 12}',
                style: theme.textTheme.bodySmall,
              ),
            if (water.warning != null) ...[
              const SizedBox(height: 8),
              Text(
                water.warning!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              '© JRC Global Surface Water, 2020',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  static List<MapEntry<SurfaceType, double>> _sortedShares(
    Map<SurfaceType, double> shares,
  ) {
    final entries =
        shares.entries.where((entry) => entry.value > 0.0005).toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    return entries;
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Chip(
      visualDensity: VisualDensity.compact,
      label: Text('$label $value'),
    );
  }
}

class _ShareChip extends StatelessWidget {
  const _ShareChip({required this.label, required this.value});

  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    final percent = (value * 100).round();
    return Chip(
      visualDensity: VisualDensity.compact,
      label: Text('$label $percent%'),
    );
  }
}

String _percent(double value) => '${(value * 100).round()}%';

String _distance(double meters) {
  if (meters < 1000) return '${meters.round()} м';
  return '${(meters / 1000).toStringAsFixed(1)} км';
}
