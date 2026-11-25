import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/plan_math.dart';
import 'package:ultra_run_calc/features/pace/pace_gpx_import_ui.dart';
import 'package:ultra_run_calc/features/pace/pace_prediction.dart';

Future<void> _openDialog(
  WidgetTester tester, {
  required void Function(PlanInputChoice?) onResult,
  PlanInputDraft draft = const PlanInputDraft(),
  PacePrediction? prediction,
  PlanPreviewBuilder? previewFor,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              onResult(
                await showPlanInputDialog(
                  context,
                  routeKm: 30,
                  draft: draft,
                  prediction: prediction,
                  previewFor:
                      previewFor ??
                      (choice) => '${choice.mode.name} ${choice.stopsMin}',
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, String key) {
  final field = tester.widget<TextField>(find.byKey(ValueKey(key)));
  return field.controller!.text;
}

void main() {
  testWidgets('диалог: режимы, стоянки и предпросмотр', (tester) async {
    PlanInputChoice? result;
    await _openDialog(
      tester,
      onResult: (value) => result = value,
      draft: const PlanInputDraft(distanceKm: 10, paceSecPerKm: 300),
    );

    expect(find.text('Как считать план?'), findsOneWidget);
    expect(find.text('withAdjustment 0'), findsOneWidget);

    await tester.tap(find.text('Плоские данные'));
    await tester.pumpAndSettle();
    expect(find.text('flatData 0'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('plan-input-stops')),
      '45',
    );
    await tester.pumpAndSettle();
    expect(find.text('flatData 45'), findsOneWidget);

    await tester.tap(find.text('Пересчитать'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.mode, PlanInputMode.flatData);
    expect(result!.stopsMin, 45);
    expect(result!.reference, isNotNull);
  });

  testWidgets('плоские поля: приоритет время → темп, темп → время', (
    tester,
  ) async {
    await _openDialog(
      tester,
      onResult: (_) {},
      draft: const PlanInputDraft(
        mode: PlanInputMode.flatData,
        distanceKm: 10,
        paceSecPerKm: 300,
      ),
    );

    expect(_text(tester, 'plan-input-flat-distance'), '10');
    expect(_text(tester, 'plan-input-flat-pace'), '5:00');
    expect(_text(tester, 'plan-input-flat-time'), '0:50');

    // Правка времени пересчитывает темп.
    await tester.enterText(
      find.byKey(const ValueKey('plan-input-flat-time')),
      '1:00:00',
    );
    await tester.pumpAndSettle();
    expect(_text(tester, 'plan-input-flat-pace'), '6:00');

    // Правка темпа пересчитывает время.
    await tester.enterText(
      find.byKey(const ValueKey('plan-input-flat-pace')),
      '5:30',
    );
    await tester.pumpAndSettle();
    expect(_text(tester, 'plan-input-flat-time'), '0:55');

    // Правка дистанции пересчитывает время по текущему темпу.
    await tester.enterText(
      find.byKey(const ValueKey('plan-input-flat-distance')),
      '20',
    );
    await tester.pumpAndSettle();
    expect(_text(tester, 'plan-input-flat-time'), '1:50');
    expect(_text(tester, 'plan-input-flat-pace'), '5:30');
  });

  testWidgets('селектор дистанций стоит в строке дистанции', (tester) async {
    await _openDialog(
      tester,
      onResult: (_) {},
      draft: const PlanInputDraft(
        mode: PlanInputMode.flatData,
        distanceKm: 10,
        paceSecPerKm: 300,
      ),
    );

    final distance = find.byKey(const ValueKey('plan-input-flat-distance'));
    final presets = find.byKey(const ValueKey('plan-input-distance-presets'));
    final presetRow = find
        .ancestor(of: presets, matching: find.byType(Row))
        .first;
    expect(find.descendant(of: presetRow, matching: distance), findsOneWidget);
  });

  testWidgets('пресет дистанции подставляет марафон', (tester) async {
    await _openDialog(
      tester,
      onResult: (_) {},
      draft: const PlanInputDraft(
        mode: PlanInputMode.flatData,
        distanceKm: 10,
        paceSecPerKm: 300,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('plan-input-distance-presets')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('plan-input-distance-preset-42.195')),
    );
    await tester.pumpAndSettle();

    expect(_text(tester, 'plan-input-flat-distance'), '42.195');
    expect(_text(tester, 'plan-input-flat-pace'), '5:00');
    expect(_text(tester, 'plan-input-flat-time'), '3:30:59');
  });

  testWidgets('треки заполняют три поля и включают Ригель', (tester) async {
    PlanInputChoice? result;
    const prediction = PacePrediction(
      targetKm: 30,
      flatPaceSecPerKm: 340,
      exponent: 1.1,
      quality: PacePredictionQuality.strong,
      asphaltTracks: 3,
      trailTracks: 1,
      maxDataKm: 45,
      extrapolated: false,
      referenceKm: 21.097,
      referenceFlatPaceSecPerKm: 330,
    );

    await _openDialog(
      tester,
      onResult: (value) => result = value,
      prediction: prediction,
      draft: const PlanInputDraft(mode: PlanInputMode.flatData),
    );

    expect(find.textContaining('Нет асфальтовых треков'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('plan-input-use-tracks')));
    await tester.pumpAndSettle();

    expect(_text(tester, 'plan-input-flat-distance'), '21.097');
    expect(_text(tester, 'plan-input-flat-pace'), '5:30');
    expect(_text(tester, 'plan-input-flat-time'), '1:56:02');

    await tester.tap(find.text('Пересчитать'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.reference!.distanceKm, closeTo(21.097, 1e-9));
    expect(result!.reference!.timeSec, closeTo(6962, 0.5));
    expect(result!.reference!.riegel, isTrue);
    expect(result!.reference!.exponent, closeTo(1.1, 1e-9));
  });

  testWidgets('Ригель по умолчанию включён, его можно выключить', (
    tester,
  ) async {
    PlanInputChoice? result;
    await _openDialog(
      tester,
      onResult: (value) => result = value,
      draft: const PlanInputDraft(
        mode: PlanInputMode.flatData,
        distanceKm: 10,
        paceSecPerKm: 300,
      ),
    );

    final riegel = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('plan-input-riegel')),
    );
    expect(riegel.value, isTrue);

    await tester.tap(find.byKey(const ValueKey('plan-input-riegel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пересчитать'));
    await tester.pumpAndSettle();

    expect(result!.reference!.riegel, isFalse);
    expect(result!.reference!.exponent, pacePredictionPriorExponent);
  });

  testWidgets('отмена возвращает null', (tester) async {
    PlanInputChoice? result = const PlanInputChoice(
      mode: PlanInputMode.flatData,
      stopsMin: 0,
    );
    await _openDialog(tester, onResult: (value) => result = value);

    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  test('parseRaceDuration: форматы и ошибки', () {
    expect(parseRaceDuration('4:16'), 4 * 3600 + 16 * 60);
    expect(parseRaceDuration('4:16:30'), 4 * 3600 + 16 * 60 + 30);
    expect(parseRaceDuration('1:02:03:04'), 86400 + 2 * 3600 + 3 * 60 + 4);
    expect(parseRaceDuration('4:99'), isNull);
    expect(parseRaceDuration('4:16:99'), isNull);
    expect(parseRaceDuration('abc'), isNull);
    expect(parseRaceDuration(''), isNull);
  });
}
