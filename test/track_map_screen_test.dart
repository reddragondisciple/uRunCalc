import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/map/map_basemap.dart';
import 'package:ultra_run_calc/features/map/map_tile_cache_base.dart';
import 'package:ultra_run_calc/features/map/manual_coverage_mark.dart';
import 'package:ultra_run_calc/features/map/track_map_data.dart';
import 'package:ultra_run_calc/features/map/track_map_screen.dart';

class _FakeCache implements MapTileCacheManager {
  _FakeCache({this.supported = true, this.region});

  final bool supported;
  PinnedMapRegion? region;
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
  Future<List<TrackMapTrack>> Function()? loader,
  TileProvider Function(MapBasemap)? providerBuilder,
  List<ManualCoverageMark> manualMarks = const <ManualCoverageMark>[],
  ValueChanged<List<ManualCoverageMark>>? onMarks,
  double Function(LatLng)? distanceResolver,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: TrackMapScreen(
        data: _data(),
        initialBasemap: basemap,
        cacheManager: cache,
        allTracksLoader: loader,
        tileProviderBuilder: providerBuilder,
        manualMarks: manualMarks,
        onManualMarksChanged: onMarks,
        distanceResolver: distanceResolver,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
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

  testWidgets('без подложки сохранение просит выбрать источник', (
    tester,
  ) async {
    final cache = _FakeCache();
    await _pumpScreen(tester, basemap: MapBasemap.none, cache: cache);

    await tester.tap(find.byKey(const ValueKey('track-map-save')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.trackMapSaveNeedsBasemap), findsOneWidget);
    expect(cache.saveCalls, 0);
  });

  testWidgets('переключатель всех треков вызывает загрузчик', (tester) async {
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

    await tester.tap(find.byKey(const ValueKey('track-map-show-all')));
    await tester.pumpAndSettle();

    expect(loaded, isTrue);
    expect(find.text(AppStrings.trackMapAllEmpty), findsOneWidget);
  });

  testWidgets('повторное сохранение предупреждает о потере района', (
    tester,
  ) async {
    final cache = _FakeCache(
      region: const PinnedMapRegion(
        sourceId: 'cyclosm',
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
    expect(cache.region!.sourceId, MapBasemap.cyclOsm.id);
    expect(find.text(AppStrings.trackMapSaved), findsOneWidget);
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
    expect(find.text(AppStrings.trackMapAddMarkHint), findsOneWidget);

    await tester.tapAt(const Offset(100, 500));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.trackMapAddMark), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('track-map-mark-confirm')));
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
}
