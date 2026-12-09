part of 'pace_view.dart';

extension _PaceEventsPart on _PaceViewState {
  Future<void> _editTextCell({
    required String title,
    required String value,
    required ValueChanged<String> onSaved,
    bool multiline = false,
  }) async {
    _hideKeyboard();
    var text = value;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: TextFormField(
            initialValue: value,
            autofocus: true,
            keyboardType: multiline
                ? TextInputType.multiline
                : TextInputType.text,
            minLines: multiline ? 3 : 1,
            maxLines: multiline ? 6 : 1,
            textInputAction: multiline
                ? TextInputAction.newline
                : TextInputAction.done,
            onChanged: (value) => text = value,
            decoration: const InputDecoration(
              hintText: AppStrings.paceEnterText,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, text),
              child: const Text(AppStrings.save),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;
    _update(() {
      onSaved(result.trim());
    });
  }

  Future<void> _editNote(int index) async {
    await _editTextCell(
      title: AppStrings.paceNoteTitle(_columnLabel(index)),
      value: _notes[index],
      onSaved: (text) {
        if (index < _notes.length) _notes[index] = text;
      },
    );
  }

  Future<void> _editListCell({
    required String title,
    required List<String> values,
    required int index,
  }) async {
    await _editTextCell(
      title: title,
      value: values[index],
      multiline: true,
      onSaved: (text) {
        if (index < values.length) values[index] = text;
      },
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showEventMenu() async {
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text(AppStrings.paceEventTitle),
          children: [
            for (final event in _controller.events)
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.pop(dialogContext, 'event:${event.name}'),
                child: Row(
                  children: [
                    Expanded(child: Text(event.name)),
                    if (event.name == _controller.selectedEvent)
                      const Icon(
                        Icons.check,
                        color: AppColors.accent,
                        size: 20,
                      ),
                  ],
                ),
              ),
            const Divider(),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, 'add'),
              child: const Text(AppStrings.paceEventAdd),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, 'remove'),
              child: const Text(AppStrings.paceEventRemove),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;

    if (result == 'add') {
      await _addEvent();
    } else if (result == 'remove') {
      await _removeEvent();
    } else if (result.startsWith('event:')) {
      final name = result.substring('event:'.length);
      await _showDistanceMenu(_controller.eventNamed(name));
    }
  }

  Future<void> _showDistanceMenu(PaceEvent event) async {
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: Text(event.name),
          children: [
            if (event.distances.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(AppStrings.paceDistanceNone),
              ),
            for (final distance in event.distances)
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.pop(dialogContext, 'distance:${distance.name}'),
                child: Row(
                  children: [
                    Expanded(child: Text(distance.name)),
                    Text(
                      AppStrings.paceCheckpoints(distance.checkpoints),
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    if (event.name == _controller.selectedEvent &&
                        distance.name == _controller.selectedDistance)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.check,
                          color: AppColors.accent,
                          size: 20,
                        ),
                      ),
                  ],
                ),
              ),
            const Divider(),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, 'add'),
              child: const Text(AppStrings.paceDistanceAdd),
            ),
            if (event.distances.isNotEmpty)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, 'remove'),
                child: const Text(AppStrings.paceDistanceRemove),
              ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;

    if (result == 'add') {
      await _addDistance(event);
    } else if (result == 'remove') {
      await _removeDistance(event);
    } else if (result.startsWith('distance:')) {
      final name = result.substring('distance:'.length);
      final distance = event.distances.firstWhere(
        (distance) => distance.name == name,
        orElse: () => event.distances.first,
      );
      _selectDistance(event, distance);
    }
  }

  void _selectDistance(PaceEvent event, PaceDistance distance) {
    _commitDays();
    _update(() {
      _saveCurrentTable();
      _controller.select(event, distance);
      _focus = const _PaceFocus.none();
      _keyboardVisible = false;
      _loadCurrentTable();
    });
  }

  Future<void> _addEvent() async {
    var name = '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(AppStrings.paceEventNew),
          content: TextFormField(
            autofocus: true,
            onChanged: (value) => name = value,
            decoration: const InputDecoration(
              hintText: AppStrings.paceDistanceName,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, name.trim()),
              child: const Text(AppStrings.add),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null || result.isEmpty) return;

    if (_controller.events.any((event) => event.name == result)) {
      _showMessage(AppStrings.paceEventExists);
      return;
    }

    _update(() {
      _controller.addEvent(result);
    });
  }

  Future<void> _removeEvent() async {
    if (_controller.events.length <= 1) {
      _showMessage(AppStrings.paceEventCannotRemoveLast);
      return;
    }

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text(AppStrings.paceEventRemoveTitle),
          children: [
            for (final event in _controller.events)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, event.name),
                child: Text(event.name),
              ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;

    final wasSelected = _controller.selectedEvent == result;
    _update(() {
      _saveCurrentTable();
      _controller.removeEvent(result);
      if (wasSelected) _loadCurrentTable();
    });
    await _deleteRemovedTracks();
  }

  Future<void> _addDistance(PaceEvent event) async {
    var name = '';
    var checkpoints = '4';

    final result = await showDialog<({String name, int checkpoints})>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(AppStrings.paceDistanceTitle(event.name)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                autofocus: true,
                onChanged: (value) => name = value,
                decoration: const InputDecoration(
                  labelText: AppStrings.paceDistanceName,
                  hintText: 'T100',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: checkpoints,
                keyboardType: TextInputType.number,
                onChanged: (value) => checkpoints = value,
                decoration: const InputDecoration(
                  labelText: AppStrings.paceDistanceCheckpoints,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, (
                name: name.trim(),
                checkpoints: int.tryParse(checkpoints) ?? 0,
              )),
              child: const Text(AppStrings.add),
            ),
          ],
        );
      },
    );

    if (!mounted || result == null || result.name.isEmpty) return;

    if (event.distances.any((distance) => distance.name == result.name)) {
      _showMessage(AppStrings.paceDistanceExists);
      return;
    }

    if (result.checkpoints < 1 ||
        result.checkpoints > _PaceViewState._maxColumns - 2) {
      _showMessage(
        AppStrings.paceCheckpointsRange(_PaceViewState._maxColumns - 2),
      );
      return;
    }

    _update(() {
      _controller.addDistance(event, result.name, result.checkpoints);
    });
  }

  Future<void> _removeDistance(PaceEvent event) async {
    if (event.distances.length <= 1) {
      _showMessage(AppStrings.paceDistanceCannotRemoveLast);
      return;
    }

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: Text(AppStrings.paceDistanceRemoveTitle(event.name)),
          children: [
            for (final distance in event.distances)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, distance.name),
                child: Text(
                  AppStrings.paceDistanceOption(
                    distance.name,
                    distance.checkpoints,
                  ),
                ),
              ),
          ],
        );
      },
    );

    if (!mounted || result == null) return;

    final wasSelected =
        event.name == _controller.selectedEvent &&
        _controller.selectedDistance == result;
    _update(() {
      _saveCurrentTable();
      _controller.removeDistance(event, result);
      if (wasSelected) _loadCurrentTable();
    });
    await _deleteRemovedTracks();
  }

  /// Удаляет каталоги треков удалённых дистанций. Ошибки файловой системы
  /// не блокируют интерфейс: трек просто останется до следующей очистки.
  Future<void> _deleteRemovedTracks() async {
    final files = _trackFiles;
    for (final (event, distance) in _controller.takeRemovedDistances()) {
      final distanceKey = trackDistanceKey(event, distance);
      // Разобранный трек удалённой дистанции больше не должен занимать память.
      _parsedTrackCache.removeWhere(
        (cachedKey, _) => cachedKey.startsWith('$distanceKey/'),
      );
      if (files == null) continue;
      try {
        await files.deleteDistance(distanceKey);
      } catch (error) {
        debugPrint(
          'uRunCalc: не удалось удалить трек $event/$distance: $error',
        );
      }
    }
  }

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
        onNutrition: _showNutritionSettings,
        onBackup: () => showBackupDialog(context),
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
          startUtc: startLocal.toUtc(),
          arrivalSecAt: _arrivalSecAt,
        ),
      ),
    );
  }

  /// Погода: источник, дата старта, ключ Visual Crossing и переключатель
  /// укатанного снега. Время старта не спрашиваем — оно берётся из лимитов.
  Future<void> _showWeatherDialog({bool tourMode = false}) async {
    if (!_requireTrackForEnvironment()) return;

    var date = tourMode
        ? DateTime(2026, 7, 26)
        : _weatherDefaultDate(_environment.startUtc?.toLocal());
    final startTime = tourMode
        ? (time: const TimeOfDay(hour: 5, minute: 0), fromLimits: true)
        : _weatherStartTime();
    final time = startTime.time;
    var groomed = _environment.groomedSnow;
    var source = _environment.weatherSource;

    final keyStore = WeatherApiKeyStore();
    final quotaStore = WeatherQuotaStore();
    final meteoblueKeyStore = WeatherApiKeyStore(
      storageKey: WeatherApiKeyStore.meteoblueStorageKey,
    );
    final meteoblueQuotaStore = MeteoblueQuotaStore();
    final keyController = TextEditingController();
    var apiKey = '';
    var obscureKey = true;
    var clearKey = false;
    var validating = false;
    String? keyStatus;
    String? quotaText;
    var keyLoadId = 0;
    var loaded = false;

    bool isKeyedSource(WeatherSource value) =>
        value == WeatherSource.visualCrossing ||
        value == WeatherSource.meteoblue;

    WeatherApiKeyStore? keyStoreFor(WeatherSource value) => switch (value) {
      WeatherSource.visualCrossing => keyStore,
      WeatherSource.meteoblue => meteoblueKeyStore,
      _ => null,
    };

    final future = showDialog<_WeatherDialogResult>(
      context: context,
      builder: (dialogContext) {
        if (tourMode) {
          UltraTourController.instance.bindAdvance(
            () => Navigator.pop(
              dialogContext,
              _WeatherDialogResult(
                date: date,
                time: time,
                groomed: groomed,
                source: source,
                apiKey: null,
              ),
            ),
          );
        }

        Future<void> checkKey(StateSetter setDialogState) async {
          final candidate = apiKey.trim();
          if (candidate.isEmpty) {
            setDialogState(
              () => keyStatus = AppStrings.environmentWeatherKeyMissing,
            );
            return;
          }
          final selected = source;
          setDialogState(() {
            validating = true;
            keyStatus = null;
          });
          try {
            final track = _loadedTrack;
            final lat = track == null || track.track.length == 0
                ? 0.0
                : track.track.lats.first;
            final lon = track == null || track.track.length == 0
                ? 0.0
                : track.track.lons.first;
            if (selected == WeatherSource.meteoblue) {
              final provider = MeteoblueProvider(
                apiKeyProvider: () async => candidate,
                quotaSink: meteoblueQuotaStore,
              );
              await provider.validateKey(lat: lat, lon: lon);
              final updated = await meteoblueQuotaStore.read();
              if (!dialogContext.mounted) return;
              setDialogState(() {
                validating = false;
                keyStatus = AppStrings.environmentWeatherKeyValid;
                quotaText = AppStrings.environmentWeatherMeteoblueQuota(
                  updated.used,
                  updated.limit,
                );
              });
            } else {
              final provider = VisualCrossingProvider(
                apiKeyProvider: () async => candidate,
                quotaSink: quotaStore,
              );
              await provider.validateKey(lat: lat, lon: lon);
              final updated = await quotaStore.read();
              if (!dialogContext.mounted) return;
              setDialogState(() {
                validating = false;
                keyStatus = AppStrings.environmentWeatherKeyValid;
                quotaText = AppStrings.environmentWeatherQuota(
                  updated.used,
                  updated.limit,
                );
              });
            }
          } catch (error) {
            if (!dialogContext.mounted) return;
            setDialogState(() {
              validating = false;
              keyStatus = AppStrings.environmentWeatherKeyError(
                environmentErrorReason(error),
              );
            });
          }
        }

        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> loadKey(WeatherSource value) async {
              final request = ++keyLoadId;
              final store = keyStoreFor(value);
              final key = tourMode || store == null
                  ? ''
                  : (await store.read() ?? '');
              String? quota;
              if (!tourMode && value == WeatherSource.visualCrossing) {
                final current = await quotaStore.read();
                quota = AppStrings.environmentWeatherQuota(
                  current.used,
                  current.limit,
                );
              } else if (!tourMode && value == WeatherSource.meteoblue) {
                final current = await meteoblueQuotaStore.read();
                quota = AppStrings.environmentWeatherMeteoblueQuota(
                  current.used,
                  current.limit,
                );
              }
              if (!dialogContext.mounted || request != keyLoadId) return;
              setDialogState(() {
                apiKey = key;
                keyController.text = key;
                quotaText = quota;
                keyStatus = null;
                clearKey = false;
              });
            }

            if (!loaded) {
              loaded = true;
              unawaited(loadKey(source));
            }
            return Dialog.fullscreen(
              child: Scaffold(
                appBar: AppBar(
                  title: const Text(AppStrings.environmentWeatherTitle),
                  leading: IconButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close),
                  ),
                ),
                body: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    TourAnchor(
                      id: 'environment-weather-date',
                      child: ListTile(
                        key: const ValueKey('environment-weather-date'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.event_outlined),
                        title: const Text(AppStrings.environmentStartDate),
                        subtitle: Text(_formatDate(date)),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: dialogContext,
                            initialDate: date,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setDialogState(() => date = picked);
                          }
                        },
                      ),
                    ),
                    if (_beyondForecast(date, source))
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          AppStrings.environmentNoForecastHint,
                          style: TextStyle(fontSize: 12, color: Colors.orange),
                        ),
                      ),
                    TourAnchor(
                      id: 'environment-weather-time',
                      child: ListTile(
                        key: const ValueKey('environment-weather-time'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.schedule_outlined),
                        title: const Text(AppStrings.environmentStartTime),
                        subtitle: Text(
                          AppStrings.environmentStartTimeValue(
                            _formatTime(time),
                            startTime.fromLimits
                                ? AppStrings.environmentStartTimeFromLimits
                                : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      AppStrings.environmentWeatherSource,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    RadioGroup<WeatherSource>(
                      groupValue: source,
                      onChanged: (value) {
                        if (value == null || value == source) return;
                        setDialogState(() {
                          source = value;
                          apiKey = '';
                          keyStatus = null;
                          quotaText = null;
                          clearKey = false;
                          validating = false;
                        });
                        unawaited(loadKey(value));
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          RadioListTile<WeatherSource>(
                            key: const ValueKey(
                              'environment-weather-source-openMeteo',
                            ),
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              AppStrings.environmentWeatherSourceOpenMeteo,
                            ),
                            value: WeatherSource.openMeteo,
                          ),
                          RadioListTile<WeatherSource>(
                            key: const ValueKey(
                              'environment-weather-source-visualCrossing',
                            ),
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              AppStrings.environmentWeatherSourceVisualCrossing,
                            ),
                            value: WeatherSource.visualCrossing,
                          ),
                          RadioListTile<WeatherSource>(
                            key: const ValueKey(
                              'environment-weather-source-metNorway',
                            ),
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              AppStrings.environmentWeatherSourceMetNorway,
                            ),
                            value: WeatherSource.metNorway,
                          ),
                          RadioListTile<WeatherSource>(
                            key: const ValueKey(
                              'environment-weather-source-meteoblue',
                            ),
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              AppStrings.environmentWeatherSourceMeteoblue,
                            ),
                            value: WeatherSource.meteoblue,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      AppStrings.environmentWeatherSourceHint,
                      style: TextStyle(fontSize: 12),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const ValueKey('environment-weather-compare'),
                        onPressed: () => _openWeatherComparison(
                          dialogContext,
                          startLocal: DateTime(
                            date.year,
                            date.month,
                            date.day,
                            time.hour,
                            time.minute,
                          ),
                        ),
                        icon: const Icon(Icons.table_chart_outlined),
                        label: const Text(AppStrings.environmentWeatherCompare),
                      ),
                    ),
                    if (source == WeatherSource.metNorway)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          AppStrings.environmentWeatherMetNorwayHint,
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    if (source == WeatherSource.meteoblue)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          AppStrings.environmentWeatherMeteoblueHint,
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    if (isKeyedSource(source)) ...[
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('environment-weather-key'),
                        controller: keyController,
                        obscureText: obscureKey,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (value) => setDialogState(() {
                          apiKey = value;
                          clearKey = false;
                          keyStatus = null;
                        }),
                        decoration: InputDecoration(
                          labelText: source == WeatherSource.meteoblue
                              ? AppStrings.environmentWeatherMeteoblueApiKey
                              : AppStrings.environmentWeatherApiKey,
                          hintText: source == WeatherSource.meteoblue
                              ? AppStrings.environmentWeatherMeteoblueApiKeyHint
                              : AppStrings.environmentWeatherApiKeyHint,
                          suffixIcon: IconButton(
                            tooltip: obscureKey
                                ? AppStrings.environmentWeatherShowKey
                                : AppStrings.environmentWeatherHideKey,
                            icon: Icon(
                              obscureKey
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setDialogState(() => obscureKey = !obscureKey),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          TextButton(
                            key: const ValueKey(
                              'environment-weather-check-key',
                            ),
                            onPressed: validating
                                ? null
                                : () => checkKey(setDialogState),
                            child: validating
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text(
                                    AppStrings.environmentWeatherCheckKey,
                                  ),
                          ),
                          TextButton(
                            key: const ValueKey(
                              'environment-weather-delete-key',
                            ),
                            onPressed: () {
                              setDialogState(() {
                                apiKey = '';
                                clearKey = true;
                                keyStatus = null;
                                keyController.clear();
                              });
                            },
                            child: const Text(
                              AppStrings.environmentWeatherDeleteKey,
                            ),
                          ),
                        ],
                      ),
                      if (source == WeatherSource.meteoblue)
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text(
                            AppStrings.environmentWeatherMeteoblueCheckHint,
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      if (keyStatus != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            keyStatus!,
                            style: TextStyle(
                              fontSize: 12,
                              color:
                                  keyStatus ==
                                      AppStrings.environmentWeatherKeyValid
                                  ? Colors.green
                                  : Colors.orange,
                            ),
                          ),
                        ),
                      if (quotaText != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            quotaText!,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const ValueKey('environment-weather-groomed'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(AppStrings.environmentGroomedSnow),
                      subtitle: const Text(
                        AppStrings.environmentGroomedSnowHint,
                      ),
                      value: groomed,
                      onChanged: (value) =>
                          setDialogState(() => groomed = value),
                    ),
                    const SizedBox(height: 24),
                    const Text(AppStrings.environmentWeatherHint),
                  ],
                ),
                bottomNavigationBar: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (_environment.weatherEnabled)
                          TextButton(
                            key: const ValueKey('environment-weather-disable'),
                            onPressed: () => Navigator.pop(
                              dialogContext,
                              const _WeatherDialogResult.disabled(),
                            ),
                            child: const Text(AppStrings.environmentDisable),
                          ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const ValueKey('environment-weather-apply'),
                          onPressed: () => Navigator.pop(
                            dialogContext,
                            _WeatherDialogResult(
                              date: date,
                              time: time,
                              groomed: groomed,
                              source: source,
                              apiKey:
                                  isKeyedSource(source) &&
                                      apiKey.trim().isNotEmpty
                                  ? apiKey.trim()
                                  : null,
                              clearKey: isKeyedSource(source) && clearKey,
                            ),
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

    if (tourMode) _enterTourPhase(_TourPhase.weatherDialog);
    final result = await future;
    // Диалог закрывается с анимацией: контроллер ещё может быть в дереве.
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 500),
        keyController.dispose,
      ),
    );

    if (!mounted || result == null) return;
    if (result.disabled) {
      _update(() {
        _environment = _environment.copyWith(weatherEnabled: false);
      });
      unawaited(_restoreEnvironmentOrRefresh(force: true));
      return;
    }
    if (!tourMode) {
      final selectedKeyStore = switch (result.source) {
        WeatherSource.visualCrossing => keyStore,
        WeatherSource.meteoblue => meteoblueKeyStore,
        _ => null,
      };
      if (selectedKeyStore != null) {
        var keySaved = true;
        if (result.clearKey) {
          keySaved = await selectedKeyStore.clear();
        } else if (result.apiKey != null) {
          keySaved = await selectedKeyStore.save(result.apiKey!);
        }
        if (!keySaved) {
          _showMessage(AppStrings.environmentWeatherKeyStorageError);
        }
      }
      if (!mounted) return;
    }
    final startLocal = DateTime(
      result.date!.year,
      result.date!.month,
      result.date!.day,
      result.time!.hour,
      result.time!.minute,
    );
    if (tourMode) {
      _applyTourEnvironment(
        _environment.copyWith(
          weatherEnabled: true,
          groomedSnow: result.groomed,
          weatherSource: result.source,
          startUtc: startLocal.toUtc(),
        ),
        shiftWeatherToUtc: startLocal.toUtc(),
      );
      _enterTourPhase(_TourPhase.planAdjusted);
      return;
    }
    final sourceChanged = result.source != _environment.weatherSource;
    _update(() {
      _environment = _environment.copyWith(
        weatherEnabled: true,
        groomedSnow: result.groomed,
        weatherSource: result.source,
        startUtc: startLocal.toUtc(),
      );
      if (sourceChanged) _environmentReady = false;
    });
    // Переключение источника сначала пробует кэш этого источника: уже
    // скачанные данные не должны пропадать и запрашиваться заново. Повторное
    // «Применить» с теми же настройками по-прежнему форсирует пересчёт.
    unawaited(_restoreEnvironmentOrRefresh(force: !sourceChanged));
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

  /// Дальше горизонта прогноза источник отдаёт нормы или статистический
  /// прогноз: погодную полосу на графике не рисуем.
  ///
  /// У MET Norway собственный горизонт 9 дней, но недостающие дни закрывает
  /// Open-Meteo, поэтому для него действует общий горизонт 16 дней.
  bool _beyondForecast(DateTime date, WeatherSource source) =>
      beyondForecastWindow(
        date,
        horizonDays: source == WeatherSource.visualCrossing
            ? visualCrossingForecastHorizonDays
            : forecastHorizonDays,
      );

  bool _requireTrackForEnvironment() {
    if (_loadedTrack != null) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(AppStrings.environmentNoTrack)),
    );
    return false;
  }

  /// Пересчитывает окружение, только если пользователь включил хотя бы одну
  /// галочку. Сначала пробуем сохранённый результат: переключение дистанций
  /// и запуск приложения не должны каждый раз ждать сеть.
  void _refreshEnvironmentIfEnabled() {
    if (!_environment.anyEnabled) return;
    unawaited(_restoreEnvironmentOrRefresh());
  }

  /// Ключ кэша окружения: трек + источник + настройки, влияющие на результат.
  ///
  /// Кроссовки, укатанный снег и время старта входят в отпечаток, поэтому
  /// переключение туда-обратно восстанавливает уже посчитанные данные, а не
  /// тянет сеть заново.
  String _environmentCacheKey([EnvironmentSettings? settings]) {
    final current = settings ?? _environment;
    final flags = <String>[
      current.surfaceEnabled ? '1' : '0',
      current.weatherEnabled ? '1' : '0',
      current.shoesEnabled ? '1' : '0',
      current.groomedSnow ? '1' : '0',
      current.weatherSource.name,
      '${current.startUtc?.millisecondsSinceEpoch ?? 0}',
      current.shoe?.name ?? '-',
      // Сэмплы погоды стоят на плановом времени прибытия. После расчёта плана
      // старые значения уже не соответствуют таблице.
      if (current.weatherEnabled) _weatherArrivalKey(),
    ];
    return '${_currentTrackKey()}'
        '|${surfaceRasterFingerprint(current.surfaceRaster)}'
        '|${flags.join(':')}';
  }

  /// Сначала пробуем восстановить результат из кэша, и только при промахе
  /// идём в сеть. [force] нужен после диалогов: настройки могли не измениться
  /// (например, пользователь исправил только ключ погоды), а в кэше лежит
  /// результат с предупреждением — его нельзя показывать вместо нового
  /// запроса.
  Future<void> _restoreEnvironmentOrRefresh({bool force = false}) async {
    if (force) {
      await _refreshEnvironment();
      return;
    }
    if (_environmentReady) return;
    final key = _environmentCacheKey();
    final cached = await _environmentCache.read(key);
    if (!mounted ||
        key != _environmentCacheKey() ||
        cached?.settings != _environment) {
      if (!mounted) return;
      await _refreshEnvironment();
      return;
    }
    _update(() {
      _environmentData = cached;
      _environmentKey = key;
      _environmentReady = true;
      _environmentLoading = false;
    }, persist: false);
    _recomputeMountainPlan();
  }

  /// Пересчитывает окружение после применения галочек. Сеть может отвечать
  /// долго, поэтому показываем индикатор и не блокируем ввод.
  Future<void> _refreshEnvironment() async {
    final request = ++_environmentRequest;
    final parsed = _loadedTrack;
    final settings = _environment;
    final cacheKey = _environmentCacheKey(settings);
    if (parsed == null || !settings.anyEnabled) {
      if (!mounted) return;
      _update(() {
        _environmentData = EnvironmentData(settings: settings);
        _environmentKey = null;
        _environmentReady = false;
        _environmentLoading = false;
      }, persist: false);
      _recomputeMountainPlan();
      return;
    }

    final profile = _factorProfile ??= await FactorProfileStore().load();
    if (!mounted || request != _environmentRequest) return;
    _update(() => _environmentLoading = true, persist: false);

    try {
      // Погоду запрашиваем на время прибытия из таблицы: план, иначе лимиты,
      // иначе плоский темп. Плоский темп по всей дистанции игнорирует стоянки
      // и рельеф, из-за чего многосуточная гонка сжималась до одной ночи.
      var data = await _environmentService.compute(
        parsed: parsed,
        settings: settings,
        profile: profile,
        flatPaceSecPerKm: _flatPaceForEnvironment(),
        movingSecAt: _arrivalSecAt,
      );
      if (!mounted || request != _environmentRequest) return;

      // Время прибытия зависит от множителей, а погода — от времени.
      // Пока план меняется заметнее 1%, уточняем времена (обычно 2 прохода).
      if (settings.weatherEnabled &&
          settings.startUtc != null &&
          _mountainEnabled &&
          data.weather.isNotEmpty) {
        for (var pass = 0; pass < 2; pass++) {
          final before = _plannedElapsedSec();
          _environmentData = data;
          _recomputeMountainPlan();
          final after = _plannedElapsedSec();
          if (before == null || after == null || after <= 0) break;
          if (pass > 0 && (after - before).abs() / after < 0.01) break;

          data = await _environmentService.compute(
            parsed: parsed,
            settings: settings,
            profile: profile,
            flatPaceSecPerKm: _flatPaceForEnvironment(),
            movingSecAt: _arrivalSecAt,
            retryFailed: false,
          );
          if (!mounted || request != _environmentRequest) return;
        }
      }

      _update(() {
        _environmentData = data;
        _environmentKey = cacheKey;
        _environmentReady = true;
        _environmentLoading = false;
      }, persist: false);
      _recomputeMountainPlan();
      await _environmentCache.write(cacheKey, data);
      if (!mounted || request != _environmentRequest) return;
      if (data.warning != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(data.warning!)));
      }
    } catch (error) {
      debugPrint('uRunCalc: окружение не рассчитано: $error');
      if (!mounted || request != _environmentRequest) return;
      _update(() {
        _environmentData = EnvironmentData(
          settings: settings,
          warning: 'Не удалось рассчитать окружение',
        );
        _environmentKey = null;
        _environmentReady = false;
        _environmentLoading = false;
      }, persist: false);
    }
  }

  /// Плоский темп для оценки времени прибытия: из опоры плана, иначе из
  /// текущей таблицы, иначе 6:00/км.
  double _flatPaceForEnvironment() {
    final anchor = _planAnchor;
    final anchored = anchor?.flatPaceSec;
    if (anchored != null && anchored > 0) return anchored;
    final distance = _totalTableDistance;
    final elapsed = _plannedElapsedSec();
    if (distance != null && distance > 0 && elapsed != null && elapsed > 0) {
      return elapsed / distance;
    }
    return 360;
  }

  /// Суммарное время плана в секундах от первой до последней колонки.
  /// `null` — времена не заполнены, уточнять нечего.
  double? _plannedElapsedSec() {
    if (_columns < 2 || _planTimes.length < _columns) return null;
    final first = _parseTimeBuffer(_planTimes[0]);
    if (first == null) return null;
    var previous = first;
    var elapsedMinutes = 0;
    for (var i = 1; i < _columns; i++) {
      final current = _parseTimeBuffer(_planTimes[i]);
      if (current == null) return null;
      var delta = current - previous;
      // Переход через полночь; сегменты длиннее 12 ч не укорачиваем.
      if (delta < -12 * 60) delta += 24 * 60;
      if (delta < 0) return null;
      elapsedMinutes += delta;
      previous = current;
    }
    return elapsedMinutes * 60.0;
  }

  /// Отпечаток планового времени прибытия для кэша окружения.
  ///
  /// Сэмплы погоды стоят на времени прибытия в точку. Если план пересчитали,
  /// старые ответы провайдера уже не годятся: кэш должен промахнуться.
  String _weatherArrivalKey() {
    final timeline =
        _elapsedTimeline(_planTimes) ?? _elapsedTimeline(_tableTimes);
    final times = timeline == null
        ? 'flat:${_flatPaceForEnvironment().round()}'
        : timeline.map((value) => value.round()).join(',');
    return '${_tableDistances.join(',')}|$times';
  }

  /// План изменился — пересчитать окружение, если времена прибытия сдвинулись.
  ///
  /// Ответы OSM и погоды кэшируются по точкам и времени, поэтому без сдвига
  /// времён сеть не дёргается. Нужно после ручного расчёта плана и
  /// автозаполнения: иначе погода остаётся на старых часах.
  void _refreshEnvironmentForPlan() {
    if (!_environment.weatherEnabled || _loadedTrack == null) return;
    if (_environmentReady && _environmentKey == _environmentCacheKey()) return;
    unawaited(_refreshEnvironment());
  }

  /// Секунды от старта до расстояния [distanceM]: план, иначе лимиты,
  /// иначе плоский темп. Между ПП время интерполируется.
  double _arrivalSecAt(double distanceM) {
    final timeline =
        _elapsedTimeline(_planTimes) ?? _elapsedTimeline(_tableTimes);
    if (timeline == null) {
      return distanceM / 1000 * _flatPaceForEnvironment();
    }

    final km = distanceM / 1000;
    for (var i = 1; i < _columns; i++) {
      final fromKm = parseDecimal(_tableDistances[i - 1]) ?? 0;
      final toKm = parseDecimal(_tableDistances[i]) ?? 0;
      if (toKm <= fromKm) continue;
      if (km <= toKm) {
        final t = ((km - fromKm) / (toKm - fromKm)).clamp(0.0, 1.0);
        return timeline[i - 1] + (timeline[i] - timeline[i - 1]) * t;
      }
    }
    return timeline.last;
  }

  /// Накопленные секунды от старта по строке времён (план или лимиты).
  /// `null` — строка заполнена не полностью или время идёт назад.
  List<double>? _elapsedTimeline(List<String> times) {
    if (_columns < 2 || times.length < _columns) return null;
    final first = _parseTimeBuffer(times[0]);
    if (first == null) return null;
    var previous = first;
    final elapsed = <double>[0];
    for (var i = 1; i < _columns; i++) {
      final current = _parseTimeBuffer(times[i]);
      if (current == null) return null;
      var delta = current - previous;
      // Переход через полночь; сегменты длиннее 12 ч не укорачиваем.
      if (delta < -12 * 60) delta += 24 * 60;
      if (delta < 0) return null;
      elapsed.add(elapsed.last + delta * 60);
      previous = current;
    }
    return elapsed;
  }

  /// Есть ли времена для оценки прибытия: план или хотя бы лимиты.
  bool get _hasTimeline =>
      _elapsedTimeline(_planTimes) != null ||
      _elapsedTimeline(_tableTimes) != null;

  /// Время старта для диалога погоды: сохранённое, иначе из трека, иначе
  /// текущее. Время суток из полей плана важнее времени трека.
  DateTime _environmentStartLocal() {
    final saved = _environment.startUtc?.toLocal();
    if (saved != null) return saved;

    final trackStart = _trackStartLocal();
    final fallback = trackStart ?? DateTime.now();
    final hours = int.tryParse(_startHours);
    final minutes = int.tryParse(_startMinutes);
    if (hours == null || minutes == null) return fallback;
    return DateTime(
      fallback.year,
      fallback.month,
      fallback.day,
      hours.clamp(0, 23),
      minutes.clamp(0, 59),
    );
  }

  /// Время старта для погоды: первая колонка лимитов, затем плана, затем
  /// введённое время старта, затем сохранённое/трековое. В диалоге время не
  /// спрашиваем, чтобы оно совпадало с таблицей.
  ({TimeOfDay time, bool fromLimits}) _weatherStartTime() {
    for (final row in <List<String>>[_tableTimes, _planTimes]) {
      if (row.isEmpty) continue;
      final minutes = _parseTimeBuffer(row[0]);
      if (minutes == null) continue;
      return (
        time: TimeOfDay(hour: (minutes ~/ 60) % 24, minute: minutes % 60),
        fromLimits: true,
      );
    }
    if (_startHours.trim().isNotEmpty || _startMinutes.trim().isNotEmpty) {
      return (
        time: TimeOfDay(
          hour: (_startTimeMinutes ~/ 60) % 24,
          minute: _startTimeMinutes % 60,
        ),
        fromLimits: false,
      );
    }
    final initial = _environmentStartLocal();
    return (
      time: TimeOfDay(hour: initial.hour, minute: initial.minute),
      fromLimits: false,
    );
  }

  DateTime? _trackStartLocal() {
    final track = _loadedTrack;
    if (track == null || !track.track.hasTime) return null;
    final first = track.track.timesSec.first;
    if (first.isNaN) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      (first * 1000).round(),
      isUtc: true,
    ).toLocal();
  }

  /// Дата по умолчанию в диалоге погоды.
  ///
  /// Сохранённый старт сегодня или в будущем — это дата забега, её оставляем.
  /// Прошедшую дату (а также её отсутствие) заменяем на завтрашнюю: время в
  /// GPX часто осталось от старого забега, и листать календарь до актуального
  /// диапазона неудобно.
  DateTime _weatherDefaultDate(DateTime? saved) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (saved != null) {
      final day = DateTime(saved.year, saved.month, saved.day);
      if (!day.isBefore(today)) return day;
    }
    return DateTime(now.year, now.month, now.day + 1);
  }

  String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year}';
  }

  String _formatTime(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _shoeLabel(ShoeKind kind) => switch (kind) {
    ShoeKind.road => AppStrings.shoeRoad,
    ShoeKind.trail => AppStrings.shoeTrail,
    ShoeKind.spikes => AppStrings.shoeSpikes,
  };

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

  /// Текст состояния окружения для верхней панели. Начинается с
  /// «обновлено чч:мм»; для вчерашних данных добавляется дата.
  /// Без включённых галочек и без результата возвращает `null`.
  String? _environmentStatusText() {
    if (!_environment.anyEnabled) return null;
    final data = _environmentData;
    if (data == null) return null;

    final parts = <String>[
      if (_environment.surfaceEnabled)
        data.rasterCoverage > 0
            ? AppStrings.environmentCoverageWithRaster(
                (data.surfaceCoverage * 100).round(),
                (data.rasterCoverage * 100).round(),
              )
            : AppStrings.environmentCoverage(
                (data.surfaceCoverage * 100).round(),
              ),
      if (_environment.weatherEnabled && data.weather.isNotEmpty)
        AppStrings.environmentWeatherRange(
          _temperatureRange(data.weather, (s) => s.tempC),
          _temperatureRange(data.weather, (s) => s.apparentC),
        ),
      if (data.warning != null) data.warning!,
    ];

    final updated = data.updatedAt?.toLocal();
    final prefix = updated == null ? null : _environmentUpdatedLabel(updated);
    if (parts.isEmpty) return prefix;
    if (prefix == null) return parts.join(' · ');
    return '$prefix · ${parts.join(' · ')}';
  }

  String _environmentUpdatedLabel(DateTime updated) {
    final now = DateTime.now();
    final sameDay =
        updated.year == now.year &&
        updated.month == now.month &&
        updated.day == now.day;
    return AppStrings.environmentUpdatedLabel(
      updated.hour,
      updated.minute,
      day: sameDay ? null : updated.day,
      month: sameDay ? null : updated.month,
    );
  }

  /// «16…22» или «18» для одного значения.
  String _temperatureRange(
    List<WeatherSample> samples,
    double Function(WeatherSample) value,
  ) {
    var min = value(samples.first);
    var max = min;
    for (final sample in samples) {
      final current = value(sample);
      if (current < min) min = current;
      if (current > max) max = current;
    }
    final low = min.round();
    final high = max.round();
    return low == high ? '$low' : '$low…$high';
  }

  Widget _buildTableToolbar() {
    return Row(
      children: [
        Expanded(
          flex: 6,
          child: _toolbarButton(
            key: 'pace-event-button',
            label: _eventLabel,
            semanticLabel: AppStrings.paceEventSemantic(_eventLabel),
            icon: Icons.flag_outlined,
            onTap: _locked
                ? null
                : () {
                    _hideKeyboard();
                    _showEventMenu();
                  },
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          flex: 2,
          child: TourAnchor(
            id: 'gear',
            child: _toolbarButton(
              key: 'pace-settings-button',
              semanticLabel: AppStrings.paceSettingsSemantic,
              icon: Icons.settings_outlined,
              onTap: _locked
                  ? null
                  : () {
                      _hideKeyboard();
                      _showSettingsMenu();
                    },
            ),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          flex: 2,
          child: _toolbarButton(
            key: 'pace-lock-button',
            semanticLabel: _locked || _lockedLimits
                ? AppStrings.paceUnlockTable
                : AppStrings.paceLockTable,
            icon: _locked || _lockedLimits ? Icons.lock : Icons.lock_open,
            onTap: _showLockMenu,
            active: _locked || _lockedLimits,
          ),
        ),
        if (_columns > _PaceViewState._baseColumns) ...[
          const SizedBox(width: 4),
          Expanded(
            flex: 2,
            child: _toolbarButton(
              key: 'pace-scale-button',
              label: _fitTable
                  ? AppStrings.paceScaleFit
                  : AppStrings.paceScaleActual,
              icon: Icons.zoom_out_map,
              onTap: _toggleScale,
            ),
          ),
        ],
        if (_environment.anyEnabled) ...[
          const SizedBox(width: 4),
          Expanded(
            flex: 2,
            child: _toolbarButton(
              key: 'pace-refresh-environment',
              semanticLabel: AppStrings.environmentRefresh,
              icon: Icons.refresh,
              loading: _environmentLoading,
              onTap: _locked
                  ? null
                  : () {
                      _hideKeyboard();
                      unawaited(_refreshEnvironment());
                    },
            ),
          ),
        ],
      ],
    );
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

  Future<void> _showPrintDialog() async {
    _hideKeyboard();
    var landscape = MediaQuery.orientationOf(context) == Orientation.landscape;

    final request = await showDialog<_PrintRequest>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text(AppStrings.pacePrintTitle),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(AppStrings.pacePrintOrientation),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text(AppStrings.pacePrintPortrait),
                        selected: !landscape,
                        onSelected: (_) =>
                            setDialogState(() => landscape = false),
                      ),
                      ChoiceChip(
                        label: const Text(AppStrings.pacePrintLandscape),
                        selected: landscape,
                        onSelected: (_) =>
                            setDialogState(() => landscape = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    AppStrings.pacePrintDescription,
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text(AppStrings.cancel),
                ),
                OutlinedButton(
                  onPressed: () => Navigator.pop(
                    dialogContext,
                    _PrintRequest(landscape: landscape, share: true),
                  ),
                  child: const Text('PDF'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(
                    dialogContext,
                    _PrintRequest(landscape: landscape, share: false),
                  ),
                  child: const Text(AppStrings.pacePrintAction),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || request == null) return;

    try {
      final data = _buildPrintData();
      final bytes = await buildTablePdf(data, landscape: request.landscape);
      if (!mounted) return;
      final fileName = _printFileName(data.event);
      if (request.share) {
        await Printing.sharePdf(bytes: bytes, filename: fileName);
      } else {
        await Printing.layoutPdf(name: fileName, onLayout: (_) async => bytes);
      }
    } catch (error) {
      if (mounted) _showMessage(AppStrings.pacePrintFailed(error));
    }
  }

  PrintTableData _buildPrintData() {
    final segmentPaces = <String>[
      for (var index = 0; index < _columns; index++)
        index == 0
            ? 'PACE'
            : _segmentPace(index) == null
            ? '—'
            : formatPaceSeconds(_segmentPace(index)!),
    ];
    final planPaces = <String>[
      for (var index = 0; index < _columns; index++) _planPaceText(index),
    ];
    final columns = <String>[
      for (var index = 0; index < _columns; index++)
        _notes[index].trim().isEmpty
            ? _columnLabel(index)
            : '${_columnLabel(index)}\n${_notes[index].trim()}',
    ];
    final pace = _overallPaceSeconds;
    final plannedPace = _overallPlannedPaceSeconds;
    final nutrition = _nutritionResult;
    final elevation = _hasElevationData ? _elevationSegments : null;
    final elevationPairs = <String>[
      if (elevation != null)
        for (var index = 0; index < _columns; index++)
          index == 0
              ? ''
              : formatElevationPair(
                  elevation.ascentM[index],
                  elevation.descentM[index],
                ),
    ];

    return PrintTableData(
      event: _eventLabel,
      columns: columns,
      times: [
        for (var index = 0; index < _columns; index++) _tableTimeText(index),
      ],
      distances: [
        for (var index = 0; index < _columns; index++)
          _tableDistanceText(index),
      ],
      segmentPaces: segmentPaces,
      planTimes: [
        for (var index = 0; index < _columns; index++) _planTimeText(index),
      ],
      planPaces: planPaces,
      water: List<String>.of(_water),
      food: List<String>.of(_food),
      waterAuto: [for (final value in nutrition.rows.water) value ?? ''],
      foodAuto: [for (final value in nutrition.rows.food) value ?? ''],
      limitTime: _formatElapsedMinutes(_totalLimitMinutes),
      limitPace: pace == null ? '—' : formatPaceSeconds(pace),
      plannedPace: plannedPace == null ? '—' : formatPaceSeconds(plannedPace),
      plannedTime: _formatElapsedMinutes(_overallPlannedFinishMinutes),
      boldColumns: _boldColumns.toList()..sort(),
      dayIndexes: List<int>.of(_limitDays),
      activeTrack: _activeTrackSlotLabel,
      elevationPairs: elevationPairs,
      totalAscent: elevation == null
          ? ''
          : formatElevationMeters(elevation.totalAscentM),
      totalDescent: elevation == null
          ? ''
          : formatElevationMeters(elevation.totalDescentM),
      profile: _hasElevationData ? _elevationProfile() : const [],
      elevationKms: [
        for (var index = 0; index < _columns; index++)
          parseDecimal(_tableDistances[index]) ?? 0,
      ],
    );
  }

  String _printFileName(String event) {
    final safe = event
        .replaceAll(RegExp(r'[^0-9A-Za-zА-Яа-яЁё_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '-')
        .substring(0, 19);
    return 'uRunCalc_${safe.isEmpty ? 'table' : safe}_$stamp.pdf';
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

/// Результат диалога погоды. `disabled` отделяет «Отключить» от «Отмены»:
/// отмена возвращает `null` и не меняет состояние.
class _WeatherDialogResult {
  const _WeatherDialogResult({
    required this.date,
    required this.time,
    required this.groomed,
    required this.source,
    required this.apiKey,
    this.clearKey = false,
  }) : disabled = false;

  const _WeatherDialogResult.disabled()
    : date = null,
      time = null,
      groomed = false,
      source = WeatherSource.openMeteo,
      apiKey = null,
      clearKey = false,
      disabled = true;

  final DateTime? date;
  final TimeOfDay? time;
  final bool groomed;
  final WeatherSource source;
  final String? apiKey;
  final bool clearKey;
  final bool disabled;
}
