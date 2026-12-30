import 'dart:convert';
import 'dart:io';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/core/persisted_json_store.dart';
import 'package:ultra_run_calc/features/gpx/track_parse.dart';
import 'package:ultra_run_calc/features/gpx/track_parse_async.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/calibration_store.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/race_live/race_live_analysis.dart';
import 'package:ultra_run_calc/features/race_live/race_live_controller.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_editor_screen.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_track_loader.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_track_store.dart';
import 'package:ultra_run_calc/features/race_live/race_live_result_screen.dart';
import 'package:ultra_run_calc/features/race_live/race_live_store.dart';
import 'package:ultra_run_calc/features/race_live/race_live_track_import.dart';
import 'package:ultra_run_calc/features/race_live/race_live_track_record.dart';
import 'package:ultra_run_calc/features/race_live/race_result_client.dart';

const String _summaryGpx =
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">'
    '<trk><trkseg>'
    '<trkpt lat="55.0" lon="37.0"/>'
    '<trkpt lat="55.05" lon="37.05"/>'
    '<trkpt lat="55.1" lon="37.1"/>'
    '</trkseg></trk></gpx>';

class _FakeSummaryTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
          '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      );
}

Map<String, dynamic> _fixture(String name) {
  return jsonDecode(File('test/fixtures/$name').readAsStringSync())
      as Map<String, dynamic>;
}

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

CalibrationSegment _segment({
  required double startM,
  required double endM,
  required double movingSec,
  double restBeforeSec = 0,
}) {
  return CalibrationSegment(
    startM: startM,
    endM: endM,
    distanceM: endM - startM,
    normalizedSec: movingSec,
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
  double flatPace = 360,
  List<CalibrationSegment> segments = const [],
  double? fatiguePct = 30,
}) {
  return CalibrationTrack(
    id: id,
    name: name,
    kind: CalibrationTrackKind.trail,
    totalKm: movingKm,
    movingKm: movingKm,
    ascentM: 100,
    flatPaceSecPerKm: flatPace,
    classifiedShare: 0,
    movingSec: movingKm * flatPace,
    classes: const {},
    createdAt: DateTime(2026, 1, 1),
    segments: segments,
    fatiguePct: fatiguePct,
    fatigueStartPaceSecPerKm: 360,
    fatigueEndPaceSecPerKm: 470,
  );
}

RaceLiveTrackRecordStore _recordStore() {
  return RaceLiveTrackRecordStore(
    store: PersistedJsonStore(
      storageKey: 'race_live_result_screen_test',
      debounce: const Duration(milliseconds: 1),
    ),
  );
}

class _FakeImporter extends RaceLiveTrackImporter {
  _FakeImporter(this.returnedTrack) : super(profile: FactorProfile.defaults());

  final CalibrationTrack Function(String id) returnedTrack;

