import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/main.dart';

const ValueKey<String> _goldenRoot = ValueKey<String>('golden-root');

Map<String, dynamic> _table() => <String, dynamic>{
  'columns': 6,
  'fitTable': true,
  'seeded': true,
  'tableTimes': <String>['0500', '0730', '1000', '1230', '1500', '1800'],
  'tableDistances': <String>['0', '18.8', '42', '65', '88', '109.5'],
  // 0735 позже лимита 0730 — красная клетка; 1220 раньше 1230,
  // но ближе 20 минут — жёлтая.
  'planTimes': <String>['0500', '0735', '1005', '1220', '1450', '1730'],
  'planPaces': List<String>.filled(6, ''),
  'notes': <String>[
    'Старт',
    'Вода · гель',
    'Заправка и горячая еда',
    'Перевал',
    'Спуск к реке',
    'Финиш',
  ],
  'water': <String>['', '0.5', '1.0', '1.0', '1.5', ''],
  'food': <String>['', 'гель', 'суп, хлеб', 'батончик', 'кола', ''],
  'mountain': <String, dynamic>{'enabled': false},
};

Map<String, dynamic> _state() => <String, dynamic>{
  'events': <Map<String, dynamic>>[
    <String, dynamic>{
      'name': 'GRUT',
      'distances': <Map<String, dynamic>>[
        <String, dynamic>{'name': 'T100', 'checkpoints': 6},
      ],
    },
  ],
  'selectedEvent': 'GRUT',
  'selectedDistance': 'T100',
  'tables': <String, dynamic>{
    'GRUT': <String, dynamic>{'T100': _table()},
  },
};

Future<void> _pumpUltra(
  WidgetTester tester, {
  required Size size,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  SharedPreferences.setMockInitialValues(<String, Object>{
    'app_mode_v1': 'ultra',
    'ultra_state_v1': jsonEncode(_state()),
  });
  await tester.pumpWidget(
    RepaintBoundary(key: _goldenRoot, child: const CalculatorApp()),
  );
  await tester.pumpAndSettle();
}

Future<void> _expectGolden(String name) async {
  await expectLater(
    find.byKey(_goldenRoot),
    matchesGoldenFile('goldens/$name.png'),
  );
}

void main() {
  setUpAll(() async {
    final regular = await rootBundle.load('assets/fonts/DejaVuSans.ttf');
    final bold = await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf');
    final iconFont = await rootBundle.load('fonts/MaterialIcons-Regular.otf');
    final loader = FontLoader('Roboto')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(regular)))
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bold)));
    await loader.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(iconFont)));
    await icons.load();
  });

  testWidgets('Ultra portrait with long notes and plan statuses', (
    tester,
  ) async {
    await _pumpUltra(tester, size: const Size(390, 844));
    await _expectGolden('ultra_portrait');
  }, skip: !Platform.isLinux);

  testWidgets('Ultra landscape', (tester) async {
    await _pumpUltra(tester, size: const Size(844, 390));
    await _expectGolden('ultra_landscape');
  }, skip: !Platform.isLinux);

  testWidgets('Ultra portrait at 2x text scale', (tester) async {
    await _pumpUltra(tester, size: const Size(390, 844), textScale: 2.0);
    await _expectGolden('ultra_portrait_text_2x');
  }, skip: !Platform.isLinux);
}
