import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/persisted_json_store.dart';
import 'package:ultra_run_calc/features/race_live/myrace_client.dart';
import 'package:ultra_run_calc/features/race_live/otime_client.dart';
import 'package:ultra_run_calc/features/race_live/race_live_controller.dart';
import 'package:ultra_run_calc/features/race_live/race_live_models.dart';
import 'package:ultra_run_calc/features/race_live/race_live_store.dart';
import 'package:ultra_run_calc/features/race_live/race_result_client.dart';

List<int> _fixtureBytes(String name) =>
    File('test/fixtures/$name').readAsBytesSync();

http.Response _bytes(List<int> bytes, {int status = 200}) =>
    http.Response.bytes(bytes, status);

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('parses MyRace event id from links', () {
    expect(parseMyRaceEventId('https://myrace.info/events/1654'), 1654);
    expect(parseMyRaceEventId('https://live.myrace.info/events/1654/'), 1654);
    expect(parseMyRaceEventId('https://example.com/events/1'), isNull);
  });

  test('MyRace client loads clax and normalizes entries', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/events/1654') {
        return _bytes(_fixtureBytes('myrace_event_1654.html'));
      }
      if (request.url.path == '/events/1654/test_1654.clax') {
        return _bytes(_fixtureBytes('myrace_1654.clax'));
      }
      return _bytes(const [], status: 404);
    });
    final myrace = MyRaceClient(client: client);
    final config = await myrace.fetchConfig(1654);
    expect(config.provider, RaceLiveProvider.myrace);
    expect(config.eventName, 'City Trail Test 2026');
    expect(config.contests[1], 'Boss · 34.9 км');
    expect(config.contests[2], 'Medium · 12.1 км');
    expect(config.supportsLive, isFalse);
    expect(config.eventOver, isTrue);
    expect(
      config.claxUrl,
      'https://live.myrace.info/events/1654/test_1654.clax',
    );

    final boss = await myrace.fetchList(config: config, contestId: 1);
    expect(boss.liveUpdateIntervalSeconds, isNull);
    expect(boss.entries.map((e) => e.bib).toSet(), {
      '101',
      '102',
      '103',
      '104',
      '105',
    });
    final stats = RaceLiveStats.fromEntries(boss.entries);
    expect(stats.started, 5);
    expect(stats.finished, 3);
    expect(stats.dnf, 1);
    expect(stats.dsq, 1);

    final first = boss.entries.firstWhere((entry) => entry.bib == '101');
    expect(first.place, 1);
    expect(first.chipSeconds, 1 * 3600 + 59 * 60 + 59);
    expect(first.gunSeconds, 2 * 3600);
    expect(first.genderPlace, 1);
    expect(first.categoryName, 'M40');
    expect(first.categoryPlace, 1);
    expect(first.isFinish, isTrue);
    expect(first.splitLabel, 'Finish');
    expect(first.checkpointKm, 34.9);

    final second = boss.entries.firstWhere((entry) => entry.bib == '102');
    expect(second.place, 2);
    expect(second.genderPlace, 2);
    expect(second.categoryPlace, 2);

    final woman = boss.entries.firstWhere((entry) => entry.bib == '103');
    expect(woman.place, 3);
    expect(woman.genderPlace, 1);
    expect(woman.categoryName, isNull);

    final dnf = boss.entries.firstWhere((entry) => entry.bib == '104');
    expect(dnf.placeRaw, 'DNF');
    expect(dnf.place, isNull);
    expect(dnf.splitLabel, 'Гришино');

    final dsq = boss.entries.firstWhere((entry) => entry.bib == '105');
    expect(dsq.placeRaw, 'DSQ');
    expect(dsq.place, isNull);

    final medium = await myrace.fetchList(config: config, contestId: 2);
    expect(medium.entries, hasLength(2));
    expect(medium.entries.first.place, 1);
    expect(medium.entries.first.checkpointKm, 12.1);
  });

  test('parses Wiclax durations', () {
    expect(parseWiclaxDuration("00h05'12"), 312);
    expect(parseWiclaxDuration("02h39'39,5"), 2 * 3600 + 39 * 60 + 40);
    expect(parseWiclaxDuration('Сошёл'), isNull);
    expect(parseWiclaxDuration(''), isNull);
  });

  test('MyRace eventOver requires result for every participant', () {
    const base = '''
<Epreuve nom="Test">
  <Parcours><Pcs nom="A" distance="10000" /></Parcours>
  <Etapes><Etape>
    <Engages>
      <E d="1" p="A" />
      <E d="2" p="A" />
    </Engages>
    <Resultats>
      <R d="1" t="00h50'00" />
      %s
    </Resultats>
  </Etape></Etapes>
</Epreuve>''';
    final unfinished = parseMyRaceClax(1, base.replaceFirst('%s', ''));
    expect(unfinished.eventOver, isFalse);
    final finished = parseMyRaceClax(
      1,
      base.replaceFirst('%s', '''<R d="2" t="Сошёл" tr="4" />'''),
    );
    expect(finished.eventOver, isTrue);
  });

  test('parses O-time event id from links', () {
    expect(parseOtimeEventId('https://reg.o-time.ru/race/26002'), 26002);
    expect(
      parseOtimeEventId(
        'https://reg.o-time.ru/race.php?ev=0&event=26002&dist=105',
      ),
      26002,
    );
    expect(parseOtimeEventId('https://example.com/race/1'), isNull);
  });

  test('decodes windows-1251', () {
    expect(decodeWindows1251([0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2]), 'Привет');
  });

  test('O-time eventOver uses event date with two-day grace', () {
    const name = '01.03.2026 ВС :: г. Петрозаводск Onego Ice Ultra';
    expect(isOtimeEventOver(name, DateTime(2026, 3, 2, 23, 59)), isFalse);
    expect(isOtimeEventOver(name, DateTime(2026, 3, 3, 0, 0, 1)), isTrue);
    expect(isOtimeEventOver('без даты', DateTime(2026, 3, 5)), isFalse);
  });

  test('O-time client parses distances and results', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/race/26002') {
        return _bytes(_fixtureBytes('otime_event_26002.html'));
      }
      if (request.url.path == '/race.php') {
        return _bytes(_fixtureBytes('otime_results_26002.html'));
      }
      return _bytes(const [], status: 404);
    });
    final otime = OtimeClient(client: client);
    final config = await otime.fetchConfig(26002);
    expect(config.provider, RaceLiveProvider.otime);
    expect(config.eventName, contains('Onego Ice Ultra'));
    expect(config.contests, {1: '105 км', 2: '54 км'});
    expect(config.distances[1]?.fetchUrl, isNot(contains('#')));
    expect(config.supportsLive, isFalse);
    expect(config.eventOver, isTrue);
    expect(config.embeddedRaceResultEventId, isNull);

    final list = await otime.fetchList(config: config, contestId: 1);
    expect(list.liveUpdateIntervalSeconds, isNull);
    expect(list.entries, hasLength(2));

    final first = list.entries[0];
    expect(first.bib, '1240');
    expect(first.place, 1);
    expect(first.chipSeconds, 13 * 3600 + 43 * 60 + 53);
    expect(first.gunSeconds, 13 * 3600 + 43 * 60 + 55);
    expect(first.genderPlace, 1);
    expect(first.categoryPlace, 1);
    expect(first.categoryName, 'Ж40');
    expect(first.paceSecondsPerKm, 7 * 60 + 51);
    expect(first.checkpointKm, 105);
    expect(first.isFinish, isTrue);

    final second = list.entries[1];
    expect(second.bib, '1226');
    expect(second.place, 2);
    expect(second.categoryName, 'М40');
    expect(second.genderPlace, 1);

    final embedded = OtimeClient(
      client: MockClient(
        (_) async => _bytes(_fixtureBytes('otime_event_embedded.html')),
      ),
    );
    final embeddedConfig = await embedded.fetchConfig(26677);
    expect(embeddedConfig.embeddedRaceResultEventId, 441077);
    expect(embeddedConfig.contests, isEmpty);
  });

  test('controller supports MyRace manual mode and course choice', () async {
    final myClient = MockClient((request) async {
      if (request.url.path == '/events/1654') {
        return _bytes(_fixtureBytes('myrace_event_1654.html'));
      }
      return _bytes(_fixtureBytes('myrace_1654.clax'));
    });
    final controller = RaceLiveController(
      eventName: 'Event',
      distanceName: 'Boss',
      myRaceClient: MyRaceClient(client: myClient),
      store: RaceLiveStore(
        store: PersistedJsonStore(
          storageKey: 'race_live_provider_test',
          debounce: const Duration(milliseconds: 1),
        ),
      ),
    );
    await controller.initialize();
    final outcome = await controller.connect('https://myrace.info/events/1654');
    expect(outcome, RaceLiveConnectOutcome.chooseContest);
    expect(controller.needsContestChoice, isTrue);
    expect(controller.contestChoices.map((c) => c.name), [
      'Boss · 34.9 км',
      'Medium · 12.1 км',
    ]);

    controller.selectContest(1);
    expect(controller.link?.provider, RaceLiveProvider.myrace);
    expect(controller.link?.eventId, 1654);
    expect(controller.link?.contestId, 1);
    expect(controller.supportsLive, isFalse);

    controller.updateBib('101');
    await controller.refresh();
    expect(controller.board?.user.place, 1);
    expect(controller.board?.stats.started, 5);
    expect(controller.board?.stats.dnf, 1);
    expect(controller.board?.stats.dsq, 1);

    controller.setLive(true);
    expect(controller.live, isFalse);
    controller.dispose();
  });

  test('finished MyRace result reopens from cache without network', () async {
    var requests = 0;
    MyRaceClient makeClient(void Function() onRequest) {
      return MyRaceClient(
        client: MockClient((request) async {
          onRequest();
          if (request.url.path == '/events/1654') {
            return _bytes(_fixtureBytes('myrace_event_1654.html'));
          }
          if (request.url.path == '/events/1654/test_1654.clax') {
            return _bytes(_fixtureBytes('myrace_1654.clax'));
          }
          return _bytes(const [], status: 404);
        }),
      );
    }

    final store = RaceLiveStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_provider_cache_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    final cacheStore = RaceLiveCacheStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_provider_cache_store_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    final first = RaceLiveController(
      eventName: 'Event',
      distanceName: 'Boss',
      myRaceClient: makeClient(() => requests++),
      store: store,
      cacheStore: cacheStore,
    );
    await first.initialize();
    expect(
      await first.connect('https://myrace.info/events/1654'),
      RaceLiveConnectOutcome.chooseContest,
    );
    first.selectContest(1);
    first.updateBib('101');
    await first.refresh();
    expect(first.eventOver, isTrue);
    expect(first.board?.user.place, 1);
    expect(requests, greaterThan(0));
    await store.flush();
    first.dispose();

    var offlineRequests = 0;
    final reloaded = RaceLiveController(
      eventName: 'Event',
      distanceName: 'Boss',
      myRaceClient: makeClient(() => offlineRequests++),
      store: RaceLiveStore(
        store: PersistedJsonStore(
          storageKey: 'race_live_provider_cache_test',
          debounce: const Duration(milliseconds: 1),
        ),
      ),
      cacheStore: RaceLiveCacheStore(
        store: PersistedJsonStore(
          storageKey: 'race_live_provider_cache_store_test',
          debounce: const Duration(milliseconds: 1),
        ),
      ),
    );
    await reloaded.initialize();
    await reloaded.refresh();
    expect(offlineRequests, 0);
    expect(reloaded.board?.user.place, 1);
    expect(reloaded.eventOver, isTrue);
    reloaded.dispose();
  });

  test('finished O-time result reopens from cache without network', () async {
    var requests = 0;
    OtimeClient makeClient(void Function() onRequest) {
      return OtimeClient(
        client: MockClient((request) async {
          onRequest();
          if (request.url.path == '/race/26002') {
            return _bytes(_fixtureBytes('otime_event_26002.html'));
          }
          if (request.url.path == '/race.php') {
            return _bytes(_fixtureBytes('otime_results_26002.html'));
          }
          return _bytes(const [], status: 404);
        }),
        now: () => DateTime(2026, 12, 30),
      );
    }

    final store = RaceLiveStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_provider_otime_cache_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    final cacheStore = RaceLiveCacheStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_provider_otime_cache_store_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    final first = RaceLiveController(
      eventName: 'Event',
      distanceName: '105',
      otimeClient: makeClient(() => requests++),
      store: store,
      cacheStore: cacheStore,
    );
    await first.initialize();
    expect(
      await first.connect('https://reg.o-time.ru/race/26002'),
      RaceLiveConnectOutcome.linked,
    );
    first.updateBib('1240');
    await first.refresh();
    expect(first.eventOver, isTrue);
    expect(first.board?.user.place, 1);
    expect(requests, greaterThan(0));
    await store.flush();
    first.dispose();

    var offlineRequests = 0;
    final reloaded = RaceLiveController(
      eventName: 'Event',
      distanceName: '105',
      otimeClient: makeClient(() => offlineRequests++),
      store: RaceLiveStore(
        store: PersistedJsonStore(
          storageKey: 'race_live_provider_otime_cache_test',
          debounce: const Duration(milliseconds: 1),
        ),
      ),
      cacheStore: RaceLiveCacheStore(
        store: PersistedJsonStore(
          storageKey: 'race_live_provider_otime_cache_store_test',
          debounce: const Duration(milliseconds: 1),
        ),
      ),
    );
    await reloaded.initialize();
    await reloaded.refresh();
    expect(offlineRequests, 0);
    expect(reloaded.board?.user.place, 1);
    expect(reloaded.eventOver, isTrue);
    reloaded.dispose();
  });

  test(
    'controller supports O-time and auto-switches embedded RaceResult',
    () async {
      final otimeHttp = MockClient((request) async {
        if (request.url.path == '/race/26002') {
          return _bytes(_fixtureBytes('otime_event_26002.html'));
        }
        if (request.url.path == '/race.php') {
          return _bytes(_fixtureBytes('otime_results_26002.html'));
        }
        if (request.url.path == '/race/26677') {
          return _bytes(_fixtureBytes('otime_event_embedded.html'));
        }
        return _bytes(const [], status: 404);
      });
      final rrHttp = MockClient((request) async {
        if (request.url.path.endsWith('/config')) {
          return _json(
            jsonDecode(
              File('test/fixtures/race_result_config.json').readAsStringSync(),
            ) as Object,
          );
        }
        if (request.url.path.endsWith('/list')) {
          return _json(
            jsonDecode(
              File('test/fixtures/race_result_list.json').readAsStringSync(),
            ) as Object,
          );
        }
        return _bytes(const [], status: 404);
      });
      final controller = RaceLiveController(
        eventName: 'Event',
        distanceName: '105',
        client: RaceResultClient(client: rrHttp),
        otimeClient: OtimeClient(client: otimeHttp),
        store: RaceLiveStore(
          store: PersistedJsonStore(
            storageKey: 'race_live_provider_test',
            debounce: const Duration(milliseconds: 1),
          ),
        ),
      );
      await controller.initialize();
      expect(
        await controller.connect('https://reg.o-time.ru/race/26002'),
        RaceLiveConnectOutcome.linked,
      );
      expect(controller.link?.provider, RaceLiveProvider.otime);
      expect(controller.link?.eventId, 26002);
      expect(controller.link?.contestId, 1);
      expect(controller.supportsLive, isFalse);
      controller.updateBib('1240');
      await controller.refresh();
      expect(controller.board?.user.place, 1);
      expect(controller.board?.user.categoryName, 'Ж40');
      controller.dispose();

      final embedded = RaceLiveController(
        eventName: 'Mad Fox Ultra',
        distanceName: 'K40',
        client: RaceResultClient(client: rrHttp),
        otimeClient: OtimeClient(client: otimeHttp),
        store: RaceLiveStore(
          store: PersistedJsonStore(
            storageKey: 'race_live_provider_test2',
            debounce: const Duration(milliseconds: 1),
          ),
        ),
      );
      await embedded.initialize();
      expect(
        await embedded.connect('https://reg.o-time.ru/race/26677'),
        RaceLiveConnectOutcome.linked,
      );
      expect(embedded.link?.provider, RaceLiveProvider.raceresult);
      expect(embedded.link?.eventId, 441077);
      expect(embedded.link?.contestId, 4);
      embedded.dispose();
    },
  );
}
