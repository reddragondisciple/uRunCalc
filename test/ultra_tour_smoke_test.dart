import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/track_store.dart';
import 'package:ultra_run_calc/features/map/map_tile_cache_base.dart';
import 'package:ultra_run_calc/features/tour/tour_controller.dart';
import 'package:ultra_run_calc/main.dart';

import 'elevation_row_widget_test.dart' show usePhoneSize;

class _FakeMapCache implements MapTileCacheManager {
  PinnedMapRegion? region;

  @override
  bool get isSupported => true;

  @override
  Future<PinnedMapRegion?> loadPinnedRegion() async => region;

  @override
  Future<void> savePinnedRegion(PinnedMapRegion value) async {
    region = value;
  }

  @override
  Future<void> clearPinnedRegion() async {
    region = null;
  }

  @override
  Future<int> countCachedTiles(PinnedMapRegion region) async => 0;

  @override
  Future<void> prune() async {}
}

final _mapCache = _FakeMapCache();

class _MemoryTrackStore implements TrackFileStore {
  final Map<String, String> files = {};

  @override
  Future<String?> read({
    required String distanceKey,
    required String fileName,
  }) async => files['$distanceKey/$fileName'];

  @override
  Future<void> write({
    required String distanceKey,
    required String fileName,
    required String content,
  }) async {
    files['$distanceKey/$fileName'] = content;
  }

  @override
  Future<void> deleteDistance(String distanceKey) async {
    files.removeWhere((k, _) => k.startsWith('$distanceKey/'));
  }

  @override
  Future<bool> exists({
    required String distanceKey,
    required String fileName,
  }) async => files.containsKey('$distanceKey/$fileName');
}

Future<void> _pumpTour(WidgetTester tester) async {
  usePhoneSize(tester);
  // rootBundle в тестах не успевает за виртуальным временем: отдаём тур
  // тот же трек, что лежит в ассетах, напрямую.
  debugUltraTourGpxContent = File('assets/tour/grut_t100.gpx')
      .readAsStringSync();
  // Покрытие и погода тура тоже читаются из ассета: на чистом устройстве
  // их неоткуда взять, а тест должен пройти шаги 12–15.
  debugUltraTourEnvironmentJson = File('assets/tour/grut_t100_environment.json')
      .readAsStringSync();
  SharedPreferences.setMockInitialValues({
    'ultra_state_v1': jsonEncode({
      'tables': {
        'GRUT': {
          'T100': {
            'columns': 8,
            'fitTable': true,
            'tableTimes': [
              '0500',
              '0700',
              '0800',
              '1000',
              '1700',
              '2035',
              '2200',
              '2300',
            ],
            'tableDistances': [
              '0',
              '11',
              '18.8',
              '30',
              '70.2',
              '94',
              '102.2',
              '109.5',
            ],
            'seeded': true,
          },
        },
      },
    }),
  });
  await tester.pumpWidget(const CalculatorApp());
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  expect(UltraTourController.instance.active, isTrue);
}

Future<void> _expectStep(WidgetTester tester, int step) async {
  expect(find.textContaining('Шаг $step из 17'), findsOneWidget);
}

