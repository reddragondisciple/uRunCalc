import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/elevation_profile.dart';
import 'package:ultra_run_calc/features/map/manual_coverage_mark.dart';
import 'package:ultra_run_calc/features/pace/elevation_chart_view.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/weather_graph_view.dart';

/// Профиль 0–20 км: подъём, плато, спуск.
ElevationChartData _data({
  EnvironmentData? environment,
  VoidCallback? onMap,
  List<ManualCoverageMark> manualMarks = const <ManualCoverageMark>[],
  List<ElevationMarker>? markers,
  List<double?> boundariesPlanSeconds = const <double?>[],
  double totalAscentM = 400,
  double totalDescentM = 0,
  bool isBackupTrack = false,
  bool hasElevation = true,
}) {
  final profile = <ProfilePoint>[
    for (var i = 0; i <= 40; i++)
      ProfilePoint(
        km: i * 0.5,
        eleM: hasElevation ? 100 + i * 10.0 : 0,
        gradeFraction: hasElevation ? 0.05 : 0,
      ),
  ];
  return ElevationChartData(
    profile: profile,
    hasElevation: hasElevation,
    markers:
        markers ??
        const [
          ElevationMarker(km: 0, label: 'Старт'),
          ElevationMarker(km: 10, label: 'CP1'),
          ElevationMarker(km: 20, label: 'Финиш'),
        ],
    totalAscentM: totalAscentM,
    totalDescentM: totalDescentM,
    boundariesKm: const [0, 10, 20],
    boundariesPlanSeconds: boundariesPlanSeconds,
    environment: environment,
    manualMarks: manualMarks,
    isBackupTrack: isBackupTrack,
    onMap: onMap,
  );
}

EnvironmentData _environment() {
  return EnvironmentData(
    settings: const EnvironmentSettings(
      surfaceEnabled: true,
      weatherEnabled: true,
      startUtc: null,
    ),
    weather: [
      WeatherSample(
        distanceM: 0,
        timeUtc: DateTime.utc(2026, 7, 24, 4),
        lat: 56,
        lon: 40,
        elevationM: 100,
        tempC: 18,
        apparentC: 17,
        humidityPct: 70,
        precipMm: 0,
        rainMm: 0,
        et0Mm: 0,
        windKmh: 5,
        snowfallCm: 0,
        snowDepthM: 0,
        soilMoistureTop: 0.3,
        soilMoistureDeep: 0.3,
        soilMoistureEff: 0.3,
        freezingLevelM: 3000,
        mode: WeatherMode.historical,
      ),
      WeatherSample(
        distanceM: 10000,
        timeUtc: DateTime.utc(2026, 7, 24, 5),
        lat: 56.1,
        lon: 40,
        elevationM: 200,
        tempC: 26,
        apparentC: 29,
        humidityPct: 70,
        precipMm: 0,
        rainMm: 0,
        et0Mm: 0,
        windKmh: 5,
        snowfallCm: 0,
        snowDepthM: 0,
        soilMoistureTop: 0.45,
        soilMoistureDeep: 0.45,
        soilMoistureEff: 0.45,
        freezingLevelM: 3000,
        mode: WeatherMode.historical,
      ),
    ],
    surface: const [
      SurfaceRun(
        startM: 0,
        endM: 5000,
        type: SurfaceType.asphalt,
        wetness: Wetness.dry,
        confidence: 1,
        factor: 1.1,
        surfaceFactor: 1.0,
        heatFactor: 1.1,
      ),
      SurfaceRun(
        startM: 5000,
        endM: 15000,
        type: SurfaceType.dirt,
        wetness: Wetness.saturated,
        confidence: 1,
        factor: 1.65,
        surfaceFactor: 1.5,
        heatFactor: 1.1,
      ),
      SurfaceRun(
        startM: 15000,
        endM: 20000,
        type: SurfaceType.mud,
        wetness: Wetness.bog,
        confidence: 1,
        isBog: true,
        bogKind: 'bog',
        factor: 1.98,
        surfaceFactor: 1.8,
        heatFactor: 1.1,
      ),
    ],
    fords: const [
      Ford(distanceM: 7000, confirmed: true),
      Ford(distanceM: 12000, confirmed: false),
    ],
    surfaceCoverage: 0.5,
    hasForecast: true,
  );
}

