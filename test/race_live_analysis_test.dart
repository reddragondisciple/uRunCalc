import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/persisted_json_store.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/reference_tracks.dart';
import 'package:ultra_run_calc/features/race_live/race_live_analysis.dart';
import 'package:ultra_run_calc/features/race_live/race_live_track_record.dart';

CalibrationSegment _segment({
  required double startM,
  required double endM,
  required double movingSec,
  double restBeforeSec = 0,
  double? normalizedSec,
}) {
  return CalibrationSegment(
    startM: startM,
    endM: endM,
    distanceM: endM - startM,
    normalizedSec: normalizedSec ?? movingSec,
    movingSec: movingSec,
    surface: SurfaceType.asphalt,
    wetness: Wetness.dry,
    effectiveSnowDepthM: 0,
    surfaceFactor: 1,
    snowFactor: 1,
    heatFactor: 1,
    gapFactor: 1,
    restBeforeSec: restBeforeSec,
  );
}

CalibrationTrack _track({
  required String id,
  String name = 'Трек',
  double movingKm = 10,
  double flatPaceSecPerKm = 360,
  List<CalibrationSegment> segments = const [],
  double? fatiguePct,
  double? fatigueStartPace,
  double? fatigueEndPace,
  double? elapsedSec,
  double? movingSecOverride,
  DateTime? createdAt,
}) {
  return CalibrationTrack(
    id: id,
    name: name,
    kind: CalibrationTrackKind.trail,
    totalKm: movingKm,
    movingKm: movingKm,
    ascentM: 100,
    flatPaceSecPerKm: flatPaceSecPerKm,
    classifiedShare: 0,
    movingSec: movingSecOverride ?? movingKm * flatPaceSecPerKm,
    elapsedSec: elapsedSec,
    classes: const {},
    createdAt: createdAt ?? DateTime(2026, 1, 1),
    segments: segments,
    fatiguePct: fatiguePct,
    fatigueStartPaceSecPerKm: fatigueStartPace,
    fatigueEndPaceSecPerKm: fatigueEndPace,
  );
}

