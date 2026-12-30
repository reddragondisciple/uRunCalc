/// Состояние и опрос RaceResult: по кнопке или в режиме Live.
///
/// Контроллер не знает о виджетах: диалог и экран результатов слушают
/// [ChangeNotifier] и вызывают [initialize], [connect], [refresh], [setLive].
/// Таймер Live живёт, пока открыт экран/диалог и приложение активно.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/app_strings.dart';
import 'race_live_board.dart';
import 'race_live_match.dart';
import 'race_live_models.dart';
import 'myrace_client.dart';
import 'otime_client.dart';
import 'race_live_store.dart';
import 'race_result_client.dart';

enum RaceLiveConnectOutcome { none, linked, chooseContest, error }

class RaceLiveController extends ChangeNotifier {
  /// Интервал автоматического обновления в режиме Live — раз в минуту.
  static const Duration liveRefreshInterval = Duration(minutes: 1);

  RaceLiveController({
    required this.eventName,
    required this.distanceName,
    RaceResultClient? client,
    MyRaceClient? myRaceClient,
    OtimeClient? otimeClient,
    RaceLiveStore? store,
    RaceLiveCacheStore? cacheStore,
    DateTime Function()? now,
    this.finishDistanceKm,
  }) : _client = client ?? RaceResultClient(),
       _ownsClient = client == null,
       _myRaceClient = myRaceClient ?? MyRaceClient(),
       _ownsMyRaceClient = myRaceClient == null,
       _otimeClient = otimeClient ?? OtimeClient(),
       _ownsOtimeClient = otimeClient == null,
       _store = store ?? RaceLiveStore(),
       _ownsStore = store == null,
       _cacheStore = cacheStore ?? RaceLiveCacheStore(),
       _ownsCacheStore = cacheStore == null,
       _now = now ?? DateTime.now;

  final String eventName;
  final String distanceName;
  final double? finishDistanceKm;
  final RaceResultClient _client;
  final bool _ownsClient;
  final MyRaceClient _myRaceClient;
  final bool _ownsMyRaceClient;
  final OtimeClient _otimeClient;
  final bool _ownsOtimeClient;
  final RaceLiveStore _store;
  final bool _ownsStore;
  final RaceLiveCacheStore _cacheStore;
  final bool _ownsCacheStore;
  final DateTime Function() _now;

  bool _initialized = false;
  bool _connecting = false;
  bool _loading = false;
  bool _live = false;
  bool _paused = false;
  bool _disposed = false;
  String? _error;
  RaceLiveLink? _link;
  String _bib = '';
  List<String> _friends = const <String>[];
  List<RaceLiveEntry>? _lastEntries;
  RaceLiveBoard? _board;
  DateTime? _updatedAt;
  bool _eventOver = false;
  int? _serverIntervalSeconds;
  int _requestGeneration = 0;
  Timer? _timer;
  RaceLiveEventConfig? _config;
  RaceLiveEventConfig? _pendingConfig;
  RaceLiveDistanceMatch? _pendingMatch;

  bool get initialized => _initialized;
  bool get connecting => _connecting;
  bool get loading => _loading;
  bool get live => _live;
  bool get paused => _paused;
  String? get error => _error;
  RaceLiveLink? get link => _link;
  String get bib => _bib;
  List<String> get friends => _friends;
  RaceLiveBoard? get board => _board;
  DateTime? get updatedAt => _updatedAt;
  bool get eventOver => _eventOver;
  int? get serverIntervalSeconds => _serverIntervalSeconds;
  RaceLiveEventConfig? get pendingConfig => _pendingConfig;
  RaceLiveDistanceMatch? get pendingMatch => _pendingMatch;
  bool get needsContestChoice => _pendingConfig != null;
  bool get supportsLive => _link?.provider == RaceLiveProvider.raceresult;

  List<RaceResultContest> get contestChoices =>
      (_pendingConfig ?? _config)?.contestList ?? const [];

