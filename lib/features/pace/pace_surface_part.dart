part of 'pace_view.dart';

extension _PaceSurfacePart on _PaceViewState {
  /// Покрытие, влажность, болота и броды считаются автоматически по треку.
  /// Здесь же выбирается растровый источник: он хранится в настройках
  /// дистанции, а не глобально. Кнопка сравнения открывает отдельный экран
  /// и не меняет выбранный источник.
  Future<void> _showSurfaceDialog({bool tourMode = false}) async {
    if (!_requireTrackForEnvironment()) return;

    var selected = tourMode
        ? SurfaceRasterSource.ioLulc2021
        : _environment.surfaceRaster;
    final future = showDialog<_SurfaceDialogResult>(
      context: context,
      builder: (dialogContext) {
        if (tourMode) {
          UltraTourController.instance.bindAdvance(
            () => Navigator.pop(
              dialogContext,
              _SurfaceDialogResult(apply: true, source: selected),
            ),
          );
        }
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Dialog.fullscreen(
              child: Scaffold(
                appBar: AppBar(
                  title: const Text(AppStrings.environmentSurfaceTitle),
                  leading: IconButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close),
                  ),
                ),
                body: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    Text(
                      AppStrings.environmentSurfaceSource,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      AppStrings.environmentSurfaceSourceHint,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    RadioGroup<SurfaceRasterSource>(
                      groupValue: selected,
                      onChanged: (value) {
                        if (value == null) return;
                        setDialogState(() => selected = value);
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final source in SurfaceRasterSource.values)
                            TourAnchor(
                              id: 'environment-surface-source-${source.id}',
                              child: RadioListTile<SurfaceRasterSource>(
                                key: ValueKey(
                                  'environment-surface-source-${source.id}',
                                ),
                                value: source,
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: Text(source.label),
                                subtitle: Text(source.classesHint),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      key: const ValueKey('environment-surface-compare'),
                      onPressed: () => Navigator.pop(
                        dialogContext,
                        _SurfaceDialogResult(
                          apply: _environment.surfaceEnabled,
                          source: selected,
                          compare: true,
                        ),
                      ),
                      icon: const Icon(Icons.compare_arrows),
                      label: const Text(AppStrings.environmentSurfaceCompare),
                    ),
                    Text(
                      AppStrings.environmentSurfaceCompareHint,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 24),
                    const Text(AppStrings.environmentSurfaceHint),
                  ],
                ),
                bottomNavigationBar: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (_environment.surfaceEnabled)
                          TextButton(
                            key: const ValueKey('environment-surface-disable'),
                            onPressed: () => Navigator.pop(
                              dialogContext,
                              _SurfaceDialogResult(
                                apply: false,
                                source: selected,
                              ),
                            ),
                            child: const Text(AppStrings.environmentDisable),
                          ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const ValueKey('environment-surface-apply'),
                          onPressed: () => Navigator.pop(
                            dialogContext,
                            _SurfaceDialogResult(apply: true, source: selected),
                          ),
                          child: const Text(AppStrings.apply),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    if (tourMode) _enterTourPhase(_TourPhase.surfaceDialog);
    final result = await future;

    if (!mounted || result == null) return;
    if (result.compare) {
      await _openRasterComparison();
      return;
    }
    if (tourMode) {
      _applyTourEnvironment(
        _environment.copyWith(
          surfaceEnabled: result.apply,
          surfaceRaster: result.source,
        ),
      );
      _enterTourPhase(_TourPhase.surfaceApplied);
      return;
    }
    _update(() {
      _environment = _environment.copyWith(
        surfaceEnabled: result.apply,
        surfaceRaster: result.source,
      );
    });
    unawaited(_restoreEnvironmentOrRefresh(force: true));
  }

  /// Открывает сравнение источников на текущем треке. OSM и расчёты не
  /// меняют таблицу: экран только показывает, где растр сходится с OSM и
  /// другим растром.
  Future<void> _openRasterComparison() async {
    final parsed = _loadedTrack;
    if (parsed == null) return;
    final profile = _factorProfile ??= await FactorProfileStore().load();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => RasterComparisonScreen(
          parsed: parsed,
          settings: _environment.copyWith(surfaceEnabled: true),
          profile: profile,
          service: _environmentService,
        ),
      ),
    );
  }

  /// Открывает сравнение трёх источников для точки трека. Дата и время
  /// берутся из диалога погоды до нажатия «Применить», чтобы можно было
  /// сравнить прогноз и передумать.
  Future<void> _openWeatherComparison(
    BuildContext context, {
    required DateTime startLocal,
  }) async {
    final parsed = _loadedTrack;
    if (parsed == null) return;
    final profile = _factorProfile ??= await FactorProfileStore().load();
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => WeatherComparisonScreen(
          parsed: parsed,
          profile: profile,
          startUtc: raceUtcFromLocal(
            startLocal,
            _environment.startOffsetMinutes ??
                startLocal.timeZoneOffset.inMinutes,
          ),
          startOffsetMinutes: _environment.startOffsetMinutes,
          startZoneId: _environment.startZoneId,
          arrivalSecAt: _arrivalSecAt,
        ),
      ),
    );
  }
}

/// Результат диалога покрытия: включение, источник и переход к сравнению.
class _SurfaceDialogResult {
  const _SurfaceDialogResult({
    required this.apply,
    required this.source,
    this.compare = false,
  });

  final bool apply;
  final SurfaceRasterSource source;
  final bool compare;
}
