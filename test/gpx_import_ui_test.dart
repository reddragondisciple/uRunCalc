import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/checkpoint_matching.dart';
import 'package:ultra_run_calc/features/gpx/checkpoint_names.dart';
import 'package:ultra_run_calc/features/gpx/gpx_import.dart';
import 'package:ultra_run_calc/features/gpx/gpx_parser.dart';
import 'package:ultra_run_calc/features/pace/pace_gpx_import_ui.dart';

CheckpointCandidate _candidate(String name, List<double> passKm) {
  return CheckpointCandidate(
    rawName: name,
    name: CheckpointName(
      labels: const [],
      suffixNote: '',
      kind: CheckpointKind.numbered,
    ),
    passes: [
      for (var i = 0; i < passKm.length; i++)
        TrackPass(index: i, distanceM: passKm[i] * 1000, offsetFromTrackM: 0),
    ],
    onTrack: true,
  );
}

ColumnSuggestion _suggestion(int column, CheckpointCandidate? candidate) {
  return ColumnSuggestion(
    column: column,
    candidate: candidate,
    pass: candidate?.passes.first,
    checked: true,
  );
}

/// Открывает диалог из кнопки и складывает результат в [done].
Future<void> _openDialog(
  WidgetTester tester,
  Future<Object?> Function(BuildContext context) open,
  void Function(Object? value) done,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async => done(await open(context)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Подмена системного диалога выбора файла.
class _FakeFileSelector extends FileSelectorPlatform {
  _FakeFileSelector({this.single, this.multiple, this.error});

  final XFile? single;
  final List<XFile>? multiple;
  final Object? error;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    if (error != null) throw error!;
    return single;
  }

  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    if (error != null) throw error!;
    return multiple ?? const [];
  }
}

XFile _gpxFile(String path, String content) {
  return XFile.fromData(Uint8List.fromList(utf8.encode(content)), path: path);
}

