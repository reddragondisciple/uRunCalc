part of 'pace_view.dart';

/// Фазы обучающего тура. Номер шага 1…17 остаётся тем же, а подшаги
/// (меню → пункт, диалог → применение) сменяют фазу и текст.
enum _TourPhase {
  intro,
  checkpoints,
  limits,
  distances,
  paces,
  gearGpx,
  menuGpx,
  gpxBusy,
  elevation,
  profileToggle,
  profileStrip,
  gearPlan,
  menuPlan,
  planDialog,
  planRows,
  planStart,
  nutrition,
  gearSurface,
  menuSurface,
  surfaceDialog,
  surfaceApplied,
  gearWeather,
  menuWeather,
  weatherDialog,
  planAdjusted,
  profileOpen,
  profileLegend,
  gearMap,
  menuMap,
  mapSave,
  mapSaved,
  finish,
}

/// Данные реальной дистанции, снятые перед стартом тура.
///
/// По ним тур собирает демонстрационную копию: GPX и уже посчитанное
/// окружение. Сеть при показе шагов не нужна.
class _TourSource {
  const _TourSource({
    required this.originalEvent,
    required this.originalDistance,
    this.trackContent,
    this.trackName = 'GRUT100 - T100.gpx',
    this.environment,
  });

  final String originalEvent;
  final String originalDistance;
  final String? trackContent;
  final String trackName;
  final EnvironmentData? environment;

  _TourSource withEnvironment(EnvironmentData? data) {
    return _TourSource(
      originalEvent: originalEvent,
      originalDistance: originalDistance,
      trackContent: trackContent,
      trackName: trackName,
      environment: data,
    );
  }
}

/// Состояние начала шага: по нему «Назад» откатывает таблицу и окружение.
class _TourCheckpoint {
  const _TourCheckpoint({
    required this.phase,
    required this.table,
    required this.loadedTrack,
    required this.loadedTrackKey,
    required this.elevationRowOpen,
    required this.environmentData,
    required this.environmentReady,
  });

  final _TourPhase phase;
  final PaceTableData table;
  final ParsedTrack? loadedTrack;
  final String? loadedTrackKey;
  final bool elevationRowOpen;
  final EnvironmentData? environmentData;
  final bool environmentReady;
}

extension _PaceTourPart on _PaceViewState {
  static const String _tourEventName = 'Обучение';
  static const String _tourDistanceName = 'GRUT T100';
  static const String _tourGpxAsset = 'assets/tour/grut_t100.gpx';

  /// Посчитанное на устройстве окружение T100: покрытие IO LULC 2021 и
  /// погода на дату тура. Встроено в приложение, чтобы шаги 12–15 работали
  /// сразу после установки, без сети и без заранее посчитанной настоящей T100.
  static const String _tourEnvironmentAsset =
      'assets/tour/grut_t100_environment.json';

  /// Предельные времена и километраж GRUT T100 с устройства. Тур показывает,
  /// как эти данные вводятся с нуля, поэтому значения записаны в сценарии.
  static const List<String> _tourLimits = <String>[
    '0500',
    '0700',
    '0800',
    '1000',
    '1700',
    '2035',
    '2200',
    '2300',
  ];

  static const List<String> _tourDistances = <String>[
    '0.00',
    '10.84',
    '18.76',
    '30.09',
    '70.17',
    '94',
    '102.14',
    '109.31',
  ];

  UltraTourController get _tour => UltraTourController.instance;

  bool get _tourRunning => _tourPhase != null;

  /// Автозапуск: только в Ultra, только на платформах с файлами (GPX) и
  /// только если тур ещё не проходили.
  Future<void> _maybeStartUltraTour() async {
    if (!_isUltra || !widget.active) return;
    // До загрузки состояния список мероприятий пуст: копию создавать нельзя.
    if (!_controller.stateLoaded) return;
    if (_tourRunning || _tourStarting) return;
    if (kIsWeb) return;

    final forced = debugUltraTourAutostart;
    final enabled = forced ?? ultraTourAutostartEnabled;
    if (!enabled) return;
    if (forced != true) {
      final seen = await const UltraTourStore().seen();
      if (!mounted || seen) return;
    }
    await _startUltraTour();
  }

