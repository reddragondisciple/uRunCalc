import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/map/map_basemap.dart';
import 'package:ultra_run_calc/features/map/map_tile_cache_base.dart';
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
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: TrackMapScreen(
        data: _data(),
        initialBasemap: basemap,
        cacheManager: cache,
        allTracksLoader: loader,
        tileProviderBuilder: providerBuilder,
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
}
