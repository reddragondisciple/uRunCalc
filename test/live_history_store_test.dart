import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/features/map/live_checkpoint.dart';
import 'package:ultra_run_calc/features/map/live_history_store.dart';

LivePosition _sample(int minute, {double lat = 55.75, double? accuracy}) {
  return LivePosition(
    point: LatLng(lat, 37.60),
    time: DateTime(2026, 1, 1, 8, minute),
    accuracyM: accuracy,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('история переживает перезапуск и сохраняет поля точки', () async {
    final store = LiveHistoryStore();
    await store.load();
    store.save('track-1', [
      _sample(0, accuracy: 8),
      LivePosition(
        point: const LatLng(55.76, 37.61),
        time: DateTime(2026, 1, 1, 8, 1),
        speedMps: 3,
      ),
    ]);
    await store.flush();
    store.dispose();

    final reopened = LiveHistoryStore();
    await reopened.load();
    final history = reopened.historyFor('track-1');

    expect(history, hasLength(2));
    expect(history.first.time, DateTime(2026, 1, 1, 8));
    expect(history.first.accuracyM, 8);
    expect(history.first.speedMps, isNull);
    expect(history.last.speedMps, 3);
    expect(history.last.accuracyM, isNull);
    expect(history.last.point.latitude, closeTo(55.76, 1e-9));
    reopened.dispose();
  });

  test('старые точки обрезаются до лимита хранилища', () async {
    final store = LiveHistoryStore();
    await store.load();
    store.save('track-1', [
      for (var index = 0; index < LiveHistoryStore.maxSamples + 20; index++)
        _sample(index),
    ]);

    final history = store.historyFor('track-1');
    expect(history, hasLength(LiveHistoryStore.maxSamples));
    expect(history.first.time, DateTime(2026, 1, 1, 8, 20));
    store.dispose();
  });

  test('история старого трека вытесняется при переполнении', () async {
    final store = LiveHistoryStore();
    await store.load();
    for (var index = 0; index < LiveHistoryStore.maxTracks + 1; index++) {
      store.save('track-$index', [_sample(index)]);
      // Разные отметки времени, иначе порядок вытеснения не определён.
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }

    expect(store.historyFor('track-0'), isEmpty);
    expect(store.historyFor('track-1'), hasLength(1));
    store.dispose();
  });

  test('clear удаляет историю трека', () async {
    final store = LiveHistoryStore();
    await store.load();
    store.save('track-1', [_sample(0)]);
    store.clear('track-1');
    await store.flush();
    store.dispose();

    final reopened = LiveHistoryStore();
    await reopened.load();
    expect(reopened.historyFor('track-1'), isEmpty);
    reopened.dispose();
  });

  test('повреждённые записи пропускаются', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'track_live_history_v1': jsonEncode({
        'version': 1,
        'tracks': {
          'bad': {
            'samples': [
              ['нет', 1, 2],
              [1704067200000, 55.7],
            ],
          },
          'good': {
            'savedAtMs': 1,
            'samples': [
              [1704067200000, 55.7, 37.6, 4],
            ],
          },
        },
      }),
    });

    final store = LiveHistoryStore();
    await store.load();
    expect(store.historyFor('bad'), isEmpty);
    final good = store.historyFor('good');
    expect(good, hasLength(1));
    expect(good.single.accuracyM, 4);
    store.dispose();
  });
}
