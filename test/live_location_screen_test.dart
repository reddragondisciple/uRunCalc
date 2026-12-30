import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/core/persisted_json_store.dart';
import 'package:ultra_run_calc/features/map/live_checkpoint.dart';
import 'package:ultra_run_calc/features/map/live_position_source.dart';
import 'package:ultra_run_calc/features/map/live_start_zone_monitor.dart';
import 'package:ultra_run_calc/features/map/map_basemap.dart';
import 'package:ultra_run_calc/features/map/map_tile_cache_base.dart';
import 'package:ultra_run_calc/features/map/track_map_data.dart';
import 'package:ultra_run_calc/features/map/track_map_screen.dart';
import 'package:ultra_run_calc/features/race_live/race_live_controller.dart';
import 'package:ultra_run_calc/features/race_live/race_live_store.dart';
import 'package:ultra_run_calc/features/race_live/race_result_client.dart';
import 'package:ultra_run_calc/theme/app_colors.dart';

class _FakeCache implements MapTileCacheManager {
  @override
  bool get isSupported => true;

  @override
  Future<PinnedMapRegion?> loadPinnedRegion() async => null;

  @override
  Future<void> savePinnedRegion(PinnedMapRegion region) async {}

  @override
  Future<void> clearPinnedRegion() async {}

  @override
  Future<int> countCachedTiles(PinnedMapRegion region) async => 0;

  @override
  Future<void> prune() async {}
}

class _FakeStartZoneMonitor implements LiveStartZoneMonitor {
  LatLng? center;
  double? radiusM;
  DateTime? notBefore;
  bool? initiallyInside;
  int startCalls = 0;
  int stopCalls = 0;
  int backgroundPermissionRequests = 0;
  LiveStartAnchor? pendingAnchor;

  @override
  Future<void> start({
    required LatLng center,
    required double radiusM,
    required DateTime notBefore,
    required bool initiallyInside,
  }) async {
    this.center = center;
    this.radiusM = radiusM;
    this.notBefore = notBefore;
    this.initiallyInside = initiallyInside;
    startCalls++;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<LiveStartAnchor?> takePendingAnchor() async {
    final anchor = pendingAnchor;
    pendingAnchor = null;
    return anchor;
  }

  @override
  Future<bool> requestBackgroundPermission() async {
    backgroundPermissionRequests++;
    return true;
  }
}

class _FakePositionSource implements LivePositionSource {
  final StreamController<LivePosition> controller =
      StreamController<LivePosition>.broadcast();

  LiveLocationPermission permission = LiveLocationPermission.granted;
  LivePosition? lastKnown;
  bool supported = true;

  @override
  bool get isSupported => supported;

  @override
  Future<LiveLocationPermission> ensurePermission({bool request = true}) async {
    return permission;
  }

  @override
  Future<LivePosition?> lastKnownPosition() async => lastKnown;

