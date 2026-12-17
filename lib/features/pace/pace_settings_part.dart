part of 'pace_view.dart';

extension _PaceSettingsPart on _PaceViewState {
  /// Меню-шестерёнка: колонки, горный режим, треки, стоянки, окружение.
  Future<void> _showSettingsMenu() async {
    final tour = UltraTourController.instance;
    final tourActive = tour.active;
    await PaceSettingsMenu.show(
      context,
      tour: tourActive ? tour : null,
      tourChoice: tourActive ? _tourSettingsChoice : null,
      state: PaceSettingsState(
        mountainMode: _mountainEnabled,
        activeSlotLabel: _activeTrackSlotLabel,
        hasTrack: _mapTrackSlot != null,
        surfaceEnabled: _environment.surfaceEnabled,
        weatherEnabled: _environment.weatherEnabled,
        shoesEnabled: _environment.shoesEnabled,
      ),
      actions: PaceSettingsActions(
        onColumns: _showColumnsDialog,
        onRecalculatePlan: () =>
            _showPlanCalculationDialog(tourMode: tourActive),
        onMountainChanged: _setMountainMode,
        onImportGpx: tourActive ? _tourImportGpx : _importGpxFlow,
        onLoadCheckpoints: _loadCheckpointsFlow,
        onLoadPlaces: _loadPlaceLayersFlow,
        onTrackSlot: _chooseTrackSlot,
        onMap: () => _openTrackMap(tourMode: tourActive),
        onSurface: () => _showSurfaceDialog(tourMode: tourActive),
        onWeather: () => _showWeatherDialog(tourMode: tourActive),
        onShoes: _showShoesDialog,
        onFactors: _showFactorProfileEditor,
        onCalibration: _showCalibration,
        onPersonalModel: _showPersonalModelDialog,
        onNutrition: _showNutritionSettings,
        onBackup: () => showBackupDialog(context),
        onCache: () => showCacheDialog(context),
        onTour: _startUltraTour,
      ),
    );
  }

  /// Настройки воды и гелей. Глобальные для приложения: нормы атлета не
  /// зависят от конкретной дистанции.
  Future<void> _showNutritionSettings() async {
    _hideKeyboard();
    final result = await showDialog<NutritionSettings>(
      context: context,
      builder: (_) => NutritionSettingsDialog(settings: _nutritionSettings),
    );
    if (result == null || !mounted) return;
    await NutritionSettingsStore().save(result);
    if (!mounted) return;
    _update(() => _nutritionSettings = result, persist: false);
  }

  /// Полный редактор коэффициентов. После сохранения профиль применяется
  /// сразу: старые данные окружения посчитаны по прежним коэффициентам,
  /// поэтому кэш трека удаляется и расчёт повторяется.
  Future<void> _showFactorProfileEditor() async {
    _hideKeyboard();
    final profile = _factorProfile ??= await FactorProfileStore().load();
    if (!mounted) return;
    final updated = await Navigator.of(context).push<FactorProfile>(
      MaterialPageRoute(builder: (_) => FactorProfileScreen(profile: profile)),
    );
    if (!mounted || updated == null) return;

    await FactorProfileStore().save(updated);
    if (!mounted) return;
    _factorProfile = updated;
    await _environmentCache.removeTrack(_currentTrackKey());
    if (!mounted) return;
    _update(() => _environmentReady = false, persist: false);
    unawaited(_refreshEnvironment());
  }

