import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/core/persisted_json_store.dart';
import 'package:ultra_run_calc/features/race_live/race_live_controller.dart';
import 'package:ultra_run_calc/features/race_live/race_live_models.dart';
import 'package:ultra_run_calc/features/race_live/race_live_store.dart';
import 'package:ultra_run_calc/features/race_live/race_result_client.dart';

Map<String, dynamic> _fixture(String name) {
  return jsonDecode(File('test/fixtures/$name').readAsStringSync())
      as Map<String, dynamic>;
}

http.Response _jsonResponse(Object body, {int status = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

RaceLiveStore _store() {
  return RaceLiveStore(
    store: PersistedJsonStore(
      storageKey: 'race_live_controller_test',
      debounce: const Duration(milliseconds: 1),
    ),
  );
}

RaceLiveCacheStore _cacheStore() {
  return RaceLiveCacheStore(
    store: PersistedJsonStore(
      storageKey: 'race_live_controller_cache_test',
      debounce: const Duration(milliseconds: 1),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('initialize restores saved link and bib', () async {
    final store = _store();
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
    await store.flush();

    final controller = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      store: store,
    );
    await controller.initialize();
    expect(controller.link, link);
    expect(controller.bib, '249');
    expect(controller.friends, ['103', '128']);
    expect(controller.live, isFalse);
    controller.dispose();
  });

  test('friends update cached board without extra network request', () async {
    var requests = 0;
    final client = RaceResultClient(
      client: MockClient((request) async {
        requests++;
        if (request.url.path.endsWith('/config')) {
          return _jsonResponse(_fixture('race_result_config.json'));
        }
        return _jsonResponse(_fixture('race_result_list.json'));
      }),
    );
    final store = _store();
    final controller = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      client: client,
      store: store,
    );
    await controller.initialize();
    await controller.connect('432812');
    controller.updateBib('115');
    await controller.refresh();
    expect(requests, 2);
    expect(controller.board!.behind, hasLength(10));

    controller.updateFriendsFromText('103, 0103, 128');
    expect(controller.friends, ['103', '128']);
    expect(requests, 2);
    expect(controller.board!.top[2].isFriend, isTrue);
    expect(controller.board!.behind, hasLength(11));
    expect(controller.board!.behind.last.entry.place, 28);
    expect(controller.board!.behind.last.isFriend, isTrue);

    controller.removeFriend('128');
    expect(controller.friends, ['103']);
    expect(requests, 2);
    expect(controller.board!.behind, hasLength(10));

    await store.flush();
    final reloaded = _store();
    await reloaded.load();
    expect(reloaded.prefsFor('Mad Fox Ultra', 'K40').friends, ['103']);
    controller.dispose();
  });

  test('connect auto-matches distance and refresh builds board', () async {
    var requests = 0;
    final client = RaceResultClient(
      client: MockClient((request) async {
        requests++;
        if (request.url.path.endsWith('/config')) {
          return _jsonResponse(_fixture('race_result_config.json'));
        }
        return _jsonResponse(_fixture('race_result_list.json'));
      }),
    );
    final store = _store();
    final now = DateTime(2026, 1, 2, 12, 34, 56);
    final controller = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      client: client,
      store: store,
      now: () => now,
    );
    await controller.initialize();
    final outcome = await controller.connect(
      'https://my.raceresult.com/432812/',
    );
    expect(outcome, RaceLiveConnectOutcome.linked);
    expect(controller.link?.contestId, 4);
    expect(controller.link?.contestName, 'К40');
    expect(requests, 1);

    controller.updateBib('115');
    await controller.refresh();
    expect(controller.error, isNull);
    expect(controller.board?.user.place, 15);
    expect(controller.board?.top, hasLength(10));
    expect(controller.board?.ahead, hasLength(10));
    expect(controller.board?.behind, hasLength(10));
    expect(controller.updatedAt, now);
    expect(controller.eventOver, isFalse);
    expect(requests, 2);

    await store.flush();
    final reloaded = _store();
    await reloaded.load();
    expect(reloaded.prefsFor('Mad Fox Ultra', 'K40').bib, '115');
    expect(reloaded.prefsFor('Mad Fox Ultra', 'K40').link?.contestId, 4);
    controller.dispose();
  });

  test('ambiguous contest requires manual choice and cancel', () async {
    final config = _fixture('race_result_config.json');
    config['contests'] = {'1': 'К40', '2': 'K40'};
    final client = RaceResultClient(
      client: MockClient((_) async => _jsonResponse(config)),
    );
    final controller = RaceLiveController(
      eventName: 'Event',
      distanceName: 'K40',
      client: client,
      store: _store(),
    );
    await controller.initialize();
    final outcome = await controller.connect('432812');
    expect(outcome, RaceLiveConnectOutcome.chooseContest);
    expect(controller.needsContestChoice, isTrue);
    expect(controller.contestChoices.map((c) => c.id), [1, 2]);

    controller.cancelContestChoice();
    expect(controller.needsContestChoice, isFalse);
    expect(controller.link, isNull);

    await controller.connect('432812');
    controller.selectContest(2);
    expect(controller.needsContestChoice, isFalse);
    expect(controller.link?.contestId, 2);
    expect(controller.link?.contestName, 'K40');
    controller.dispose();
  });

  test(
    'reports invalid link, empty bib, missing participant and server error',
    () async {
      var returnError = false;
      final client = RaceResultClient(
        client: MockClient((request) async {
          if (returnError) {
            return _jsonResponse({'error': 'list not found'}, status: 404);
          }
          if (request.url.path.endsWith('/config')) {
            return _jsonResponse(_fixture('race_result_config.json'));
          }
          return _jsonResponse(_fixture('race_result_list.json'));
        }),
      );
      final controller = RaceLiveController(
        eventName: 'Mad Fox Ultra',
        distanceName: 'K40',
        client: client,
        store: _store(),
      );
      await controller.initialize();
      expect(
        await controller.connect('bad link'),
        RaceLiveConnectOutcome.error,
      );
      expect(controller.error, AppStrings.raceLiveInvalidEvent);

      expect(await controller.connect('432812'), RaceLiveConnectOutcome.linked);
      controller.updateBib('');
      await controller.refresh();
      expect(controller.error, AppStrings.raceLiveNoBib);

      controller.updateBib('777');
      await controller.refresh();
      expect(controller.error, AppStrings.raceLiveNotFound);
      expect(controller.board, isNull);

      returnError = true;
      controller.updateBib('115');
      await controller.refresh();
      expect(controller.error, AppStrings.raceLiveErrorHttpStatus(404));
      controller.dispose();
    },
  );

  test('live mode refreshes on toggle, pauses and resumes', () async {
    var listRequests = 0;
    final client = RaceResultClient(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/config')) {
          return _jsonResponse(_fixture('race_result_config.json'));
        }
        listRequests++;
        return _jsonResponse(_fixture('race_result_list.json'));
      }),
    );
    final controller = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      client: client,
      store: _store(),
    );
    await controller.initialize();
    await controller.connect('432812');
    controller.updateBib('115');
    await controller.refresh();
    expect(listRequests, 1);

    controller.setLive(true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.live, isTrue);
    expect(listRequests, 2);

    controller.pause();
    expect(controller.paused, isTrue);
    controller.resume();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(listRequests, 3);

    controller.setLive(false);
    expect(controller.live, isFalse);
    controller.dispose();
  });

  test('finished event caches result and reopens without network', () async {
    final config = _fixture('race_result_config.json');
    config['EventOver'] = true;
    var requests = 0;
    RaceResultClient makeClient(void Function() onRequest) {
      return RaceResultClient(
        client: MockClient((request) async {
          onRequest();
          if (request.url.path.endsWith('/config')) {
            return _jsonResponse(config);
          }
          return _jsonResponse(_fixture('race_result_list.json'));
        }),
      );
    }

    final savedAt = DateTime(2026, 1, 2, 12, 34, 56);
    final store = _store();
    final cacheStore = _cacheStore();
    final controller = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      client: makeClient(() => requests++),
      store: store,
      cacheStore: cacheStore,
      now: () => savedAt,
    );
    await controller.initialize();
    await controller.connect('432812');
    controller.updateBib('115');
    await controller.refresh();
    expect(requests, 2);
    expect(controller.eventOver, isTrue);
    expect(controller.board?.user.place, 15);
    await store.flush();
    controller.dispose();

    final reloadedStore = _store();
    final reloadedCache = _cacheStore();
    var offlineRequests = 0;
    final offlineNow = DateTime(2026, 2, 1, 10);
    final offline = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      client: makeClient(() => offlineRequests++),
      store: reloadedStore,
      cacheStore: reloadedCache,
      now: () => offlineNow,
    );
    await offline.initialize();
    expect(offline.link?.eventId, 432812);
    expect(offline.bib, '115');

    await offline.refresh();
    expect(offlineRequests, 0);
    expect(offline.board?.user.place, 15);
    expect(offline.eventOver, isTrue);
    expect(offline.updatedAt, savedAt);

    // Явное обновление на экране результатов всё же идёт в сеть.
    await offline.refresh(force: true);
    expect(offlineRequests, 2);
    expect(offline.board?.user.place, 15);
    expect(offline.updatedAt, offlineNow);
    offline.dispose();
  });

  test('unfinished event is not cached', () async {
    var requests = 0;
    RaceResultClient makeClient(void Function() onRequest) {
      return RaceResultClient(
        client: MockClient((request) async {
          onRequest();
          if (request.url.path.endsWith('/config')) {
            return _jsonResponse(_fixture('race_result_config.json'));
          }
          return _jsonResponse(_fixture('race_result_list.json'));
        }),
      );
    }

    final store = _store();
    final cacheStore = _cacheStore();
    final controller = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      client: makeClient(() => requests++),
      store: store,
      cacheStore: cacheStore,
    );
    await controller.initialize();
    await controller.connect('432812');
    controller.updateBib('115');
    await controller.refresh();
    expect(requests, 2);
    expect(controller.eventOver, isFalse);
    await store.flush();
    controller.dispose();

    final reloaded = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      client: makeClient(() => requests++),
      store: _store(),
      cacheStore: _cacheStore(),
    );
    await reloaded.initialize();
    await reloaded.refresh();
    expect(requests, 4);
    expect(reloaded.board?.user.place, 15);
    expect(reloaded.eventOver, isFalse);
    reloaded.dispose();
  });

  test('event over stops live automatically', () async {
    final config = _fixture('race_result_config.json');
    config['EventOver'] = true;
    final client = RaceResultClient(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/config')) {
          return _jsonResponse(config);
        }
        return _jsonResponse(_fixture('race_result_list.json'));
      }),
    );
    final controller = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      client: client,
      store: _store(),
    );
    await controller.initialize();
    await controller.connect('432812');
    controller.updateBib('115');
    controller.setLive(true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.eventOver, isTrue);
    expect(controller.live, isFalse);
    expect(controller.board?.user.place, 15);
    controller.dispose();
  });
}
