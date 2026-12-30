import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/persisted_json_store.dart';
import 'package:ultra_run_calc/features/race_live/race_live_models.dart';
import 'package:ultra_run_calc/features/race_live/race_live_store.dart';

RaceLiveStore _store(String key) {
  return RaceLiveStore(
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

  test('saves link and bib per event and distance', () async {
    final store = _store('race_live_test');
    await store.load();
    const link = RaceLiveLink(
      eventId: 432812,
      contestId: 4,
      contestName: 'К40',
    );
    store.save(
      'Mad Fox Ultra',
      'K40',
      const RaceLivePrefs(link: link, bib: '249', friends: ['103', '128']),
    );
    store.save('GRUT', 'T100', const RaceLivePrefs(bib: '12'));
    store.save('GRUT', 'T80', const RaceLivePrefs(friends: ['7']));
    await store.flush();

    final reloaded = _store('race_live_test');
    await reloaded.load();
    final saved = reloaded.prefsFor('Mad Fox Ultra', 'K40');
    expect(saved.link, link);
    expect(saved.bib, '249');
    expect(saved.friends, ['103', '128']);
    final other = reloaded.prefsFor('GRUT', 'T100');
    expect(other.link, isNull);
    expect(other.bib, '12');
    expect(other.friends, isEmpty);
    expect(reloaded.prefsFor('GRUT', 'T80').friends, ['7']);
    expect(reloaded.prefsFor('Mad Fox Ultra', 'K70').link, isNull);
  });

  test('cache store saves and restores finished result entries', () async {
    final savedAt = DateTime(2026, 1, 2, 12, 34, 56);
    const link = RaceLiveLink(
      eventId: 1654,
      contestId: 1,
      contestName: 'Boss · 34.9 км',
      provider: RaceLiveProvider.myrace,
    );
    const entry = RaceLiveEntry(
      bib: '101',
      bib1: '0101',
      placeRaw: '1',
      place: 1,
      splitLabel: 'Finish',
      chipSeconds: 7199,
      gunSeconds: 7200,
      paceSecondsPerKm: 206,
      genderRankRaw: '1',
      genderPlace: 1,
      categoryRaw: 'M40 - 1',
      categoryPlace: 1,
      categoryName: 'M40',
      checkpointNumber: 3,
      checkpointKm: 34.9,
      isFinish: true,
    );
    final store = RaceLiveCacheStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_cache_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    await store.load();
    expect(store.cachedFor(link), isNull);
    store.save(
      link,
      RaceLiveCachedResult(
        link: link,
        entries: const [entry],
        savedAt: savedAt,
        eventOver: true,
        liveUpdateIntervalSeconds: 10,
      ),
    );
    await store.flush();

    final reloaded = RaceLiveCacheStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_cache_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    await reloaded.load();
    final cached = reloaded.cachedFor(link);
    expect(cached, isNotNull);
    expect(cached!.eventOver, isTrue);
    expect(cached.savedAt, savedAt);
    expect(cached.liveUpdateIntervalSeconds, 10);
    final restored = cached.entries.single;
    expect(restored.bib, '101');
    expect(restored.bib1, '0101');
    expect(restored.placeRaw, '1');
    expect(restored.place, 1);
    expect(restored.splitLabel, 'Finish');
    expect(restored.chipSeconds, 7199);
    expect(restored.gunSeconds, 7200);
    expect(restored.paceSecondsPerKm, 206);
    expect(restored.genderRankRaw, '1');
    expect(restored.genderPlace, 1);
    expect(restored.categoryRaw, 'M40 - 1');
    expect(restored.categoryPlace, 1);
    expect(restored.categoryName, 'M40');
    expect(restored.checkpointNumber, 3);
    expect(restored.checkpointKm, 34.9);
    expect(restored.isFinish, isTrue);

    const otherLink = RaceLiveLink(
      eventId: 1654,
      contestId: 2,
      contestName: 'Medium',
      provider: RaceLiveProvider.myrace,
    );
    expect(reloaded.cachedFor(otherLink), isNull);
  });

  test('cache store ignores malformed records', () async {
    SharedPreferences.setMockInitialValues({
      'race_live_cache_test': jsonEncode({
        'version': 1,
        'entries': {
          'bad': 'text',
          'no-date': {
            'link': {
              'provider': 'myrace',
              'eventId': 1,
              'contestId': 1,
              'contestName': 'A',
            },
            'eventOver': true,
            'entries': <Object>[],
          },
        },
      }),
    });
    final store = RaceLiveCacheStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_cache_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    await store.load();
    const link = RaceLiveLink(
      eventId: 1,
      contestId: 1,
      contestName: 'A',
      provider: RaceLiveProvider.myrace,
    );
    expect(store.cachedFor(link), isNull);
  });

  test('ignores malformed entries and removes empty prefs', () async {
    SharedPreferences.setMockInitialValues({
      'race_live_test': jsonEncode({
        'version': 1,
        'entries': {
          'good\u0001K40': {
            'link': {'eventId': 432812, 'contestId': 4, 'contestName': 'К40'},
            'bib': '249',
            'friends': ['103', '0103', '128'],
          },
          'bad\u0001K70': 'text',
          'bad-link\u0001K70': {
            'link': {'eventId': 'x', 'contestId': 3, 'contestName': 'K70'},
          },
        },
      }),
    });
    final store = _store('race_live_test');
    await store.load();
    expect(store.prefsFor('good', 'K40').link?.contestId, 4);
    expect(store.prefsFor('good', 'K40').friends, ['103', '128']);
    expect(store.prefsFor('bad', 'K70').link, isNull);
    expect(store.prefsFor('bad-link', 'K70').link, isNull);

    store.save('good', 'K40', const RaceLivePrefs());
    await store.flush();
    final reloaded = _store('race_live_test');
    await reloaded.load();
    expect(reloaded.prefsFor('good', 'K40').link, isNull);
    expect(reloaded.prefsFor('good', 'K40').bib, isNull);
  });
}