  /// Загружает сохранённую привязку и последний номер для дистанции.
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    await _store.load();
    await _cacheStore.load();
    if (_disposed) return;
    final prefs = _store.prefsFor(eventName, distanceName);
    _link = prefs.link;
    _bib = prefs.bib ?? '';
    _friends = List<String>.of(prefs.friends);
    notifyListeners();
  }

  /// Запоминает введённый номер. Сеть не вызывается до «Показать»/Live.
  void updateBib(String value) {
    final next = value.trim();
    if (_bib == next) return;
    _bib = next;
    _persist();
  }

  /// Обновляет список друзей из строки ввода (запятая/пробел/точка с запятой).
  void updateFriendsFromText(String raw) {
    final next = parseRaceLiveFriendBibs(raw);
    if (listEquals(_friends, next)) return;
    _friends = List<String>.unmodifiable(next);
    _persist();
    if (!_loading) _rebuildBoardFromCache();
    notifyListeners();
  }

  /// Удаляет друга из выбранного списка и сразу перестраивает таблицу.
  void removeFriend(String bib) {
    final key = normalizeRaceBib(bib);
    if (key.isEmpty) return;
    final next = _friends
        .where((friend) => normalizeRaceBib(friend) != key)
        .toList(growable: false);
    if (next.length == _friends.length) return;
    _friends = List<String>.unmodifiable(next);
    _persist();
    if (!_loading) _rebuildBoardFromCache();
    notifyListeners();
  }

  /// Подключает событие по ссылке или ID и подбирает дистанцию.
  Future<RaceLiveConnectOutcome> connect(String input) async {
    if (_connecting || _disposed) return RaceLiveConnectOutcome.none;
    final otimeId = parseOtimeEventId(input);
    final myRaceId = otimeId == null ? parseMyRaceEventId(input) : null;
    final raceResultId = otimeId == null && myRaceId == null
        ? parseRaceResultEventId(input)
        : null;
    if (otimeId == null && myRaceId == null && raceResultId == null) {
      _error = AppStrings.raceLiveInvalidEvent;
      notifyListeners();
      return RaceLiveConnectOutcome.error;
    }
    _connecting = true;
    _error = null;
    _pendingConfig = null;
    _pendingMatch = null;
    notifyListeners();
    try {
      final RaceLiveEventConfig config;
      if (otimeId != null) {
        config = await _fetchConfig(RaceLiveProvider.otime, otimeId);
      } else if (myRaceId != null) {
        config = await _fetchConfig(RaceLiveProvider.myrace, myRaceId);
      } else {
        config = await _fetchConfig(RaceLiveProvider.raceresult, raceResultId!);
      }
      if (_disposed) return RaceLiveConnectOutcome.none;
      final match = matchRaceLiveDistance(
        distanceName: distanceName,
        contests: config.contests,
      );
      if (match.autoContestId != null) {
        _applyLink(
          config,
          RaceLiveLink(
            eventId: config.eventId,
            contestId: match.autoContestId!,
            contestName: config.contests[match.autoContestId!]!,
            provider: config.provider,
          ),
        );
        _connecting = false;
        notifyListeners();
        return RaceLiveConnectOutcome.linked;
      }
      _pendingConfig = config;
      _pendingMatch = match;
      _connecting = false;
      notifyListeners();
      return RaceLiveConnectOutcome.chooseContest;
    } on RaceLiveException catch (error) {
      if (_disposed) return RaceLiveConnectOutcome.none;
      _connecting = false;
      _error = _errorText(error);
      notifyListeners();
      return RaceLiveConnectOutcome.error;
    } catch (_) {
      if (_disposed) return RaceLiveConnectOutcome.none;
      _connecting = false;
      _error = AppStrings.raceLiveErrorNetwork;
      notifyListeners();
      return RaceLiveConnectOutcome.error;
    }
  }

  Future<RaceLiveEventConfig> _fetchConfig(
    RaceLiveProvider provider,
    int eventId,
  ) async {
    switch (provider) {
      case RaceLiveProvider.raceresult:
        return _client.fetchConfig(eventId);
      case RaceLiveProvider.myrace:
        return _myRaceClient.fetchConfig(eventId);
      case RaceLiveProvider.otime:
        final config = await _otimeClient.fetchConfig(eventId);
        final embedded = config.embeddedRaceResultEventId;
        if (embedded != null) {
          return _client.fetchConfig(embedded);
        }
        return config;
    }
  }

  /// Сохраняет ручной выбор дистанции после `connect`.
  void selectContest(int contestId) {
    final config = _pendingConfig ?? _config;
    if (config == null) return;
    final name = config.contests[contestId];
    if (name == null) return;
    _applyLink(
      config,
      RaceLiveLink(
        eventId: config.eventId,
        contestId: contestId,
        contestName: name,
        provider: config.provider,
      ),
    );
    _pendingConfig = null;
    _pendingMatch = null;
    _error = null;
    notifyListeners();
  }

  void cancelContestChoice() {
    _pendingConfig = null;
    _pendingMatch = null;
    notifyListeners();
  }

  void _applyLink(RaceLiveEventConfig config, RaceLiveLink link) {
    _stopTimer();
    _requestGeneration++;
    _loading = false;
    _live = false;
    _config = config;
    _link = link;
    _lastEntries = null;
    _board = null;
    _updatedAt = null;
    _eventOver = false;
    _serverIntervalSeconds = null;
    _error = null;
    _persist();
  }

  /// Один запрос результатов. В режиме Live после него планируется следующий.
  ///
  /// Для завершённой гонки сначала берётся сохранённый снимок из
  /// [RaceLiveCacheStore] — без сетевого запроса. [force] заставляет
  /// перечитать данные из сети (кнопка обновления на экране результатов).
  Future<void> refresh({bool force = false}) async {
    if (_loading || _connecting || _disposed) return;
    final link = _link;
    if (link == null) {
      _setError(AppStrings.raceLiveNotConfigured);
      return;
    }
    final bib = _bib.trim();
    if (bib.isEmpty) {
      _setError(AppStrings.raceLiveNoBib);
      return;
    }

    _loading = true;
    _error = null;
    final generation = ++_requestGeneration;
    notifyListeners();

    try {
      if (!force) {
        final cached = _cacheStore.cachedFor(link);
        if (cached != null && cached.eventOver) {
          if (_disposed || generation != _requestGeneration) return;
          _applyResult(
            entries: cached.entries,
            eventOver: true,
            updatedAt: cached.savedAt,
            liveUpdateIntervalSeconds: cached.liveUpdateIntervalSeconds,
          );
          return;
        }
      }
      var config = _config;
      if (config == null ||
          config.eventId != link.eventId ||
          config.provider != link.provider ||
          link.provider != RaceLiveProvider.raceresult) {
        config = await _fetchConfig(link.provider, link.eventId);
        if (_disposed || generation != _requestGeneration) return;
        _config = config;
      }
      if (!config.contests.containsKey(link.contestId)) {
        throw const RaceLiveException(
          RaceLiveErrorKind.format,
          detail: 'contest not found',
        );
      }

      RaceResultListResult result;
      try {
        if (config is RaceResultConfig) {
          result = await _client.fetchList(
            config: config,
            contestId: link.contestId,
          );
        } else if (config is MyRaceConfig) {
          result = await _myRaceClient.fetchList(
            config: config,
            contestId: link.contestId,
          );
        } else if (config is OtimeConfig) {
          result = await _otimeClient.fetchList(
            config: config,
            contestId: link.contestId,
          );
        } else {
          throw const RaceLiveException(
            RaceLiveErrorKind.format,
            detail: 'unknown provider',
          );
        }
      } on RaceLiveException catch (error) {
        // Ключ или список RaceResult могли устареть — перечитаем config.
        if (config is RaceResultConfig &&
            error.kind == RaceLiveErrorKind.http) {
          _config = null;
        }
        rethrow;
      }
      if (_disposed || generation != _requestGeneration) return;

      final updatedAt = _now();
      final eventOver = config.eventOver;
      final interval = result.liveUpdateIntervalSeconds;
      if (eventOver && result.entries.isNotEmpty) {
        _cacheStore.save(
          link,
          RaceLiveCachedResult(
            link: link,
            entries: List<RaceLiveEntry>.unmodifiable(result.entries),
            savedAt: updatedAt,
            eventOver: true,
            liveUpdateIntervalSeconds: interval,
          ),
        );
        await _cacheStore.flush();
        if (_disposed || generation != _requestGeneration) return;
      }
      _applyResult(
        entries: result.entries,
        eventOver: eventOver,
        updatedAt: updatedAt,
        liveUpdateIntervalSeconds: interval,
      );
    } on RaceLiveException catch (error) {
      if (_disposed || generation != _requestGeneration) return;
      _loading = false;
      _error = _errorText(error);
      notifyListeners();
      if (_live) _scheduleRetry();
    } catch (_) {
      if (_disposed || generation != _requestGeneration) return;
      _loading = false;
      _error = AppStrings.raceLiveErrorNetwork;
      notifyListeners();
      if (_live) _scheduleRetry();
    }
  }

  void _applyResult({
    required List<RaceLiveEntry> entries,
    required bool eventOver,
    required DateTime updatedAt,
    required int? liveUpdateIntervalSeconds,
  }) {
    _lastEntries = entries;
    final board = _buildBoard(entries, _bib.trim());
    _loading = false;
    _updatedAt = updatedAt;
    _eventOver = eventOver;
    _serverIntervalSeconds = liveUpdateIntervalSeconds;
    if (board == null) {
      _board = null;
      _error = AppStrings.raceLiveNotFound;
      notifyListeners();
      if (_live && !_eventOver) {
        _scheduleNext();
      } else if (_live && _eventOver) {
        _live = false;
        _stopTimer();
        notifyListeners();
      }
      return;
    }
    _board = board;
    _error = null;
    notifyListeners();
    if (_eventOver) {
      if (_live) {
        _live = false;
        _stopTimer();
        notifyListeners();
      }
    } else if (_live) {
      _scheduleNext();
    }
  }

  /// Включает или выключает автоматическое обновление.
  void setLive(bool enabled) {
    if (_live == enabled) return;
    if (!enabled) {
      _live = false;
      _stopTimer();
      notifyListeners();
      return;
    }
    if (_link == null) {
      _setError(AppStrings.raceLiveNotConfigured);
      return;
    }
    if (!supportsLive) return;
    _live = true;
    _paused = false;
    notifyListeners();
    unawaited(refresh());
  }

  /// Останавливает таймер, когда приложение уходит в фон.
  void pause() {
    if (_paused) return;
    _paused = true;
    _stopTimer();
  }

  /// Возвращает Live-опрос после выхода приложения на передний план.
  void resume() {
    if (!_paused) return;
    _paused = false;
    if (_live && !_eventOver && !_loading && !_connecting) {
      unawaited(refresh());
    }
  }

  void _setError(String message) {
    _loading = false;
    _error = message;
    if (!_disposed) notifyListeners();
  }

  void _scheduleNext() {
    _stopTimer();
    if (!_live || _paused || _disposed || _eventOver) return;
    _timer = Timer(liveRefreshInterval, () {
      _timer = null;
      if (!_live || _paused || _disposed) return;
      unawaited(refresh());
    });
  }

  void _scheduleRetry() {
    _stopTimer();
    if (!_live || _paused || _disposed) return;
    _timer = Timer(liveRefreshInterval, () {
      _timer = null;
      if (!_live || _paused || _disposed) return;
      unawaited(refresh());
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  String _errorText(RaceLiveException error) {
    return switch (error.kind) {
      RaceLiveErrorKind.network => AppStrings.raceLiveErrorNetwork,
      RaceLiveErrorKind.timeout => AppStrings.raceLiveErrorTimeout,
      RaceLiveErrorKind.http => AppStrings.raceLiveErrorHttpStatus(
        error.statusCode,
      ),
      RaceLiveErrorKind.format => AppStrings.raceLiveErrorFormat,
      RaceLiveErrorKind.noLiveList => AppStrings.raceLiveErrorNoLiveList,
    };
  }

  double? get _resolvedFinishKm =>
      finishDistanceKm ??
      extractRaceLiveDistanceKm(normalizeRaceLiveText(distanceName));

  RaceLiveBoard? _buildBoard(List<RaceLiveEntry> entries, String bib) {
    return buildRaceLiveBoard(
      entries: entries,
      bib: bib,
      friends: _friends,
      finishDistanceKm: _resolvedFinishKm,
    );
  }

  void _rebuildBoardFromCache() {
    final entries = _lastEntries;
    if (entries == null || _link == null) return;
    final bib = _bib.trim();
    if (bib.isEmpty) return;
    final board = _buildBoard(entries, bib);
    _board = board;
    _error = board == null ? AppStrings.raceLiveNotFound : null;
  }

  void _persist() {
    _store.save(
      eventName,
      distanceName,
      RaceLivePrefs(
        link: _link,
        bib: _bib.trim().isEmpty ? null : _bib,
        friends: _friends,
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _requestGeneration++;
    _stopTimer();
    if (_ownsStore) _store.dispose();
    if (_ownsCacheStore) _cacheStore.dispose();
    if (_ownsClient) _client.close();
    if (_ownsMyRaceClient) _myRaceClient.close();
    if (_ownsOtimeClient) _otimeClient.close();
    super.dispose();
  }
}