Future<void> _next(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('ultra-tour-next')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    debugParseTrackSynchronously = true;
    debugUltraTourAutostart = true;
    debugTrackFileStoreOverride = _MemoryTrackStore();
    debugMapTileCacheOverride = _mapCache;
    UltraTourController.instance.resetForTest();
  });

  tearDown(() {
    debugParseTrackSynchronously = false;
    debugUltraTourAutostart = null;
    debugUltraTourGpxContent = null;
    debugUltraTourEnvironmentJson = null;
    debugTrackFileStoreOverride = null;
    debugMapTileCacheOverride = null;
    UltraTourController.instance.resetForTest();
  });

  testWidgets('тур проходит все шаги и убирает копию', (tester) async {
    await _pumpTour(tester);

    expect(find.byKey(const ValueKey('ultra-tour-next')), findsOneWidget);
    expect(find.text(AppStrings.ultraTourIntroLabel), findsOneWidget);
    expect(find.text(AppStrings.ultraTourIntro), findsOneWidget);
    expect(find.byKey(const ValueKey('ultra-tour-back')), findsNothing);
    expect(find.textContaining('Обучение'), findsWidgets);

    await _next(tester);
    await _expectStep(tester, 1);

    await _next(tester);
    await _expectStep(tester, 2);
    expect(find.text('05:00'), findsWidgets);

    await _next(tester);
    await _expectStep(tester, 3);
    expect(find.text('10.84'), findsWidgets);

    await _next(tester);
    await _expectStep(tester, 4);

    await _next(tester);
    await _expectStep(tester, 5);

    await _next(tester);
    expect(find.text(AppStrings.paceSettingsImportGpx), findsOneWidget);

    await _next(tester);
    await _expectStep(tester, 6);

    await _next(tester);
    expect(find.text(AppStrings.ultraTourProfileToggle), findsOneWidget);

    await _next(tester);
    expect(find.text(AppStrings.ultraTourProfileStrip), findsOneWidget);

    await _next(tester);
    await _expectStep(tester, 8);

    await _next(tester);
    expect(
      find.byKey(const ValueKey('pace-settings-recalculate-plan')),
      findsOneWidget,
    );

    await _next(tester);
    expect(find.text(AppStrings.ultraTourPlanDialog), findsOneWidget);

    await _next(tester);
    await _expectStep(tester, 9);

    // Возврат к расчёту плана: строки плана очищаются и считаются заново.
    await tester.tap(find.byKey(const ValueKey('ultra-tour-back')));
    await tester.pumpAndSettle();
    await _expectStep(tester, 8);

    await _next(tester);
    await _next(tester);
    await _next(tester);
    await _expectStep(tester, 9);

    await _next(tester);
    await _expectStep(tester, 10);
    expect(find.text('05:05'), findsWidgets);

    await _next(tester);
    await _expectStep(tester, 11);

    await _next(tester);
    await _expectStep(tester, 12);

    await _next(tester);
    expect(find.byKey(const ValueKey('pace-settings-surface')), findsOneWidget);

    await _next(tester);
    expect(find.text(AppStrings.environmentSurfaceTitle), findsOneWidget);

    await _next(tester);
    expect(find.text(AppStrings.ultraTourSurfaceApplied), findsOneWidget);

    await _next(tester);
    await _expectStep(tester, 13);

    await _next(tester);
    expect(find.byKey(const ValueKey('pace-settings-weather')), findsOneWidget);

    await _next(tester);
    expect(find.text('26.07.2026'), findsWidgets);

    await _next(tester);
    await _expectStep(tester, 14);

    await _next(tester);
    await _expectStep(tester, 15);

    await _next(tester);
    expect(find.text(AppStrings.ultraTourProfileLegend), findsOneWidget);
    // Встроенное окружение T100 должно дать легенду покрытия: иначе на
    // чистом устройстве шаг 15 остаётся пустым.
    expect(
      find.byKey(const ValueKey('elevation-chart-surface-legend')),
      findsOneWidget,
    );
    // Нажатие на профиль показывается усиленной волной, а легенда покрытия —
    // без затемнения остального экрана.
    expect(UltraTourController.instance.pulseStrength, 2);
    expect(UltraTourController.instance.dim, isFalse);

    // Назад из подробного профиля: окно закрывается, шаг откатывается.
    await tester.tap(find.byKey(const ValueKey('ultra-tour-back')));
    await tester.pumpAndSettle();
    await _expectStep(tester, 14);

    await _next(tester);
    await _expectStep(tester, 15);
    expect(find.text(AppStrings.ultraTourProfileOpen), findsOneWidget);

    await _next(tester);
    expect(find.text(AppStrings.ultraTourProfileLegend), findsOneWidget);

    await _next(tester);
    await _expectStep(tester, 16);
    expect(UltraTourController.instance.dim, isTrue);

    await _next(tester);
    expect(find.byKey(const ValueKey('pace-settings-map')), findsOneWidget);

    await _next(tester);
    expect(find.text(AppStrings.ultraTourMapSave), findsOneWidget);

    await _next(tester);
    expect(find.text(AppStrings.ultraTourMapSaved), findsOneWidget);

    // Назад с карты: маршрут закрывается, тур возвращается к профилю.
    await tester.tap(find.byKey(const ValueKey('ultra-tour-back')));
    await tester.pumpAndSettle();
    await _expectStep(tester, 15);
    expect(find.text(AppStrings.ultraTourProfileOpen), findsOneWidget);

    await _next(tester);
    expect(find.text(AppStrings.ultraTourProfileLegend), findsOneWidget);
    await _next(tester);
    await _expectStep(tester, 16);
    await _next(tester);
    expect(find.byKey(const ValueKey('pace-settings-map')), findsOneWidget);
    await _next(tester);
    expect(find.text(AppStrings.ultraTourMapSave), findsOneWidget);
    await _next(tester);
    expect(find.text(AppStrings.ultraTourMapSaved), findsOneWidget);

    await _next(tester);
    await _expectStep(tester, 17);
    expect(find.text(AppStrings.ultraTourDone), findsOneWidget);

    await _next(tester);
    expect(UltraTourController.instance.active, isFalse);
    expect(find.textContaining('Обучение'), findsNothing);
    expect(find.textContaining('GRUT'), findsWidgets);
  });

  testWidgets('назад возвращает состояние предыдущего шага', (tester) async {
    await _pumpTour(tester);

    await _next(tester);
    await _expectStep(tester, 1);

    await _next(tester);
    await _expectStep(tester, 2);
    expect(find.text('05:00'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('ultra-tour-back')));
    await tester.pumpAndSettle();
    await _expectStep(tester, 1);
    expect(find.text('05:00'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ultra-tour-back')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.ultraTourIntroLabel), findsOneWidget);
    expect(find.byKey(const ValueKey('ultra-tour-back')), findsNothing);

    // Вперёд до меню GPX и назад: меню должно закрыться, шаг — откатиться.
    for (var i = 0; i < 6; i++) {
      await _next(tester);
    }
    expect(find.text(AppStrings.paceSettingsImportGpx), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ultra-tour-back')));
    await tester.pumpAndSettle();
    await _expectStep(tester, 4);
    expect(find.text(AppStrings.paceSettingsImportGpx), findsNothing);
  });

  testWidgets('тур можно пропустить и копия удаляется', (tester) async {
    await _pumpTour(tester);

    for (var i = 0; i < 7; i++) {
      await _next(tester);
    }
    await _expectStep(tester, 6);

    await tester.tap(find.byKey(const ValueKey('ultra-tour-skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ultra-tour-next')), findsNothing);
    expect(find.text(AppStrings.ultraTourSkipped), findsOneWidget);
    expect(find.textContaining('Обучение'), findsNothing);
  });
}