  @override
  Future<RaceLiveTrackImportResult> importFile({
    required PickedTrackFile file,
    required ShoeKind? shoe,
    required String id,
  }) async {
    return RaceLiveTrackImportResult(
      track: returnedTrack(id),
      hrMax: 172,
      hrDriftPct: 4.5,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<RaceLiveController> makeController({
    required void Function() onListRequest,
  }) async {
    final client = RaceResultClient(
      client: MockClient((request) async {
        if (request.url.path.endsWith('/config')) {
          return _json(_fixture('race_result_config.json'));
        }
        onListRequest();
        return _json(_fixture('race_result_list.json'));
      }),
    );
    final controller = RaceLiveController(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      client: client,
      store: RaceLiveStore(
        store: PersistedJsonStore(
          storageKey: 'race_live_result_screen_prefs',
          debounce: const Duration(milliseconds: 1),
        ),
      ),
      finishDistanceKm: 40.7,
    );
    await controller.initialize();
    await controller.connect('432812');
    controller.updateBib('115');
    controller.updateFriendsFromText('101');
    await controller.refresh();
    return controller;
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    required RaceLiveController controller,
    RaceLiveTrackRecordStore? recordStore,
    RaceLivePlanReference? planReference,
    RaceLiveTrackImporter? importer,
    Future<PickedTrackFile?> Function()? pickTrackFile,
    PosterTrackLoader? posterTrackLoader,
    PosterTileProviderBuilder? posterTileProviderBuilder,
  }) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: RaceLiveResultScreen(
          controller: controller,
          eventName: 'Mad Fox Ultra',
          distanceName: 'K40',
          planReference: planReference,
          recordStore: recordStore,
          profile: FactorProfile.defaults(),
          importer: importer,
          pickTrackFile: pickTrackFile,
          posterTrackLoader:
              posterTrackLoader ??
              PosterTrackLoader(
                geometryStore: MemoryPosterGeometryStore(),
                officialTrackReader: (_, _) async => null,
              ),
          posterTileProviderBuilder: posterTileProviderBuilder,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows finish data, stats, refresh and empty analysis states', (
    tester,
  ) async {
    var listRequests = 0;
    final controller = await makeController(
      onListRequest: () => listRequests++,
    );
    addTearDown(controller.dispose);
    final store = _recordStore();
    await pumpScreen(tester, controller: controller, recordStore: store);

    expect(find.text('Mad Fox Ultra · K40'), findsOneWidget);
    expect(find.text('115 · Финиш'), findsOneWidget);
    expect(find.byKey(const ValueKey('race-result-chip')), findsOneWidget);
    expect(find.byKey(const ValueKey('race-result-gun')), findsOneWidget);
    expect(find.text('04:10:00'), findsWidgets);
    expect(find.textContaining('M40-49'), findsWidgets);
    expect(find.text(AppStrings.raceLiveStarted), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('race-result-started')))
          .data,
      '31',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('race-result-finished')))
          .data,
      '30',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('race-result-dnf'))).data,
      '1',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('race-result-dsq'))).data,
      '0',
    );
    expect(find.text(AppStrings.raceLiveTrackPrompt), findsOneWidget);
    expect(find.text(AppStrings.raceLivePlanBacktestTitle), findsNothing);
    expect(
      find.byKey(const ValueKey('race-result-fatigue-chart')),
      findsNothing,
    );
    expect(find.text(AppStrings.raceLiveFriendsTitle), findsOneWidget);
    expect(find.text(AppStrings.raceLiveHistoryTitle), findsNothing);

    expect(listRequests, 1);
    await tester.tap(find.byKey(const ValueKey('race-result-refresh-icon')));
    await tester.pumpAndSettle();
    expect(listRequests, 2);
  });

  testWidgets('camera button opens the screen prepared for a screenshot', (
    tester,
  ) async {
    final controller = await makeController(onListRequest: () {});
    addTearDown(controller.dispose);
    final posterLoader = PosterTrackLoader(
      geometryStore: MemoryPosterGeometryStore(),
      officialTrackReader: (_, _) async => null,
    );
    await pumpScreen(
      tester,
      controller: controller,
      recordStore: _recordStore(),
      posterTrackLoader: posterLoader,
    );

    final button = find.byKey(const ValueKey('race-result-poster'));
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.raceLivePosterTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-placeholder')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-hero-chipTime')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-event-name')), findsOneWidget);
  });

  testWidgets('summary frame fills the screen over the track map', (
    tester,
  ) async {
    debugParseTrackSynchronously = true;
    addTearDown(() => debugParseTrackSynchronously = false);
    final controller = await makeController(onListRequest: () {});
    addTearDown(controller.dispose);
    final loader = PosterTrackLoader(
      geometryStore: MemoryPosterGeometryStore(),
      officialTrackReader: (_, _) async => _summaryGpx,
    );
    await pumpScreen(
      tester,
      controller: controller,
      recordStore: _recordStore(),
      posterTrackLoader: loader,
      posterTileProviderBuilder: (_) => _FakeSummaryTileProvider(),
    );

    final frame = find.byKey(const ValueKey('race-summary-frame'));
    expect(frame, findsOneWidget);
    expect(tester.getSize(frame), const Size(430, 1200));
    expect(find.byKey(const ValueKey('poster-map')), findsOneWidget);
    expect(find.byType(PolylineLayer), findsOneWidget);
    final attribution = tester.widget<Text>(
      find.byKey(const ValueKey('race-summary-attribution')),
    );
    expect(attribution.data, contains('CyclOSM'));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('race-result-title'))).data,
      'Mad Fox Ultra · K40',
    );
    expect(find.text(AppStrings.raceLiveChipTime), findsOneWidget);
    expect(find.text(AppStrings.raceLiveGunTime), findsOneWidget);
    expect(find.text('Chip time'), findsOneWidget);
    expect(find.text('Gun time'), findsOneWidget);
  });

  testWidgets('shows linked track analysis, plan, backtest and history', (
    tester,
  ) async {
    final controller = await makeController(onListRequest: () {});
    addTearDown(controller.dispose);
    final segments = [
      _segment(startM: 0, endM: 5000, movingSec: 7800),
      _segment(startM: 5000, endM: 10000, movingSec: 6600, restBeforeSec: 600),
    ];
    final current = _track(
      id: 'current',
      name: 'Мой трек',
      segments: segments,
      movingKm: 10,
      flatPace: 360,
    );
    final library = [
      _track(id: 'a', movingKm: 10, flatPace: 360),
      _track(id: 'b', movingKm: 20, flatPace: 380),
      _track(id: 'c', movingKm: 30, flatPace: 410),
      current,
    ];
    await CalibrationTrackStore().save(library);
    final store = _recordStore();
    await store.load();
    store.saveRecord(
      RaceLiveTrackRecord(
        trackId: 'old',
        eventName: 'Mad Fox Ultra',
        distanceName: 'K40',
        bib: '100',
        savedAt: DateTime(2025, 1, 1),
        eventId: 432812,
        contestId: 4,
        chipSeconds: 15500,
        status: 'finish',
      ),
    );
    store.saveRecord(
      RaceLiveTrackRecord(
        trackId: 'current',
        eventName: 'Mad Fox Ultra',
        distanceName: 'K40',
        bib: '115',
        savedAt: DateTime(2026, 1, 1),
        eventId: 432812,
        contestId: 4,
        chipSeconds: 15000,
        gunSeconds: 15050,
        status: 'finish',
        placeOverall: 15,
        placeGender: 15,
        placeCategory: 15,
        categoryName: 'M40-49',
        started: 31,
        finished: 30,
        dnf: 1,
        dsq: 0,
        hrMax: 171,
        hrDriftPct: 5.2,
      ),
    );
    await store.flush();
    final plan = buildRaceLivePlanReference(
      planTimes: const ['1000', '1100', '1200'],
      limitTimes: const ['1000', '1130', '1330'],
      distances: const ['', '5', '10'],
      columns: 3,
    );
    await pumpScreen(
      tester,
      controller: controller,
      recordStore: store,
      planReference: plan,
    );

    expect(
      find.byKey(const ValueKey('race-result-track-saved')),
      findsOneWidget,
    );
    expect(find.text('Трек: Мой трек'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('race-result-fatigue-chart')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('race-result-stops-total')),
      findsOneWidget,
    );
    expect(find.text('00:10:00'), findsWidgets);
    expect(find.text(AppStrings.raceLivePlanBacktestTitle), findsOneWidget);
    expect(find.text(AppStrings.raceLivePlanEmpty), findsNothing);
    expect(
      find.byKey(const ValueKey('race-result-backtest-pace')),
      findsOneWidget,
    );
    expect(find.text(AppStrings.raceLiveHistoryPersonalBest), findsOneWidget);
    expect(find.text(AppStrings.raceLiveHrTitle), findsWidgets);
    expect(find.textContaining('171'), findsWidgets);
    expect(find.text(AppStrings.raceLiveFriendsTitle), findsOneWidget);
  });

  testWidgets('imports GPX track, saves to library and links result', (
    tester,
  ) async {
    final controller = await makeController(onListRequest: () {});
    addTearDown(controller.dispose);
    final store = _recordStore();
    final importer = _FakeImporter(
      (id) => _track(
        id: id,
        name: 'race.gpx',
        segments: [
          _segment(startM: 0, endM: 5000, movingSec: 7800),
          _segment(
            startM: 5000,
            endM: 10000,
            movingSec: 6600,
            restBeforeSec: 600,
          ),
        ],
      ),
    );
    await pumpScreen(
      tester,
      controller: controller,
      recordStore: store,
      importer: importer,
      pickTrackFile: () async =>
          const PickedTrackFile(name: 'race.gpx', content: '<gpx/>'),
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey('race-result-import-track')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('race-result-import-track')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.calibrationShoesTitle), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('race-result-shoe-trail')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('race-result-track-saved')),
      findsOneWidget,
    );
    expect(find.text('Трек: race.gpx'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('race-result-fatigue-chart')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('race-result-import-error')),
      findsNothing,
    );

    final tracks = await CalibrationTrackStore().load();
    expect(tracks, hasLength(1));
    expect(tracks.single.name, 'race.gpx');
    expect(tracks.single.id, startsWith('race-'));
    final record = store.forRace(
      eventName: 'Mad Fox Ultra',
      distanceName: 'K40',
      bib: '115',
      eventId: 432812,
      contestId: 4,
    );
    expect(record?.trackId, tracks.single.id);
    expect(record?.chipSeconds, 15000);
    expect(record?.hrMax, 172);
  });
}
