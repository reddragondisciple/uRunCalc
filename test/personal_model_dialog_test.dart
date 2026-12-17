import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/calibration_store.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/personal_model_dialog.dart';
import 'package:ultra_run_calc/features/pace/reference_tracks.dart';

CalibrationTrack _track({
  required String id,
  required double km,
  required double ascent,
  required double pace,
  required DateTime date,
  bool modelEnabled = true,
  double? startLat,
  double? startLon,
  double? finishLat,
  double? finishLon,
}) {
  return CalibrationTrack(
    id: id,
    name: id,
    scenario: CalibrationScenario.dirtDry,
    totalKm: km,
    movingKm: km,
    ascentM: ascent,
    flatPaceSecPerKm: pace,
    classifiedShare: 0,
    movingSec: pace * km,
    startLat: startLat,
    startLon: startLon,
    finishLat: finishLat,
    finishLon: finishLon,
    classes: const {},
    createdAt: date,
    modelEnabled: modelEnabled,
  );
}

void main() {
  testWidgets('диалог показывает треки, пересчитывает и сохраняет', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final tracks = [
      _track(
        id: 'short',
        km: 20,
        ascent: 400,
        pace: 380,
        date: DateTime(2025, 5, 1),
        startLat: 55.1,
        startLon: 37.1,
        finishLat: 55.001,
        finishLon: 37.001,
      ),
      _track(
        id: 'long',
        km: 60,
        ascent: 3000,
        pace: 500,
        date: DateTime(2026, 5, 1),
        startLat: 55.0,
        startLon: 37.0,
        finishLat: 55.0,
        finishLon: 37.0,
      ),
      _track(
        id: 'repeat',
        km: 61,
        ascent: 3000,
        pace: 505,
        date: DateTime(2025, 5, 1),
        startLat: 54.9,
        startLon: 36.9,
        finishLat: 55.0,
        finishLon: 37.0,
      ),
    ];
    bool? applied;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('open-model'),
                onPressed: () async {
                  applied = await showDialog<bool>(
                    context: context,
                    builder: (_) => PersonalModelDialog(
                      tracks: tracks,
                      profile: FactorProfile.defaults(),
                      targetKm: 60,
                      targetAscentM: 3000,
                      targetFinishLat: 55.0,
                      targetFinishLon: 37.0,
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

    await tester.tap(find.byKey(const ValueKey('open-model')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.personalModelTitle), findsOneWidget);
    expect(find.textContaining('3 трека в модели'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('personal-model-track-long')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('personal-model-track-repeat')),
      findsOneWidget,
    );
    expect(
      find.textContaining(AppStrings.personalModelRepeat(1)),
      findsNWidgets(2),
    );
    expect(find.textContaining('тот же финиш'), findsWidgets);
    expect(
      find.byKey(const ValueKey('personal-model-track-short')),
      findsOneWidget,
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey('personal-model-track-short')),
    );
    await tester.tap(find.byKey(const ValueKey('personal-model-track-short')));
    await tester.pumpAndSettle();

    final tile = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('personal-model-track-short')),
    );
    expect(tile.value, isFalse);
    expect(find.textContaining('2 трека в модели'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('personal-model-apply')));
    await tester.pumpAndSettle();

    expect(applied, isTrue);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(CalibrationTrackStore.tracksKey);
    final list = jsonDecode(raw!) as List;
    final short = list.firstWhere((item) => (item as Map)['id'] == 'short');
    expect((short as Map)['modelEnabled'], isFalse);
  });

  testWidgets('переключатель моделей показывает сравнение и сохраняет выбор', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final tracks = [
      _track(
        id: 'long',
        km: 60,
        ascent: 3000,
        pace: 500,
        date: DateTime(2026, 5, 1),
      ),
      _track(
        id: 'repeat',
        km: 61,
        ascent: 3000,
        pace: 505,
        date: DateTime(2025, 5, 1),
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('open-model'),
                onPressed: () {
                  showDialog<bool>(
                    context: context,
                    builder: (_) => PersonalModelDialog(
                      tracks: tracks,
                      profile: FactorProfile.defaults(),
                      targetKm: 60,
                      targetAscentM: 3000,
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
    await tester.tap(find.byKey(const ValueKey('open-model')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('personal-model-selection')),
      findsOneWidget,
    );
    // Сегментов нет — доступна только обычная модель, она и рекомендована.
    expect(
      find.byKey(const ValueKey('personal-model-crown-standard')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('personal-model-crown-endurance')),
      findsNothing,
    );
    expect(
      find.textContaining(AppStrings.personalModelComparisonTitle),
      findsOneWidget,
    );
    expect(
      find.textContaining(AppStrings.personalModelComparisonUnavailable),
      findsOneWidget,
    );

    await tester.tap(find.text(AppStrings.personalModelChoiceEndurance));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(AppStrings.personalModelEnduranceFallback),
      findsOneWidget,
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey('personal-model-apply')),
    );
    await tester.tap(find.byKey(const ValueKey('personal-model-apply')));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(CalibrationTrackStore.personalModelSelectionKey),
      PersonalModelSelection.endurance.name,
    );
  });

  testWidgets('можно добавить ручной результат без GPX', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final tracks = [
      _track(
        id: 'long',
        km: 60,
        ascent: 3000,
        pace: 500,
        date: DateTime(2026, 5, 1),
        startLat: 55.0,
        startLon: 37.0,
        finishLat: 55.0,
        finishLon: 37.0,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('open-model'),
                onPressed: () {
                  showDialog<bool>(
                    context: context,
                    builder: (_) => PersonalModelDialog(
                      tracks: tracks,
                      profile: FactorProfile.defaults(),
                      targetKm: 60,
                      targetAscentM: 3000,
                      targetFinishLat: 55.0,
                      targetFinishLon: 37.0,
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

    await tester.tap(find.byKey(const ValueKey('open-model')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('personal-model-add-manual')),
    );
    await tester.tap(find.byKey(const ValueKey('personal-model-add-manual')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.personalModelManualTitle), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('personal-model-manual-time')),
      '5:02:52',
    );
    await tester.enterText(
      find.byKey(const ValueKey('personal-model-manual-date')),
      '2025-12-21',
    );
    await tester.enterText(
      find.byKey(const ValueKey('personal-model-manual-flat')),
      '6:17',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('personal-model-manual-add')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('personal-model-manual-add')));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(
        CheckboxListTile,
        AppStrings.personalModelManualDefaultName,
      ),
      findsOneWidget,
    );
  });
}
