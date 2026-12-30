import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/track_parse_async.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_data.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_editor_screen.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_photo_background.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_photo_math.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_track.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_track_loader.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_track_store.dart';
import 'package:ultra_run_calc/features/race_live/race_live_board.dart';
import 'package:ultra_run_calc/features/race_live/race_live_models.dart';

const String _officialGpx =
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">'
    '<trk><trkseg>'
    '<trkpt lat="55.0" lon="37.0"/>'
    '<trkpt lat="55.05" lon="37.05"/>'
    '<trkpt lat="55.1" lon="37.1"/>'
    '</trkseg></trk></gpx>';

late Uint8List _tilePng;
late Uint8List _photoPng;

class _FakeTileProvider extends TileProvider {
  _FakeTileProvider(this.bytes);

  final Uint8List bytes;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(bytes);
}

Future<Uint8List> _makePng({
  int width = 16,
  int height = 16,
  Color color = const Color(0xFF808080),
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = color,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

PosterData _data() {
  const user = RaceLiveEntry(
    bib: '123',
    bib1: '123',
    placeRaw: '5',
    place: 5,
    splitLabel: 'Finish',
    chipSeconds: 12345,
    paceSecondsPerKm: 360,
    gunSeconds: 12400,
    genderRankRaw: '4',
    genderPlace: 4,
    categoryPlace: 2,
    categoryRaw: '2',
    categoryName: 'M40',
    isFinish: true,
  );
  const board = RaceLiveBoard(
    user: user,
    top: [],
    ahead: [],
    behind: [],
    rankedCount: 100,
    stats: RaceLiveStats(started: 100, finished: 80, dnf: 15, dsq: 5),
    gapToWinnerSeconds: 600,
    gapToCategoryWinnerSeconds: 120,
    overallPercentile: 95,
    categoryPercentile: 90,
  );
  return const PosterData(
    eventName: 'Тестовая гонка',
    distanceName: '100 км',
    board: board,
  );
}

PosterTrackGeometry _geometry() => PosterTrackGeometry(
  segments: const [
    [
      PosterTrackPoint(55.0, 37.0),
      PosterTrackPoint(55.05, 37.08),
      PosterTrackPoint(55.1, 37.0),
    ],
  ],
);

Future<PosterTrackLoader> _personalLoader() async {
  final store = MemoryPosterGeometryStore();
  await store.save('personal-1', _geometry());
  return PosterTrackLoader(
    geometryStore: store,
    officialTrackReader: (_, _) async => null,
  );
}

Future<PosterTrackLoader> _officialLoader() {
  return Future.value(
    PosterTrackLoader(
      geometryStore: MemoryPosterGeometryStore(),
      officialTrackReader: (_, _) async => _officialGpx,
    ),
  );
}

void _usePhoneSurface(WidgetTester tester, {Size size = const Size(390, 844)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _app(Widget child) =>
    MaterialApp(theme: ThemeData.dark(useMaterial3: true), home: child);

Future<void> _pumpPoster(
  WidgetTester tester, {
  required PosterTrackLoader loader,
  String? personalTrackId,
  Future<Uint8List?> Function()? pickPhoto,
}) async {
  await tester.pumpWidget(
    _app(
      PosterEditorScreen(
        data: _data(),
        personalTrackId: personalTrackId,
        trackLoader: loader,
        pickPhoto: pickPhoto,
        tileProviderBuilder: (_) => _FakeTileProvider(_tilePng),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(
  WidgetTester tester,
  String listKey,
  Finder finder,
) async {
  final list = find.byKey(ValueKey(listKey));
  await tester.drag(list, const Offset(0, 2000));
  await tester.pumpAndSettle();
  final scrollable = find
      .descendant(of: list, matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(finder, 120, scrollable: scrollable);
  await tester.pumpAndSettle();
}

Future<void> _tapInList(
  WidgetTester tester,
  String listKey,
  Finder finder,
) async {
  await _scrollTo(tester, listKey, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    debugParseTrackSynchronously = true;
    _tilePng = await _makePng(width: 8, height: 8);
    _photoPng = await _makePng(width: 96, height: 96);
  });

  tearDownAll(() {
    debugParseTrackSynchronously = false;
  });

  testWidgets('по умолчанию показывает личный трек на приглушённой карте', (
    tester,
  ) async {
    _usePhoneSurface(tester);
    final loader = await _personalLoader();
    await _pumpPoster(tester, loader: loader, personalTrackId: 'personal-1');

    expect(find.byKey(const ValueKey('poster-map')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-placeholder')), findsNothing);
    expect(find.text(AppStrings.raceLivePosterPersonalTrack), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-hero-chipTime')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-attribution')), findsOneWidget);
    final attribution = tester.widget<Text>(
      find.byKey(const ValueKey('poster-attribution')),
    );
    expect(attribution.data, contains('CyclOSM'));
  });

  testWidgets('без личного трека подставляет официальный трек дистанции', (
    tester,
  ) async {
    _usePhoneSurface(tester);
    final loader = await _officialLoader();
    await _pumpPoster(tester, loader: loader);

    expect(find.byKey(const ValueKey('poster-map')), findsOneWidget);
    expect(find.text(AppStrings.raceLivePosterOfficialTrack), findsOneWidget);
  });

  testWidgets('картой можно управлять: масштаб, поворот, подложки', (
    tester,
  ) async {
    _usePhoneSurface(tester);
    final loader = await _personalLoader();
    await _pumpPoster(tester, loader: loader, personalTrackId: 'personal-1');

    MapCamera camera() => tester
        .widget<FlutterMap>(find.byKey(const ValueKey('poster-map')))
        .mapController!
        .camera;
    final initialZoom = camera().zoom;

    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-zoom-in')),
    );
    expect(camera().zoom, greaterThan(initialZoom));

    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-rotate-right')),
    );
    expect(camera().rotation, closeTo(15, 0.01));
    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-rotate-left')),
    );
    expect(camera().rotation, closeTo(0, 0.01));

    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-rotate-right')),
    );
    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-reset-rotation')),
    );
    expect(camera().rotation, closeTo(0, 0.01));

    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-basemap-osm')),
    );
    final osm = tester.widget<Text>(
      find.byKey(const ValueKey('poster-attribution')),
    );
    expect(osm.data, contains('OpenStreetMap'));
    expect(find.byKey(const ValueKey('poster-map')), findsOneWidget);

    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-basemap-none')),
    );
    expect(find.byKey(const ValueKey('poster-attribution')), findsNothing);
    expect(find.byKey(const ValueKey('poster-map')), findsOneWidget);
  });

  testWidgets('стили, форматы и лимит показателей работают без потери данных', (
    tester,
  ) async {
    _usePhoneSurface(tester);
    final loader = await _officialLoader();
    await _pumpPoster(tester, loader: loader);

    await tester.tap(find.text(AppStrings.raceLivePosterViewTab));
    await tester.pumpAndSettle();
    await _tapInList(
      tester,
      'poster-view-list',
      find.byKey(const ValueKey('poster-style-edges')),
    );
    expect(
      find.byKey(const ValueKey('poster-overlay-edges-top')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('poster-overlay-edges-bottom')),
      findsOneWidget,
    );

    await _tapInList(
      tester,
      'poster-view-list',
      find.byKey(const ValueKey('poster-style-top')),
    );
    expect(find.byKey(const ValueKey('poster-overlay-top')), findsOneWidget);

    await _tapInList(
      tester,
      'poster-view-list',
      find.byKey(const ValueKey('poster-aspect-ratio11')),
    );
    expect(find.byKey(const ValueKey('poster-map')), findsOneWidget);

    await tester.tap(find.text(AppStrings.raceLivePosterDataTab));
    await tester.pumpAndSettle();
    for (final field in [
      PosterField.gunTime,
      PosterField.gapWinner,
      PosterField.gapCategory,
      PosterField.dnf,
    ]) {
      await _tapInList(
        tester,
        'poster-data-list',
        find.byKey(ValueKey('poster-field-${field.name}')),
      );
    }
    await tester.drag(
      find.byKey(const ValueKey('poster-data-list')),
      const Offset(0, 1600),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('poster-fields-limit')), findsOneWidget);

    await _scrollTo(
      tester,
      'poster-data-list',
      find.byKey(const ValueKey('poster-field-started')),
    );
    final blocked = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('poster-field-started')),
    );
    expect(blocked.onChanged, isNull);

    await _tapInList(
      tester,
      'poster-data-list',
      find.byKey(const ValueKey('poster-field-dnf')),
    );
    await _scrollTo(
      tester,
      'poster-data-list',
      find.byKey(const ValueKey('poster-field-started')),
    );
    final enabled = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('poster-field-started')),
    );
    expect(enabled.onChanged, isNotNull);
  });

  testWidgets('фото: выбор из галереи, три режима кадрирования и сброс рамки', (
    tester,
  ) async {
    _usePhoneSurface(tester);
    var picks = 0;
    // Официального трека нет — без карты остаётся выбор фото.
    final noTrack = PosterTrackLoader(
      geometryStore: MemoryPosterGeometryStore(),
      officialTrackReader: (_, _) async => null,
    );
    await _pumpPoster(
      tester,
      loader: noTrack,
      pickPhoto: () async {
        picks++;
        return _photoPng;
      },
    );

    expect(find.byKey(const ValueKey('poster-placeholder')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-map')), findsNothing);
    final pickButton = find.byKey(const ValueKey('poster-pick-photo-empty'));
    await _scrollTo(tester, 'poster-background-list', pickButton);
    await tester.runAsync(() async {
      await tester.tap(pickButton);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pumpAndSettle();
    expect(picks, 1);
    expect(find.byKey(const ValueKey('poster-photo')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-placeholder')), findsNothing);
    expect(find.byKey(const ValueKey('poster-attribution')), findsNothing);

    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('poster-crop-fit')))
          .selected,
      isTrue,
    );
    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-crop-cover')),
    );
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('poster-crop-cover')))
          .selected,
      isTrue,
    );
    expect(
      find.byKey(const ValueKey('poster-photo-crop-gestures')),
      findsNothing,
    );

    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-crop-frame')),
    );
    final gestures = find.byKey(const ValueKey('poster-photo-crop-gestures'));
    expect(gestures, findsOneWidget);
    expect(
      tester
          .widget<PosterPhotoBackground>(
            find.byKey(const ValueKey('poster-photo')),
          )
          .crop,
      PosterCropState.identity,
    );

    await tester.drag(gestures, const Offset(36, 0));
    await tester.pumpAndSettle();
    final moved = tester
        .widget<PosterPhotoBackground>(
          find.byKey(const ValueKey('poster-photo')),
        )
        .crop;
    expect(moved, isNot(PosterCropState.identity));

    await _tapInList(
      tester,
      'poster-background-list',
      find.byKey(const ValueKey('poster-crop-reset')),
    );
    expect(
      tester
          .widget<PosterPhotoBackground>(
            find.byKey(const ValueKey('poster-photo')),
          )
          .crop,
      PosterCropState.identity,
    );
    expect(find.byKey(const ValueKey('poster-crop-reset')), findsNothing);
  });

  testWidgets('режим скриншота скрывает управление и выходит по нажатию', (
    tester,
  ) async {
    _usePhoneSurface(tester);
    final loader = await _officialLoader();
    await _pumpPoster(tester, loader: loader);

    await tester.tap(find.text(AppStrings.raceLivePosterViewTab));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('poster-aspect-screen')), findsOneWidget);
    await _tapInList(
      tester,
      'poster-view-list',
      find.byKey(const ValueKey('poster-prepare')),
    );

    expect(find.byKey(const ValueKey('poster-clean-view')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-hero-chipTime')), findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    expect(find.text(AppStrings.raceLivePosterTitle), findsNothing);

    await tester.tap(find.byKey(const ValueKey('poster-clean-view')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('poster-clean-view')), findsNothing);
    expect(find.text(AppStrings.raceLivePosterTitle), findsOneWidget);
  });

  testWidgets('ошибка выбора фото показывается и не ломает экран', (
    tester,
  ) async {
    _usePhoneSurface(tester);
    final loader = await _personalLoader();
    await _pumpPoster(
      tester,
      loader: loader,
      personalTrackId: 'personal-1',
      pickPhoto: () async => throw StateError('нет доступа'),
    );

    await tester.tap(find.byKey(const ValueKey('poster-bg-photo')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.raceLivePosterPhotoPickFailed), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-map')), findsOneWidget);
  });
}
