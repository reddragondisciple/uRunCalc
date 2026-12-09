part of 'pace_view.dart';

extension _PaceWeatherPart on _PaceViewState {
  /// Погода: источник, дата старта, ключ Visual Crossing и переключатель
  /// укатанного снега. Время старта не спрашиваем — оно берётся из лимитов.
  Future<void> _showWeatherDialog({bool tourMode = false}) async {
    if (!_requireTrackForEnvironment()) return;

    final savedStart =
        _environment.startWallLocal ?? _environment.startUtc?.toLocal();
    final savedDate = savedStart == null
        ? null
        : DateTime(savedStart.year, savedStart.month, savedStart.day);
    var date = tourMode
        ? DateTime(2026, 7, 26)
        : (savedDate ?? _weatherDefaultDate());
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
                    ListTile(
                      key: const ValueKey('environment-weather-zone'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.public),
                      title: const Text(AppStrings.environmentStartZone),
                      subtitle: Text(_startZoneLabel()),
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
    final startWall = DateTime(
      result.date!.year,
      result.date!.month,
      result.date!.day,
      result.time!.hour,
      result.time!.minute,
    );
    final offset =
        _environment.startOffsetMinutes ?? startWall.timeZoneOffset.inMinutes;
    final zoneUtc = raceUtcFromWallAtZone(startWall, _environment.startZoneId);
    final resolvedOffset = zoneUtc == null
        ? offset
        : ((wallClockMs(startWall) - zoneUtc.millisecondsSinceEpoch) / 60000)
              .round();
    final startUtc = zoneUtc ?? raceUtcFromLocal(startWall, resolvedOffset);
    if (tourMode) {
      _applyTourEnvironment(
        _environment.copyWith(
          weatherEnabled: true,
          groomedSnow: result.groomed,
          weatherSource: result.source,
          startUtc: startUtc,
          startWallMs: wallClockMs(startWall),
          startOffsetMinutes: zoneUtc == null
              ? _environment.startOffsetMinutes
              : resolvedOffset,
        ),
        shiftWeatherToUtc: startUtc,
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
        startUtc: startUtc,
        startWallMs: wallClockMs(startWall),
        startOffsetMinutes: zoneUtc == null
            ? _environment.startOffsetMinutes
            : resolvedOffset,
      );
      if (sourceChanged) _environmentReady = false;
    });
    // Переключение источника сначала пробует кэш этого источника: уже
    // скачанные данные не должны пропадать и запрашиваться заново. Повторное
    // «Применить» с теми же настройками по-прежнему форсирует пересчёт.
    unawaited(_restoreEnvironmentOrRefresh(force: !sourceChanged));
  }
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
