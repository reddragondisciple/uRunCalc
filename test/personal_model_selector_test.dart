import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/pace/personal_model_selector.dart';
import 'package:ultra_run_calc/features/pace/reference_tracks.dart';
import 'package:ultra_run_calc/widgets/crown_icon.dart';

void main() {
  testWidgets('корона стоит у рекомендуемой модели и выбирает её', (
    tester,
  ) async {
    PersonalModelSelection? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PersonalModelSelector(
            selection: PersonalModelSelection.standard,
            recommended: PersonalModelSelection.endurance,
            crownKeyPrefix: 'test-model',
            onChanged: (value) => selected = value,
          ),
        ),
      ),
    );

    expect(find.byType(CrownIcon), findsOneWidget);
    expect(
      find.byKey(const ValueKey('test-model-crown-endurance')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('test-model-crown-standard')),
      findsNothing,
    );
    expect(
      find.byTooltip(AppStrings.personalModelRecommendedHint),
      findsOneWidget,
    );

    await tester.tap(find.text(AppStrings.personalModelChoiceEndurance));
    await tester.pumpAndSettle();
    expect(selected, PersonalModelSelection.endurance);
  });

  testWidgets('переключатель с короной помещается на узком экране', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320 * 2, 640 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: PersonalModelSelector(
              selection: PersonalModelSelection.endurance,
              recommended: PersonalModelSelection.endurance,
              crownKeyPrefix: 'test-model',
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('без рекомендации корона не показывается', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PersonalModelSelector(
            selection: PersonalModelSelection.standard,
            recommended: null,
            crownKeyPrefix: 'test-model',
            onChanged: (_) {},
          ),
        ),
      ),
    );

    expect(find.byType(CrownIcon), findsNothing);
    expect(
      find.byTooltip(AppStrings.personalModelRecommendedHint),
      findsNothing,
    );
  });
}
