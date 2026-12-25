import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/parsed_track.dart';
import 'package:ultra_run_calc/features/gpx/track_parse.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/calibration_store.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_service.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/personal_tracks_screen.dart';
import 'package:ultra_run_calc/features/pace/personal_track_source_store.dart';
import 'package:ultra_run_calc/features/pace/track_location_provider.dart';
import 'package:ultra_run_calc/features/pace/weather_core.dart';

String _gpx() {
  final start = DateTime.utc(2026, 1, 1);
  final buffer = StringBuffer('<gpx><trk><trkseg>');
  for (var i = 0; i < 12; i++) {
    final lat = 55 + i * 100 / 111111;
    final time = start.add(Duration(seconds: i * 30)).toIso8601String();
    buffer.write(
      '<trkpt lat="$lat" lon="37"><ele>100</ele><time>$time</time></trkpt>',
    );
  }
  buffer.write('</trkseg></trk></gpx>');
  return buffer.toString();
}

class _FakeEnvironmentService extends EnvironmentService {
  _FakeEnvironmentService(this.runs);

  final List<SurfaceRun> runs;

  @override
  Future<EnvironmentData> compute({
    required ParsedTrack parsed,
    required EnvironmentSettings settings,
    required FactorProfile profile,
    required double flatPaceSecPerKm,
    double Function(double distanceM)? movingSecAt,
    bool retryFailed = true,
  }) async {
    return EnvironmentData(settings: settings, surface: runs);
  }
}

class _FakePlaces implements TrackPlaceProvider {
  @override
  Future<TrackPlace?> lookup({required double lat, required double lon}) async {
    return const TrackPlace(city: 'Москва');
  }
}

class _UnusedWeather implements WeatherProvider {
  @override
  Future<WeatherFetchResult> fetch({
    required List<WeatherQuery> queries,
    required FactorProfile profile,
  }) async {
    throw StateError('погода не должна запрашиваться');
  }
}

CalibrationTrack _trailTrack() {
  return CalibrationTrack(
    id: 'trail',
    name: 'trail.gpx',
    kind: CalibrationTrackKind.trail,
    totalKm: 10,
    movingKm: 10,
    ascentM: 100,
    flatPaceSecPerKm: 360,
    classifiedShare: 1,
    classes: const {
      SurfaceType.dirt: CalibrationAggregate(distanceM: 6000, flatSec: 2160),
      SurfaceType.grass: CalibrationAggregate(distanceM: 4000, flatSec: 1440),
    },
    createdAt: DateTime.utc(2026, 1, 2),
  );
}

void main() {
  testWidgets('личные треки показывают сверху переходы и два раздела', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: PersonalTracksScreen(
          profile: FactorProfile.defaults(),
          historicalWeather: _UnusedWeather(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.personalTracksTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey('personal-tracks-calibration')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('personal-tracks-model')), findsOneWidget);
    expect(find.text(AppStrings.personalTracksAsphaltTitle), findsOneWidget);
    expect(find.text(AppStrings.personalTracksTrailTitle), findsOneWidget);
    expect(find.text(AppStrings.personalTracksNoAsphalt), findsOneWidget);
    expect(find.text(AppStrings.personalTracksNoTrail), findsOneWidget);
    expect(
      tester
          .getTopLeft(find.byKey(const ValueKey('personal-tracks-calibration')))
          .dy,
      lessThan(
        tester
            .getTopLeft(find.byKey(const ValueKey('personal-tracks-asphalt')))
            .dy,
      ),
    );
  });

  testWidgets('асфальтовый эталон вводится вручную и открывает калибровку', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: PersonalTracksScreen(
          profile: FactorProfile.defaults(),
          historicalWeather: _UnusedWeather(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('personal-tracks-add-asphalt-manual')),
    );
    await tester.tap(
      find.byKey(const ValueKey('personal-tracks-add-asphalt-manual')),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.personalTracksManualTitle), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('manual-reference-distance')),
      '10',
    );
    await tester.enterText(
      find.byKey(const ValueKey('manual-reference-time')),
      '1:00:00',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('manual-reference-add')),
    );
    await tester.tap(find.byKey(const ValueKey('manual-reference-add')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.calibrationManualDefaultName), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final saved = CalibrationTrack.tryFromJson(
      jsonDecode(prefs.getString(CalibrationTrackStore.tracksKey)!).first,
    )!;
    expect(saved.kind, CalibrationTrackKind.asphalt);
    expect(saved.movingKm, closeTo(10, 1e-9));
    expect(saved.timedPaceSecPerKm, closeTo(360, 1e-6));

    await tester.tap(find.byKey(const ValueKey('personal-tracks-calibration')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.calibrationBaselineTitle), findsOneWidget);
    expect(find.text(AppStrings.calibrationManualDefaultName), findsOneWidget);
  });

  testWidgets('разобранный трейл показывает доли покрытия и открывает модель', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([_trailTrack().toJson()]),
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PersonalTracksScreen(
          profile: FactorProfile.defaults(),
          historicalWeather: _UnusedWeather(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Покрытие: Грунт 60% · Трава 40%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('personal-tracks-model')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.personalModelTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('personal-model-apply')), findsOneWidget);
  });

  testWidgets('неразобранный трек разбирается повторно и удаляет исходник', (
    tester,
  ) async {
    final content = _gpx();
    final parsed = parseTrackContent(
      content: content,
      withCandidates: false,
    ).parsed!;
    final track = buildCalibrationTrack(
      id: 'unparsed',
      name: 'trail.gpx',
      kind: CalibrationTrackKind.trail,
      parsed: parsed,
      shoe: ShoeKind.trail,
      profile: FactorProfile.defaults(),
      createdAt: DateTime.utc(2026, 1, 1),
    ).track!;
    expect(track.hasAutoSurface, isFalse);
    final sources = MemoryPersonalTrackSourceStore();
    await sources.write(track.id, content);
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([track.toJson()]),
    });
    const run = SurfaceRun(
      startM: 0,
      endM: 100000,
      type: SurfaceType.dirt,
      wetness: Wetness.dry,
      confidence: 1,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PersonalTracksScreen(
          profile: FactorProfile.defaults(),
          environmentService: _FakeEnvironmentService(const [run]),
          placeProvider: _FakePlaces(),
          sourceStore: sources,
          historicalWeather: _UnusedWeather(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.personalTrackNotAnalyzed), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('personal-track-reanalyze-unparsed')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Покрытие: Грунт 100%'), findsOneWidget);
    expect(find.text(AppStrings.personalTrackNotAnalyzed), findsNothing);
    expect(await sources.read(track.id), isNull);

    final prefs = await SharedPreferences.getInstance();
    final saved = CalibrationTrack.tryFromJson(
      jsonDecode(prefs.getString(CalibrationTrackStore.tracksKey)!).first,
    )!;
    expect(saved.hasAutoSurface, isTrue);
    expect(saved.classes.keys, [SurfaceType.dirt]);
    expect(saved.city, 'Москва');
  });
}