void main() {
  test('builds plan reference from Pace/Ultra table times', () {
    final reference = buildRaceLivePlanReference(
      planTimes: const ['1000', '1100', '1200'],
      limitTimes: const ['1000', '1130', '1330'],
      distances: const ['', '5', '10'],
      columns: 3,
    );
    expect(reference, isNotNull);
    expect(reference!.points, hasLength(2));
    expect(reference.points[0].km, 5);
    expect(reference.points[0].planSeconds, 3600);
    expect(reference.points[0].limitSeconds, 5400);
    expect(reference.points[1].km, 10);
    expect(reference.points[1].planSeconds, 7200);
    expect(reference.points[1].limitSeconds, 12600);
  });

  test('полное время трека включает все стоянки и паузы', () {
    final track = _track(
      id: 'full',
      movingKm: 10,
      flatPaceSecPerKm: 420,
      movingSecOverride: 4200,
      elapsedSec: 4800,
      segments: [
        _segment(startM: 0, endM: 5000, movingSec: 2100),
        _segment(
          startM: 5000,
          endM: 10000,
          movingSec: 2100,
          restBeforeSec: 120,
        ),
      ],
    );
    final analysis = buildRaceLiveTrackAnalysis(track: track);
    expect(analysis.elapsedSeconds, 4800);
    expect(analysis.movingSeconds, 4200);
    expect(analysis.totalStopSeconds, 600);
    expect(analysis.stops, hasLength(1));
    expect(analysis.longestStopSeconds, 120);
  });

  test('plan reference is null for empty table columns', () {
    expect(
      buildRaceLivePlanReference(
        planTimes: const ['1000', '1000'],
        limitTimes: const ['1000', '1000'],
        distances: const ['', ''],
        columns: 2,
      ),
      isNull,
    );
  });

  test('analyses fatigue, stops, splits, fade and plan comparison', () {
    final track = _track(
      id: 'track',
      segments: [
        _segment(startM: 0, endM: 5000, movingSec: 1800, normalizedSec: 1800),
        _segment(
          startM: 5000,
          endM: 10000,
          movingSec: 2400,
          restBeforeSec: 600,
          normalizedSec: 2400,
        ),
      ],
      fatiguePct: 30,
      fatigueStartPace: 360,
      fatigueEndPace: 470,
    );
    final plan = buildRaceLivePlanReference(
      planTimes: const ['1000', '1100', '1200'],
      limitTimes: const ['1000', '1130', '1330'],
      distances: const ['', '5', '10'],
      columns: 3,
    );
    final record = RaceLiveTrackRecord(
      trackId: 'track',
      eventName: 'Event',
      distanceName: '10K',
      bib: '42',
      savedAt: DateTime(2026, 1, 1),
      hrMax: 171,
      hrDriftPct: 5.2,
    );
    final analysis = buildRaceLiveTrackAnalysis(
      track: track,
      plan: plan,
      record: record,
    );

    expect(analysis.fatigueCurve, isNotEmpty);
    expect(analysis.stops, hasLength(1));
    expect(analysis.stops.single.km, 5);
    expect(analysis.stops.single.seconds, 600);
    expect(analysis.totalStopSeconds, 600);
    expect(analysis.longestStopSeconds, 600);
    expect(analysis.movingSeconds, 4200);
    expect(analysis.elapsedSeconds, 4800);
    expect(analysis.kmSplits, hasLength(10));
    expect(analysis.kmSplits[4].elapsedSeconds, 1800);
    expect(analysis.kmSplits[9].elapsedSeconds, 4800);
    expect(analysis.fastestKm?.km, 1);
    expect(analysis.slowestKm, isNotNull);
    expect(analysis.firstHalfSeconds, 1800);
    expect(analysis.secondHalfSeconds, 3000);
    expect(analysis.fadePct, closeTo((3000 / 1800 - 1) * 100, 0.01));
    expect(analysis.hrMax, 171);
    expect(analysis.hrDriftPct, 5.2);

    expect(analysis.planComparison.rows, hasLength(2));
    final five = analysis.planComparison.rows[0];
    expect(five.km, 5);
    expect(five.actualSeconds, 1800);
    expect(five.planSeconds, 3600);
    expect(five.deltaPlanSeconds, -1800);
    expect(five.limitSeconds, 5400);
    final ten = analysis.planComparison.rows[1];
    expect(ten.actualSeconds, 4800);
    expect(ten.deltaPlanSeconds, -2400);
    expect(ten.deltaLimitSeconds, 4800 - 12600);
  });

  test('runs personal model backtest excluding current track', () {
    final library = [
      _track(id: 'a', movingKm: 10, flatPaceSecPerKm: 360),
      _track(id: 'b', movingKm: 20, flatPaceSecPerKm: 380),
      _track(id: 'c', movingKm: 30, flatPaceSecPerKm: 410),
    ];
    final current = _track(
      id: 'current',
      movingKm: 10,
      flatPaceSecPerKm: 370,
      segments: [
        _segment(startM: 0, endM: 5000, movingSec: 1850),
        _segment(
          startM: 5000,
          endM: 10000,
          movingSec: 2100,
          restBeforeSec: 300,
        ),
      ],
    );
    final backtest = buildRaceLivePersonalBacktest(
      library: [...library, current],
      current: current,
      profile: FactorProfile.defaults(),
      selection: PersonalModelSelection.standard,
      actualChipSeconds: 4550,
    );
    expect(backtest, isNotNull);
    expect(backtest!.usedTracks, greaterThanOrEqualTo(2));
    expect(backtest.predictedFlatPaceSecPerKm, greaterThan(0));
    expect(backtest.actualFlatPaceSecPerKm, greaterThan(0));
    expect(backtest.predictedFinishSeconds, greaterThan(0));
    expect(backtest.actualFinishSeconds, 4550);
    expect(backtest.finishErrorSeconds, isNotNull);

    expect(
      buildRaceLivePersonalBacktest(
        library: [current],
        current: current,
        profile: FactorProfile.defaults(),
        selection: PersonalModelSelection.standard,
      ),
      isNull,
    );
  });

  test('builds personal history summary', () {
    final records = [
      RaceLiveTrackRecord(
        trackId: 'old',
        eventName: 'Event',
        distanceName: 'K40',
        bib: '1',
        savedAt: DateTime(2025, 1, 1),
        status: 'finish',
        chipSeconds: 15000,
      ),
      RaceLiveTrackRecord(
        trackId: 'dnf',
        eventName: 'Event',
        distanceName: 'K40',
        bib: '2',
        savedAt: DateTime(2025, 2, 1),
        status: 'dnf',
        chipSeconds: 5000,
      ),
    ];
    final best = buildRaceLiveHistorySummary(
      records: records,
      currentTrackId: 'new',
      distanceName: 'K40',
      currentChipSeconds: 14000,
    );
    expect(best.previousFinishes, 1);
    expect(best.previousBestSeconds, 15000);
    expect(best.isPersonalBest, isTrue);
    expect(best.deltaToPreviousBestSeconds, -1000);

    final slower = buildRaceLiveHistorySummary(
      records: records,
      currentTrackId: 'new',
      distanceName: 'K40',
      currentChipSeconds: 16000,
    );
    expect(slower.isPersonalBest, isFalse);
    expect(slower.deltaToPreviousBestSeconds, 1000);

    final first = buildRaceLiveHistorySummary(
      records: const [],
      currentTrackId: 'new',
      distanceName: 'K40',
      currentChipSeconds: 14000,
    );
    expect(first.previousFinishes, 0);
    expect(first.previousBestSeconds, isNull);
    expect(first.isPersonalBest, isTrue);
  });

  test('track record store round-trips and finds race', () async {
    SharedPreferences.setMockInitialValues({});
    final store = RaceLiveTrackRecordStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_records_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    await store.load();
    final record = RaceLiveTrackRecord(
      trackId: 'track-1',
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      bib: '04529',
      savedAt: DateTime(2026, 1, 2, 3, 4, 5),
      eventId: 432812,
      contestId: 4,
      chipSeconds: 15000,
      gunSeconds: 15100,
      status: 'finish',
      placeOverall: 803,
      placeGender: 513,
      placeCategory: 278,
      categoryName: 'M40-49',
      started: 862,
      finished: 850,
      dnf: 10,
      dsq: 2,
      hrMax: 171,
      hrDriftPct: 5.2,
    );
    store.saveRecord(record);
    await store.flush();

    final reloaded = RaceLiveTrackRecordStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_records_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    await reloaded.load();
    expect(reloaded.forTrack('track-1')?.chipSeconds, 15000);
    final found = reloaded.forRace(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      bib: '4529',
      eventId: 432812,
      contestId: 4,
    );
    expect(found?.trackId, 'track-1');
    expect(found?.placeCategory, 278);
    expect(found?.categoryName, 'M40-49');
    expect(found?.hrMax, 171);

    reloaded.removeRecord('track-1');
    await reloaded.flush();
    final empty = RaceLiveTrackRecordStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_records_test',
        debounce: const Duration(milliseconds: 1),
      ),
    );
    await empty.load();
    expect(empty.records, isEmpty);
  });
}