  /// Запуск из меню и автозапуск. Создаёт копию, не трогая настоящую T100.
  Future<void> _startUltraTour() async {
    if (!_isUltra || _tourStarting || _tourRunning) return;
    _tourStarting = true;
    _tourCheckpoints.clear();
    final generation = ++_tourGeneration;
    _tour.bindSkip(() => unawaited(_skipUltraTour()));
    _tour.show(step: 1, text: AppStrings.ultraTourPreparing, busy: true);
    try {
      final source = await _captureTourSource();
      if (!mounted || generation != _tourGeneration) return;
      _tourSource = source;
      await _createTourCopy();
      if (!mounted || generation != _tourGeneration) return;
      _enterTourPhase(_TourPhase.intro);
    } catch (error) {
      debugPrint('uRunCalc: не удалось запустить обучение: $error');
      if (mounted && generation == _tourGeneration) _abortUltraTour();
    } finally {
      if (generation == _tourGeneration) _tourStarting = false;
    }
  }

  /// Снимает трек и окружение настоящей T100. Если открыта другая дистанция,
  /// временно переключается на T100; после тура выбор восстановится.
  Future<_TourSource> _captureTourSource() async {
    final originalEvent = _controller.selectedEvent;
    final originalDistance = _controller.selectedDistance;

    PaceEvent? grut;
    for (final event in _controller.events) {
      if (event.name == 'GRUT') {
        grut = event;
        break;
      }
    }
    PaceDistance? t100;
    if (grut != null) {
      for (final distance in grut.distances) {
        if (distance.name == 'T100') {
          t100 = distance;
          break;
        }
      }
    }

    if (grut == null || t100 == null) {
      return _TourSource(
        originalEvent: originalEvent,
        originalDistance: originalDistance,
        environment: await _loadBundledTourEnvironment(),
      );
    }

    if (originalEvent != grut.name || originalDistance != t100.name) {
      _update(() {
        _saveCurrentTable();
        _controller.select(grut!, t100!);
        _loadCurrentTable();
      });
      await _ensureTrackLoaded();
      if (!mounted) {
        return _TourSource(
          originalEvent: originalEvent,
          originalDistance: originalDistance,
        );
      }
    }

    String? content;
    String name = 'GRUT100 - T100.gpx';
    final slot = _mapTrackSlot;
    final files = _trackFiles;
    if (slot != null && files != null) {
      final meta = slot.meta;
      name = meta.originalName.isEmpty ? name : meta.originalName;
      try {
        content = await files.read(
          distanceKey: trackDistanceKey(grut.name, t100.name),
          fileName: meta.relativePath,
        );
      } catch (error) {
        debugPrint('uRunCalc: трек T100 не прочитан для тура: $error');
      }
    }

    final environment = await _captureTourEnvironment();
    if (!mounted) {
      return _TourSource(
        originalEvent: originalEvent,
        originalDistance: originalDistance,
      );
    }
    // Сразу возвращаем исходный выбор. Если пользователь пропустит тур прямо
    // во время подготовки, он останется на своей дистанции, а не на T100.
    if (originalEvent != grut.name || originalDistance != t100.name) {
      _restoreTourSelection(originalEvent, originalDistance);
    }
    return _TourSource(
      originalEvent: originalEvent,
      originalDistance: originalDistance,
      trackContent: content,
      trackName: name,
      environment: environment,
    );
  }

  /// Возвращает выбор мероприятия и дистанции, снятый перед туром.
  void _restoreTourSelection(String eventName, String distanceName) {
    if (!mounted) return;
    final event = _controller.eventNamed(eventName);
    PaceDistance? distance;
    for (final item in event.distances) {
      if (item.name == distanceName) {
        distance = item;
        break;
      }
    }
    final selected = distance;
    if (selected == null) return;
    _update(() {
      _controller.select(event, selected);
      _loadCurrentTable();
    });
  }

