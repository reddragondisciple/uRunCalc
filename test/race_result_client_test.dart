import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/race_live/race_live_models.dart';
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

void main() {
  test('parses event id from numeric input and links', () {
    expect(parseRaceResultEventId('432812'), 432812);
    expect(parseRaceResultEventId('https://my.raceresult.com/432812/'), 432812);
    expect(
      parseRaceResultEventId('https://my.raceresult.com/432812/live?lang=en'),
      432812,
    );
    expect(parseRaceResultEventId('my.raceresult.com/432812'), 432812);
    expect(parseRaceResultEventId('not a link'), isNull);
    expect(parseRaceResultEventId(''), isNull);
  });

  test('parses config and chooses visible live list', () {
    final config = parseRaceResultConfig(
      432812,
      _fixture('race_result_config.json'),
    );
    expect(config.key, 'test-key');
    expect(config.listName, 'Online|Live');
    expect(config.tabName, 'live');
    expect(config.eventOver, isFalse);
    expect(config.contests[4], 'К40');
    expect(config.contestList.map((c) => c.id), [1, 2, 3, 4, 5]);

    final checkpoints = config.checkpointsForContest(4);
    expect(checkpoints.map((checkpoint) => checkpoint.label), [
      '14.8km - Александрова гора',
      '24km - Переславль',
      'Finish',
    ]);
    expect(checkpoints[0].number, 1);
    expect(checkpoints[0].distanceKm, 14.8);
    expect(checkpoints[0].isFinish, isFalse);
    expect(checkpoints[1].number, 2);
    expect(checkpoints[1].distanceKm, 24);
    expect(checkpoints[2].isFinish, isTrue);
    expect(
      config.checkpointForLabel(4, '14.8km - Александрова гора')?.number,
      1,
    );
    expect(config.checkpointForLabel(4, '24km - Переславль')?.number, 2);
    expect(config.checkpointForLabel(4, 'Finish')?.isFinish, isTrue);
  });

  test('config without visible live list fails clearly', () {
    final json = _fixture('race_result_config.json');
    json['TabConfig'] = {
      'Lists': [
        {'Name': 'Hidden', 'Mode': 'hidden', 'Format': 'V', 'Live': 1},
      ],
    };
    expect(
      () => parseRaceResultConfig(432812, json),
      throwsA(
        isA<RaceLiveException>().having(
          (error) => error.kind,
          'kind',
          RaceLiveErrorKind.noLiveList,
        ),
      ),
    );
  });

  test(
    'fetchConfig and fetchList send expected requests and parse rows',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/config')) {
          return _jsonResponse(_fixture('race_result_config.json'));
        }
        if (request.url.path.endsWith('/list')) {
          return _jsonResponse(_fixture('race_result_list.json'));
        }
        return _jsonResponse({'error': 'not found'}, status: 404);
      });
      final raceResult = RaceResultClient(client: client);
      final config = await raceResult.fetchConfig(432812);
      final list = await raceResult.fetchList(config: config, contestId: 4);

      expect(requests, hasLength(2));
      expect(requests[0].url.path, '/432812/live/config');
      expect(requests[0].url.queryParameters['lang'], 'en');
      expect(requests[1].url.path, '/432812/live/list');
      expect(requests[1].url.queryParameters['key'], 'test-key');
      expect(requests[1].url.queryParameters['listname'], 'Online|Live');
      expect(requests[1].url.queryParameters['page'], 'live');
      expect(requests[1].url.queryParameters['r'], 'all');
      expect(
        requests[1].headers['Referer'] ?? requests[1].headers['referer'],
        'https://my.raceresult.com/432812/live',
      );

      expect(list.liveUpdateIntervalSeconds, 10);
      expect(list.entries, hasLength(31));
      final user = list.entries.firstWhere((entry) => entry.bib == '115');
      expect(user.place, 15);
      expect(user.splitLabel, 'Finish');
      expect(user.chipSeconds, 3 * 3600 + 14 * 300);
      expect(user.paceSecondsPerKm, 7 * 60 + 30);
      expect(user.genderPlace, 15);
      expect(user.genderRankRaw, '15');
      expect(user.categoryPlace, 15);
      expect(user.categoryName, 'M40-49');
      expect(user.gunSeconds, user.chipSeconds);
      expect(user.isFinish, isTrue);
      expect(user.checkpointNumber, isNull);
      expect(user.checkpointKm, isNull);
      expect(list.entries.any((entry) => entry.bib == '700'), isFalse);
    },
  );

  test('fills checkpoint number and km from splits config', () {
    final config = parseRaceResultConfig(
      432812,
      _fixture('race_result_config.json'),
    );
    final json = <String, dynamic>{
      'DataFields': [
        'BIB',
        'ID',
        'Withstatus({Selector}.Overall)',
        'Bib1',
        '{Selector}.LABEL',
        '{Selector}.CHIP',
        '{Selector}.PACE',
      ],
      'data': {
        '#4_К40': {
          '#8_Male': {
            '#35_M30-39': [
              ['1', '1', '1', '1', '24km - Переславль', '02:00:00', '5:00'],
              [
                '2',
                '2',
                '2',
                '2',
                '14.8km - Александрова гора',
                '01:20:00',
                '5:24',
              ],
              ['3', '3', '3', '3', 'Finish', '03:50:00', '5:39'],
            ],
          },
        },
      },
    };
    final list = parseRaceResultList(
      json,
      contestId: 4,
      checkpoints: config.checkpointsForContest(4),
    );
    expect(list.entries[0].checkpointNumber, 2);
    expect(list.entries[0].checkpointKm, 24);
    expect(list.entries[1].checkpointNumber, 1);
    expect(list.entries[1].checkpointKm, 14.8);
    expect(list.entries[2].isFinish, isTrue);
    expect(list.entries[2].checkpointNumber, isNull);
  });

  test('parses gun time, gender/category places and statuses', () {
    final config = parseRaceResultConfig(
      432812,
      _fixture('race_result_config.json'),
    );
    final json = <String, dynamic>{
      'DataFields': [
        'BIB',
        'ID',
        'Withstatus({Selector}.Overall)',
        'Withstatus({Selector}.Gender)',
        'if([CONTEST]<8;[AgeGroupRank.p] & " " & "(" &[AGEGROUP.NAMESHORT] & ")";)',
        'Bib1',
        'DisplayName',
        'COUNTRY.ALPHA3',
        'YEAR',
        'CITY',
        '{Selector}.LABEL',
        '{Selector}.CHIP',
        '{Selector}.GUN',
        '{Selector}.PACE',
      ],
      'data': {
        '#4_К40': {
          '#8_Male': {
            '#36_M40-49': [
              [
                '1',
                '1',
                '1',
                '1',
                '1. (M40-49)',
                '1',
                'A',
                'RUS',
                '1990',
                'X',
                'Finish',
                '03:00:00',
                '03:00:05',
                '7:30',
              ],
              [
                '2',
                '2',
                'DNF',
                'DNF',
                'DNF (M40-49)',
                '2',
                'B',
                'RUS',
                '1990',
                'X',
                '20km - ПП',
                '01:00:00',
                '01:00:02',
                '6:00',
              ],
              [
                '3',
                '3',
                'DSQ',
                'DSQ',
                ' (M40-49)',
                '3',
                'C',
                'RUS',
                '1990',
                'X',
                'Finish',
                '02:00:00',
                '02:00:03',
                '6:00',
              ],
            ],
          },
        },
      },
    };
    final list = parseRaceResultList(
      json,
      contestId: 4,
      checkpoints: config.checkpointsForContest(4),
    );
    expect(list.entries[0].place, 1);
    expect(list.entries[0].genderPlace, 1);
    expect(list.entries[0].categoryPlace, 1);
    expect(list.entries[0].categoryName, 'M40-49');
    expect(list.entries[0].gunSeconds, 3 * 3600 + 5);
    expect(list.entries[1].place, isNull);
    expect(list.entries[1].placeRaw, 'DNF');
    expect(list.entries[1].categoryName, 'M40-49');
    expect(list.entries[2].placeRaw, 'DSQ');
    expect(list.entries[2].categoryName, 'M40-49');
    expect(RaceLiveStats.fromEntries(list.entries).started, 3);
    expect(RaceLiveStats.fromEntries(list.entries).finished, 1);
    expect(RaceLiveStats.fromEntries(list.entries).dnf, 1);
    expect(RaceLiveStats.fromEntries(list.entries).dsq, 1);
  });

  test('handles nested search-like rows and metadata lists', () {
    final json = <String, dynamic>{
      'DataFields': [
        'BIB',
        'ID',
        'Withstatus({Selector}.Overall)',
        'Bib1',
        '{Selector}.LABEL',
        '{Selector}.CHIP',
        '{Selector}.PACE',
      ],
      'data': {
        '#4_К40': {
          '#8_Male': {
            '#35_M30-39': [
              ['100', '5000', '12', 'A1', 'Finish', '04:00:00', '6:00'],
              [1],
            ],
          },
        },
      },
      'LiveUpdateInterval': 7,
    };
    final list = parseRaceResultList(json, contestId: 4);
    expect(list.entries, hasLength(1));
    expect(list.entries.single.place, 12);
    expect(list.entries.single.bib1, 'A1');
    expect(list.liveUpdateIntervalSeconds, 7);
  });

  test('surfaces HTTP errors with server message', () async {
    final client = MockClient(
      (_) async => _jsonResponse({'error': 'list not found'}, status: 404),
    );
    final raceResult = RaceResultClient(client: client);
    await expectLater(
      raceResult.fetchConfig(432812),
      throwsA(
        isA<RaceLiveException>()
            .having((error) => error.kind, 'kind', RaceLiveErrorKind.http)
            .having((error) => error.statusCode, 'status', 404)
            .having((error) => error.detail, 'detail', 'list not found'),
      ),
    );
  });

  test('malformed JSON is a format error', () async {
    final client = MockClient(
      (_) async => http.Response('<html>oops</html>', 200),
    );
    final raceResult = RaceResultClient(client: client);
    await expectLater(
      raceResult.fetchConfig(432812),
      throwsA(
        isA<RaceLiveException>().having(
          (error) => error.kind,
          'kind',
          RaceLiveErrorKind.format,
        ),
      ),
    );
  });

  test('normalizeRaceBib handles numeric leading zeros', () {
    expect(normalizeRaceBib(' 0249 '), '249');
    expect(normalizeRaceBib('000'), '0');
  });
}