void main() {
  group('режим импорта и подтверждения', () {
    testWidgets('выбор «только финиш» и «финиш + чекпойнты»', (tester) async {
      Object? result = 'init';
      await _openDialog(
        tester,
        showImportModeDialog,
        (value) => result = value,
      );
      expect(find.text(AppStrings.paceTrackImportModeTitle), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('gpx-mode-finish')));
      await tester.pumpAndSettle();
      expect(result, GpxImportMode.finishOnly);

      await _openDialog(
        tester,
        showImportModeDialog,
        (value) => result = value,
      );
      await tester.tap(find.byKey(const ValueKey('gpx-mode-checkpoints')));
      await tester.pumpAndSettle();
      expect(result, GpxImportMode.checkpoints);

      // Закрытие диалога мимо кнопок ничего не выбирает.
      await _openDialog(
        tester,
        showImportModeDialog,
        (value) => result = value,
      );
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });

    testWidgets('замена трека: «Заменить» и «Отмена»', (tester) async {
      Object? result;
      await _openDialog(
        tester,
        confirmTrackOverwrite,
        (value) => result = value,
      );
      expect(
        find.text(AppStrings.paceTrackImportOverwriteTitle),
        findsOneWidget,
      );
      await tester.tap(find.text(AppStrings.paceTrackImportReplace));
      await tester.pumpAndSettle();
      expect(result, isTrue);

      await _openDialog(
        tester,
        confirmTrackOverwrite,
        (value) => result = value,
      );
      await tester.tap(find.text(AppStrings.cancel));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });

    testWidgets('разблокировка перед импортом', (tester) async {
      Object? result;
      await _openDialog(
        tester,
        confirmUnlockForImport,
        (value) => result = value,
      );
      expect(find.text(AppStrings.paceTrackImportNeedsUnlock), findsOneWidget);
      await tester.tap(find.text(AppStrings.paceTrackImportUnlockAction));
      await tester.pumpAndSettle();
      expect(result, isTrue);

      await _openDialog(
        tester,
        confirmUnlockForImport,
        (value) => result = value,
      );
      await tester.tap(find.text(AppStrings.cancel));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });

    testWidgets('вопрос о старте трека', (tester) async {
      Object? result;
      await _openDialog(tester, askTrackStart, (value) => result = value);
      expect(find.text(AppStrings.paceTrackStartPromptTitle), findsOneWidget);
      await tester.tap(find.text(AppStrings.paceTrackStartAtPoint));
      await tester.pumpAndSettle();
      expect(result, TrackStartChoice.nearestPoint);

      await _openDialog(tester, askTrackStart, (value) => result = value);
      await tester.tap(find.text(AppStrings.paceTrackStartAsIs));
      await tester.pumpAndSettle();
      expect(result, TrackStartChoice.trackAsIs);
    });

    test('тексты ошибок импорта', () {
      expect(
        importErrorText(GpxImportError.finishBeforeLastCheckpoint),
        AppStrings.paceTrackImportFinishBeforeLast,
      );
      expect(
        importErrorText(GpxImportError.nonMonotonicDistances),
        AppStrings.paceTrackImportNonMonotonic,
      );
    });
  });

  group('сравнение чекпойнтов', () {
    testWidgets('флажки применяются и снимаются', (tester) async {
      final first = _candidate('ПП 1', [10.5]);
      final second = _candidate('ПП 2', [20.5]);
      final suggestions = [_suggestion(1, first), _suggestion(2, second)];
      Object? result;
      await _openDialog(
        tester,
        (context) => showCheckpointCompareDialog(
          context,
          labels: const ['ПП 1', 'ПП 2'],
          currentKm: const [10, 20],
          suggestions: suggestions,
        ),
        (value) => result = value,
      );

      expect(find.text(AppStrings.paceTrackCompareTitle), findsOneWidget);
      expect(find.textContaining('ПП 1: 10.50 км'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('gpx-compare-ПП 2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.paceTrackCompareApply));
      await tester.pumpAndSettle();

      final choices = result! as List<ColumnChoice>;
      expect(choices[0].pass, isNotNull);
      expect(choices[0].pass!.pass!.distanceM, closeTo(10500, 1e-9));
      expect(choices[1].pass, isNull);
    });

    testWidgets('отмена возвращает null', (tester) async {
      Object? result = 'init';
      await _openDialog(
        tester,
        (context) => showCheckpointCompareDialog(
          context,
          labels: const ['ПП 1'],
          currentKm: const [10],
          suggestions: [
            _suggestion(1, _candidate('ПП 1', [10])),
          ],
        ),
        (value) => result = value,
      );
      await tester.tap(find.text(AppStrings.cancel));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });

    testWidgets('без совпадения флажок недоступен', (tester) async {
      await _openDialog(
        tester,
        (context) => showCheckpointCompareDialog(
          context,
          labels: const ['ПП 1'],
          currentKm: const [10],
          suggestions: [_suggestion(1, null)],
        ),
        (_) {},
      );

      final tile = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('gpx-compare-ПП 1')),
      );
      expect(tile.value, isFalse);
      expect(tile.onChanged, isNull);
      expect(find.text(AppStrings.paceTrackCompareNoMatch), findsOneWidget);
    });

    testWidgets('список проходок выбирает нужную точку', (tester) async {
      final loop = _candidate('ПП 5', [30.1, 60.2]);
      Object? result;
      await _openDialog(
        tester,
        (context) => showCheckpointCompareDialog(
          context,
          labels: const ['ПП 5'],
          currentKm: const [30],
          suggestions: [_suggestion(1, loop)],
          allCandidates: [loop],
        ),
        (value) => result = value,
      );

      final dropdown = find.byKey(const ValueKey('gpx-compare-choice-ПП 5'));
      expect(dropdown, findsOneWidget);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('60.2 км').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.paceTrackCompareApply));
      await tester.pumpAndSettle();

      final choices = result! as List<ColumnChoice>;
      expect(choices.single.pass!.pass!.distanceM, closeTo(60200, 1e-9));
    });

    testWidgets('«нет совпадения» снимает выбор', (tester) async {
      final loop = _candidate('ПП 5', [30.1]);
      Object? result;
      await _openDialog(
        tester,
        (context) => showCheckpointCompareDialog(
          context,
          labels: const ['ПП 5'],
          currentKm: const [30],
          suggestions: [_suggestion(1, loop)],
          allCandidates: [loop],
        ),
        (value) => result = value,
      );

      await tester.tap(find.byKey(const ValueKey('gpx-compare-choice-ПП 5')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.paceTrackCompareNoMatch).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.paceTrackCompareApply));
      await tester.pumpAndSettle();

      final choices = result! as List<ColumnChoice>;
      expect(choices.single.pass, isNull);
    });

    testWidgets('флажок после «нет совпадения» берёт первую проходку', (
      tester,
    ) async {
      final loop = _candidate('ПП 5', [30.1, 60.2]);
      Object? result;
      await _openDialog(
        tester,
        (context) => showCheckpointCompareDialog(
          context,
          labels: const ['ПП 5'],
          currentKm: const [30],
          suggestions: [_suggestion(1, loop)],
          allCandidates: [loop],
        ),
        (value) => result = value,
      );

      await tester.tap(find.byKey(const ValueKey('gpx-compare-choice-ПП 5')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.paceTrackCompareNoMatch).last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('gpx-compare-ПП 5')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.paceTrackCompareApply));
      await tester.pumpAndSettle();

      final choices = result! as List<ColumnChoice>;
      expect(choices.single.pass!.pass!.distanceM, closeTo(30100, 1e-9));
    });
  });

  group('выбор файла трека', () {
    late FileSelectorPlatform original;

    setUp(() => original = FileSelectorPlatform.instance);
    tearDown(() => FileSelectorPlatform.instance = original);

    test('возвращает имя и содержимое файла', () async {
      FileSelectorPlatform.instance = _FakeFileSelector(
        single: _gpxFile('tracks/main.gpx', '<gpx/>'),
      );
      final picked = await TrackFilePicker.pick();
      expect(picked, isNotNull);
      expect(picked!.name, 'main.gpx');
      expect(picked.content, '<gpx/>');
    });

    test('отмена выбора возвращает null', () async {
      FileSelectorPlatform.instance = _FakeFileSelector();
      expect(await TrackFilePicker.pick(), isNull);
    });

    test('ошибка системного диалога переводится в понятный текст', () async {
      FileSelectorPlatform.instance = _FakeFileSelector(
        error: StateError('no dialog'),
      );
      expect(
        TrackFilePicker.pick(),
        throwsA(
          isA<TrackFilePickException>().having(
            (error) => error.message,
            'message',
            AppStrings.paceTrackReadError,
          ),
        ),
      );
    });

    test('файл больше лимита не читается', () async {
      FileSelectorPlatform.instance = _FakeFileSelector(
        single: XFile.fromData(
          Uint8List.fromList(const [1]),
          path: 'big.gpx',
          length: gpxMaxBytes + 1,
        ),
      );
      expect(
        TrackFilePicker.pick(),
        throwsA(
          isA<TrackFilePickException>().having(
            (error) => error.message,
            'message',
            AppStrings.paceTrackFileTooLarge,
          ),
        ),
      );
    });

    test('нечитаемый файл даёт ошибку чтения', () async {
      FileSelectorPlatform.instance = _FakeFileSelector(
        single: XFile('missing-track-file.gpx'),
      );
      expect(
        TrackFilePicker.pick(),
        throwsA(
          isA<TrackFilePickException>().having(
            (error) => error.message,
            'message',
            AppStrings.paceTrackReadError,
          ),
        ),
      );
    });

    test('pickMany читает все выбранные файлы', () async {
      FileSelectorPlatform.instance = _FakeFileSelector(
        multiple: [
          _gpxFile('a.gpx', '<gpx>a</gpx>'),
          _gpxFile('b.gpx', '<gpx>b</gpx>'),
        ],
      );
      final picked = await TrackFilePicker.pickMany();
      expect(picked.map((file) => file.name), ['a.gpx', 'b.gpx']);
      expect(picked.map((file) => file.content), [
        '<gpx>a</gpx>',
        '<gpx>b</gpx>',
      ]);
    });

    test('pickMany без выбора возвращает пустой список', () async {
      FileSelectorPlatform.instance = _FakeFileSelector();
      expect(await TrackFilePicker.pickMany(), isEmpty);
    });

    test('pickMany переводит ошибку диалога', () async {
      FileSelectorPlatform.instance = _FakeFileSelector(
        error: StateError('no dialog'),
      );
      expect(
        TrackFilePicker.pickMany(),
        throwsA(
          isA<TrackFilePickException>().having(
            (error) => error.message,
            'message',
            AppStrings.paceTrackReadError,
          ),
        ),
      );
    });
  });
}