  /// Окружение T100: живое, из кэша, встроенное или — как крайний случай —
  /// посчитанное заново. Встроенный снимок гарантирует покрытие и погоду на
  /// чистом устройстве, поэтому сеть при показе шагов не нужна.
  Future<EnvironmentData?> _captureTourEnvironment() async {
    final live = _environmentData;
    if (_hasTourEnvironmentContent(live) &&
        _environmentKey == _environmentCacheKey() &&
        live!.settings.sameCalculationInputs(_environment)) {
      return live;
    }
    try {
      final cached = await _environmentCache.read(_environmentCacheKey());
      if (_hasTourEnvironmentContent(cached)) return cached;
    } catch (error) {
      debugPrint('uRunCalc: кэш окружения T100 недоступен: $error');
    }
    final bundled = await _loadBundledTourEnvironment();
    if (bundled != null) return bundled;
    if (!_environment.anyEnabled) return null;
    if (!mounted) return null;
    if (_loadedTrack == null) {
      try {
        final parsed = await _loadTrackForMap();
        if (parsed != null) {
          _loadedTrack = parsed;
          _loadedTrackKey = _currentTrackKey();
        }
      } catch (error) {
        debugPrint('uRunCalc: трек T100 не загружен для окружения: $error');
      }
    }
    if (!mounted) return null;
    await _restoreEnvironmentOrRefresh(force: true);
    return _environmentData;
  }

  /// Нужны оба слоя: и покрытие, и погода. Если на устройстве посчитан только
  /// один, тур берёт встроенный снимок целиком, а не показывает пустой шаг.
  bool _hasTourEnvironmentContent(EnvironmentData? data) =>
      data != null && data.weather.isNotEmpty && data.surface.isNotEmpty;

  /// Читает встроенное окружение T100. Ошибка ассета не роняет тур: шаги
  /// просто останутся без покрытия и погоды, как раньше.
  Future<EnvironmentData?> _loadBundledTourEnvironment() async {
    var content = debugUltraTourEnvironmentJson;
    if (content == null) {
      try {
        content = await rootBundle.loadString(_tourEnvironmentAsset);
      } catch (error) {
        debugPrint('uRunCalc: встроенное окружение T100 не найдено: $error');
        return null;
      }
    }
    try {
      final decoded = jsonDecode(content);
      final data = EnvironmentData.tryFromJson(decoded);
      if (data == null || !data.hasContent) {
        debugPrint('uRunCalc: встроенное окружение T100 пустое');
        return null;
      }
      return data;
    } catch (error) {
      debugPrint('uRunCalc: встроенное окружение T100 повреждено: $error');
      return null;
    }
  }

  /// Создаёт мероприятие «Обучение» с пустой таблицей на 6 ПП (8 колонок).
  Future<void> _createTourCopy() async {
    // Старая копия могла остаться после сбоя: удаляем и чистим её треки.
    for (final event in List<PaceEvent>.of(_controller.events)) {
      if (event.name == _tourEventName) {
        _controller.removeEvent(event.name);
      }
    }
    await _deleteRemovedTracks();
    if (!mounted) return;

    _controller.addEvent(_tourEventName);
    final event = _controller.eventNamed(_tourEventName);
    _controller.addDistance(event, _tourDistanceName, 6);
    final distance = event.distances.firstWhere(
      (item) => item.name == _tourDistanceName,
    );
    final columns = distance.checkpoints + 2;
    final table = PaceTableData(
      columns: columns,
      fitTable: true,
      times: List<String>.filled(columns, ''),
      distances: <String>['0.00', for (var i = 1; i < columns; i++) ''],
      planTimes: List<String>.filled(columns, ''),
      planPaces: List<String>.filled(columns, ''),
      notes: List<String>.filled(columns, ''),
      water: List<String>.filled(columns, ''),
      food: List<String>.filled(columns, ''),
      seeded: true,
      autofillDone: true,
    );

    _update(() {
      _saveCurrentTable();
      _controller.select(event, distance);
      _controller.saveCurrent(table);
      _loadCurrentTable();
    });
  }

  /// Шаг 1 → 2: лимитные времена.
  void _tourFillLimits() {
    _update(() {
      _tableTimes = List<String>.of(_tourLimits);
      _limitDays = _computeDays(_tableTimes);
      _saveCurrentTable();
    });
  }

