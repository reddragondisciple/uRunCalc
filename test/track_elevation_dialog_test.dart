import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/pace/track_elevation_dialog.dart';

void main() {
  testWidgets('предупреждение показывает подсказку и чекбокс', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                result = await showTrackNoElevationDialog(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.paceTrackNoElevationTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey('track-elevation-hint-image')),
      findsOneWidget,
    );
    expect(find.text(AppStrings.paceTrackNoElevationHint), findsOneWidget);
    final checkbox = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('track-elevation-approximate')),
    );
    expect(checkbox.value, isTrue);

    await tester.tap(find.byKey(const ValueKey('track-elevation-approximate')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('track-elevation-continue')));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(find.text(AppStrings.paceTrackNoElevationTitle), findsNothing);
  });

  testWidgets('отмена не запускает импорт', (tester) async {
    bool? result = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                result = await showTrackNoElevationDialog(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.cancel));
    await tester.pumpAndSettle();

    expect(result, isNull);
  });
}
