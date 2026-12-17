import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/plan_math.dart';
import 'package:ultra_run_calc/features/pace/pace_gpx_import_ui.dart';
import 'package:ultra_run_calc/features/pace/pace_prediction.dart';
import 'package:ultra_run_calc/features/pace/reference_tracks.dart';

Future<void> _openDialog(
  WidgetTester tester, {
  required void Function(PlanInputChoice?) onResult,
  PlanInputDraft draft = const PlanInputDraft(),
  PacePrediction? prediction,
  PacePrediction? standardPrediction,
  PacePrediction? endurancePrediction,
  PersonalModelSelection modelSelection = PersonalModelSelection.standard,
  ValueChanged<PersonalModelSelection>? onModelSelectionChanged,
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
                  standardPrediction: standardPrediction,
                  endurancePrediction: endurancePrediction,
                  modelSelection: modelSelection,
                  onModelSelectionChanged: onModelSelectionChanged,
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

    await tester.tap(find.text('Из асфальта/истории'));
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

  testWidgets('диалог занимает весь экран', (tester) async {
    await _openDialog(tester, onResult: (_) {});

    expect(find.byType(AlertDialog), findsNothing);
    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);

    final size = tester.getSize(dialog);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(size.width, closeTo(screen.width, 0.5));
    expect(size.height, closeTo(screen.height, 0.5));
  });

  testWidgets('подписи режимов видны в кнопках целиком на узком экране', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320 * 2, 640 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await _openDialog(tester, onResult: (_) {});
    expect(tester.takeException(), isNull);

    for (final label in [
      AppStrings.paceInputModeFlat,
      AppStrings.paceInputModeAdjusted,
    ]) {
      final text = find.text(label);
      expect(text, findsOneWidget);
      final button = find.ancestor(
        of: text,
        matching: find.byType(OutlinedButton),
      );
      expect(button, findsOneWidget);
      final buttonSize = tester.getSize(button);
      final textSize = tester.getSize(text);
      expect(textSize.width, lessThanOrEqualTo(buttonSize.width));
      // Кнопка обнимает перенесённый текст, а не обрезает его.
      expect(buttonSize.height, greaterThan(textSize.height));
    }
  });

  testWidgets('перенесённая подпись режима рисуется полностью', (tester) async {
    tester.view.physicalSize = const Size(200 * 2, 640 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await _openDialog(tester, onResult: (_) {});
    expect(tester.takeException(), isNull);

    final label = AppStrings.paceInputModeAdjusted;
    final text = find.text(label);
    final paragraph = tester.renderObject<RenderParagraph>(text);

    // Строки не обрезаны: painter видит все переставленные строки.
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: label.length),
    );
    expect(boxes.length, greaterThan(1));
    for (final box in boxes) {
      expect(box.right, lessThanOrEqualTo(paragraph.size.width + 0.5));
      expect(box.bottom, lessThanOrEqualTo(paragraph.size.height + 0.5));
    }
    expect(paragraph.didExceedMaxLines, isFalse);

    final button = find.ancestor(
      of: text,
      matching: find.byType(OutlinedButton),
    );
    expect(
      tester.getSize(button).height,
      greaterThanOrEqualTo(paragraph.size.height),
    );
  });

  testWidgets('режим с поправкой: темп, стоянки и время', (tester) async {
    PlanInputChoice? result;
    await _openDialog(
      tester,
      onResult: (value) => result = value,
      draft: const PlanInputDraft(
        mode: PlanInputMode.withAdjustment,
        paceSecPerKm: 360,
      ),
    );

    expect(_text(tester, 'plan-input-adjusted-pace'), '6:00');
    expect(_text(tester, 'plan-input-adjusted-time'), '3:00');

    await tester.enterText(
      find.byKey(const ValueKey('plan-input-adjusted-pace')),
      '6:30',
    );
    await tester.pumpAndSettle();
    expect(_text(tester, 'plan-input-adjusted-time'), '3:15');

    await tester.enterText(
      find.byKey(const ValueKey('plan-input-stops')),
      '30',
    );
    await tester.pumpAndSettle();
    expect(_text(tester, 'plan-input-adjusted-time'), '3:45');

    await tester.enterText(
      find.byKey(const ValueKey('plan-input-adjusted-time')),
      '4:00',
    );
    await tester.pumpAndSettle();
    expect(_text(tester, 'plan-input-adjusted-pace'), '7:00');

    await tester.tap(find.text('Пересчитать'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.mode, PlanInputMode.withAdjustment);
    expect(result!.stopsMin, 30);
    expect(result!.byTime, isTrue);
    expect(result!.value, 4 * 3600);
  });

  testWidgets('режим с поправкой: неверное время блокирует кнопку', (
    tester,
  ) async {
    await _openDialog(
      tester,
      onResult: (_) {},
      draft: const PlanInputDraft(
        mode: PlanInputMode.withAdjustment,
        paceSecPerKm: 360,
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('plan-input-adjusted-time')),
      '0:00',
    );
    await tester.pumpAndSettle();
    final apply = tester.widget<FilledButton>(
      find.byKey(const ValueKey('plan-input-apply')),
    );
    expect(apply.onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('plan-input-adjusted-time')),
      '3:30',
    );
    await tester.pumpAndSettle();
    final enabled = tester.widget<FilledButton>(
      find.byKey(const ValueKey('plan-input-apply')),
    );
    expect(enabled.onPressed, isNotNull);
  });

  testWidgets('плоские поля: пустой темп блокирует кнопку', (tester) async {
    await _openDialog(
      tester,
      onResult: (_) {},
      draft: const PlanInputDraft(mode: PlanInputMode.flatData, distanceKm: 10),
    );

    final apply = tester.widget<FilledButton>(
      find.byKey(const ValueKey('plan-input-apply')),
    );
    expect(apply.onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('plan-input-flat-pace')),
      '5:00',
    );
    await tester.pumpAndSettle();
    final enabled = tester.widget<FilledButton>(
      find.byKey(const ValueKey('plan-input-apply')),
    );
    expect(enabled.onPressed, isNotNull);
  });

  testWidgets('подпись прогноза показывает грубую и экстраполяцию', (
    tester,
  ) async {
    const prediction = PacePrediction(
      targetKm: 60,
      flatPaceSecPerKm: 360,
      exponent: 1.1,
      quality: PacePredictionQuality.rough,
      asphaltTracks: 1,
      trailTracks: 2,
      maxDataKm: 30,
      extrapolated: true,
      referenceKm: 21.097,
      referenceFlatPaceSecPerKm: 330,
    );

    await _openDialog(
      tester,
      onResult: (_) {},
      prediction: prediction,
      draft: const PlanInputDraft(
        mode: PlanInputMode.flatData,
        useTracks: true,
      ),
    );

    expect(
      find.textContaining(AppStrings.pacePredictionTrailBasis),
      findsOneWidget,
    );
    expect(find.textContaining(AppStrings.pacePredictionRough), findsOneWidget);
    expect(
      find.textContaining(AppStrings.pacePredictionExtrapolated),
      findsOneWidget,
    );
  });

  testWidgets('личная модель показывает треки, модель и ошибку', (
    tester,
  ) async {
    const prediction = PacePrediction(
      targetKm: 60,
      flatPaceSecPerKm: 360,
      exponent: 1.1,
      quality: PacePredictionQuality.strong,
      asphaltTracks: 0,
      trailTracks: 8,
      maxDataKm: 50,
      extrapolated: false,
      referenceKm: 60,
      referenceFlatPaceSecPerKm: 360,
      samplesUsed: 8,
      model: PacePredictionModel.kmEffort,
      looErrorPct: 0.06,
    );

    await _openDialog(
      tester,
      onResult: (_) {},
      prediction: prediction,
      draft: const PlanInputDraft(
        mode: PlanInputMode.flatData,
        useTracks: true,
      ),
    );

    expect(
      find.textContaining(AppStrings.pacePredictionTracksBasis),
      findsOneWidget,
    );
    expect(
      find.textContaining(AppStrings.pacePredictionModelKm),
      findsOneWidget,
    );
    expect(find.textContaining('6%'), findsOneWidget);
    expect(find.textContaining(AppStrings.pacePredictionRange), findsOneWidget);
    expect(
      find.textContaining(AppStrings.pacePredictionTrailBasis),
      findsNothing,
    );
  });

  testWidgets(
    'личная модель: переключатель моделей, поля заблокированы, Ригель не применяется',
    (tester) async {
      PlanInputChoice? result;
      PersonalModelSelection? selected;
      const standard = PacePrediction(
        targetKm: 30,
        flatPaceSecPerKm: 360,
        exponent: 1.1,
        quality: PacePredictionQuality.strong,
        asphaltTracks: 1,
        trailTracks: 3,
        maxDataKm: 45,
        extrapolated: false,
        referenceKm: 30,
        referenceFlatPaceSecPerKm: 360,
        samplesUsed: 4,
        model: PacePredictionModel.flat,
        looErrorPct: 0.05,
      );
      const endurance = PacePrediction(
        targetKm: 30,
        flatPaceSecPerKm: 375,
        exponent: 1.12,
        quality: PacePredictionQuality.strong,
        asphaltTracks: 1,
        trailTracks: 3,
        maxDataKm: 45,
        extrapolated: false,
        referenceKm: 30,
        referenceFlatPaceSecPerKm: 375,
        samplesUsed: 4,
        model: PacePredictionModel.endurance,
        looErrorPct: 0.07,
      );

      await _openDialog(
        tester,
        onResult: (value) => result = value,
        prediction: standard,
        standardPrediction: standard,
        endurancePrediction: endurance,
        onModelSelectionChanged: (value) => selected = value,
        draft: const PlanInputDraft(
          mode: PlanInputMode.flatData,
          useTracks: true,
        ),
      );

      expect(find.text(AppStrings.paceInputUseTracks), findsOneWidget);
      expect(find.text(AppStrings.paceInputModelSwitchHint), findsOneWidget);
      expect(
        find.byKey(const ValueKey('plan-input-model-selection')),
        findsOneWidget,
      );
      // Ошибка обычной модели меньше — корона у неё.
      expect(
        find.byKey(const ValueKey('plan-input-model-crown-standard')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('plan-input-model-crown-endurance')),
        findsNothing,
      );
      expect(
        find.byTooltip(AppStrings.personalModelRecommendedHint),
        findsOneWidget,
      );
      for (final key in [
        'plan-input-flat-distance',
        'plan-input-flat-pace',
        'plan-input-flat-time',
      ]) {
        final field = tester.widget<TextField>(find.byKey(ValueKey(key)));
        expect(field.enabled, isFalse, reason: key);
      }
      final riegel = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('plan-input-riegel')),
      );
      expect(riegel.value, isFalse);
      expect(riegel.onChanged, isNull);
      expect(
        find.textContaining(AppStrings.paceInputRiegelPersonalHint),
        findsOneWidget,
      );

      await tester.tap(find.text(AppStrings.personalModelChoiceEndurance));
      await tester.pumpAndSettle();
      expect(selected, PersonalModelSelection.endurance);
      expect(
        find.textContaining(AppStrings.pacePredictionModelEndurance),
        findsOneWidget,
      );
      expect(
        find.text(AppStrings.personalModelEnduranceFallback),
        findsNothing,
      );

      await tester.tap(find.text('Пересчитать'));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.reference!.riegel, isFalse);
      expect(result!.reference!.distanceKm, closeTo(30, 1e-9));
      expect(result!.reference!.timeSec, closeTo(375 * 30, 0.5));
      expect(result!.personalPrediction, same(endurance));
    },
  );

  testWidgets(
    'корона в плане у модели очков выносливости, если её ошибка меньше',
    (tester) async {
      const standard = PacePrediction(
        targetKm: 30,
        flatPaceSecPerKm: 360,
        exponent: 1.1,
        quality: PacePredictionQuality.strong,
        asphaltTracks: 1,
        trailTracks: 3,
        maxDataKm: 45,
        extrapolated: false,
        referenceKm: 30,
        referenceFlatPaceSecPerKm: 360,
        samplesUsed: 4,
        model: PacePredictionModel.flat,
        looErrorPct: 0.08,
      );
      const endurance = PacePrediction(
        targetKm: 30,
        flatPaceSecPerKm: 375,
        exponent: 1.12,
        quality: PacePredictionQuality.strong,
        asphaltTracks: 1,
        trailTracks: 3,
        maxDataKm: 45,
        extrapolated: false,
        referenceKm: 30,
        referenceFlatPaceSecPerKm: 375,
        samplesUsed: 4,
        model: PacePredictionModel.endurance,
        looErrorPct: 0.03,
      );

      await _openDialog(
        tester,
        onResult: (_) {},
        prediction: standard,
        standardPrediction: standard,
        endurancePrediction: endurance,
        draft: const PlanInputDraft(
          mode: PlanInputMode.flatData,
          useTracks: true,
        ),
      );

      expect(
        find.byKey(const ValueKey('plan-input-model-crown-endurance')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('plan-input-model-crown-standard')),
        findsNothing,
      );
    },
  );

  test('parsePaceInput: форматы и ошибки', () {
    expect(parsePaceInput('4:30'), 270);
    expect(parsePaceInput('4:5'), 245);
    expect(parsePaceInput('45'), 45 * 60);
    expect(parsePaceInput('430'), 270);
    expect(parsePaceInput('4'), 4 * 60);
    expect(parsePaceInput('4:30:00'), isNull);
    expect(parsePaceInput('4:99'), isNull);
    expect(parsePaceInput('-4:30'), isNull);
    expect(parsePaceInput('abc'), isNull);
    expect(parsePaceInput(''), isNull);
  });

  test('parseTimeInput: часы, минуты и секунды', () {
    expect(parseTimeInput('4:30'), 4 * 3600 + 30 * 60);
    expect(parseTimeInput('45:00'), 45 * 60);
    expect(parseTimeInput('2:10:30'), 2 * 3600 + 10 * 60 + 30);
    expect(parseTimeInput('90'), 90 * 60);
    expect(parseTimeInput('1:2:3:4'), 86400 + 2 * 3600 + 3 * 60 + 4);
    expect(parseTimeInput('4:99'), isNull);
    expect(parseTimeInput('1:2:99:4'), isNull);
    expect(parseTimeInput('abc'), isNull);
    expect(parseTimeInput(''), isNull);
  });

  test('formatTimeInput: секунды только при необходимости', () {
    expect(formatTimeInput(0), '0:00');
    expect(formatTimeInput(300), '0:05');
    expect(formatTimeInput(3600), '1:00');
    expect(formatTimeInput(3723), '1:02:03');
  });
}
