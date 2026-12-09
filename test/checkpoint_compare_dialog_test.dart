import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/checkpoint_matching.dart';
import 'package:ultra_run_calc/features/gpx/checkpoint_names.dart';
import 'package:ultra_run_calc/features/gpx/gpx_import.dart';
import 'package:ultra_run_calc/features/pace/pace_gpx_import_ui.dart';

CheckpointCandidate _candidate(String rawName, double km) {
  return CheckpointCandidate(
    rawName: rawName,
    name: normalizeCheckpointName(rawName),
    passes: [TrackPass(index: 0, distanceM: km * 1000, offsetFromTrackM: 5)],
    onTrack: true,
  );
}

void main() {
  testWidgets('внешнюю точку можно переназначить через выпадающий список', (
    tester,
  ) async {
    final first = _candidate('ПП Ширдау', 12);
    final second = _candidate('КП Двойка', 20);
    final suggestions = [
      ColumnSuggestion(
        column: 0,
        candidate: first,
        pass: first.passes.single,
        checked: false,
      ),
      const ColumnSuggestion(
        column: 1,
        candidate: null,
        pass: null,
        checked: false,
      ),
    ];
    List<ColumnChoice>? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              key: const ValueKey('open'),
              onPressed: () async {
                result = await showCheckpointCompareDialog(
                  context,
                  labels: const ['START', 'CP1'],
                  currentKm: const [0, 12],
                  suggestions: suggestions,
                  allCandidates: [first, second],
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(Dialog)),
      tester.view.physicalSize / tester.view.devicePixelRatio,
    );
    expect(
      find.byKey(const ValueKey('gpx-compare-choice-START')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('gpx-compare-choice-START')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20 км · КП Двойка'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.paceTrackCompareApply));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    final choices = result!;
    expect(choices[0].pass!.pass!.distanceM, 20000);
    expect(choices[0].pass!.candidate!.rawName, 'КП Двойка');
    expect(choices[1].pass, isNull);
  });

  testWidgets('отмеченная подсказка сохраняется без повторного выбора', (
    tester,
  ) async {
    final candidate = _candidate('ПП Ширдау', 12);
    final suggestions = [
      ColumnSuggestion(
        column: 0,
        candidate: candidate,
        pass: candidate.passes.single,
        checked: true,
      ),
    ];
    List<ColumnChoice>? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              key: const ValueKey('open'),
              onPressed: () async {
                result = await showCheckpointCompareDialog(
                  context,
                  labels: const ['CP1'],
                  currentKm: const [12],
                  suggestions: suggestions,
                  allCandidates: [candidate],
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();

    final checkbox = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('gpx-compare-CP1')),
    );
    expect(checkbox.value, isTrue);

    await tester.tap(find.text(AppStrings.paceTrackCompareApply));
    await tester.pumpAndSettle();

    expect(result!.single.pass!.pass!.distanceM, 12000);
  });
}
