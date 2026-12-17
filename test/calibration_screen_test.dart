import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/calibration_screen.dart';
import 'package:ultra_run_calc/features/pace/calibration_store.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/weather_summary.dart';

CalibrationTrack _city({double gapKm = 0}) {
  return CalibrationTrack(
    id: 'city',
    name: 'city.gpx',
    scenario: CalibrationScenario.city,
    totalKm: 10,
    movingKm: 10,
    gapKm: gapKm,
    ascentM: 20,
    flatPaceSecPerKm: 300,
    timedPaceSecPerKm: 310,
    classifiedShare: 1,
    classes: const {
      SurfaceType.asphalt: CalibrationAggregate(
        distanceM: 10000,
        flatSec: 3000,
      ),
    },
    createdAt: DateTime.utc(2026, 1, 1),
    city: 'Москва',
    avgHeartRate: 150,
    weather: const WeatherSummary(
      mode: WeatherMode.historical,
      tempMinC: 12,
      tempMaxC: 20,
      precipMm: 0,
      humidityMinPct: 55,
      humidityMaxPct: 70,
      soilMoistureMin: 0.2,
      soilMoistureMax: 0.3,
    ),
  );
}

CalibrationTrack _snowWithBins() {
  return CalibrationTrack(
    id: 'snow',
    name: 'snow.gpx',
    scenario: CalibrationScenario.snow,
    totalKm: 40,
    movingKm: 40,
    ascentM: 300,
    flatPaceSecPerKm: 340,
    classifiedShare: 1,
    classes: const {
      SurfaceType.dirt: CalibrationAggregate(distanceM: 40000, flatSec: 13600),
    },
    snowBins: const [
      CalibrationSnowBin(
        distanceM: 40000,
        adjustedFlatSec: 13600,
        tempC: -8,
        effectiveDepthM: 0.25,
      ),
    ],
    createdAt: DateTime.utc(2026, 1, 2),
  );
}

CalibrationTrack _dirt() {
  return CalibrationTrack(
    id: 'dirt',
    name: 'dirt.gpx',
    scenario: CalibrationScenario.dirtDry,
    totalKm: 10,
    movingKm: 10,
    ascentM: 120,
    flatPaceSecPerKm: 330,
    classifiedShare: 0,
    classes: const {},
    createdAt: DateTime.utc(2026, 1, 2),
  );
}