  /// Калибровка по личным трекам. Возвращает уже собранный профиль, поэтому
  /// сохранение и сброс кэша окружения делает этот же экран.
  Future<void> _showCalibration() async {
    _hideKeyboard();
    final profile = _factorProfile ??= await FactorProfileStore().load();
    if (!mounted) return;
    final updated = await Navigator.of(context).push<FactorProfile>(
      MaterialPageRoute(builder: (_) => CalibrationScreen(profile: profile)),
    );
    if (!mounted || updated == null) return;

    await FactorProfileStore().save(updated);
    if (!mounted) return;
    _factorProfile = updated;
    _calibrationTracks = null;
    await _environmentCache.removeTrack(_currentTrackKey());
    if (!mounted) return;
    _update(() => _environmentReady = false, persist: false);
    unawaited(_refreshEnvironment());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.calibrationApplied)),
      );
    }
  }

  /// Диалог личной модели: какие треки учтены, их `K`, дата, похожесть.
  /// Изменения сохраняются в тех же сводках, что и «Калибровка».
  Future<void> _showPersonalModelDialog() async {
    _hideKeyboard();
    final profile = _factorProfile ??= await FactorProfileStore().load();
    if (!mounted) return;
    final tracks = await _calibrationTracksWithWeather(profile);
    if (!mounted) return;
    final selection = _personalModelSelection ??= await CalibrationTrackStore()
        .loadPersonalModelSelection();
    if (!mounted) return;
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => PersonalModelDialog(
        tracks: tracks,
        profile: profile,
        requireWeather: _environment.weatherEnabled,
        targetKm: _totalTableDistance,
        targetAscentM: _loadedTrack?.modelAscentM,
        targetMaxEleM: _targetMaxEleM,
        targetSurfaceShares: _targetSurfaceShares,
        targetStartLat: _targetStartLat,
        targetStartLon: _targetStartLon,
        targetFinishLat: _targetFinishLat,
        targetFinishLon: _targetFinishLon,
        selection: selection,
      ),
    );
    if (changed == true && mounted) {
      _calibrationTracks = null;
      _personalModelSelection = await CalibrationTrackStore()
          .loadPersonalModelSelection();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.personalModelApplied)),
      );
    }
  }

  /// Кроссовки: один глобальный множитель на всю таблицу.
  Future<void> _showShoesDialog() async {
    // Если модель ещё не выбрана, по умолчанию считаем трейловые.
    var shoe = _environment.shoe ?? ShoeKind.trail;

    final result = await showDialog<({bool disabled, ShoeKind? shoe})>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text(AppStrings.environmentShoesTitle),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(AppStrings.environmentShoesHint),
                    const SizedBox(height: 8),
                    RadioGroup<ShoeKind>(
                      groupValue: shoe,
                      onChanged: (value) {
                        if (value == null) return;
                        setDialogState(() => shoe = value);
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final kind in ShoeKind.values)
                            RadioListTile<ShoeKind>(
                              key: ValueKey('environment-shoe-${kind.name}'),
                              contentPadding: EdgeInsets.zero,
                              title: Text(_shoeLabel(kind)),
                              value: kind,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text(AppStrings.cancel),
                ),
                if (_environment.shoesEnabled)
                  TextButton(
                    key: const ValueKey('environment-shoes-disable'),
                    onPressed: () => Navigator.pop(dialogContext, (
                      disabled: true,
                      shoe: null,
                    )),
                    child: const Text(AppStrings.environmentDisable),
                  ),
                FilledButton(
                  key: const ValueKey('environment-shoes-apply'),
                  onPressed: () => Navigator.pop(dialogContext, (
                    disabled: false,
                    shoe: shoe,
                  )),
                  child: const Text(AppStrings.apply),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || result == null) return;
    _update(() {
      _environment = result.disabled
          ? _environment.copyWith(shoesEnabled: false)
          : _environment.copyWith(shoesEnabled: true, shoe: result.shoe);
    });
    unawaited(_restoreEnvironmentOrRefresh(force: true));
  }

  Future<void> _showColumnsDialog() async {
    var columns = _columns;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text(AppStrings.paceColumnsTitle),
              content: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    key: const ValueKey('pace-columns-minus'),
                    onPressed: columns > 3
                        ? () => setDialogState(() => columns--)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      '$columns',
                      style: const TextStyle(fontSize: 24),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('pace-columns-plus'),
                    onPressed: columns < _PaceViewState._maxColumns
                        ? () => setDialogState(() => columns++)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text(AppStrings.cancel),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _resizeTable(columns);
                  },
                  child: const Text(AppStrings.apply),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _toggleScale() {
    _hideKeyboard();
    _update(() {
      _fitTable = !_fitTable;
    });
  }

  Future<void> _showLockMenu() async {
    _hideKeyboard();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text(AppStrings.paceLockTitle),
          children: [
            if (!_locked) ...[
              SimpleDialogOption(
                onPressed: () => Navigator.pop(
                  dialogContext,
                  _lockedLimits ? 'unlock_limits' : 'lock_limits',
                ),
                child: Text(
                  _lockedLimits
                      ? AppStrings.paceUnlockLimits
                      : AppStrings.paceLockLimits,
                ),
              ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, 'lock_all'),
                child: const Text(AppStrings.paceLockAll),
              ),
            ] else
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, 'unlock_all'),
                child: const Text(AppStrings.paceUnlockAll),
              ),
            const Divider(),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, 'print'),
              child: const Text(AppStrings.paceLockPaper),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;

    switch (result) {
      case 'lock_limits':
        _applyLocks(limits: true);
      case 'unlock_limits':
        _applyLocks(limits: false);
      case 'lock_all':
        _applyLocks(all: true);
      case 'unlock_all':
        _applyLocks(all: false);
      case 'print':
        await _showPrintDialog();
    }
  }

  /// Применяет фиксацию без лишних подтверждений.
  ///
  /// [all] управляет полной фиксацией, [limits] — только рядами
  /// «Лимит» и «Расстояние». Полная фиксация всегда включает лимиты.
  void _applyLocks({bool? all, bool? limits}) {
    _update(() {
      if (all != null) {
        _locked = all;
        _lockedLimits = all;
      }
      if (limits != null) {
        if (!_locked) _lockedLimits = limits;
      }
      _keyboardVisible = false;
      _focus = const _PaceFocus.none();
    });
    _persist();
  }

  Widget _toolbarButton({
    required String key,
    String? label,
    String? semanticLabel,
    required IconData icon,
    VoidCallback? onTap,
    bool active = false,
    bool loading = false,
  }) {
    final enabled = onTap != null;
    final accent = active ? AppColors.accent : Colors.grey;
    final iconOnly = label == null;
    final button = InkWell(
      key: ValueKey(key),
      onTap: onTap,
      child: Container(
        height: 34,
        padding: EdgeInsets.symmetric(horizontal: iconOnly ? 0 : 6),
        decoration: BoxDecoration(
          color: AppColors.background,
          border: Border.all(color: active ? accent : Colors.grey.shade700),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading)
              SizedBox(
                width: iconOnly ? 20 : 15,
                height: iconOnly ? 20 : 15,
                child: const CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                icon,
                size: iconOnly ? 20 : 15,
                color: enabled ? accent : Colors.grey.shade600,
              ),
            if (label != null) ...[
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      color: enabled ? Colors.white : Colors.grey.shade600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    // Кнопки без подписи (например, замок) не читаются скринридером, поэтому
    // задаём отдельную семантическую подпись и дублируем действие.
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      onTap: onTap,
      excludeSemantics: true,
      child: button,
    );
  }
}
