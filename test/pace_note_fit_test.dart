import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/main.dart';

void main() {
  setUpAll(() async {
    final data = await rootBundle.load('assets/fonts/DejaVuSans.ttf');
    final loader = FontLoader('Roboto')
      ..addFont(Future.value(ByteData.sublistView(data)));
    await loader.load();
  });

  Future<void> pumpUltra(
    WidgetTester tester, {
    required int columns,
    required String note,
    double textScale = 1.15,
  }) async {
    // Ширина телефона из жалобы: 360 dp, десять колонок дают клетку ~26 px.
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final notes = List<String>.filled(columns, '');
    notes[0] = note;
    SharedPreferences.setMockInitialValues({
      'app_mode_v1': 'simple',
      'ultra_state_v1': jsonEncode({
        'tables': {
          'GRUT': {
            'T100': {
              'columns': columns,
              'fitTable': true,
              'seeded': true,
              'notes': notes,
            },
          },
        },
      }),
    });
    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mode-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ultra').last);
    await tester.pumpAndSettle();
  }

  /// Текст заметки в первой колонке: подпись ПП рисуется шрифтом 30.
  Text noteText(WidgetTester tester) {
    final texts = tester.widgetList<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('pace-note-0')),
        matching: find.byType(Text),
      ),
    );
    return texts.firstWhere((text) => text.style?.fontSize != 30.0);
  }

  int noteLineCount(WidgetTester tester) {
    final data = noteText(tester).data!;
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byKey(const ValueKey('pace-note-0')),
        matching: find.text(data),
      ),
    );
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: data.length),
    );
    return boxes.length;
  }

  testWidgets('заметка «Вода» остаётся одной строкой при 10 колонках', (
    tester,
  ) async {
    await pumpUltra(tester, columns: 10, note: 'Вода');
    final fontSize = noteText(tester).style!.fontSize!;
    expect(fontSize, greaterThan(6));
    expect(fontSize, lessThan(19));
    expect(noteLineCount(tester), 1);
  });

  testWidgets('системный масштаб 1.3 не рвёт «Вода»', (tester) async {
    await pumpUltra(tester, columns: 10, note: 'Вода', textScale: 1.3);
    expect(noteLineCount(tester), 1);
  });

  testWidgets('пятибуквенное слово остаётся одной строкой', (tester) async {
    await pumpUltra(tester, columns: 10, note: 'Очень');
    expect(noteText(tester).style!.fontSize, greaterThan(6));
    expect(noteLineCount(tester), 1);
  });

  testWidgets('«Кидекша» переносится по слогам без одной буквы', (
    tester,
  ) async {
    await pumpUltra(tester, columns: 10, note: 'Кидекша');
    final text = noteText(tester);
    expect(text.style!.fontSize, 6.0);
    final fragments = text.data!.split('\u00AD');
    expect(fragments.length, greaterThan(1));
    expect(fragments.every((fragment) => fragment.length >= 2), isTrue);
    expect(noteLineCount(tester), fragments.length);
  });

  testWidgets('«Заправка» переносится по слогам без хвоста', (tester) async {
    await pumpUltra(tester, columns: 10, note: 'Заправка');
    final text = noteText(tester);
    expect(text.style!.fontSize, 6.0);
    final fragments = text.data!.split('\u00AD');
    expect(fragments.length, greaterThan(1));
    expect(fragments.every((fragment) => fragment.length >= 2), isTrue);
  });

  testWidgets('разделитель привязан к предыдущему слову', (tester) async {
    await pumpUltra(tester, columns: 10, note: 'Гель · Вода');
    final data = noteText(tester).data!;
    expect(data, contains('\u00A0·'));
    expect(data, isNot(contains(' ·')));
  });

  testWidgets('на высокой плотности слово дробится без хвостов', (
    tester,
  ) async {
    await pumpUltra(tester, columns: 14, note: 'Заправка');
    final text = noteText(tester);
    expect(text.style!.fontSize, 6.0);
    final fragments = text.data!.split('\u00AD');
    expect(fragments.length, greaterThan(1));
    expect(fragments.every((fragment) => fragment.length >= 2), isTrue);
  });

  testWidgets('неразрешимое слово показывается целиком, а не по буквам', (
    tester,
  ) async {
    await pumpUltra(tester, columns: 20, note: 'Кидекша');
    final text = noteText(tester);
    expect(text.softWrap, isFalse);
    expect(noteLineCount(tester), 1);
  });
}