  /// Шаг 2 → 3: километраж чекпойнтов.
  void _tourFillDistances() {
    _update(() {
      _tableDistances = List<String>.of(_tourDistances);
      _saveCurrentTable();
    });
  }

  /// Шаг 10: плановое время старта 05:05. Все последующие времена сдвигаются
  /// на ту же разницу — так план сохраняет сегментные темпы.
  void _tourSetPlanStart(int newMinutes) {
    final old =
        _parseTimeBuffer(_planTimes[0]) ?? _parseTimeBuffer(_tableTimes[0]);
    if (old == null) return;
    final delta = newMinutes - old;
    _update(() {
      _planTimes[0] = _timeBufferFromMinutes(newMinutes);
      for (
        var index = 1;
        index < _columns && index < _planTimes.length;
        index++
      ) {
        final time = _parseTimeBuffer(_planTimes[index]);
        if (time == null) continue;
        _planTimes[index] = _timeBufferFromMinutes(time + delta);
      }
      _planDays = _computeDays(_planTimes);
      _saveCurrentTable();
    });
  }

  /// Шаг 5: программный импорт GPX без выбора файла и диалогов.
  Future<void> _tourImportGpx() async {
    if (!_tourRunning) return;
    final generation = _tourGeneration;
    _enterTourPhase(_TourPhase.gpxBusy);
    final files = _trackFiles;
    if (files == null) {
      _abortUltraTour();
      return;
    }

    var content = _tourSource?.trackContent ?? debugUltraTourGpxContent;
    final name = _tourSource?.trackName ?? 'GRUT100 - T100.gpx';
    if (content == null) {
      try {
        content = await rootBundle.loadString(_tourGpxAsset);
      } catch (error) {
        debugPrint('uRunCalc: учебный GPX не найден: $error');
      }
    }
    if (content == null) {
      _showMessage(AppStrings.ultraTourTrackMissing);
      _abortUltraTour();
      return;
    }

    final parsed = await parseTrackFileAsync(
      PickedTrackFile(name: name, content: content),
      withCandidates: false,
    );
    if (!mounted || !_tourRunning || generation != _tourGeneration) return;
    final track = parsed.parsed;
    if (track == null) {
      _showMessage(
        '${AppStrings.paceTrackParseErrorPrefix}${parsed.error ?? ''}',
      );
      _abortUltraTour();
      return;
    }

    final key = trackDistanceKey(
      _controller.selectedEvent,
      _controller.selectedDistance,
    );
    try {
      await files.write(
        distanceKey: key,
        fileName: 'primary.gpx',
        content: content,
      );
    } catch (error) {
      debugPrint('uRunCalc: учебный трек не сохранён: $error');
      if (!mounted) return;
      _showMessage(AppStrings.paceTrackReadError);
      _abortUltraTour();
      return;
    }
    if (!mounted || !_tourRunning || generation != _tourGeneration) return;

    final meta = TrackMeta(
      relativePath: 'primary.gpx',
      originalName: name,
      importedAtMs: DateTime.now().millisecondsSinceEpoch,
      points: track.track.length,
      lengthM: track.metrics.totalDistance2d,
      ascentM: track.totalAscentM,
      descentM: track.totalDescentM,
      hasElevation: track.track.hasElevation,
      offsetM: track.startOffsetM,
    );
    _update(() {
      _mountainEnabled = true;
      _tracks = TrackSlots(primary: meta);
      _saveCurrentTable();
    });
    _parsedTrackCache[_currentTrackKey()] = track;
    _trimTrackCache();
    _update(() {
      _loadedTrack = track;
      _loadedTrackKey = _currentTrackKey();
      _clearDerivedTrackCache();
      _recomputeMountainPlan();
    }, persist: false);
    _enterTourPhase(_TourPhase.elevation);
  }

