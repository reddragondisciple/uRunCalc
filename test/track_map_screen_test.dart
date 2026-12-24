import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/map/map_basemap.dart';
import 'package:ultra_run_calc/features/map/map_tile_cache_base.dart';
import 'package:ultra_run_calc/features/map/manual_coverage_mark.dart';
import 'package:ultra_run_calc/features/map/track_map_data.dart';
import 'package:ultra_run_calc/features/map/track_map_screen.dart';

class _FakeCache implements MapTileCacheManager {
  _FakeCache({this.supported = true, this.region, this.cachedTiles = 0});

  final bool supported;
  PinnedMapRegion? region;
  final int cachedTiles;
  int saveCalls = 0;
  int pruneCalls = 0;

  @override
  bool get isSupported => supported;

  @override
  Future<PinnedMapRegion?> loadPinnedRegion() async => region;

  @override
  Future<void> savePinnedRegion(PinnedMapRegion region) async {
    saveCalls++;
    this.region = region;
  }

  @override
  Future<void> clearPinnedRegion() async {
    region = null;
  }

  @override
  Future<int> countCachedTiles(PinnedMapRegion region) async => cachedTiles;

  @override
  Future<void> prune() async {
    pruneCalls++;
  }
}

class _MemoryTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

TrackMapData _data() {
  return TrackMapData(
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
          ),
        ],
      ),
    ],
  );
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required MapBasemap basemap,
  required _FakeCache cache,
  TrackMapData? data,
  Future<List<TrackMapTrack>> Function()? loader,
  TileProvider Function(MapBasemap)? providerBuilder,
  List<ManualCoverageMark> manualMarks = const <ManualCoverageMark>[],
  ValueChanged<List<ManualCoverageMark>>? onMarks,
  double Function(LatLng)? distanceResolver,
  LatLng Function(LatLng)? snapResolver,
  TrackMapPointInfo? Function(LatLng)? pointInfoResolver,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: TrackMapScreen(
        data: data ?? _data(),
        initialBasemap: basemap,
        cacheManager: cache,
        allTracksLoader: loader,
        tileProviderBuilder: providerBuilder,
        manualMarks: manualMarks,
        onManualMarksChanged: onMarks,
        distanceResolver: distanceResolver,
        snapResolver: snapResolver,
        pointInfoResolver: pointInfoResolver,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    // `prune()` при открытии карты запускается по отметке в prefs.
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('карта показывает заголовок и элементы управления', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(tester, basemap: MapBasemap.none, cache: cache);

    expect(find.text('Тестовая дистанция'), findsOneWidget);
    expect(find.byKey(const ValueKey('track-map-close')), findsOneWidget);
    expect(find.byKey(const ValueKey('track-map-basemap')), findsOneWidget);
    expect(find.byKey(const ValueKey('track-map-save')), findsOneWidget);
    expect(cache.pruneCalls, 1);
  });

  testWidgets('повторное открытие карты не запускает полный prune', (
    tester,
  ) async {
    final first = _FakeCache();
    await _pumpScreen(tester, basemap: MapBasemap.none, cache: first);
    expect(first.pruneCalls, 1);

    final second = _FakeCache();
    await _pumpScreen(tester, basemap: MapBasemap.none, cache: second);
    expect(second.pruneCalls, 0);
  });

  testWidgets('без подложки район всё равно защищается для всех подложек', (
    tester,
  ) async {
    final cache = _FakeCache(cachedTiles: 3);
    await _pumpScreen(tester, basemap: MapBasemap.none, cache: cache);

    await tester.tap(find.byKey(const ValueKey('track-map-save')));
    await tester.pumpAndSettle();

    expect(cache.saveCalls, 1);
    expect(find.text(AppStrings.trackMapSaved(3)), findsOneWidget);
  });

  testWidgets('треки мероприятия загружаются автоматически', (tester) async {
    var loaded = false;
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      loader: () async {
        loaded = true;
        return const <TrackMapTrack>[];
      },
    );

    expect(loaded, isTrue);

    await tester.tap(find.byKey(const ValueKey('track-map-basemap')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.trackMapLayers), findsOneWidget);
    expect(find.text(AppStrings.trackMapLayersNoTracks), findsOneWidget);
  });

  testWidgets('слой знаковых мест показывает названия и чекбокс в слоях', (
    tester,
  ) async {
    final cache = _FakeCache();
    final layer = TrackMapTrack(
      id: 'places',
      label: 'Знаковые места',
      colorValue: 0xFF999999,
      segments: const [],
      markers: const [
        TrackMapMarker(
          point: LatLng(55.755, 37.605),
          label: 'озеро Утино',
          kind: TrackMapMarkerKind.waypoint,
        ),
      ],
      isWaypointLayer: true,
    );

    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      loader: () async => [layer],
      distanceResolver: (_) => 12345,
    );

    expect(
      find.byKey(
        const ValueKey('track-map-waypoint-places-12.35 км · озеро Утино'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('track-map-basemap')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('track-map-place-places')),
      findsOneWidget,
    );
  });

  testWidgets('повторное сохранение предупреждает о потере района', (
    tester,
  ) async {
    final cache = _FakeCache(
      region: const PinnedMapRegion(
        south: 55,
        west: 37,
        north: 56,
        east: 38,
        savedAtMs: 1,
      ),
    );
    await _pumpScreen(
      tester,
      basemap: MapBasemap.cyclOsm,
      cache: cache,
      providerBuilder: (_) => _MemoryTileProvider(),
    );

    await tester.tap(find.byKey(const ValueKey('track-map-save')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.trackMapSaveWarning), findsOneWidget);
    expect(cache.saveCalls, 0);

    await tester.tap(find.byKey(const ValueKey('track-map-save-confirm')));
    await tester.pumpAndSettle();

    expect(cache.saveCalls, 1);
    expect(cache.region!.savedAtMs, greaterThan(1));
    expect(find.text(AppStrings.trackMapSaved(0)), findsOneWidget);
  });

  testWidgets('сохранение сообщает, сколько тайлов района уже в кэше', (
    tester,
  ) async {
    final cache = _FakeCache(cachedTiles: 42);
    await _pumpScreen(
      tester,
      basemap: MapBasemap.cyclOsm,
      cache: cache,
      providerBuilder: (_) => _MemoryTileProvider(),
    );

    await tester.tap(find.byKey(const ValueKey('track-map-save')));
    await tester.pumpAndSettle();

    expect(cache.saveCalls, 1);
    expect(find.text(AppStrings.trackMapSaved(42)), findsOneWidget);
  });

  testWidgets('слои карты объясняют, как работает офлайн-кэш', (tester) async {
    final cache = _FakeCache();
    await _pumpScreen(tester, basemap: MapBasemap.none, cache: cache);

    await tester.tap(find.byKey(const ValueKey('track-map-basemap')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('track-map-cache-hint')), findsOneWidget);
    expect(find.text(AppStrings.trackMapCacheHint), findsOneWidget);
  });

  testWidgets('без файлового кэша сохранение объясняет про браузер', (
    tester,
  ) async {
    final cache = _FakeCache(supported: false);
    await _pumpScreen(tester, basemap: MapBasemap.none, cache: cache);

    await tester.tap(find.byKey(const ValueKey('track-map-save')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.trackMapCacheUnavailable), findsOneWidget);
    expect(cache.saveCalls, 0);
  });

  testWidgets('сохранение без предыдущего района не спрашивает', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.cyclOsm,
      cache: cache,
      providerBuilder: (_) => _MemoryTileProvider(),
    );

    await tester.tap(find.byKey(const ValueKey('track-map-save')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.trackMapSaveWarning), findsNothing);
    expect(cache.saveCalls, 1);
  });

  testWidgets('защищённый район включает ручные метки', (tester) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.cyclOsm,
      cache: cache,
      providerBuilder: (_) => _MemoryTileProvider(),
      manualMarks: const [
        ManualCoverageMark(lat: 55.9, lon: 38.2, kind: ManualCoverageKind.bog),
      ],
      onMarks: (_) {},
    );

    await tester.tap(find.byKey(const ValueKey('track-map-save')));
    await tester.pumpAndSettle();

    expect(cache.saveCalls, 1);
    expect(cache.region!.north, greaterThanOrEqualTo(55.9));
    expect(cache.region!.east, greaterThanOrEqualTo(38.2));
  });

  testWidgets('без редактора кнопки метки нет', (tester) async {
    final cache = _FakeCache();
    await _pumpScreen(tester, basemap: MapBasemap.none, cache: cache);

    expect(find.byKey(const ValueKey('track-map-add-mark')), findsNothing);
  });

  testWidgets('ручные метки показываются на карте', (tester) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      manualMarks: const [
        ManualCoverageMark(
          lat: 55.751,
          lon: 37.601,
          kind: ManualCoverageKind.ford,
        ),
        ManualCoverageMark(
          lat: 55.752,
          lon: 37.602,
          kind: ManualCoverageKind.bog,
          comment: 'топь',
        ),
      ],
      onMarks: (_) {},
    );

    expect(find.byKey(const ValueKey('track-map-add-mark')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('track-map-manual-mark-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('track-map-manual-mark-1')),
      findsOneWidget,
    );
  });

  testWidgets('тап по метке меняет тип и комментарий', (tester) async {
    final cache = _FakeCache();
    List<ManualCoverageMark>? saved;
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      manualMarks: const [
        ManualCoverageMark(
          lat: 55.751,
          lon: 37.601,
          kind: ManualCoverageKind.ford,
          comment: 'старый',
        ),
      ],
      onMarks: (marks) => saved = marks,
    );

    await tester.tap(find.byKey(const ValueKey('track-map-manual-mark-0')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.trackMapEditMark), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('track-map-mark-kind-sand')));
    await tester.enterText(
      find.byKey(const ValueKey('track-map-mark-comment')),
      'сухой песок',
    );
    await tester.tap(find.byKey(const ValueKey('track-map-mark-confirm')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved, hasLength(1));
    expect(saved!.first.kind, ManualCoverageKind.sand);
    expect(saved!.first.comment, 'сухой песок');
    expect(saved!.first.distanceM, isNull);
  });

  testWidgets('метку можно удалить из редактора', (tester) async {
    final cache = _FakeCache();
    List<ManualCoverageMark>? saved;
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      manualMarks: const [
        ManualCoverageMark(
          lat: 55.751,
          lon: 37.601,
          kind: ManualCoverageKind.sand,
        ),
      ],
      onMarks: (marks) => saved = marks,
    );

    await tester.tap(find.byKey(const ValueKey('track-map-manual-mark-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('track-map-mark-delete')));
    await tester.pumpAndSettle();

    expect(saved, isEmpty);
    expect(find.byKey(const ValueKey('track-map-manual-mark-0')), findsNothing);
    expect(find.text(AppStrings.trackMapMarkDeleted), findsOneWidget);
  });

  testWidgets('режим метки добавляет её по тапу на карту', (tester) async {
    final cache = _FakeCache();
    List<ManualCoverageMark>? saved;
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      onMarks: (marks) => saved = marks,
      distanceResolver: (point) => 1234,
    );

    await tester.tap(find.byKey(const ValueKey('track-map-add-mark')));
    await tester.pumpAndSettle();
    // Сначала диалог типа метки, потом постановка на карте.
    expect(find.text(AppStrings.trackMapMarkTypeTitle), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('track-map-mark-confirm')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.trackMapMarkPointHint), findsOneWidget);

    await tester.tap(find.byType(FlutterMap));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved, hasLength(1));
    expect(saved!.first.kind, ManualCoverageKind.ford);
    expect(saved!.first.distanceM, 1234);
    expect(saved!.first.createdAtMs, greaterThan(0));
    expect(
      find.byKey(const ValueKey('track-map-manual-mark-0')),
      findsOneWidget,
    );
    expect(find.text(AppStrings.trackMapMarkAdded), findsOneWidget);
  });

  testWidgets('метка-участок ставится двумя касаниями', (tester) async {
    final cache = _FakeCache();
    List<ManualCoverageMark>? saved;
    var distance = 1000.0;
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      onMarks: (marks) => saved = marks,
      distanceResolver: (point) {
        final value = distance;
        distance += 800;
        return value;
      },
    );

    await tester.tap(find.byKey(const ValueKey('track-map-add-mark')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('track-map-mark-kind-bog')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('track-map-mark-confirm')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.trackMapMarkStartHint), findsOneWidget);

    final mapCenter = tester.getCenter(find.byType(FlutterMap));
    await tester.tapAt(mapCenter);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.trackMapMarkEndHint), findsOneWidget);

    await tester.tapAt(mapCenter + const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved, hasLength(1));
    expect(saved!.first.kind, ManualCoverageKind.bog);
    expect(saved!.first.isSection, isTrue);
    expect(saved!.first.distanceM, 1000);
    expect(saved!.first.endDistanceM, 1800);
    expect(find.text(AppStrings.trackMapMarkSectionAdded), findsOneWidget);
  });

  testWidgets('короткий участок не добавляется', (tester) async {
    final cache = _FakeCache();
    List<ManualCoverageMark>? saved;
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      onMarks: (marks) => saved = marks,
      distanceResolver: (point) => 1000,
    );

    await tester.tap(find.byKey(const ValueKey('track-map-add-mark')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('track-map-mark-kind-sand')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('track-map-mark-confirm')));
    await tester.pumpAndSettle();

    final mapCenter = tester.getCenter(find.byType(FlutterMap));
    await tester.tapAt(mapCenter);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tapAt(mapCenter + const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(saved, isNull);
    expect(find.text(AppStrings.trackMapMarkTooShort), findsOneWidget);
  });

  testWidgets('в слоях карты есть чекбоксы треков и режимы основного', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      loader: () async => [
        TrackMapTrack(
          id: 'other',
          label: 'Другая дистанция',
          colorValue: 0xFF2196F3,
          segments: const [
            [LatLng(55.80, 37.70), LatLng(55.81, 37.71)],
          ],
          lengthM: 5000,
        ),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('track-map-basemap')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('track-map-display-color')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('track-map-display-elevation')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('track-map-display-coverage')),
      findsOneWidget,
    );
    final checkbox = find.byKey(const ValueKey('track-map-track-other'));
    expect(checkbox, findsOneWidget);

    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(checkbox).value, isTrue);
  });

  testWidgets('метка ПП раскрывает детали в самой подписи', (tester) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      data: TrackMapData(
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
                point: LatLng(55.755, 37.61),
                label: 'ПП 1',
                kind: TrackMapMarkerKind.checkpoint,
                number: 1,
                distanceM: 12000,
                limitMinutes: 90,
                planMinutes: 85,
                limitClockMinutes: 7 * 60 + 30,
                planClockMinutes: 7 * 60 + 25,
                stopSeconds: 300,
                weather: 'Погода: +15° (+14°), 🌧 0.2 мм, 💨 ➡️ 2.8 м/с',
              ),
            ],
          ),
        ],
      ),
    );

    const markerKey = ValueKey('track-map-marker-ПП 1-checkpoint');
    const detailKey = ValueKey('track-map-marker-detail-ПП 1-checkpoint');
    expect(find.byKey(markerKey), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    // В свёрнутой подписи номерного ПП виден километраж, а не название.
    expect(find.text('12 км'), findsOneWidget);
    expect(find.text('ПП 1'), findsNothing);
    expect(find.byKey(detailKey), findsNothing);

    await tester.tap(find.byKey(markerKey));
    await tester.pumpAndSettle();

    expect(find.text('ПП 1'), findsOneWidget);
    expect(find.byKey(detailKey), findsOneWidget);
    expect(
      find.text(
        '12 км, лимит 07:30 (1:30), план 07:25 (1:25)\n'
        'Погода: +15° (+14°), 🌧 0.2 мм, 💨 ➡️ 2.8 м/с',
      ),
      findsOneWidget,
    );
    expect(find.text(AppStrings.trackMapCheckpointStop), findsNothing);

    await tester.tap(find.byKey(markerKey));
    await tester.pumpAndSettle();
    expect(find.byKey(detailKey), findsNothing);
    expect(find.text('12 км'), findsOneWidget);
    expect(find.text('ПП 1'), findsNothing);
  });

  testWidgets(
    'совпадающие старт и финиш дают общую подсказку с двумя блоками',
    (tester) async {
      final cache = _FakeCache();
      await _pumpScreen(
        tester,
        basemap: MapBasemap.none,
        cache: cache,
        data: TrackMapData(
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
                  planClockMinutes: 5 * 60 + 50,
                ),
                TrackMapMarker(
                  point: LatLng(55.75, 37.60),
                  label: 'Финиш',
                  kind: TrackMapMarkerKind.finish,
                  distanceM: 42000,
                  limitMinutes: 540,
                  planMinutes: 480,
                  limitClockMinutes: 15 * 60,
                  planClockMinutes: 14 * 60,
                ),
              ],
            ),
          ],
        ),
      );

      const markerKey = ValueKey('track-map-marker-Старт / Финиш-start-finish');
      const detailKey = ValueKey('track-map-marker-detail-start-finish');
      expect(find.byKey(markerKey), findsOneWidget);
      expect(find.byKey(detailKey), findsNothing);

      await tester.tap(find.byKey(markerKey));
      await tester.pumpAndSettle();

      expect(find.byKey(detailKey), findsOneWidget);
      expect(
        find.text(
          'Старт: 0.0 км, лимит 06:00, план 05:50\n'
          'Финиш: 42 км, лимит 15:00 (9:00), план 14:00 (8:00)',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('подпись вертикального трека встаёт сбоку от метки', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      data: TrackMapData(
        title: 'Тестовая дистанция',
        tracks: [
          TrackMapTrack(
            id: 'current',
            label: 'Тест',
            colorValue: 0xFFFF9800,
            vertices: const [
              [
                TrackMapVertex(point: LatLng(55.75, 37.60), distanceM: 0),
                TrackMapVertex(point: LatLng(55.755, 37.60), distanceM: 556),
                TrackMapVertex(point: LatLng(55.76, 37.60), distanceM: 1112),
              ],
            ],
            markers: const [
              TrackMapMarker(
                point: LatLng(55.755, 37.60),
                label: 'ПП 1',
                kind: TrackMapMarkerKind.checkpoint,
                number: 1,
                distanceM: 556,
              ),
            ],
          ),
        ],
      ),
    );

    const prefix = 'track-map-caption-placement-ПП 1-checkpoint-';
    final sides = <String>[
      for (final side in ['above', 'below', 'left', 'right'])
        if (find.byKey(ValueKey('$prefix$side')).evaluate().isNotEmpty) side,
    ];
    expect(sides, hasLength(1));
    expect(sides.single, anyOf('left', 'right'));
  });

  testWidgets('близкие подписи разводятся по разным сторонам', (tester) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      data: TrackMapData(
        title: 'Тестовая дистанция',
        tracks: [
          TrackMapTrack(
            id: 'current',
            label: 'Тест',
            colorValue: 0xFFFF9800,
            vertices: [
              [
                for (var index = 0; index <= 20; index++)
                  TrackMapVertex(
                    point: LatLng(55.75 + index * 0.0005, 37.60),
                    distanceM: index * 55.6,
                  ),
              ],
            ],
            markers: const [
              TrackMapMarker(
                point: LatLng(55.75495, 37.60),
                label: 'ПП 1',
                kind: TrackMapMarkerKind.checkpoint,
                number: 1,
                distanceM: 550,
              ),
              TrackMapMarker(
                point: LatLng(55.755, 37.60),
                label: 'ПП 2',
                kind: TrackMapMarkerKind.checkpoint,
                number: 2,
                distanceM: 556,
              ),
            ],
          ),
        ],
      ),
    );

    String? sideOf(String stateKey) {
      for (final side in ['above', 'below', 'left', 'right']) {
        if (find
            .byKey(ValueKey('track-map-caption-placement-$stateKey-$side'))
            .evaluate()
            .isNotEmpty) {
          return side;
        }
      }
      return null;
    }

    final first = sideOf('ПП 1-checkpoint');
    final second = sideOf('ПП 2-checkpoint');
    expect(first, isNotNull);
    expect(second, isNotNull);
    expect(first, isNot(second));
  });

  testWidgets('одноимённые отметки не дублируют ключи при движении', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      data: TrackMapData(
        title: 'Тестовая дистанция',
        tracks: [
          TrackMapTrack(
            id: 'current',
            label: 'Тест',
            colorValue: 0xFFFF9800,
            vertices: const [
              [
                TrackMapVertex(point: LatLng(55.75, 37.60), distanceM: 0),
                TrackMapVertex(point: LatLng(55.76, 37.60), distanceM: 1112),
              ],
            ],
            markers: const [
              TrackMapMarker(
                point: LatLng(55.752, 37.60),
                label: 'Брод',
                kind: TrackMapMarkerKind.waypoint,
              ),
              TrackMapMarker(
                point: LatLng(55.755, 37.60),
                label: 'Брод',
                kind: TrackMapMarkerKind.waypoint,
              ),
              TrackMapMarker(
                point: LatLng(55.758, 37.60),
                label: 'Брод',
                kind: TrackMapMarkerKind.waypoint,
              ),
            ],
          ),
        ],
      ),
    );

    // Одинаковые названия получают суффикс, поэтому ключи уникальны.
    for (final key in [
      'Брод-waypoint',
      'Брод-waypoint-#1',
      'Брод-waypoint-#2',
    ]) {
      expect(
        find.byKey(ValueKey('track-map-marker-caption-$key')),
        findsOneWidget,
      );
    }
    expect(find.text('Брод'), findsNWidgets(3));

    for (var i = 0; i < 5; i++) {
      await tester.drag(find.byType(TrackMapScreen), const Offset(-60, -40));
      await tester.pump();
    }

    // Старые копии подписей не накапливаются: их по-прежнему три.
    expect(find.text('Брод'), findsNWidgets(3));
  });

  testWidgets('старт и финиш рядом показываются одной подписью', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      data: TrackMapData(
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
              ),
              TrackMapMarker(
                point: LatLng(55.7505, 37.60),
                label: 'Финиш',
                kind: TrackMapMarkerKind.finish,
                distanceM: 1000,
              ),
            ],
          ),
        ],
      ),
    );

    expect(find.text('Старт / Финиш'), findsOneWidget);
    expect(find.text('Финиш'), findsNothing);
    expect(find.byIcon(Icons.flag), findsOneWidget);
  });

  testWidgets('флаг показывает чекпойнты второстепенных треков в 100 м', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      data: TrackMapData(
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
                label: 'ПП 1',
                kind: TrackMapMarkerKind.checkpoint,
                number: 1,
                distanceM: 10000,
              ),
            ],
          ),
        ],
      ),
      loader: () async => [
        TrackMapTrack(
          id: 'other',
          label: 'Другая дистанция',
          colorValue: 0xFF2196F3,
          segments: const [
            [LatLng(55.7501, 37.60), LatLng(55.751, 37.601)],
          ],
          markers: const [
            TrackMapMarker(
              point: LatLng(55.7502, 37.60),
              label: 'Старт',
              kind: TrackMapMarkerKind.start,
            ),
            TrackMapMarker(
              point: LatLng(55.7503, 37.60),
              label: 'ПП 7',
              kind: TrackMapMarkerKind.checkpoint,
              number: 7,
            ),
          ],
        ),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('track-map-basemap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('track-map-track-other')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('track-map-secondary-flag-ПП 1-checkpoint')),
      findsOneWidget,
    );
    expect(find.text('старт'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    // Рядом стоящие метки второстепенного трека не дублируются.
    expect(
      find.byKey(const ValueKey('track-map-secondary-marker-other-С')),
      findsNothing,
    );
  });

  testWidgets('в горизонтальном режиме панель сбоку, в портретном — сверху', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final cache = _FakeCache();
    await _pumpScreen(tester, basemap: MapBasemap.none, cache: cache);

    final panel = find.byKey(const ValueKey('track-map-panel'));
    final portrait = tester.getSize(panel);
    expect(portrait.width, greaterThan(300));

    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();

    final landscape = tester.getSize(panel);
    expect(landscape.width, lessThan(60));
    expect(landscape.height, greaterThan(portrait.height));
    expect(find.text('Тестовая дистанция'), findsOneWidget);
  });

  testWidgets('карта строится с сетевым провайдером тайлов по умолчанию', (
    tester,
  ) async {
    // Регрессия: `TileLayer` дописывает `User-Agent` в карту заголовков
    // провайдера через `putIfAbsent`, поэтому карта обязана быть изменяемой.
    // На `const`-карте исключение в `build` в release превращало весь экран в
    // серый `ErrorWidget` без текста.
    await tester.pumpWidget(
      MaterialApp(
        home: TrackMapScreen(
          data: _data(),
          initialBasemap: MapBasemap.osmStandard,
          cacheManager: _FakeCache(supported: false),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Тестовая дистанция'), findsOneWidget);
    expect(find.byKey(const ValueKey('track-map-close')), findsOneWidget);
    expect(find.byType(TileLayer), findsOneWidget);
  });

  testWidgets('тап по треку открывает панель с данными о точке', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      pointInfoResolver: (_) => const TrackMapPointInfo(
        km: 12.345,
        nextCheckpoint: 'CP2 · 3.4 км',
        rows: [
          TrackMapInfoRow('Высота', '240 м'),
          TrackMapInfoRow('Покрытие', 'Грунт'),
        ],
      ),
    );

    expect(find.byKey(const ValueKey('track-map-point-km')), findsNothing);
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final onTap = map.options.onTap;
    expect(onTap, isNotNull);
    onTap!(
      const TapPosition(Offset(100, 200), Offset(100, 200)),
      const LatLng(55.75, 37.61),
    );
    await tester.pumpAndSettle();

    expect(find.text('12.35 км'), findsOneWidget);
    expect(
      find.text('${AppStrings.trackMapPointNext}: CP2 · 3.4 км'),
      findsOneWidget,
    );
    expect(find.text('Высота: 240 м'), findsOneWidget);
    expect(find.text('Покрытие: Грунт'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('track-map-point-marker')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('track-map-point-close')));
    await tester.pumpAndSettle();
    expect(find.text('12.35 км'), findsNothing);
    expect(find.byKey(const ValueKey('track-map-point-marker')), findsNothing);
  });

  testWidgets('линейка считает расстояние по треку и убирается крестиком', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      distanceResolver: (point) => point.longitude * 100000,
      snapResolver: (point) => point,
    );

    await tester.tap(find.byKey(const ValueKey('track-map-ruler')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.trackMapRulerHint), findsOneWidget);

    await tester.tapAt(const Offset(200, 300));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(280, 340));
    await tester.pumpAndSettle();

    final alongLabel = tester
        .widget<Text>(find.byKey(const ValueKey('track-map-ruler-distance')))
        .data;
    expect(alongLabel, matches(RegExp(r'^\d+([.,]\d+)?\s*(м|км)$')));

    await tester.tap(find.byKey(const ValueKey('track-map-ruler-clear')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('track-map-ruler-distance')),
      findsNothing,
    );
  });

  testWidgets('линейка считает по прямой, если точка вне трека', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(
      tester,
      basemap: MapBasemap.none,
      cache: cache,
      distanceResolver: (point) => point.longitude * 100000,
      snapResolver: (point) => LatLng(point.latitude + 1, point.longitude),
    );

    await tester.tap(find.byKey(const ValueKey('track-map-ruler')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 300));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(280, 340));
    await tester.pumpAndSettle();

    final straightLabel = tester
        .widget<Text>(find.byKey(const ValueKey('track-map-ruler-distance')))
        .data;
    expect(straightLabel, matches(RegExp(r'^\d+([.,]\d+)?\s*(м|км)$')));
  });
}
