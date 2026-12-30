/// Хранилища привязок и кэша результатов онлайн-таблиц.
///
/// Привязки лежат в `race_live_v1` (ключ — `мероприятие\u0001дистанция`, как
/// у таблиц Pace). Снимки завершённых гонок — в `race_live_cache_v1`, чтобы
/// повторно не скачивать уже полученный протокол.
library;

import '../../core/persisted_json_store.dart';
import 'race_live_models.dart';

class RaceLiveStore {
  RaceLiveStore({PersistedJsonStore? store})
    : _store =
          store ??
          PersistedJsonStore(
            storageKey: 'race_live_v1',
            debounce: const Duration(milliseconds: 300),
          );

  static const String keySeparator = '\u0001';

  final PersistedJsonStore _store;
  final Map<String, RaceLivePrefs> _entries = {};
  bool _loaded = false;

  static String prefsKey(String event, String distance) =>
      '$event$keySeparator$distance';

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _store.load();
    final entries = raw?['entries'];
    if (entries is! Map) return;
    for (final entry in entries.entries) {
      final key = entry.key;
      if (key is! String || key.isEmpty) continue;
      _entries[key] = RaceLivePrefs.tryFromJson(entry.value);
    }
  }

  RaceLivePrefs prefsFor(String event, String distance) =>
      _entries[prefsKey(event, distance)] ?? const RaceLivePrefs();

  void save(String event, String distance, RaceLivePrefs prefs) {
    final key = prefsKey(event, distance);
    if (prefs.link == null &&
        (prefs.bib == null || prefs.bib!.trim().isEmpty) &&
        prefs.friends.isEmpty) {
      _entries.remove(key);
    } else {
      _entries[key] = prefs;
    }
    _store.schedule(() {
      return {
        'entries': {
          for (final entry in _entries.entries) entry.key: entry.value.toJson(),
        },
      };
    });
  }

  Future<void> flush() => _store.flush();

  void dispose() => _store.dispose();
}

/// Кэш снимков завершённых гонок по источнику, событию и дистанции.
class RaceLiveCacheStore {
  RaceLiveCacheStore({PersistedJsonStore? store})
    : _store =
          store ??
          PersistedJsonStore(
            storageKey: 'race_live_cache_v1',
            debounce: const Duration(milliseconds: 300),
          );

  final PersistedJsonStore _store;
  final Map<String, RaceLiveCachedResult> _entries = {};
  bool _loaded = false;

  static String cacheKey(RaceLiveLink link) =>
      '${link.provider.name}:${link.eventId}:${link.contestId}';

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _store.load();
    final entries = raw?['entries'];
    if (entries is! Map) return;
    for (final entry in entries.entries) {
      final key = entry.key;
      if (key is! String || key.isEmpty) continue;
      final parsed = RaceLiveCachedResult.tryFromJson(entry.value);
      if (parsed != null) _entries[key] = parsed;
    }
  }

  RaceLiveCachedResult? cachedFor(RaceLiveLink link) {
    final value = _entries[cacheKey(link)];
    if (value == null) return null;
    if (value.link.provider != link.provider ||
        value.link.eventId != link.eventId ||
        value.link.contestId != link.contestId) {
      return null;
    }
    return value;
  }

  void save(RaceLiveLink link, RaceLiveCachedResult result) {
    _entries[cacheKey(link)] = result;
    _store.schedule(() {
      return {
        'entries': {
          for (final entry in _entries.entries) entry.key: entry.value.toJson(),
        },
      };
    });
  }

  Future<void> flush() => _store.flush();

  void dispose() => _store.dispose();
}