  /// Шаг 7: показываем нажатие на ↑↓ и раскрываем профиль.
  Future<void> _tourToggleProfile() async {
    if (!_tourRunning) return;
    _tour.emitPulse();
    await Future<void>.delayed(const Duration(milliseconds: 420));
    if (!mounted || !_tourRunning || _tourPhase != _TourPhase.profileToggle) {
      return;
    }
    if (!_elevationRowOpen) _toggleElevationRow();
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted || !_tourRunning || _tourPhase != _TourPhase.profileToggle) {
      return;
    }
    _enterTourPhase(_TourPhase.profileStrip);
  }

  /// Шаг 10: показываем нажатие и меняем время старта.
  Future<void> _tourApplyPlanStart() async {
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (!mounted || !_tourRunning || _tourPhase != _TourPhase.planStart) {
      return;
    }
    _tour.emitPulse();
    _tourSetPlanStart(5 * 60 + 5);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted || !_tourRunning || _tourPhase != _TourPhase.planStart) {
      return;
    }
    _tour.update(busy: false);
    _tour.bindAdvance(() => _enterTourPhase(_TourPhase.nutrition));
  }

  /// Шаг 15: показываем нажатие на полосу и открываем подробный профиль.
  Future<void> _tourOpenProfile() async {
    if (!_tourRunning) return;
    // Нажатие на профиль показываем дольше и крупнее: это главный акцент
    // шага, и за ним нужно успеть разглядеть полосу профиля.
    _tour.emitPulse(strength: 2);
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    if (!mounted || !_tourRunning || _tourPhase != _TourPhase.profileOpen) {
      return;
    }
    _enterTourPhase(_TourPhase.profileLegend);
    await showElevationChart(context, _elevationChartData(), tour: _tour);
    if (!mounted || !_tourRunning || _tourPhase != _TourPhase.profileLegend) {
      return;
    }
    // Профиль закрыт: шаг 16 начинается с шестерёнки.
    _enterTourPhase(_TourPhase.gearMap);
  }

  /// Открывает меню-шестерёнку в нужной фазе. Пункт меню подсветится, когда
  /// диалог построится, и сам подпишет «Далее» на выбор.
  Future<void> _tourOpenGear(_TourPhase menuPhase) async {
    if (!_tourRunning) return;
    _enterTourPhase(menuPhase);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted || !_tourRunning || _tourPhase != menuPhase) return;
    unawaited(_showSettingsMenu());
  }

  /// Пункт меню, который должен выбрать тур на текущей фазе.
  PaceSettingsChoice _tourSettingsChoice() {
    return switch (_tourPhase) {
      _TourPhase.menuPlan => PaceSettingsChoice.recalculatePlan,
      _TourPhase.menuSurface => PaceSettingsChoice.surface,
      _TourPhase.menuWeather => PaceSettingsChoice.weather,
      _TourPhase.menuMap => PaceSettingsChoice.map,
      _ => PaceSettingsChoice.importGpx,
    };
  }

  /// Окружение для шагов 12–14: берём уже посчитанное покрытие T100 и
  /// подменяем только настройки и дату погоды. Сеть не нужна.
  void _applyTourEnvironment(
    EnvironmentSettings settings, {
    DateTime? shiftWeatherToUtc,
  }) {
    final source = _tourSource?.environment;
    var data = source == null
        ? EnvironmentData(
            settings: settings,
            hasForecast: settings.weatherEnabled,
            updatedAt: DateTime.now().toUtc(),
          )
        : source.copyWith(
            settings: settings,
            hasForecast: settings.weatherEnabled || source.hasForecast,
            updatedAt: DateTime.now().toUtc(),
            clearWarning: true,
          );
    if (shiftWeatherToUtc != null && data.weather.isNotEmpty) {
      final first = data.weather.first.timeUtc;
      final delta = shiftWeatherToUtc.difference(first);
      data = data.copyWith(
        weather: [
          for (final sample in data.weather)
            sample.copyWith(timeUtc: sample.timeUtc.add(delta)),
        ],
      );
    }
    _update(() {
      _environment = settings;
      _environmentData = data;
      _environmentReady = true;
      _environmentLoading = false;
      _recomputeMountainPlan();
      _saveCurrentTable();
    }, persist: false);
    _persist();
  }

  /// Возвращает на исходную дистанцию и удаляет копию вместе с треком.
  Future<void> _cleanupTourCopy() async {
    if (!mounted) return;
    final source = _tourSource;
    final hadCopy = _controller.events.any(
      (event) => event.name == _tourEventName,
    );
    if (!hadCopy) return;

    _update(() {
      _saveCurrentTable();
      for (final event in List<PaceEvent>.of(_controller.events)) {
        if (event.name == _tourEventName) {
          _controller.removeEvent(event.name);
        }
      }
      PaceEvent target = _controller.events.first;
      if (source != null) {
        for (final event in _controller.events) {
          if (event.name == source.originalEvent) {
            target = event;
            break;
          }
        }
      }
      PaceDistance? distance = target.distances.isEmpty
          ? null
          : target.distances.first;
      if (source != null) {
        for (final item in target.distances) {
          if (item.name == source.originalDistance) {
            distance = item;
            break;
          }
        }
      }
      if (distance != null) _controller.select(target, distance);
      _loadCurrentTable();
    });
    await _deleteRemovedTracks();
    _environmentData = null;
    _environmentReady = false;
    _refreshEnvironmentIfEnabled();
  }

  /// Финальный шаг после карты: убираем копию и показываем исходную Ultra.
  Future<void> _completeUltraTour() async {
    if (!_tourRunning) return;
    await _cleanupTourCopy();
    if (!mounted) return;
    await const UltraTourStore().markSeen();
    _tourSource = null;
    _enterTourPhase(_TourPhase.finish);
  }

  /// Тур завершён кнопкой «Готово».
  void _finishUltraTour() {
    _tourGeneration++;
    _tourPhase = null;
    _tourCheckpoints.clear();
    _tourSource = null;
    _tourStarting = false;
    _tour.finish();
  }

  /// Пропуск на любом шаге: закрываем диалоги/карту, чистим копию.
  Future<void> _skipUltraTour() async {
    if (!_tourRunning && !_tourStarting) return;
    _tourGeneration++;
    _tourPhase = null;
    _tourCheckpoints.clear();
    _tour.finish();
    if (mounted) {
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil((route) => route.isFirst);
    }
    await _cleanupTourCopy();
    await const UltraTourStore().markSeen();
    _tourSource = null;
    _tourStarting = false;
    if (mounted) _showMessage(AppStrings.ultraTourSkipped);
  }

  /// Сбой подготовки: закрываем тур, не оставляя копию в списке.
  void _abortUltraTour() {
    _tourGeneration++;
    _tourPhase = null;
    _tourCheckpoints.clear();
    _tour.finish();
    unawaited(_cleanupTourCopy());
    _tourSource = null;
    _tourStarting = false;
    if (mounted) _showMessage(AppStrings.ultraTourAborted);
  }

  /// «Назад»: закрывает открытые меню, диалоги и карту, восстанавливает
  /// снимок начала предыдущего шага и показывает его заново.
  void _tourGoBack() {
    if (!_tourRunning || _tour.busy) return;
    final target = _tour.step - 1;
    if (target < 0) return;
    final checkpoint = _tourCheckpoints[target];
    if (checkpoint == null) return;
    // Сначала гасим фазу: пока маршруты закрываются, их продолжения не
    // должны решить, что шаг ещё идёт.
    _tourPhase = null;
    Navigator.of(
      context,
      rootNavigator: true,
    ).popUntil((route) => route.isFirst);
    _restoreTourCheckpoint(checkpoint);
  }

  /// Возвращает таблицу, трек и окружение к началу шага.
  void _restoreTourCheckpoint(_TourCheckpoint checkpoint) {
    // Отменяем возможный ответ окружения, начатый до отката.
    _environmentRequest++;
    _update(() {
      _boldColumns.clear();
      _clearDerivedTrackCache();
      _applyTableData(checkpoint.table);
      _loadedTrack = checkpoint.loadedTrack;
      _loadedTrackKey = checkpoint.loadedTrackKey;
      _trackLoadSettled = checkpoint.loadedTrack != null;
      _elevationRowOpen = checkpoint.elevationRowOpen;
      _environmentData = checkpoint.environmentData;
      _environmentReady = checkpoint.environmentReady;
      _environmentLoading = false;
      _autofillPending = false;
      _saveCurrentTable();
    });
    _enterTourPhase(checkpoint.phase);
  }

  /// Показывает фазу: номер шага, текст, якоря и действие «Далее».
  void _enterTourPhase(_TourPhase phase) {
    if (!mounted) return;
    _tourPhase = phase;
    var step = 1;
    var text = '';
    var anchors = const <String>[];
    var busy = false;
    var last = false;
    var dim = true;
    VoidCallback? advance;

    switch (phase) {
      case _TourPhase.intro:
        step = 0;
        text = AppStrings.ultraTourIntro;
        dim = false;
        advance = () => _enterTourPhase(_TourPhase.checkpoints);
      case _TourPhase.checkpoints:
        step = 1;
        text = AppStrings.ultraTourCheckpoints;
        anchors = const ['row-checkpoints'];
        advance = () {
          _tourFillLimits();
          _enterTourPhase(_TourPhase.limits);
        };
      case _TourPhase.limits:
        step = 2;
        text = AppStrings.ultraTourLimits;
        anchors = const ['row-limit'];
        advance = () {
          _tourFillDistances();
          _enterTourPhase(_TourPhase.distances);
        };
      case _TourPhase.distances:
        step = 3;
        text = AppStrings.ultraTourDistances;
        anchors = const ['row-distance'];
        advance = () => _enterTourPhase(_TourPhase.paces);
      case _TourPhase.paces:
        step = 4;
        text = AppStrings.ultraTourPaces;
        anchors = const ['row-segment-pace'];
        advance = () => _enterTourPhase(_TourPhase.gearGpx);
      case _TourPhase.gearGpx:
        step = 5;
        text = AppStrings.ultraTourGear;
        anchors = const ['gear'];
        advance = () => unawaited(_tourOpenGear(_TourPhase.menuGpx));
      case _TourPhase.menuGpx:
        step = 5;
        text = AppStrings.ultraTourGpxItem;
        anchors = const ['settings-import-gpx'];
      case _TourPhase.gpxBusy:
        step = 5;
        text = AppStrings.ultraTourGpxBusy;
        busy = true;
      case _TourPhase.elevation:
        step = 6;
        text = AppStrings.ultraTourElevation;
        anchors = const ['row-elevation', 'row-elevation-total'];
        advance = () => _enterTourPhase(_TourPhase.profileToggle);
      case _TourPhase.profileToggle:
        step = 7;
        text = AppStrings.ultraTourProfileToggle;
        anchors = const ['elevation-toggle'];
        advance = () => unawaited(_tourToggleProfile());
      case _TourPhase.profileStrip:
        step = 7;
        text = AppStrings.ultraTourProfileStrip;
        anchors = const ['elevation-strip-row'];
        advance = () => _enterTourPhase(_TourPhase.gearPlan);
      case _TourPhase.gearPlan:
        step = 8;
        text = AppStrings.ultraTourPlanGear;
        anchors = const ['gear'];
        advance = () => unawaited(_tourOpenGear(_TourPhase.menuPlan));
      case _TourPhase.menuPlan:
        step = 8;
        text = AppStrings.ultraTourPlanItem;
        anchors = const ['settings-recalculate-plan'];
      case _TourPhase.planDialog:
        step = 8;
        text = AppStrings.ultraTourPlanDialog;
        anchors = const ['plan-input-flat-pace'];
      case _TourPhase.planRows:
        step = 9;
        text = AppStrings.ultraTourPlanRows;
        anchors = const ['row-plan-time', 'row-plan-pace'];
        advance = () => _enterTourPhase(_TourPhase.planStart);
      case _TourPhase.planStart:
        step = 10;
        text = AppStrings.ultraTourPlanStart;
        anchors = const ['plan-start'];
        busy = true;
        unawaited(_tourApplyPlanStart());
      case _TourPhase.nutrition:
        step = 11;
        text = AppStrings.ultraTourNutrition;
        anchors = const ['row-water', 'row-food'];
        advance = () => _enterTourPhase(_TourPhase.gearSurface);
      case _TourPhase.gearSurface:
        step = 12;
        text = AppStrings.ultraTourSurfaceGear;
        anchors = const ['gear'];
        advance = () => unawaited(_tourOpenGear(_TourPhase.menuSurface));
      case _TourPhase.menuSurface:
        step = 12;
        text = AppStrings.ultraTourSurfaceItem;
        anchors = const ['settings-surface'];
      case _TourPhase.surfaceDialog:
        step = 12;
        text = AppStrings.ultraTourSurfaceDialog;
        anchors = const ['environment-surface-source-io-lulc-2021'];
      case _TourPhase.surfaceApplied:
        step = 12;
        text = AppStrings.ultraTourSurfaceApplied;
        anchors = const ['elevation-strip-row'];
        advance = () => _enterTourPhase(_TourPhase.gearWeather);
      case _TourPhase.gearWeather:
        step = 13;
        text = AppStrings.ultraTourWeatherGear;
        anchors = const ['gear'];
        advance = () => unawaited(_tourOpenGear(_TourPhase.menuWeather));
      case _TourPhase.menuWeather:
        step = 13;
        text = AppStrings.ultraTourWeatherItem;
        anchors = const ['settings-weather'];
      case _TourPhase.weatherDialog:
        step = 13;
        text = AppStrings.ultraTourWeatherDialog;
        anchors = const [
          'environment-weather-date',
          'environment-weather-time',
        ];
      case _TourPhase.planAdjusted:
        step = 14;
        text = AppStrings.ultraTourPlanAdjusted;
        anchors = const ['row-plan-time', 'row-plan-pace'];
        advance = () => _enterTourPhase(_TourPhase.profileOpen);
      case _TourPhase.profileOpen:
        step = 15;
        text = AppStrings.ultraTourProfileOpen;
        anchors = const ['elevation-strip-row'];
        advance = () => unawaited(_tourOpenProfile());
      case _TourPhase.profileLegend:
        step = 15;
        text = AppStrings.ultraTourProfileLegend;
        anchors = const ['elevation-chart-surface-legend'];
        // Рамка без затемнения: легенду покрытия нужно видеть целиком.
        dim = false;
      // Окно профиля само подписывает «Далее» на закрытие.
      case _TourPhase.gearMap:
        step = 16;
        text = AppStrings.ultraTourMapGear;
        anchors = const ['gear'];
        advance = () => unawaited(_tourOpenGear(_TourPhase.menuMap));
      case _TourPhase.menuMap:
        step = 16;
        text = AppStrings.ultraTourMapItem;
        anchors = const ['settings-map'];
      case _TourPhase.mapSave:
        step = 16;
        text = AppStrings.ultraTourMapSave;
        anchors = const ['track-map-save'];
      // Кнопку сохранения подписывает экран карты.
      case _TourPhase.mapSaved:
        step = 16;
        text = AppStrings.ultraTourMapSaved;
        anchors = const ['track-map-saved'];
      // Возврат на Ultra подписан в [_onTourMapSaved].
      case _TourPhase.finish:
        step = 17;
        text = AppStrings.ultraTourFinish;
        anchors = const ['row-checkpoints'];
        last = true;
        advance = _finishUltraTour;
    }

    _tourCheckpoints.putIfAbsent(
      step,
      () => _TourCheckpoint(
        phase: phase,
        table: _snapshotTable(),
        loadedTrack: _loadedTrack,
        loadedTrackKey: _loadedTrackKey,
        elevationRowOpen: _elevationRowOpen,
        environmentData: _environmentData,
        environmentReady: _environmentReady,
      ),
    );
    _tour.show(
      step: step,
      text: text,
      anchorIds: anchors,
      busy: busy,
      last: last,
      dim: dim,
      canBack: step > 0 && !last,
    );
    _tour.clearAdvance();
    if (advance != null) _tour.bindAdvance(advance);
    _tour.bindBack(_tourGoBack);
  }

  /// Карта сохранила район: подсвечиваем сообщение и ждём «Далее», чтобы
  /// закрыть карту.
  void _onTourMapSaved() {
    if (!mounted || !_tourRunning) return;
    _enterTourPhase(_TourPhase.mapSaved);
    _tour.bindAdvance(() {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
    });
  }
}