void main() {
  testWidgets('калибровка показывает результат и применяет коэффициент', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([
        _city(gapKm: 2.5).toJson(),
        _dirt().toJson(),
      ]),
    });

    FactorProfile? applied;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('open-calibration'),
                onPressed: () async {
                  applied = await Navigator.of(context).push<FactorProfile>(
                    MaterialPageRoute(
                      builder: (_) =>
                          CalibrationScreen(profile: FactorProfile.defaults()),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open-calibration')));
    await tester.pumpAndSettle();
    expect(find.text('Город / асфальт'), findsOneWidget);
    expect(find.textContaining('Москва'), findsOneWidget);
    expect(find.textContaining('ср. пульс 150'), findsOneWidget);
    expect(find.textContaining('погода:'), findsOneWidget);
    expect(find.textContaining('снег'), findsNothing);
    expect(find.textContaining('факт. 5:10/км'), findsOneWidget);
    expect(find.textContaining('ровный 5:00/км'), findsWidgets);
    expect(find.textContaining('Асфальт: 10.0 км'), findsOneWidget);
    expect(
      find.text('10.0 км из 12.5 км — в файле пропуски времени или скачки GPS'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('calibration-calculate')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('calibration-results')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('calibration-results')), findsOneWidget);
    expect(find.text(AppStrings.calibrationFactorHint), findsOneWidget);
    expect(find.text('Грунт'), findsOneWidget);
    expect(find.textContaining('1.10'), findsWidgets);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('calibration-apply')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('calibration-apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('calibration-apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Применить'));
    await tester.pumpAndSettle();

    expect(applied, isNotNull);
    expect(applied!.surface[SurfaceType.dirt], closeTo(1.10, 0.001));
  });

  testWidgets('снежная кривая показывается с графиком и применяется', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([
        _city().toJson(),
        _snowWithBins().toJson(),
      ]),
    });

    FactorProfile? applied;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('open-calibration'),
                onPressed: () async {
                  applied = await Navigator.of(context).push<FactorProfile>(
                    MaterialPageRoute(
                      builder: (_) =>
                          CalibrationScreen(profile: FactorProfile.defaults()),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open-calibration')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('calibration-calculate')));
    await tester.pumpAndSettle();

    final snowCard = find.byKey(const ValueKey('calibration-snow-curve'));
    await tester.scrollUntilVisible(
      snowCard,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(snowCard, findsOneWidget);
    expect(find.text(AppStrings.calibrationSnowCurveTitle), findsOneWidget);
    expect(
      find.text(AppStrings.calibrationSnowCurveDescription),
      findsOneWidget,
    );
    expect(find.text(AppStrings.calibrationSnowCurveTempAxis), findsOneWidget);
    expect(find.text(AppStrings.calibrationSnowCurveDepthAxis), findsOneWidget);
    expect(
      find.byKey(const ValueKey('calibration-snow-curve-chart')),
      findsOneWidget,
    );

    final depthAxis = find.text(AppStrings.calibrationSnowCurveDepthAxis);
    await tester.ensureVisible(depthAxis);
    await tester.pumpAndSettle();
    await tester.tap(depthAxis);
    await tester.pumpAndSettle();
    final reference = tester.widget<Text>(
      find.byKey(const ValueKey('calibration-snow-curve-reference')),
    );
    expect(reference.data, contains('при температуре'));
    expect(find.textContaining('Форма по глубине не меняется'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('calibration-apply')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('calibration-apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('calibration-apply')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(AppStrings.calibrationSnowCurveTitle),
      findsWidgets,
    );
    await tester.tap(find.text('Применить'));
    await tester.pumpAndSettle();

    expect(applied, isNotNull);
    expect(
      applied!.snow.tempCoeff.at(-8),
      isNot(closeTo(FactorProfile.defaults().snow.tempCoeff.at(-8), 0.01)),
    );
  });

  testWidgets('галочка личной модели снимается и сохраняется', (tester) async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([
        _city().toJson(),
        _dirt().toJson(),
      ]),
    });
    await tester.pumpWidget(
      MaterialApp(home: CalibrationScreen(profile: FactorProfile.defaults())),
    );
    await tester.pumpAndSettle();

    final key = const ValueKey('calibration-track-model-city');
    expect(find.byKey(key), findsOneWidget);
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.calibrationTrackModelOff), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(CalibrationTrackStore.tracksKey);
    final list = jsonDecode(raw!) as List;
    final city = list.firstWhere((item) => (item as Map)['id'] == 'city');
    expect((city as Map)['modelEnabled'], isFalse);
  });

  testWidgets('DNF-трек исключается из модели и сохраняется', (tester) async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([
        _city().toJson(),
        _dirt().toJson(),
      ]),
    });
    await tester.pumpWidget(
      MaterialApp(home: CalibrationScreen(profile: FactorProfile.defaults())),
    );
    await tester.pumpAndSettle();

    final key = const ValueKey('calibration-track-dnf-city');
    expect(find.byKey(key), findsOneWidget);
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.calibrationDnfOn), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(CalibrationTrackStore.tracksKey);
    final list = jsonDecode(raw!) as List;
    final city =
        list.firstWhere((item) => (item as Map)['id'] == 'city') as Map;
    expect(city['isDnf'], isTrue);
    expect(city['modelEnabled'], isFalse);
  });

  testWidgets('асфальтовый эталон добавляется вручную', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(home: CalibrationScreen(profile: FactorProfile.defaults())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('calibration-add-city-manual')));
    await tester.pumpAndSettle();
    expect(
      find.text(AppStrings.calibrationManualReferenceTitle),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('manual-reference-distance')),
      '10',
    );
    await tester.enterText(
      find.byKey(const ValueKey('manual-reference-time')),
      '1:00:00',
    );
    await tester.tap(find.byKey(const ValueKey('manual-reference-add')));
    await tester.pumpAndSettle();

    expect(find.textContaining('10.0 км'), findsOneWidget);
    expect(find.textContaining('6:00/км'), findsWidgets);
    expect(
      find.textContaining(AppStrings.calibrationReference),
      findsOneWidget,
    );

    final stored = await SharedPreferences.getInstance();
    final saved = CalibrationTrack.tryFromJson(
      jsonDecode(stored.getString(CalibrationTrackStore.tracksKey)!).first,
    )!;
    expect(saved.scenario, CalibrationScenario.city);
    expect(saved.movingKm, closeTo(10, 1e-9));
    expect(saved.timedPaceSecPerKm, closeTo(360, 1e-6));
    expect(saved.flatPaceSecPerKm, closeTo(360, 1e-6));
  });

  testWidgets('тип обуви выбирается при загрузке и правится в карточке', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([_city().toJson()]),
    });
    await tester.pumpWidget(
      MaterialApp(home: CalibrationScreen(profile: FactorProfile.defaults())),
    );
    await tester.pumpAndSettle();

    // Перед выбором файлов спрашиваем обувь; отменяем, чтобы не дёргать
    // платформенный pickер в тесте.
    final addCity = find.byKey(const ValueKey('calibration-add-city'));
    await tester.ensureVisible(addCity);
    await tester.pumpAndSettle();
    await tester.tap(addCity);
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.calibrationShoesTitle), findsOneWidget);
    expect(find.text(AppStrings.shoeTrail), findsOneWidget);
    await tester.tap(find.text(AppStrings.cancel));
    await tester.pumpAndSettle();

    final shoe = find.byKey(const ValueKey('calibration-track-shoe-city'));
    await tester.ensureVisible(shoe);
    await tester.pumpAndSettle();
    await tester.tap(shoe);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.shoeRoad));
    await tester.tap(find.byKey(const ValueKey('calibration-shoes-apply')));
    await tester.pumpAndSettle();

    expect(find.textContaining(AppStrings.shoeRoad), findsWidgets);
    final stored = await SharedPreferences.getInstance();
    final saved = CalibrationTrack.tryFromJson(
      jsonDecode(stored.getString(CalibrationTrackStore.tracksKey)!).first,
    );
    expect(saved!.shoe, ShoeKind.road);
  });
}
