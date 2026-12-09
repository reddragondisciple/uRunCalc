import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/persisted_json_store.dart';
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
  });
}
