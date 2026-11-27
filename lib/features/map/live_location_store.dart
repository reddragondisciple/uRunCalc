/// Состояние сервиса локации на карте.
///
/// Хранится по идентификатору трека: включён ли сервис и какой чекпойнт
/// выбран вручную. «Первого включения за день» больше нет: дата старта гонки
/// известна из плана/лимитов, поэтому состояние переживает полночь и
/// перезапуск, а цель в авто-режиме всегда считается от текущей позиции.
library;

import '../../core/persisted_json_store.dart';

class LiveLocationState {
  const LiveLocationState({this.enabled = false, this.manualMarkerKey});

  final bool enabled;

  /// Ключ вручную выбранного чекпойнта. `null` — авто-режим.
  final String? manualMarkerKey;

  LiveLocationState copyWith({
    bool? enabled,
    String? manualMarkerKey,
    bool clearManual = false,
  }) {
    return LiveLocationState(
      enabled: enabled ?? this.enabled,
      manualMarkerKey: clearManual
          ? null
          : (manualMarkerKey ?? this.manualMarkerKey),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    if (manualMarkerKey != null) 'manualMarkerKey': manualMarkerKey,
  };

  static LiveLocationState? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final enabled = raw['enabled'];
    final manual = raw['manualMarkerKey'];
    return LiveLocationState(
      enabled: enabled is bool && enabled,
      manualMarkerKey: manual is String && manual.isNotEmpty ? manual : null,
    );
  }
}

/// Читает и сохраняет [LiveLocationState] для каждого трека.
class LiveLocationStore {
  LiveLocationStore({PersistedJsonStore? store})
    : _store =
          store ?? PersistedJsonStore(storageKey: 'track_live_location_v1');

  final PersistedJsonStore _store;
  final Map<String, LiveLocationState> _states = {};
  bool _loaded = false;

  /// Загружает состояния один раз. Повреждённые данные игнорируются.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await _store.load();
    final tracks = raw?['tracks'];
    if (tracks is! Map) return;
    for (final entry in tracks.entries) {
      final key = entry.key;
      if (key is! String) continue;
      final state = LiveLocationState.tryFromJson(entry.value);
      if (state != null) _states[key] = state;
    }
  }

  LiveLocationState stateFor(String trackId) =>
      _states[trackId] ?? const LiveLocationState();

  void save(String trackId, LiveLocationState state) {
    _states[trackId] = state;
    _store.schedule(() {
      return {
        'tracks': {
          for (final entry in _states.entries) entry.key: entry.value.toJson(),
        },
      };
    });
  }

  Future<void> flush() => _store.flush();

  void dispose() => _store.dispose();
}
