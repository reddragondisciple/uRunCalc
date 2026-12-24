import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/map/live_checkpoint.dart';
import 'package:ultra_run_calc/features/map/live_position_source.dart';
import 'package:ultra_run_calc/features/map/map_basemap.dart';
import 'package:ultra_run_calc/features/map/map_tile_cache_base.dart';
import 'package:ultra_run_calc/features/map/track_map_data.dart';
import 'package:ultra_run_calc/features/map/track_map_screen.dart';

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

class _MemoryTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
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
        ),
      ],
    ),
  ],
);

Future<void> _pump(
  WidgetTester tester, {
  required _FakePositionSource source,
  MapBasemap basemap = MapBasemap.none,
  Future<bool> Function(Uri uri)? sosUriLauncher,
  Future<bool> Function(String text)? sosTextSharer,
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: TrackMapScreen(
        data: _data(),
        initialBasemap: basemap,
        cacheManager: _FakeCache(),
        tileProviderBuilder: (_) => _MemoryTileProvider(),
        positionSource: source,
        sosUriLauncher: sosUriLauncher,
        sosTextSharer: sosTextSharer,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('SOS под линейкой и кнопки не перекрывают легенду', (
    tester,
  ) async {
    final source = _FakePositionSource();
    addTearDown(source.controller.close);
    await _pump(tester, source: source, basemap: MapBasemap.osmStandard);

    // Включаем режим «Подъём», чтобы появилась легенда.
    await tester.tap(find.byKey(const ValueKey('track-map-basemap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('track-map-display-elevation')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    final ruler = tester.getRect(find.byKey(const ValueKey('track-map-ruler')));
    final sos = tester.getRect(find.byKey(const ValueKey('track-map-sos')));
    final legend = tester.getRect(
      find.byKey(const ValueKey('track-map-legend')),
    );

    expect(sos.top, greaterThanOrEqualTo(ruler.bottom));
    expect(sos.left, lessThan(100));
    expect(ruler.overlaps(legend), isFalse);
    expect(sos.overlaps(legend), isFalse);
  });

  testWidgets('SOS показывает крупные координаты и отправляет их', (
    tester,
  ) async {
    final source = _FakePositionSource()
      ..lastKnown = LivePosition(
        point: const LatLng(55.755, 37.61),
        time: DateTime(2026, 1, 1, 12),
        accuracyM: 8,
      );
    addTearDown(source.controller.close);
    final launched = <Uri>[];
    final shared = <String>[];
    await _pump(
      tester,
      source: source,
      sosUriLauncher: (uri) async {
        launched.add(uri);
        return true;
      },
      sosTextSharer: (text) async {
        shared.add(text);
        return true;
      },
    );

    await tester.tap(find.byKey(const ValueKey('track-map-sos')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('track-map-sos-dialog')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('track-map-sos-latitude')))
          .data,
      '55.755000',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('track-map-sos-longitude')))
          .data,
      '37.610000',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('track-map-sos-latitude')))
          .style
          ?.fontSize,
      greaterThanOrEqualTo(24),
    );
    expect(find.text(AppStrings.trackMapSosAccuracy(8)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('track-map-sos-sms')));
    await tester.pumpAndSettle();
    expect(launched, hasLength(1));
    expect(launched.single.scheme, 'sms');
    expect(launched.single.queryParameters['body'], contains('55.755000'));

    await tester.tap(find.byKey(const ValueKey('track-map-sos-share')));
    await tester.pumpAndSettle();
    expect(shared, hasLength(1));
    expect(shared.single, contains('55.755000, 37.610000'));

    await tester.tap(find.byKey(const ValueKey('track-map-sos-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('track-map-sos-dialog')), findsNothing);
  });

  testWidgets('SOS без разрешения на геолокацию просит включить доступ', (
    tester,
  ) async {
    final source = _FakePositionSource()
      ..permission = LiveLocationPermission.denied;
    addTearDown(source.controller.close);
    await _pump(tester, source: source);

    await tester.tap(find.byKey(const ValueKey('track-map-sos')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('track-map-sos-dialog')), findsNothing);
    expect(find.text(AppStrings.trackMapLiveDenied), findsOneWidget);
  });
}
