import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/pace_nutrition.dart';
import 'package:ultra_run_calc/features/pace/pace_nutrition_dialog.dart';

void main() {
  testWidgets('saves edited water norm for the selected basis', (tester) async {
    NutritionSettings? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('open'),
                onPressed: () async {
                  saved = await showDialog<NutritionSettings>(
                    context: context,
                    builder: (_) => const NutritionSettingsDialog(
                      settings: NutritionSettings.defaults,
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
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nutrition-basis-distance')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('nutrition-water-km')),
      '90',
    );
    await tester.tap(find.byKey(const ValueKey('nutrition-save')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.basis, NutritionBasis.distance);
    expect(saved!.waterPerKm, 90);
    expect(saved!.waterPerHour, NutritionSettings.defaults.waterPerHour);
  });

  testWidgets('dialog returns settings with mode, basis and display', (
    tester,
  ) async {
    NutritionSettings? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('open'),
                onPressed: () async {
                  saved = await showDialog<NutritionSettings>(
                    context: context,
                    builder: (_) => const NutritionSettingsDialog(
                      settings: NutritionSettings.defaults,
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
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nutrition-mode-expenditure')));
    await tester.tap(find.byKey(const ValueKey('nutrition-basis-distance')));
    await tester.tap(find.byKey(const ValueKey('nutrition-display-gels')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('nutrition-weight')), findsOneWidget);
    expect(find.byKey(const ValueKey('nutrition-water-km')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('nutrition-weight')),
      '80',
    );
    await tester.tap(find.byKey(const ValueKey('nutrition-save')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.mode, NutritionMode.expenditure);
    expect(saved!.basis, NutritionBasis.distance);
    expect(saved!.display, NutritionDisplay.gels);
    expect(saved!.weightKg, 80);
  });

  testWidgets('reset returns defaults', (tester) async {
    NutritionSettings? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('open'),
                onPressed: () async {
                  saved = await showDialog<NutritionSettings>(
                    context: context,
                    builder: (_) => NutritionSettingsDialog(
                      settings: NutritionSettings.defaults.copyWith(
                        basis: NutritionBasis.distance,
                        display: NutritionDisplay.calories,
                        waterPerKm: 120,
                      ),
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
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nutrition-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nutrition-save')));
    await tester.pumpAndSettle();

    expect(saved!.basis, NutritionBasis.time);
    expect(saved!.display, NutritionDisplay.carbs);
    expect(saved!.waterPerKm, NutritionSettings.defaults.waterPerKm);
  });
}