  @override
  Stream<LivePosition> get positions => controller.stream;
}

TrackMapData _data() => TrackMapData(
  title: 'Тестовая дистанция',
  tracks: [
    TrackMapTrack(
      id: 'current',
      label: 'Тест',
      colorValue: 0xFFFF9800,
      segments: const [
        [LatLng(55.75, 37.60), LatLng(55.76, 37.62)],
      ],
      markers: const [
        TrackMapMarker(
          point: LatLng(55.75, 37.60),
          label: 'Старт',
          kind: TrackMapMarkerKind.start,
          distanceM: 0,
          limitClockMinutes: 6 * 60,
          planClockMinutes: 6 * 60,
        ),
        TrackMapMarker(
          point: LatLng(55.755, 37.61),
          label: 'ПП 1',
          kind: TrackMapMarkerKind.checkpoint,
          number: 1,
          distanceM: 20000,
          limitMinutes: 300,
          planMinutes: 240,
          limitClockMinutes: 11 * 60,
          planClockMinutes: 10 * 60,
        ),
        TrackMapMarker(
          point: LatLng(55.76, 37.62),
          label: 'Финиш',
          kind: TrackMapMarkerKind.finish,
          distanceM: 40000,
          limitMinutes: 540,
          planMinutes: 480,
          limitClockMinutes: 15 * 60,
          planClockMinutes: 14 * 60,
        ),
      ],
    ),
  ],
);

Future<void> _pump(
  WidgetTester tester, {
  required _FakePositionSource source,
  required DateTime now,
  double distanceM = 15000,
  double Function(LatLng point)? distanceResolver,
  _FakeStartZoneMonitor? monitor,
  Size size = const Size(400, 800),
  RaceLiveController? raceLiveController,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: TrackMapScreen(
        data: _data(),
        initialBasemap: MapBasemap.none,
        cacheManager: _FakeCache(),
        distanceResolver: distanceResolver ?? (_) => distanceM,
        snapResolver: (point) => point,
        raceStart: DateTime(2026, 1, 1, 6),
        now: () => now,
        positionSource: source,
        startZoneMonitor: monitor ?? _FakeStartZoneMonitor(),
        raceLiveController: raceLiveController,
        raceLiveEventName: raceLiveController == null ? null : 'Mad Fox Ultra',
        raceLiveDistanceName: raceLiveController == null ? null : 'K40',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _emit(
  WidgetTester tester,
  _FakePositionSource source, {
  required DateTime now,
  LatLng point = const LatLng(55.755, 37.61),
  double accuracy = 8,
}) async {
  source.controller.add(
    LivePosition(point: point, time: now, accuracyM: accuracy),
  );
  await tester.pumpAndSettle();
}

Future<void> _enable(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('track-map-live-toggle')));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _raceFixture(String name) {
  return jsonDecode(File('test/fixtures/$name').readAsStringSync())
      as Map<String, dynamic>;
}

http.Response _raceJson(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

Future<RaceLiveController> _raceController({bool configured = true}) async {
  final client = RaceResultClient(
    client: MockClient((request) async {
      if (request.url.path.endsWith('/config')) {
        return _raceJson(_raceFixture('race_result_config.json'));
      }
      return _raceJson(_raceFixture('race_result_list.json'));
    }),
  );
  final controller = RaceLiveController(
    eventName: 'Mad Fox Ultra',
    distanceName: 'K40',
    client: client,
    store: RaceLiveStore(
      store: PersistedJsonStore(
        storageKey: 'race_live_map_test',
        debounce: const Duration(milliseconds: 1),
      ),
    ),
    finishDistanceKm: 40.7,
  );
  await controller.initialize();
  if (configured) {
    await controller.connect('432812');
    controller.updateBib('115');
    controller.updateFriendsFromText('101, 102, 103, 104, 105, 128');
    await controller.refresh();
  }
  return controller;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('play раскрывает панель с целью, временем и пейсами', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(
      tester,
      source: source,
      now: DateTime(2026, 1, 1, 8),
      distanceResolver: (point) => point.longitude > 37.605 ? 15000 : 0,
    );
    await _enable(tester);

    expect(find.text('Цель: ПП 1'), findsOneWidget);
    // Время из таблицы, а прошедшее — в скобках.
    expect(find.text('10:00'), findsOneWidget);
    expect(find.text(' (4:00)'), findsOneWidget);
    expect(find.text('11:00'), findsOneWidget);
    expect(find.text(' (5:00)'), findsOneWidget);

    // Старт: внутри зоны, затем выход из неё.
    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 6),
      point: const LatLng(55.75, 37.60),
    );
    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 6),
      point: const LatLng(55.752, 37.603),
    );
    await _emit(tester, source, now: DateTime(2026, 1, 1, 8));

    expect(find.text('±8 м'), findsOneWidget);
    // 5 км до ПП: 2 ч до плана = 24:00/км, 3 ч до лимита = 36:00/км.
    expect(find.text('24:00'), findsOneWidget);
    expect(find.text('36:00'), findsOneWidget);
    // Общий темп от старта: 15 км за 2 ч = 8:00/км, ETA 8:40.
    expect(find.text('8:00'), findsOneWidget);
    expect(find.text('08:40'), findsOneWidget);
  });

  testWidgets('просроченные темпы показываются отрицательными и красным', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(
      tester,
      source: source,
      now: DateTime(2026, 1, 1, 12),
      distanceM: 10000,
    );
    await _enable(tester);
    await _emit(tester, source, now: DateTime(2026, 1, 1, 12));

    // Просроченные пейсы больше не показываются, на их месте прочерк.
    expect(find.text('-12:00'), findsNothing);
    expect(find.text('-6:00'), findsNothing);
    expect(find.text('—'), findsWidgets);
  });

  testWidgets('свёрнутая панель показывает обратный отсчёт крупными цифрами', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(tester, source: source, now: DateTime(2026, 1, 1, 8));
    await _enable(tester);
    await _emit(tester, source, now: DateTime(2026, 1, 1, 8));

    expect(find.text('24:00'), findsOneWidget);
    expect(find.text('36:00'), findsOneWidget);

    final downsize = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const ValueKey('track-map-live-minimize')),
        matching: find.byType(Icon),
      ),
    );
    expect(downsize.icon, Icons.keyboard_double_arrow_up);
    expect(downsize.color, AppColors.accent);

    await tester.tap(find.byKey(const ValueKey('track-map-live-minimize')));
    await tester.pumpAndSettle();

    expect(find.text('Цель: ПП 1'), findsNothing);
    expect(find.text(AppStrings.trackMapLiveBeforePlan), findsOneWidget);
    expect(find.text(AppStrings.trackMapLiveBeforeLimit), findsOneWidget);

    // В начале свёрнутой строки — номер цели в кружочке, как на карте.
    final badge = find.byKey(const ValueKey('track-map-live-badge'));
    expect(badge, findsOneWidget);
    expect(
      find.descendant(of: badge, matching: find.text('1')),
      findsOneWidget,
    );
    final expandIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const ValueKey('track-map-live-expand')),
        matching: find.byType(Icon),
      ),
    );
    expect(expandIcon.icon, Icons.keyboard_double_arrow_down);
    expect(expandIcon.color, AppColors.accent);
    // План в 10:00, лимит в 11:00, сейчас 8:00.
    expect(find.text('2:00'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);
    final countdown = tester.widget<Text>(find.text('2:00').first);
    expect(countdown.style?.fontSize, 17);
    expect(countdown.style?.color, isNot(AppColors.danger));

    await tester.tap(find.byKey(const ValueKey('track-map-live-expand')));
    await tester.pumpAndSettle();
    expect(find.text('Цель: ПП 1'), findsOneWidget);
  });

  testWidgets('в свёрнутом виде просроченное время красное и без пейса', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(
      tester,
      source: source,
      now: DateTime(2026, 1, 1, 12),
      distanceM: 10000,
    );
    await _enable(tester);
    await _emit(tester, source, now: DateTime(2026, 1, 1, 12));
    await tester.tap(find.byKey(const ValueKey('track-map-live-minimize')));
    await tester.pumpAndSettle();

    final plan = tester.widget<Text>(find.text('-2:00'));
    final limit = tester.widget<Text>(find.text('-1:00'));
    expect(plan.style?.color, AppColors.danger);
    expect(limit.style?.color, AppColors.danger);
    // Пейсы в скобках больше не показываются после просрочки.
    expect(find.text(' (-12:00)'), findsNothing);
    expect(find.text(' (-6:00)'), findsNothing);
  });

  testWidgets('стрелки и «Авто» переключают целевой чекпойнт', (tester) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(tester, source: source, now: DateTime(2026, 1, 1, 8));
    await _enable(tester);
    await _emit(tester, source, now: DateTime(2026, 1, 1, 8));

    expect(find.text('Цель: ПП 1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('track-map-live-next')));
    await tester.pumpAndSettle();
    expect(find.text('Цель: Финиш'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('track-map-live-auto')));
    await tester.pumpAndSettle();
    expect(find.text('Цель: ПП 1'), findsOneWidget);
  });

  testWidgets('на неподдерживаемой платформе кнопка сервиса скрыта', (
    tester,
  ) async {
    final source = _FakePositionSource()..supported = false;
    addTearDown(source.controller.close);
    await _pump(tester, source: source, now: DateTime(2026, 1, 1, 8));

    expect(find.byKey(const ValueKey('track-map-live-toggle')), findsNothing);
  });

  testWidgets('без разрешения панель не открывается', (tester) async {
    final source = _FakePositionSource()
      ..permission = LiveLocationPermission.denied;
    addTearDown(source.controller.close);
    await _pump(tester, source: source, now: DateTime(2026, 1, 1, 8));
    await _enable(tester);

    expect(find.text(AppStrings.trackMapLiveDenied), findsOneWidget);
    expect(find.text('Цель: ПП 1'), findsNothing);
  });

  testWidgets('частые измерения не обновляют панель чаще двух секунд', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(tester, source: source, now: DateTime(2026, 1, 1, 8));
    await _enable(tester);

    await _emit(tester, source, now: DateTime(2026, 1, 1, 8), accuracy: 8);
    expect(find.text('±8 м'), findsOneWidget);

    // То же время и та же точка: обновление подавлено, история не важна.
    await _emit(tester, source, now: DateTime(2026, 1, 1, 8), accuracy: 3);
    expect(find.text('±8 м'), findsOneWidget);
    expect(find.text('±3 м'), findsNothing);

    // Прошло больше двух секунд — точка обновляется.
    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 8, 0, 3),
      accuracy: 3,
    );
    expect(find.text('±3 м'), findsOneWidget);
  });

  testWidgets('новое измерение не пересобирает статические линии трека', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(tester, source: source, now: DateTime(2026, 1, 1, 8));
    await _enable(tester);
    await _emit(tester, source, now: DateTime(2026, 1, 1, 8));

    final polylines = tester
        .widget<PolylineLayer>(find.byType(PolylineLayer).first)
        .polylines;
    expect(polylines, isNotEmpty);

    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 8, 0, 10),
      accuracy: 4,
    );

    final after = tester
        .widget<PolylineLayer>(find.byType(PolylineLayer).first)
        .polylines;
    expect(identical(polylines, after), isTrue);
    expect(find.text('±4 м'), findsOneWidget);
  });

  testWidgets('сворачивание останавливает GPS, возврат поднимает поток', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(tester, source: source, now: DateTime(2026, 1, 1, 8));
    await _enable(tester);
    expect(source.controller.hasListener, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    expect(source.controller.hasListener, isFalse);

    // Новые измерения в свёрнутом приложении не принимаются.
    await _emit(tester, source, now: DateTime(2026, 1, 1, 8), accuracy: 8);
    expect(find.text(AppStrings.trackMapLiveWaiting), findsOneWidget);
    expect(find.text('±8 м'), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(source.controller.hasListener, isTrue);

    // После возврата история и панель продолжаются с новой точки.
    await _emit(tester, source, now: DateTime(2026, 1, 1, 8, 2), accuracy: 5);
    expect(find.text('±5 м'), findsOneWidget);
  });

  testWidgets('круг старта и подсказка исчезают после выхода из зоны', (
    tester,
  ) async {
    final source = _FakePositionSource();
    final monitor = _FakeStartZoneMonitor();
    addTearDown(source.controller.close);
    await _pump(
      tester,
      source: source,
      now: DateTime(2026, 1, 1, 6, 10),
      monitor: monitor,
    );
    await _enable(tester);

    expect(find.text(AppStrings.trackMapLiveAwaitingStart), findsOneWidget);
    expect(
      find.text(AppStrings.trackMapLiveStartZoneHint(150)),
      findsOneWidget,
    );
    var layer = tester.widget<CircleLayer>(
      find.byKey(const ValueKey('track-map-start-zone')),
    );
    expect(layer.circles, hasLength(1));
    expect(layer.circles.single.useRadiusInMeter, isTrue);
    expect(layer.circles.single.radius, 150);
    expect(layer.circles.single.point.latitude, closeTo(55.75, 1e-9));

    // Внутри стартовой зоны: старт ещё не засчитан.
    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 6, 5),
      point: const LatLng(55.75, 37.60),
    );
    expect(find.text(AppStrings.trackMapLiveAwaitingStart), findsOneWidget);
    expect(monitor.startCalls, 1);
    expect(monitor.radiusM, 150);
    expect(monitor.initiallyInside, isTrue);
    expect(monitor.notBefore, DateTime(2026, 1, 1, 6));
    expect(monitor.backgroundPermissionRequests, 1);

    // Вышли из круга: старт зафиксирован, круг и подсказка убраны.
    await _emit(tester, source, now: DateTime(2026, 1, 1, 6, 6));
    expect(find.byKey(const ValueKey('track-map-start-zone')), findsNothing);
    expect(find.text(AppStrings.trackMapLiveStartZoneHint(150)), findsNothing);
    expect(find.text(AppStrings.trackMapLiveAwaitingStart), findsNothing);
    expect(find.text(AppStrings.trackMapLiveOverallPace), findsOneWidget);
    expect(find.text(AppStrings.trackMapLiveActualPace), findsOneWidget);
    expect(monitor.stopCalls, greaterThanOrEqualTo(1));
  });

  testWidgets('радиус стартовой зоны растёт при включении дальше от старта', (
    tester,
  ) async {
    final source = _FakePositionSource();
    final monitor = _FakeStartZoneMonitor();
    addTearDown(source.controller.close);
    await _pump(
      tester,
      source: source,
      now: DateTime(2026, 1, 1, 5, 55),
      monitor: monitor,
    );
    await _enable(tester);

    // Примерно 220 м от старта: радиус округляется вверх до 300 м.
    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 5, 54),
      point: const LatLng(55.752, 37.60),
    );

    final layer = tester.widget<CircleLayer>(
      find.byKey(const ValueKey('track-map-start-zone')),
    );
    expect(layer.circles.single.radius, 300);
    expect(
      find.text(AppStrings.trackMapLiveStartZoneHint(300)),
      findsOneWidget,
    );
    expect(monitor.radiusM, 300);
  });

  testWidgets('пауза больше трёх минут не очищает историю темпа', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(
      tester,
      source: source,
      now: DateTime(2026, 1, 1, 8),
      distanceResolver: (point) => (point.longitude - 37.60) * 1000000,
    );
    await _enable(tester);
    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 6),
      point: const LatLng(55.75, 37.60),
    );
    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 6, 1),
      point: const LatLng(55.752, 37.603),
    );
    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 6, 2),
      point: const LatLng(55.755, 37.606),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    // Через 4 минуты после прошлой точки окно всё ещё содержит якорь.
    await _emit(
      tester,
      source,
      now: DateTime(2026, 1, 1, 6, 6),
      point: const LatLng(55.758, 37.609),
    );

    // 6 км за 300 с по якорю и последней точке = 0:50/км.
    expect(find.text('0:50'), findsOneWidget);
  });

  testWidgets('якорь старта из фона сразу включает темп гонки', (tester) async {
    final source = _FakePositionSource();
    final monitor = _FakeStartZoneMonitor()
      ..pendingAnchor = LiveStartAnchor(
        time: DateTime(2026, 1, 1, 7),
        point: const LatLng(55.75, 37.60),
      );
    addTearDown(source.controller.close);
    await _pump(
      tester,
      source: source,
      now: DateTime(2026, 1, 1, 8),
      distanceResolver: (point) => point.longitude > 37.605 ? 15000 : 0,
      monitor: monitor,
    );
    await _enable(tester);

    expect(find.byKey(const ValueKey('track-map-start-zone')), findsNothing);
    expect(find.text(AppStrings.trackMapLiveAwaitingStart), findsNothing);
    await _emit(tester, source, now: DateTime(2026, 1, 1, 8));

    // 15 км за час от фонового якоря = 4:00/км, ETA 8:20.
    expect(find.text('4:00'), findsOneWidget);
    expect(find.text('08:20'), findsOneWidget);
  });

  testWidgets('в горизонтальном режиме панель расширяется вправо', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(
      tester,
      source: source,
      now: DateTime(2026, 1, 1, 8),
      size: const Size(800, 400),
    );

    expect(
      tester.getSize(find.byKey(const ValueKey('track-map-panel'))).width,
      lessThan(60),
    );

    await _enable(tester);

    expect(
      tester.getSize(find.byKey(const ValueKey('track-map-panel'))).width,
      greaterThan(250),
    );
  });

  testWidgets(
    'live-режим карты показывает окно результатов и прокручивает его',
    (tester) async {
      final source = _FakePositionSource();
      addTearDown(source.controller.close);
      final controller = await _raceController();
      addTearDown(controller.dispose);
      await _pump(
        tester,
        source: source,
        now: DateTime(2026, 1, 1, 8),
        raceLiveController: controller,
      );
      expect(
        find.byKey(const ValueKey('track-map-race-results')),
        findsNothing,
      );

      await _enable(tester);
      expect(
        find.byKey(const ValueKey('track-map-race-results')),
        findsOneWidget,
      );
      final scroll = find.byKey(
        const ValueKey('track-map-race-results-scroll'),
      );
      expect(scroll, findsOneWidget);
      expect(tester.getSize(scroll).height, lessThanOrEqualTo(100.0));

      // Лидер, друзья и пользователь; строки без дублирования.
      for (final bib in ['101', '102', '103', '104', '105', '128', '115']) {
        expect(find.byKey(ValueKey('track-map-race-row-$bib')), findsOneWidget);
      }
      final friendText = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('track-map-race-row-102')),
          matching: find.text('102'),
        ),
      );
      expect(friendText.style?.color, AppColors.focus);
      final userText = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('track-map-race-row-115')),
          matching: find.text('115'),
        ),
      );
      expect(userText.style?.color, AppColors.accent);

      // Прокрутка: первая строка уходит вверх.
      final before = tester.getTopLeft(
        find.byKey(const ValueKey('track-map-race-row-101')),
      );
      await tester.drag(scroll, const Offset(0, -40));
      await tester.pumpAndSettle();
      final after = tester.getTopLeft(
        find.byKey(const ValueKey('track-map-race-row-101')),
      );
      expect(after.dy, lessThan(before.dy));

      // Сворачивание и разворачивание.
      await tester.tap(
        find.byKey(const ValueKey('track-map-race-results-toggle')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('track-map-race-row-101')),
        findsNothing,
      );
      expect(find.text(AppStrings.raceLiveTitle), findsNothing);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('track-map-race-results')))
            .width,
        lessThanOrEqualTo(48),
      );
      await tester.tap(
        find.byKey(const ValueKey('track-map-race-results-toggle')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('track-map-race-row-101')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('track-map-live-toggle')));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('окно результатов подсказывает настроить RaceResult', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    final controller = await _raceController(configured: false);
    addTearDown(controller.dispose);
    await _pump(
      tester,
      source: source,
      now: DateTime(2026, 1, 1, 8),
      raceLiveController: controller,
    );
    await _enable(tester);

    expect(
      find.byKey(const ValueKey('track-map-race-results-setup')),
      findsOneWidget,
    );
    expect(find.text(AppStrings.trackMapRaceResultsSetup), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('track-map-live-toggle')));
    await tester.pumpAndSettle();
  });
}
