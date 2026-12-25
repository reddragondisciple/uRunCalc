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

CalibrationTrack _city({String id = 'city'}) {
  return CalibrationTrack(
    id: id,
    name: 'city.gpx',
    kind: CalibrationTrackKind.asphalt,
    totalKm: 10,
    movingKm: 10,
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
  );
}

CalibrationTrack _dirt({String id = 'dirt', double pace = 330}) {
  return CalibrationTrack(
    id: id,
    name: '$id.gpx',
    kind: CalibrationTrackKind.trail,
    totalKm: 10,
    movingKm: 10,
    ascentM: 120,
    flatPaceSecPerKm: pace,
    classifiedShare: 1,
    classes: {
      SurfaceType.dirt: CalibrationAggregate(
        distanceM: 10000,
        flatSec: pace * 10,
      ),
    },
    createdAt: DateTime.utc(2026, 1, 2),
  );
}

CalibrationTrack _snowWithBins() {
  return CalibrationTrack(
    id: 'snow',
    name: 'snow.gpx',
    kind: CalibrationTrackKind.trail,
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

Future<void> _openScreen(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const ValueKey('open-calibration'),
              onPressed: () async {
                await Navigator.of(context).push<FactorProfile>(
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
}

void main() {
  testWidgets('калибровка показывает покрытие и применяет коэффициент', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([
        _city().toJson(),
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

    expect(find.text(AppStrings.calibrationTitle), findsOneWidget);
    expect(find.text(AppStrings.calibrationBaselineTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey('calibration-baseline-city')),
      findsOneWidget,
    );
    expect(find.text('Грунт'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('calibration-surface-dirt-dirt')),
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
    await tester.tap(find.text(AppStrings.apply));
    await tester.pumpAndSettle();

    expect(applied, isNotNull);
    expect(applied!.surface[SurfaceType.dirt], closeTo(1.10, 0.001));
  });

  testWidgets('для покрытия учитываются только отмеченные треки', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([
        _city().toJson(),
        _dirt(id: 'fast', pace: 330).toJson(),
        _dirt(id: 'slow', pace: 360).toJson(),
      ]),
    });
    await _openScreen(tester);

    await tester.ensureVisible(
      find.byKey(const ValueKey('calibration-surface-dirt-fast')),
    );
    await tester.tap(
      find.byKey(const ValueKey('calibration-surface-dirt-fast')),
    );
    await tester.pumpAndSettle();
    // Остаётся только медленный трек: 360 / 300 = 1.20.
    await tester.tap(find.byKey(const ValueKey('calibration-calculate')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('calibration-factor-dirt')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('1.20'), findsWidgets);

    await tester.ensureVisible(
      find.byKey(const ValueKey('calibration-surface-dirt-slow')),
    );
    await tester.tap(
      find.byKey(const ValueKey('calibration-surface-dirt-slow')),
    );
    await tester.pumpAndSettle();
    final calculate = tester.widget<FilledButton>(
      find.byKey(const ValueKey('calibration-calculate')),
    );
    expect(calculate.onPressed, isNull);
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
    expect(find.byKey(const ValueKey('calibration-snow-snow')), findsOneWidget);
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
      find.byKey(const ValueKey('calibration-snow-curve-chart')),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('calibration-apply')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('calibration-apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('calibration-apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.apply));
    await tester.pumpAndSettle();

    expect(applied, isNotNull);
    expect(
      applied!.snow.tempCoeff.at(-8),
      isNot(closeTo(FactorProfile.defaults().snow.tempCoeff.at(-8), 0.01)),
    );
  });

  testWidgets('без асфальтового трека расчёт недоступен', (tester) async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.tracksKey: jsonEncode([_dirt().toJson()]),
    });
    await _openScreen(tester);
    expect(find.text(AppStrings.calibrationNoBaseline), findsOneWidget);
    final calculate = tester.widget<FilledButton>(
      find.byKey(const ValueKey('calibration-calculate')),
    );
    expect(calculate.onPressed, isNull);
  });
}
