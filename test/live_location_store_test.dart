import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/persisted_json_store.dart';
import 'package:ultra_run_calc/features/map/live_checkpoint.dart';
import 'package:ultra_run_calc/features/map/live_location_store.dart';

LiveLocationStore _store(String key) {
  return LiveLocationStore(
    store: PersistedJsonStore(
      storageKey: key,
      debounce: const Duration(milliseconds: 1),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('state for an unknown track is disabled and automatic', () async {
    final store = _store('live_state_test');
    await store.load();

    final state = store.stateFor('track');
    expect(state.enabled, isFalse);
    expect(state.manualMarkerKey, isNull);
  });

  test('saved state survives a reload', () async {
    final store = _store('live_state_test');
    await store.load();
    store.save(
      'track',
      const LiveLocationState(enabled: true, manualMarkerKey: 'checkpoint-3'),
    );
    await store.flush();

    final reloaded = _store('live_state_test');
    await reloaded.load();
    final state = reloaded.stateFor('track');
    expect(state.enabled, isTrue);
    expect(state.manualMarkerKey, 'checkpoint-3');
  });

  test('states are stored separately for each track', () async {
    final store = _store('live_state_test');
    await store.load();
    store.save('a', const LiveLocationState(enabled: true));
    store.save('b', const LiveLocationState(manualMarkerKey: 'finish'));
    await store.flush();

    final reloaded = _store('live_state_test');
    await reloaded.load();
    expect(reloaded.stateFor('a').enabled, isTrue);
    expect(reloaded.stateFor('a').manualMarkerKey, isNull);
    expect(reloaded.stateFor('b').enabled, isFalse);
    expect(reloaded.stateFor('b').manualMarkerKey, 'finish');
  });

  test('load ignores malformed tracks', () async {
    SharedPreferences.setMockInitialValues({
      'live_state_test': jsonEncode({
        'version': 1,
        'tracks': {
          'good': {'enabled': true, 'manualMarkerKey': 'cp'},
          'wrong-entry': 'text',
          'wrong-enabled': {'enabled': 'yes', 'manualMarkerKey': 3},
          'empty-manual': {'enabled': false, 'manualMarkerKey': ''},
        },
      }),
    });
    final store = _store('live_state_test');
    await store.load();

    expect(store.stateFor('good').enabled, isTrue);
    expect(store.stateFor('good').manualMarkerKey, 'cp');
    expect(store.stateFor('wrong-enabled').enabled, isFalse);
    expect(store.stateFor('wrong-enabled').manualMarkerKey, isNull);
    expect(store.stateFor('empty-manual').manualMarkerKey, isNull);
  });

  test('copyWith can explicitly clear the manual marker', () {
    const state = LiveLocationState(
      enabled: true,
      manualMarkerKey: 'checkpoint-1',
    );

    final kept = state.copyWith(enabled: false);
    expect(kept.enabled, isFalse);
    expect(kept.manualMarkerKey, 'checkpoint-1');

    final cleared = state.copyWith(clearManual: true);
    expect(cleared.manualMarkerKey, isNull);
  });

  test('tryFromJson rejects non-map values and keeps valid fields', () {
    expect(LiveLocationState.tryFromJson('text'), isNull);

    final state = LiveLocationState.tryFromJson({
      'enabled': true,
      'manualMarkerKey': 'cp',
    });
    expect(state?.enabled, isTrue);
    expect(state?.manualMarkerKey, 'cp');
    expect(state?.startAnchor, isNull);
    expect(state?.startZoneRadiusM, isNull);
  });

  test('якорь старта и радиус зоны переживают перезапуск', () async {
    final store = _store('live_state_test');
    await store.load();
    store.save(
      'track',
      LiveLocationState(
        enabled: true,
        startAnchor: LiveStartAnchor(
          time: DateTime(2026, 1, 1, 6, 5),
          point: const LatLng(55.75, 37.60),
        ),
        startZoneRadiusM: 300,
      ),
    );
    await store.flush();

    final reloaded = _store('live_state_test');
    await reloaded.load();
    final state = reloaded.stateFor('track');
    expect(state.enabled, isTrue);
    expect(state.startZoneRadiusM, 300);
    expect(state.startAnchor?.time, DateTime(2026, 1, 1, 6, 5));
    expect(state.startAnchor?.point.latitude, closeTo(55.75, 1e-9));
    expect(state.startAnchor?.point.longitude, closeTo(37.60, 1e-9));
  });

  test('повреждённые якорь и радиус игнорируются', () async {
    final state = LiveLocationState.tryFromJson({
      'enabled': true,
      'startAnchor': {'timeMs': 'нет', 'lat': 55.7, 'lon': 37.6},
      'startZoneRadiusM': 9000,
    });
    expect(state?.startAnchor, isNull);
    expect(state?.startZoneRadiusM, isNull);
  });

  test('copyWith очищает якорь и радиус старта', () {
    final state = LiveLocationState(
      enabled: true,
      startAnchor: LiveStartAnchor(
        time: DateTime(2026, 1, 1, 6),
        point: const LatLng(55.75, 37.60),
      ),
      startZoneRadiusM: 200,
    );

    final cleared = state.copyWith(clearAnchor: true, clearRadius: true);
    expect(cleared.startAnchor, isNull);
    expect(cleared.startZoneRadiusM, isNull);
  });
}