/// Экран с кнопкой, которая открывает карту с данными [data].
Future<void> _pumpHost(
  WidgetTester tester, {
  required Size size,
  required ElevationChartData data,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const ValueKey('open'),
              onPressed: () => showElevationChart(context, data),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
}

String _textOf(WidgetTester tester, Key key) {
  final text = tester.widget<Text>(find.byKey(key));
  return text.data ?? text.textSpan?.toPlainText() ?? '';
}

void main() {
  const portrait = Size(390, 844);
  const landscape = Size(844, 390);

  test('подписи близких отметок чередуют стороны', () {
    expect(
      nextAuxiliaryLabelSide(100, double.negativeInfinity, false),
      isFalse,
    );
    expect(nextAuxiliaryLabelSide(110, 100, false), isTrue);
    expect(nextAuxiliaryLabelSide(120, 110, true), isFalse);
    expect(nextAuxiliaryLabelSide(300, 120, false), isFalse);
  });

  group('портрет (полный экран)', () {
    testWidgets('открывается на весь экран с заголовком и холстом профиля', (
      tester,
    ) async {
      await _pumpHost(tester, size: portrait, data: _data());

      expect(find.text(AppStrings.elevationChartTitle), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(CustomPaint), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('без высот рисует условный профиль и погодный график', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(
          environment: _environment(),
          hasElevation: false,
          totalAscentM: 0,
        ),
      );

      expect(
        find.byKey(const ValueKey('elevation-chart-no-elevation')),
        findsOneWidget,
      );
      expect(find.text(AppStrings.elevationChartNoData), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey('elevation-chart-weather-mode')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('weather-graph-canvas')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('ручные метки передаются в painter профиля', (tester) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(
          manualMarks: const [
            ManualCoverageMark(
              lat: 55.75,
              lon: 37.62,
              kind: ManualCoverageKind.ford,
              distanceM: 7000,
            ),
          ],
        ),
      );

      final painters = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<ElevationProfilePainter>()
          .toList();

      expect(painters, isNotEmpty);
      expect(painters.first.manualMarks, hasLength(1));
      expect(painters.first.manualMarks.first.kind, ManualCoverageKind.ford);
      expect(tester.takeException(), isNull);
    });

    testWidgets('резервный трек включает метку на профиле', (tester) async {
      await _pumpHost(tester, size: portrait, data: _data(isBackupTrack: true));

      final painters = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<ElevationProfilePainter>()
          .toList();

      expect(painters, isNotEmpty);
      expect(painters.first.showBackupBadge, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('кнопка карты открывает карту трека', (tester) async {
      var opened = false;
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(onMap: () => opened = true),
      );

      expect(find.byKey(const ValueKey('elevation-chart-map')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('elevation-chart-map')));
      await tester.pumpAndSettle();
      expect(opened, isTrue);
    });

    testWidgets('без трека кнопки карты нет', (tester) async {
      await _pumpHost(tester, size: portrait, data: _data());

      expect(find.byKey(const ValueKey('elevation-chart-map')), findsNothing);
    });

    testWidgets('закрывается крестиком', (tester) async {
      await _pumpHost(tester, size: portrait, data: _data());

      await tester.tap(find.byKey(const ValueKey('elevation-chart-close')));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.elevationChartTitle), findsNothing);
    });

    testWidgets('кнопка режима включает график погоды и возвращает текст', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      expect(
        find.byKey(const ValueKey('elevation-chart-weather-block')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('elevation-chart-weather-mode')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('weather-graph-canvas')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('elevation-chart-weather-block')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey('elevation-chart-weather-mode')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('elevation-chart-weather-block')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('свайп по погодному блоку открывает график', (tester) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      await tester.fling(
        find.byKey(const ValueKey('elevation-chart-weather-block')),
        const Offset(-300, 0),
        1000,
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('weather-graph-canvas')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('набор и сброс в сводке всегда в метрах', (tester) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(totalAscentM: 1485, totalDescentM: 1203),
      );

      final summary = _textOf(
        tester,
        const ValueKey('elevation-chart-summary'),
      );
      expect(summary, contains('1485 м'));
      expect(summary, contains('1203 м'));
    });

    testWidgets('набор и сброс стоят перед покрытием', (tester) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      final summary = find.byKey(const ValueKey('elevation-chart-summary'));
      final legend = find.byKey(
        const ValueKey('elevation-chart-surface-legend'),
      );
      expect(summary, findsOneWidget);
      expect(legend, findsOneWidget);
      expect(
        tester.getTopLeft(summary).dy,
        lessThan(tester.getTopLeft(legend).dy),
      );
    });

    testWidgets('в режиме графика текст над графиками скрыт', (tester) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      expect(
        find.byKey(const ValueKey('elevation-chart-summary')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('elevation-chart-surface-legend')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('elevation-chart-weather-mode')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('elevation-chart-summary')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('elevation-chart-surface-legend')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('elevation-chart-weather')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('свайп по строке значений возвращает текст по дням', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      await tester.tap(
        find.byKey(const ValueKey('elevation-chart-weather-mode')),
      );
      await tester.pumpAndSettle();

      await tester.fling(
        find.byKey(const ValueKey('weather-graph-readout')),
        const Offset(300, 0),
        1000,
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('elevation-chart-weather-block')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('закрывается системной кнопкой «назад»', (tester) async {
      await _pumpHost(tester, size: portrait, data: _data());

      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      navigator.maybePop();
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.elevationChartTitle), findsNothing);
    });

    testWidgets('без данных показывает «нет данных о высоте»', (tester) async {
      const empty = ElevationChartData(
        profile: [],
        markers: [],
        totalAscentM: 0,
        totalDescentM: 0,
        boundariesKm: [],
      );
      await _pumpHost(tester, size: portrait, data: empty);

      expect(find.text(AppStrings.elevationChartNoData), findsOneWidget);
    });
  });

  group('ландшафт (полноэкранный профиль)', () {
    testWidgets('открывается полноэкранно с заголовком', (tester) async {
      await _pumpHost(tester, size: landscape, data: _data());

      expect(find.text(AppStrings.elevationChartTitle), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('закрывается крестиком', (tester) async {
      await _pumpHost(tester, size: landscape, data: _data());

      await tester.tap(find.byKey(const ValueKey('elevation-chart-close')));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.elevationChartTitle), findsNothing);
    });

    testWidgets('закрывается свайпом вниз', (tester) async {
      await _pumpHost(tester, size: landscape, data: _data());

      await tester.fling(
        find.text(AppStrings.elevationChartTitle),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.elevationChartTitle), findsNothing);
    });

    testWidgets('закрывается системной кнопкой «назад»', (tester) async {
      await _pumpHost(tester, size: landscape, data: _data());

      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      navigator.maybePop();
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.elevationChartTitle), findsNothing);
    });

    testWidgets('подробная погода не переполняет ландшафт', (tester) async {
      final base = _environment();
      final environment = base.copyWith(
        outlook: WeatherOutlook(
          previousDays: [
            for (var day = 20; day <= 23; day++)
              WeatherDaySummary(
                date: DateTime.utc(2026, 7, day),
                summary: WeatherPeriodSummary(
                  tempMinC: 10,
                  tempMaxC: 20,
                  apparentMinC: 9,
                  apparentMaxC: 19,
                  precipMm: 1,
                  windMaxKmh: 12,
                ),
              ),
          ],
          startDay: const WeatherPeriodSummary(
            tempMinC: 14,
            tempMaxC: 24,
            precipMm: 0,
          ),
          startNight: const WeatherPeriodSummary(
            tempMinC: 8,
            tempMaxC: 12,
            precipMm: 2,
          ),
        ),
      );
      await _pumpHost(
        tester,
        size: landscape,
        data: _data(environment: environment),
      );

      expect(find.text(AppStrings.elevationChartTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('elevation-chart-canvas')))
            .height,
        greaterThan(80),
      );
    });
  });

  group('жесты карты (тап — подсказка, фокус — двойной тап / «Сегмент»)', () {
    Finder canvas() => find.byKey(const ValueKey('elevation-chart-canvas'));

    // Одиночный тап отдаётся только после окна двойного тапа.
    Future<void> settleTap(WidgetTester tester) =>
        tester.pump(const Duration(milliseconds: 400));

    Offset at(WidgetTester tester, double fx) =>
        tester.getTopLeft(canvas()) +
        Offset(
          tester.getSize(canvas()).width * fx,
          tester.getSize(canvas()).height / 2,
        );

    testWidgets('тап показывает подсказку с км, высотой и уклоном', (
      tester,
    ) async {
      await _pumpHost(tester, size: portrait, data: _data());

      await tester.tapAt(at(tester, 0.5));
      await settleTap(tester);

      expect(
        find.byKey(const ValueKey('elevation-chart-touch')),
        findsOneWidget,
      );
    });

    testWidgets('тап добавляет тип покрытия в подсказку', (tester) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      await tester.tapAt(at(tester, 0.5)); // 10 км — грунт
      await settleTap(tester);

      final tooltip = tester.widget<Text>(
        find.byKey(const ValueKey('elevation-chart-touch')),
      );
      expect(tooltip.data, contains('10.00 км'));
      expect(tooltip.data, contains('Грунт'));
    });

    testWidgets('двойной тап фокусирует сегмент и показывает чип сброса', (
      tester,
    ) async {
      await _pumpHost(tester, size: portrait, data: _data());
      expect(find.byKey(const ValueKey('elevation-chart-reset')), findsNothing);

      final p = at(tester, 0.25); // ~5 км, сегмент 0–10
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(p);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('elevation-chart-reset')),
        findsOneWidget,
      );
    });

    testWidgets('кнопка «Сегмент» фокусирует сегмент по последнему тапу', (
      tester,
    ) async {
      await _pumpHost(tester, size: portrait, data: _data());
      final button = find.byKey(const ValueKey('elevation-chart-segment'));
      expect(tester.widget<TextButton>(button).onPressed, isNull);

      await tester.tapAt(at(tester, 0.75));
      await settleTap(tester);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('elevation-chart-reset')),
        findsOneWidget,
      );
    });

    testWidgets('подпись дополнительной отметки появляется только в сегменте', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(
          markers: const [
            ElevationMarker(km: 0, label: 'Старт'),
            ElevationMarker(km: 10, label: 'CP1'),
            ElevationMarker(km: 20, label: 'Финиш'),
            ElevationMarker(km: 5, label: 'Брод', isCheckpoint: false),
          ],
        ),
      );

      ElevationProfilePainter painter(WidgetTester tester) => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<ElevationProfilePainter>()
          .first;

      expect(painter(tester).showAuxiliaryLabels, isFalse);
      expect(painter(tester).markers.last.isCheckpoint, isFalse);

      final p = at(tester, 0.25); // ~5 км, сегмент 0–10
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(p);
      await tester.pumpAndSettle();

      expect(painter(tester).showAuxiliaryLabels, isTrue);
    });

    testWidgets('чип «← вся дистанция» возвращает весь трек', (tester) async {
      await _pumpHost(tester, size: portrait, data: _data());

      final p = at(tester, 0.75);
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(p);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('elevation-chart-reset')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('elevation-chart-reset')), findsNothing);
    });
  });

  group('слои окружения', () {
    testWidgets('карта с покрытием, бродами и погодой рисуется без ошибок', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      expect(find.text(AppStrings.elevationChartTitle), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('в окне карты есть расшифровка долей покрытия', (tester) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      expect(
        find.byKey(const ValueKey('elevation-chart-surface-legend')),
        findsOneWidget,
      );
      expect(find.text('Асфальт 25%'), findsOneWidget);
      expect(find.text('Грунт 50% (+25%)'), findsOneWidget);
      expect(find.text('Грязь 25% (+20%)'), findsOneWidget);
    });

    testWidgets('погодная строка показывает добавленное время и процент', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      expect(
        find.text(
          AppStrings.elevationChartWeather(
            time: '+0:12',
            percent: '+10%',
            source: AppStrings.environmentWeatherSourceOpenMeteo,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('погодная строка называет выбранный источник', (tester) async {
      final base = _environment();
      final environment = base.copyWith(
        settings: base.settings.copyWith(
          weatherSource: WeatherSource.visualCrossing,
        ),
      );
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: environment),
      );

      expect(
        find.text(
          AppStrings.elevationChartWeather(
            time: '+0:12',
            percent: '+10%',
            source: AppStrings.environmentWeatherSourceVisualCrossing,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('погодная строка называет реальный источник при резерве', (
      tester,
    ) async {
      final base = _environment();
      final environment = base.copyWith(
        settings: base.settings.copyWith(
          weatherSource: WeatherSource.visualCrossing,
        ),
        weatherSourceLabel: AppStrings.environmentWeatherSourceOpenMeteo,
      );
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: environment),
      );

      expect(
        find.text(
          AppStrings.elevationChartWeather(
            time: '+0:12',
            percent: '+10%',
            source: AppStrings.environmentWeatherSourceOpenMeteo,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('строка дня показывает температуру, осадки и ветер', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      final line = _textOf(
        tester,
        const ValueKey('elevation-chart-weather-plan-0'),
      );
      expect(line, startsWith('24.07 - '));
      expect(line, contains('💧 70%'));
      expect(line, isNot(contains('🌧')));
      expect(line, contains('💨 1.4 м/с'));
      expect(line, contains('🪴'));
      expect(line, isNot(contains('❄')));
    });

    testWidgets('погода стоит выше покрытия', (tester) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      final weather = find.byKey(
        const ValueKey('elevation-chart-weather-plan-0'),
      );
      final legend = find.byKey(
        const ValueKey('elevation-chart-surface-legend'),
      );
      expect(weather, findsOneWidget);
      expect(legend, findsOneWidget);
      expect(
        tester.getTopLeft(weather).dy,
        lessThan(tester.getTopLeft(legend).dy),
      );
    });

    testWidgets('подробная погода показывает дни до старта и день/ночь', (
      tester,
    ) async {
      final base = _environment();
      final environment = base.copyWith(
        settings: base.settings.copyWith(
          startUtc: DateTime.utc(2026, 7, 24, 4),
        ),
        outlook: WeatherOutlook(
          previousDays: [
            WeatherDaySummary(
              date: DateTime.utc(2026, 7, 23),
              summary: const WeatherPeriodSummary(
                tempMinC: 12,
                tempMaxC: 21,
                precipMm: 1.5,
                windMaxKmh: 9,
                windDirectionDeg: 90,
              ),
              day: const WeatherPeriodSummary(tempMinC: 14, tempMaxC: 21),
              night: const WeatherPeriodSummary(tempMinC: 9, tempMaxC: 14),
            ),
          ],
          startDay: const WeatherPeriodSummary(
            tempMinC: 14,
            tempMaxC: 24,
            apparentMinC: 13,
            apparentMaxC: 23,
            humidityMinPct: 45,
            humidityMaxPct: 70,
            precipMm: 0,
            windMaxKmh: 12,
            windDirectionDeg: 45,
            soilMoistureEff: 0.32,
            snowDepthM: 0.05,
          ),
          startNight: const WeatherPeriodSummary(
            tempMinC: 8,
            tempMaxC: 12,
            apparentMinC: 7,
            apparentMaxC: 11,
            humidityMinPct: 70,
            humidityMaxPct: 90,
            precipMm: 2,
            windMaxKmh: 8,
            windDirectionDeg: 90,
            soilMoistureEff: 0.36,
            snowDepthM: 0.03,
          ),
        ),
      );
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: environment),
      );

      final before = _textOf(
        tester,
        const ValueKey('elevation-chart-weather-outlook-0'),
      );
      expect(before, startsWith('23.07 🌡 +21 °C +9 °C'));
      expect(before, contains('🌧 1.5 мм'));
      expect(before, contains('💨 ➡️ 2.5 м/с'));
      final startDay = _textOf(
        tester,
        const ValueKey('elevation-chart-weather-start-day'),
      );
      expect(startDay, startsWith('24.07 - днём 🌡 +24 °C (+23 °C)'));
      expect(startDay, contains('💧 45–70%'));
      expect(startDay, contains('ночью 🌡 +8 °C (+7 °C)'));
      expect(startDay, contains('💧 70–90%'));
      expect(startDay, contains('🌧 2 мм'));
      expect(startDay, contains('💨 ↗️ 3.3 м/с'));
      expect(startDay, contains('🪴 0.34'));
      expect(startDay, contains('❄ 5 см'));
      final startText = tester.widget<Text>(
        find.byKey(const ValueKey('elevation-chart-weather-start-day')),
      );
      expect(
        startText.style?.fontWeight ?? startText.textSpan?.style?.fontWeight,
        FontWeight.bold,
      );
    });

    testWidgets('сегмент показывает погоду на плановый интервал времени', (
      tester,
    ) async {
      final base = _environment();
      final startUtc = DateTime.utc(2026, 7, 24, 4);
      final environment = base.copyWith(
        settings: base.settings.copyWith(startUtc: startUtc),
        outlook: const WeatherOutlook(
          startDay: WeatherPeriodSummary(tempMinC: 14, tempMaxC: 24),
          startNight: WeatherPeriodSummary(tempMinC: 8, tempMaxC: 12),
        ),
      );
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(
          environment: environment,
          boundariesPlanSeconds: const [0, 3600, 7200],
        ),
      );

      final canvas = find.byKey(const ValueKey('elevation-chart-canvas'));
      final p =
          tester.getTopLeft(canvas) +
          Offset(tester.getSize(canvas).width * 0.25, 40);
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(p);
      await tester.pumpAndSettle();

      final expectedTime = AppStrings.weatherTimeRange(
        startUtc.toLocal(),
        startUtc.add(const Duration(hours: 1)).toLocal(),
      );
      final details = _textOf(
        tester,
        const ValueKey('elevation-chart-weather-details'),
      );
      expect(details, startsWith('Погода в сегменте 0.0–10.0 км'));
      expect(details, contains(expectedTime));
      expect(details, isNot(contains('🌧')));
      expect(details, contains('💨'));
      expect(
        find.byKey(const ValueKey('elevation-chart-weather-start-day')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('elevation-chart-weather-outlook-0')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('elevation-chart-weather-plan-0')),
        findsNothing,
      );
    });

    testWidgets('климатические нормы не выдают себя за дневную погоду', (
      tester,
    ) async {
      final environment = _environment();
      final normals = EnvironmentData(
        settings: environment.settings,
        weather: [
          for (final sample in environment.weather)
            WeatherSample(
              distanceM: sample.distanceM,
              timeUtc: sample.timeUtc,
              lat: sample.lat,
              lon: sample.lon,
              elevationM: sample.elevationM,
              tempC: sample.tempC,
              apparentC: sample.apparentC,
              humidityPct: sample.humidityPct,
              precipMm: sample.precipMm,
              rainMm: sample.rainMm,
              et0Mm: sample.et0Mm,
              windKmh: sample.windKmh,
              snowfallCm: sample.snowfallCm,
              snowDepthM: sample.snowDepthM,
              soilMoistureTop: sample.soilMoistureTop,
              soilMoistureDeep: sample.soilMoistureDeep,
              soilMoistureEff: sample.soilMoistureEff,
              freezingLevelM: sample.freezingLevelM,
              mode: WeatherMode.normals,
            ),
        ],
        surface: environment.surface,
        hasForecast: false,
      );
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: normals),
      );

      expect(
        find.byKey(const ValueKey('elevation-chart-weather-details')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('elevation-chart-weather-start-day')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('elevation-chart-weather-plan-0')),
        findsNothing,
      );
    });

    testWidgets('открытый сегмент показывает только своё покрытие и погоду', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      final canvas = find.byKey(const ValueKey('elevation-chart-canvas'));
      final p =
          tester.getTopLeft(canvas) +
          Offset(tester.getSize(canvas).width * 0.25, 40);
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(p);
      await tester.pumpAndSettle();

      expect(find.text('Асфальт 50%'), findsOneWidget);
      expect(find.text('Грунт 50% (+25%)'), findsOneWidget);
      expect(find.textContaining('Грязь'), findsNothing);
      expect(
        find.text(
          AppStrings.elevationChartWeather(
            time: '+0:06',
            percent: '+10%',
            source: AppStrings.environmentWeatherSourceOpenMeteo,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('свайп влево перелистывает на следующий сегмент', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: _environment()),
      );

      final canvas = find.byKey(const ValueKey('elevation-chart-canvas'));
      final p =
          tester.getTopLeft(canvas) +
          Offset(tester.getSize(canvas).width * 0.25, 40);
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(p);
      await tester.pumpAndSettle();

      await tester.fling(canvas, const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Грунт 50% (+25%)'), findsOneWidget);
      expect(find.text('Грязь 50% (+40%)'), findsOneWidget);
      expect(find.textContaining('Асфальт'), findsNothing);
    });

    testWidgets('без окружения расшифровки покрытия нет', (tester) async {
      await _pumpHost(tester, size: portrait, data: _data());

      expect(
        find.byKey(const ValueKey('elevation-chart-surface-legend')),
        findsNothing,
      );
    });

    test('доли покрытия взвешены по длине и отсортированы', () {
      const environment = EnvironmentData(
        settings: EnvironmentSettings(surfaceEnabled: true),
        surface: [
          SurfaceRun(
            startM: 0,
            endM: 2000,
            type: SurfaceType.asphalt,
            wetness: Wetness.dry,
            confidence: 1,
          ),
          SurfaceRun(
            startM: 2000,
            endM: 9000,
            type: SurfaceType.dirt,
            wetness: Wetness.dry,
            confidence: 1,
          ),
          SurfaceRun(
            startM: 9000,
            endM: 9990,
            type: SurfaceType.mud,
            wetness: Wetness.bog,
            confidence: 1,
          ),
          SurfaceRun(
            startM: 9990,
            endM: 10000,
            type: SurfaceType.snowPacked,
            wetness: Wetness.dry,
            confidence: 1,
          ),
        ],
      );

      final shares = surfaceShares(environment);

      expect(shares.map((share) => share.type), [
        SurfaceType.dirt,
        SurfaceType.asphalt,
        SurfaceType.mud,
        SurfaceType.snowPacked,
      ]);
      expect(shares[0].percent, closeTo(70, 0.001));
      expect(shares[1].percent, closeTo(20, 0.001));
      expect(shares[2].percent, closeTo(9.9, 0.001));
      expect(shares[3].percent, closeTo(0.1, 0.001));
      expect(formatSurfacePercent(shares[3].percent), '<1%');
    });

    test('под сезонным снегом покрытие не добавляет время', () {
      const environment = EnvironmentData(
        settings: EnvironmentSettings(
          surfaceEnabled: true,
          weatherEnabled: true,
        ),
        surface: [
          SurfaceRun(
            startM: 0,
            endM: 1000,
            type: SurfaceType.dirt,
            wetness: Wetness.saturated,
            confidence: 1,
            factor: 1.2,
            surfaceFactor: 1.0,
            snowFactor: 1.2,
          ),
        ],
      );

      final share = surfaceShares(environment).single;

      expect(share.addedPercent, closeTo(0, 0.001));
      expect(formatAddedPercent(share.addedPercent), isEmpty);
    });

    test('снег считается на всей трассе и на выбранном отрезке', () {
      const environment = EnvironmentData(
        settings: EnvironmentSettings(
          surfaceEnabled: true,
          weatherEnabled: true,
        ),
        surface: [
          SurfaceRun(
            startM: 0,
            endM: 5000,
            type: SurfaceType.asphalt,
            wetness: Wetness.dry,
            confidence: 1,
            snowFactor: 1.2,
          ),
          SurfaceRun(
            startM: 5000,
            endM: 15000,
            type: SurfaceType.dirt,
            wetness: Wetness.dry,
            confidence: 1,
            snowFactor: 1.0,
          ),
          SurfaceRun(
            startM: 15000,
            endM: 20000,
            type: SurfaceType.asphalt,
            wetness: Wetness.dry,
            confidence: 1,
            snowFactor: 1.4,
          ),
        ],
      );

      final whole = snowShare(environment)!;
      expect(whole.percent, closeTo(50, 0.001));
      expect(whole.factor, closeTo(1.3, 0.001));
      expect(whole.addedPercent, closeTo(15, 0.001));

      final first = snowShare(environment, fromKm: 0, toKm: 5)!;
      expect(first.percent, closeTo(100, 0.001));
      expect(first.addedPercent, closeTo(20, 0.001));

      expect(snowShare(environment, fromKm: 5, toKm: 15), isNull);
    });

    testWidgets('снег в легенде пересчитывается для сегмента', (tester) async {
      final base = _environment();
      final snowy = base.copyWith(
        surface: const [
          SurfaceRun(
            startM: 0,
            endM: 10000,
            type: SurfaceType.asphalt,
            wetness: Wetness.dry,
            confidence: 1,
            factor: 1.2,
            surfaceFactor: 1.0,
            heatFactor: 1.0,
            snowFactor: 1.2,
          ),
          SurfaceRun(
            startM: 10000,
            endM: 20000,
            type: SurfaceType.asphalt,
            wetness: Wetness.dry,
            confidence: 1,
            factor: 1.0,
            surfaceFactor: 1.0,
            heatFactor: 1.0,
            snowFactor: 1.0,
          ),
        ],
      );
      await _pumpHost(
        tester,
        size: portrait,
        data: _data(environment: snowy),
      );

      expect(find.text('Снег 50% (+10%)'), findsOneWidget);

      final canvas = find.byKey(const ValueKey('elevation-chart-canvas'));
      final p =
          tester.getTopLeft(canvas) +
          Offset(tester.getSize(canvas).width * 0.25, 40);
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(p);
      await tester.pumpAndSettle();

      expect(find.text('Снег 100% (+20%)'), findsOneWidget);

      await tester.fling(canvas, const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('elevation-chart-snow-factor')),
        findsNothing,
      );
    });

    test('пустое окружение не даёт долей покрытия', () {
      expect(surfaceShares(null), isEmpty);
      expect(
        surfaceShares(const EnvironmentData(settings: EnvironmentSettings())),
        isEmpty,
      );
    });

    test('у каждого типа покрытия есть подпись', () {
      for (final type in SurfaceType.values) {
        expect(surfaceTypeLabel(type), isNotEmpty);
        expect(surfaceOverlayColor(type), isA<Color>());
      }
    });

    test('проценты покрытия читаются без ложной точности', () {
      expect(formatSurfacePercent(0), '0%');
      expect(formatSurfacePercent(0.4), '<1%');
      expect(formatSurfacePercent(9.6), '10%');
      expect(formatSurfacePercent(50), '50%');
      expect(formatSurfacePercent(100), '100%');
    });

    test('цвета покрытия, мокрости и погоды заданы для всех значений', () {
      for (final wetness in Wetness.values) {
        expect(wetnessOverlayColor(wetness), isA<Color>());
      }
      for (final temp in [-20.0, -8.0, 0.0, 10.0, 20.0, 30.0, 40.0]) {
        expect(apparentTemperatureColor(temp), isA<Color>());
      }
      // Холод и жара различаются заметно.
      expect(
        apparentTemperatureColor(-15),
        isNot(apparentTemperatureColor(35)),
      );
    });
  });

  group('погодный график', () {
    testWidgets('нулевой диапазон показывает заглушку', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeatherGraph(
              environment: _environment(),
              fromKm: 5,
              toKm: 5,
              checkpoints: const [],
              touchKm: null,
              onTouchKm: (_) {},
              onSwipeBack: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.weatherGraphNoData), findsOneWidget);
    });
  });
}
