part of 'pace_view.dart';

extension _PaceEnvironmentPart on _PaceViewState {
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
    // Смена дистанции, трека или настроек делает прежний расчёт ненужным:
    // прерываем его запросы, а не ждём ответа впустую.
    _environmentRequest++;
    _environmentService.cancelPending();
    if (!_environment.anyEnabled) return;
    unawaited(_restoreEnvironmentOrRefresh());
  }

  /// Определяет пояс старта один раз на координаты и дату.
  ///
  /// Результат сохраняется в настройках дистанции: при следующем расчёте
  /// запроса за поясом уже нет. 90% сценариев — это Open-Meteo, который
  /// отдаёт пояс вместе с прогнозом; остальные источники получают уже
  /// сохранённое смещение.
  Future<void> _ensureStartOffset({bool retry = false}) async {
    // Тур работает на сохранённых данных и не должен ходить в сеть.
    if (UltraTourController.instance.active) return;
    final parsed = _loadedTrack;
    final settings = _environment;
    if (!settings.weatherEnabled || settings.startUtc == null) return;
    if (parsed == null) return;
    final point = weatherPointAtDistance(parsed, 0);
    if (point == null) return;

    final wall =
        settings.startWallLocal ??
        raceLocalFromUtc(settings.startUtc!, settings.startOffsetMinutes);
    final pointKey = _startPointKey(point);
    final key = _startOffsetKey(point, wall);

    // Пояс уже известен для этой точки: смещение на дату считаем сами, без
    // сети. Так смена даты/времени не повторяет запрос к Open-Meteo.
    final zoneId = settings.startZoneId;
    if (zoneId != null &&
        (settings.startZonePointKey == null ||
            settings.startZonePointKey == pointKey)) {
      final zoneUtc = raceUtcFromWallAtZone(wall, zoneId);
      if (zoneUtc != null) {
        final offset =
            zoneOffsetMinutesAt(wall, zoneId) ?? settings.startOffsetMinutes;
        if (settings.startOffsetKey != key ||
            settings.startOffsetMinutes != offset ||
            settings.startZonePointKey != pointKey) {
          _update(() {
            _environment = settings.copyWith(
              startUtc: zoneUtc,
              startWallMs: wallClockMs(wall),
              startOffsetMinutes: offset,
              startZoneId: zoneId,
              startZonePointKey: pointKey,
              startOffsetKey: key,
            );
            _environmentReady = false;
          });
        }
        return;
      }
    }

    if (settings.startOffsetMinutes != null && settings.startOffsetKey == key) {
      return;
    }
    if (!retry && _startOffsetFailedKey == key) return;
    if (_startOffsetResolving) return;
    _startOffsetResolving = true;
    try {
      final info = await _environmentService.resolveStartTimeZone(
        lat: point.lat,
        lon: point.lon,
        localDate: wall,
      );
      if (!mounted || info == null) {
        if (mounted && info == null) _startOffsetFailedKey = key;
        return;
      }
      final current = _environment;
      final track = _loadedTrack;
      final currentPoint = track == null
          ? null
          : weatherPointAtDistance(track, 0);
      if (currentPoint == null) return;
      final currentWall = current.startWallLocal ?? wall;
      if (_startOffsetKey(currentPoint, currentWall) != key) return;

      // Open-Meteo отдаёт utc_offset_seconds на момент запроса, поэтому для
      // даты гонки смещение считаем по IANA-имени пояса.
      final zoneUtc = raceUtcFromWallAtZone(currentWall, info.zoneId);
      final offset =
          zoneOffsetMinutesAt(currentWall, info.zoneId) ?? info.offsetMinutes;
      final utc = zoneUtc ?? raceUtcFromLocal(currentWall, offset);
      _startOffsetFailedKey = null;
      _update(() {
        _environment = current.copyWith(
          startUtc: utc,
          startWallMs: wallClockMs(currentWall),
          startOffsetMinutes: offset,
          startZoneId: info.zoneId,
          startZonePointKey: _startPointKey(currentPoint),
          startOffsetKey: key,
        );
        _environmentReady = false;
      });
    } catch (error) {
      debugPrint('uRunCalc: пояс старта не определён: $error');
      if (mounted) _startOffsetFailedKey = key;
    } finally {
      _startOffsetResolving = false;
    }
  }

  String _startPointKey(WeatherSamplePoint point) =>
      '${point.lat.toStringAsFixed(4)},${point.lon.toStringAsFixed(4)}';

  String _startOffsetKey(WeatherSamplePoint point, DateTime wall) {
    final month = wall.month.toString().padLeft(2, '0');
    final day = wall.day.toString().padLeft(2, '0');
    final hour = wall.hour.toString().padLeft(2, '0');
    final minute = wall.minute.toString().padLeft(2, '0');
    return '${_startPointKey(point)}|'
        '${wall.year}-$month-$day $hour:$minute';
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
    await _ensureStartOffset(retry: force);
    if (!mounted) return;
    if (force) {
      await _refreshEnvironment();
      return;
    }
    if (_environmentReady) return;
    final key = _environmentCacheKey();
    final cached = await _environmentCache.read(key);
    if (!mounted ||
        key != _environmentCacheKey() ||
        cached?.settings.sameCalculationInputs(_environment) != true) {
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
    await _ensureStartOffset();
    if (!mounted) return;
    final request = ++_environmentRequest;
    _environmentService.cancelPending();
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
    final wall = _environment.startWallLocal;
    if (wall != null) return wall;
    final saved = _environment.startUtc == null
        ? null
        : raceLocalFromUtc(
            _environment.startUtc!,
            _environment.startOffsetMinutes,
          );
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
    final utc = DateTime.fromMillisecondsSinceEpoch(
      (first * 1000).round(),
      isUtc: true,
    );
    return raceLocalFromUtc(
      utc,
      _environment.startOffsetMinutes,
      zoneId: _environment.startZoneId,
    );
  }

  /// Дата по умолчанию, если старт ещё не задан: завтрашняя.
  ///
  /// Явно сохранённую дату, даже прошедшую, не заменяем: пользователь мог
  /// открыть историческую гонку или проверять погоду за прошлый год.
  DateTime _weatherDefaultDate() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1);
  }

  /// Подпись пояса старта в диалоге погоды.
  String _startZoneLabel() {
    final offset = _environment.startOffsetMinutes;
    if (offset == null) return AppStrings.environmentStartZoneAuto;
    final zone = _environment.startZoneId;
    final formatted = formatUtcOffset(offset);
    return zone == null ? formatted : '$zone · $formatted';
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
}
