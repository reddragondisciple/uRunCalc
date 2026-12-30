import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/race_live/race_live_board.dart';
import 'package:ultra_run_calc/features/race_live/race_live_models.dart';
import 'package:ultra_run_calc/features/race_live/race_live_time.dart';
import 'package:ultra_run_calc/features/race_live/race_result_client.dart';

void main() {
  test('parses RaceResult clock and pace', () {
    expect(parseRaceResultClock('23:14:43'), 23 * 3600 + 14 * 60 + 43);
    expect(parseRaceResultClock('25:29:41'), 25 * 3600 + 29 * 60 + 41);
    expect(parseRaceResultClock('1:02:03:04'), 86400 + 2 * 3600 + 3 * 60 + 4);
    expect(parseRaceResultClock('DNF'), isNull);
    expect(parseRaceResultClock('12:60:00'), isNull);
    expect(parseRaceResultPace('8:26'), 8 * 60 + 26);
    expect(parseRaceResultPace('—'), isNull);
  });

  test('formats signed difference and checkpoint distance', () {
    expect(formatRaceLiveDifference(-300), '-0:05:00');
    expect(formatRaceLiveDifference(3725), '+1:02:05');
    expect(formatRaceLiveDifference(0), '0:00:00');
    expect(formatRaceLiveDifference(null), isNull);
    expect(formatRaceLiveClock(9312), '02:35:12');
    expect(formatRaceLiveClock(25 * 3600 + 29 * 60 + 41), '25:29:41');
    expect(formatRaceLiveClock(null), isNull);
    expect(formatRaceLiveKm(14.8), '14.8');
    expect(formatRaceLiveKm(24), '24');
    expect(formatRaceLiveKm(40.7), '40.7');
    expect(formatRaceLiveKm(111.25), '111.25');
    expect(formatRaceLiveKm(null), isNull);

    expect(parseRaceLiveCheckpointKm('72km - Рахманово'), 72);
    expect(parseRaceLiveCheckpointKm('20,3 км'), 20.3);
    expect(parseRaceLiveCheckpointKm('Finish', finishDistanceKm: 40.7), 40.7);
    expect(parseRaceLiveCheckpointKm('Старт'), isNull);
  });

  test('builds top-10 and ten neighbors around the user', () {
    final json = jsonDecode(
      File('test/fixtures/race_result_list.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final list = parseRaceResultList(json, contestId: 4);
    expect(list.entries, hasLength(31));
    expect(list.liveUpdateIntervalSeconds, 10);

    final board = buildRaceLiveBoard(entries: list.entries, bib: '115');
    expect(board, isNotNull);
    expect(board!.user.place, 15);
    expect(board.rankedCount, 30);
    expect(board.top, hasLength(10));
    expect(board.top.first.entry.displayBib, '101');
    expect(board.top.first.entry.place, 1);
    expect(board.top.first.timeDifferenceSeconds, -70 * 60);
    expect(board.ahead, hasLength(10));
    expect(board.ahead.first.entry.place, 5);
    expect(board.ahead.last.entry.place, 14);
    expect(board.ahead.last.timeDifferenceSeconds, -5 * 60);
    expect(board.ahead.last.estimated, isFalse);
    expect(board.behind, hasLength(10));
    expect(board.behind.first.entry.place, 16);
    expect(board.behind.first.timeDifferenceSeconds, 5 * 60);
    expect(board.behind.last.entry.place, 25);
  });

  test('includes user in top-10 and keeps user between neighbors', () {
    final json = jsonDecode(
      File('test/fixtures/race_result_list.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final entries = parseRaceResultList(json, contestId: 4).entries;

    // Участник на 5-м месте: он есть в топ-10 и между соседями.
    final topTenUser = buildRaceLiveBoard(entries: entries, bib: '105')!;
    expect(topTenUser.user.place, 5);
    expect(topTenUser.top, hasLength(10));
    expect(topTenUser.top[4].entry.place, 5);
    expect(topTenUser.top[4].entry.matchesBib('105'), isTrue);
    expect(topTenUser.top[4].timeDifferenceSeconds, 0);
    expect(topTenUser.ahead.map((standing) => standing.entry.place), [
      1,
      2,
      3,
      4,
    ]);
    expect(topTenUser.behind.take(10).map((standing) => standing.entry.place), [
      6,
      7,
      8,
      9,
      10,
      11,
      12,
      13,
      14,
      15,
    ]);
    expect(
      topTenUser.ahead.any((standing) => standing.entry.matchesBib('105')),
      isFalse,
    );
    expect(
      topTenUser.behind.any((standing) => standing.entry.matchesBib('105')),
      isFalse,
    );
    expect(topTenUser.userStanding.timeDifferenceSeconds, 0);
  });

  test('user on first place has empty ahead and top-1 highlighted', () {
    final json = jsonDecode(
      File('test/fixtures/race_result_list.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final entries = parseRaceResultList(json, contestId: 4).entries;
    final board = buildRaceLiveBoard(entries: entries, bib: '101')!;
    expect(board.user.place, 1);
    expect(board.top.first.entry.matchesBib('101'), isTrue);
    expect(board.top.first.timeDifferenceSeconds, 0);
    expect(board.ahead, isEmpty);
    expect(board.behind.map((standing) => standing.entry.place), [
      2,
      3,
      4,
      5,
      6,
      7,
      8,
      9,
      10,
      11,
    ]);
  });

  test('user on last place has empty behind', () {
    final json = jsonDecode(
      File('test/fixtures/race_result_list.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final entries = parseRaceResultList(json, contestId: 4).entries;
    final board = buildRaceLiveBoard(entries: entries, bib: '130')!;
    expect(board.user.place, 30);
    expect(board.ahead.map((standing) => standing.entry.place), [
      20,
      21,
      22,
      23,
      24,
      25,
      26,
      27,
      28,
      29,
    ]);
    expect(board.behind, isEmpty);
  });

  test('highlights friends and appends those outside top and nearest', () {
    final json = jsonDecode(
      File('test/fixtures/race_result_list.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final entries = parseRaceResultList(json, contestId: 4).entries;

    final board = buildRaceLiveBoard(
      entries: entries,
      bib: '115',
      friends: const ['103', '118', '128', '115'],
    )!;
    // 103 — в топ-10, но не в ближайших: не дублируется впереди.
    expect(board.top.firstWhere((s) => s.entry.place == 3).isFriend, isTrue);
    expect(board.top.firstWhere((s) => s.entry.place == 1).isFriend, isFalse);
    expect(board.ahead.any((s) => s.entry.place == 3), isFalse);
    // 118 уже в ближайших позади — подсвечен, но не продублирован.
    final friendInNearest = board.behind.firstWhere((s) => s.entry.place == 18);
    expect(friendInNearest.isFriend, isTrue);
    expect(board.behind.where((s) => s.entry.place == 18).length, 1);
    // 128 дальше ближайших позади — дописан после них.
    expect(board.behind.map((s) => s.entry.place), [
      16,
      17,
      18,
      19,
      20,
      21,
      22,
      23,
      24,
      25,
      28,
    ]);
    expect(board.behind.last.isFriend, isTrue);
    // Сам пользователь не становится «другом».
    expect(board.userStanding.isFriend, isFalse);
  });

  test('friend ahead outside top-10 is prepended before nearest ahead', () {
    final json = jsonDecode(
      File('test/fixtures/race_result_list.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final entries = parseRaceResultList(json, contestId: 4).entries;
    final board = buildRaceLiveBoard(
      entries: entries,
      bib: '125',
      friends: const ['112'],
    )!;
    expect(board.user.place, 25);
    expect(board.ahead.map((s) => s.entry.place), [
      12,
      15,
      16,
      17,
      18,
      19,
      20,
      21,
      22,
      23,
      24,
    ]);
    expect(board.ahead.first.entry.place, 12);
    expect(board.ahead.first.isFriend, isTrue);
    expect(board.ahead[1].isFriend, isFalse);
  });

  test('parses friend numbers and removes duplicates', () {
    expect(parseRaceLiveFriendBibs('103, 0103; 128  4529'), [
      '103',
      '128',
      '4529',
    ]);
    expect(parseRaceLiveFriendBibs(' , ; '), isEmpty);
  });

  test('computes race stats, gaps and percentiles', () {
    final json = jsonDecode(
      File('test/fixtures/race_result_list.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final entries = parseRaceResultList(json, contestId: 4).entries;
    final board = buildRaceLiveBoard(entries: entries, bib: '115')!;
    expect(board.stats.started, 31);
    expect(board.stats.finished, 30);
    expect(board.stats.dnf, 1);
    expect(board.stats.dsq, 0);
    expect(board.gapToWinnerSeconds, 70 * 60);
    expect(board.gapToCategoryWinnerSeconds, 70 * 60);
    expect(board.categoryFinishers, 30);
    expect(board.overallPercentile, closeTo(50, 0.001));
    expect(board.categoryPercentile, closeTo(50, 0.001));
    expect(board.gapToCategoryWinnerSeconds, isNotNull);
  });

  test('counts DSQ and ignores unfinished ranked rows in finished', () {
    const entries = [
      RaceLiveEntry(
        bib: '1',
        bib1: '1',
        placeRaw: '1',
        place: 1,
        splitLabel: 'Finish',
        chipSeconds: 3600,
        paceSecondsPerKm: 300,
        isFinish: true,
      ),
      RaceLiveEntry(
        bib: '2',
        bib1: '2',
        placeRaw: '2',
        place: 2,
        splitLabel: '10km - ПП',
        chipSeconds: 1200,
        paceSecondsPerKm: 300,
      ),
      RaceLiveEntry(
        bib: '3',
        bib1: '3',
        placeRaw: 'DNF',
        place: null,
        splitLabel: '5km - ПП',
        chipSeconds: 600,
        paceSecondsPerKm: 300,
      ),
      RaceLiveEntry(
        bib: '4',
        bib1: '4',
        placeRaw: 'DSQ',
        place: null,
        splitLabel: 'Finish',
        chipSeconds: 3600,
        paceSecondsPerKm: 300,
        isFinish: true,
      ),
    ];
    final stats = RaceLiveStats.fromEntries(entries);
    expect(stats.started, 4);
    expect(stats.finished, 1);
    expect(stats.dnf, 1);
    expect(stats.dsq, 1);
  });

  test('shows DNF status and keeps top-10 without neighbors', () {
    final json = jsonDecode(
      File('test/fixtures/race_result_list.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final entries = parseRaceResultList(json, contestId: 4).entries;
    final board = buildRaceLiveBoard(entries: entries, bib: '999');
    expect(board, isNotNull);
    expect(board!.user.place, isNull);
    expect(board.user.placeRaw, 'DNF');
    expect(board.top, hasLength(10));
    expect(board.ahead, isEmpty);
    expect(board.behind, isEmpty);
    expect(buildRaceLiveBoard(entries: entries, bib: '000000'), isNull);
  });

  test('estimates difference for different checkpoints by pace', () {
    const user = RaceLiveEntry(
      bib: '10',
      bib1: '10',
      placeRaw: '20',
      place: 20,
      splitLabel: '40km - ПП',
      chipSeconds: 4 * 3600,
      paceSecondsPerKm: 360,
    );
    const ahead = RaceLiveEntry(
      bib: '11',
      bib1: '11',
      placeRaw: '1',
      place: 1,
      splitLabel: 'Finish',
      chipSeconds: 4 * 3600 + 1800,
      paceSecondsPerKm: 300,
    );
    const unknown = RaceLiveEntry(
      bib: '12',
      bib1: '12',
      placeRaw: '2',
      place: 2,
      splitLabel: 'Без километража',
      chipSeconds: 4 * 3600 + 600,
      paceSecondsPerKm: 300,
    );
    final board = buildRaceLiveBoard(
      entries: [ahead, unknown, user],
      bib: '10',
      finishDistanceKm: 50,
    );
    expect(board, isNotNull);
    expect(board!.finishDistanceKm, 50);
    expect(board.top.first.estimated, isTrue);
    expect(board.top.first.timeDifferenceSeconds, -20 * 60);
    expect(board.top[1].estimated, isFalse);
    expect(board.top[1].timeDifferenceSeconds, isNull);
  });

  test('matches alphanumeric Bib1 and normalizes bib', () {
    const entry = RaceLiveEntry(
      bib: '500',
      bib1: 'A12',
      placeRaw: '7',
      place: 7,
      splitLabel: 'Finish',
      chipSeconds: 3600,
      paceSecondsPerKm: 300,
    );
    expect(entry.matchesBib('a12'), isTrue);
    expect(entry.matchesBib('A012'), isFalse);
    expect(entry.matchesBib('000500'), isTrue);
    expect(normalizeRaceBib('А12'), 'A12');
  });
}
