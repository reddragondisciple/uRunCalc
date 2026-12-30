import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/gpx_track.dart';
import 'package:ultra_run_calc/features/gpx/track_parse_async.dart';
import 'package:ultra_run_calc/features/map/map_basemap.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_data.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_map_background.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_photo.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_photo_math.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_track.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_track_loader.dart';
import 'package:ultra_run_calc/features/race_live/poster/poster_track_store.dart';
import 'package:ultra_run_calc/features/race_live/race_live_analysis.dart';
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

PosterData _data({
  RaceLiveTrackAnalysis? analysis,
  RaceLiveHistorySummary? history,
  CalibrationTrack? linkedTrack,
}) {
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
    categoryRaw: '2',
    categoryPlace: 2,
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
  return PosterData(
    eventName: 'Тестовая гонка',
    distanceName: '100 км',
    board: board,
    analysis: analysis,
    history: history,
    linkedTrack: linkedTrack,
  );
}

PosterData _trackData({
  required int previousFinishes,
  required bool isPersonalBest,
}) {
  final track = CalibrationTrack(
    id: 'track',
    name: 'Трек',
    kind: CalibrationTrackKind.trail,
    totalKm: 100,
    movingKm: 100,
    ascentM: 2500,
    descentM: 2300,
    flatPaceSecPerKm: 360,
    classifiedShare: 0,
    classes: const {},
    createdAt: DateTime(2026),
    avgHeartRate: 158,
  );
  final analysis = RaceLiveTrackAnalysis(
    track: track,
    fatigueCurve: const [],
    stops: const [RaceLiveStop(km: 10, seconds: 600)],
    totalStopSeconds: 900,
    movingSeconds: 24000,
    elapsedSeconds: 24900,
    kmSplits: const [],
    fastestKm: const RaceLiveKmSplit(
      km: 5,
      elapsedSeconds: 300,
      paceSeconds: 300,
    ),
    slowestKm: const RaceLiveKmSplit(
      km: 30,
      elapsedSeconds: 450,
      paceSeconds: 450,
    ),
    firstHalfSeconds: 7200,
    secondHalfSeconds: 7800,
    fadePct: 8.3,
    planComparison: const RaceLivePlanComparison(rows: []),
    hrMax: 171,
    hrDriftPct: 5.2,
  );
  final history = RaceLiveHistorySummary(
    previousFinishes: previousFinishes,
    previousBestSeconds: previousFinishes > 0 ? 15100 : null,
    isPersonalBest: isPersonalBest,
    deltaToPreviousBestSeconds: previousFinishes > 0 ? -200 : null,
  );
  return _data(analysis: analysis, history: history, linkedTrack: track);
}

GpxTrack _gpxTrack() {
  return GpxTrack(
    lats: Float64List.fromList([55, 55.01, 55.02, 55.03, 55.04, 55.05]),
    lons: Float64List.fromList([37, 37.01, 37.02, 37.03, 37.04, 37.05]),
    eles: Float64List.fromList([1, 2, 3, 4, 5, 6]),
    segmentStarts: const [0, 4],
    waypoints: const [],
    droppedPoints: 0,
  );
}

Future<Uint8List> _coloredPhotoPng() async {
  const size = 96.0;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, size, size),
    ui.Paint()..color = const ui.Color(0xFF808080),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, size, 18),
    ui.Paint()..color = const ui.Color(0xFFE53935),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 78, size, 18),
    ui.Paint()..color = const ui.Color(0xFF1E88E5),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 18, 18, 60),
    ui.Paint()..color = const ui.Color(0xFF43A047),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(78, 18, 18, 60),
    ui.Paint()..color = const ui.Color(0xFFFDD835),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(96, 96);
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  debugParseTrackSynchronously = true;

  group('геометрия трека', () {
    test('упрощает трек, сохраняя сегменты и концы', () {
      final geometry = PosterTrackGeometry.fromGpx(_gpxTrack(), maxPoints: 3);
      expect(geometry.segments, hasLength(2));
      expect(geometry.segments[0].first.lat, 55);
      expect(geometry.segments[0].last.lon, 37.03);
      expect(geometry.segments[1].first.lat, 55.04);
      expect(geometry.segments[1].last.lon, 37.05);
      expect(geometry.pointCount, lessThanOrEqualTo(6));
    });

    test('сериализуется и читается обратно', () {
      final geometry = PosterTrackGeometry.fromGpx(_gpxTrack());
      final decoded = PosterTrackGeometry.tryFromJson(
        jsonDecode(jsonEncode(geometry.toJson())),
      );
      expect(decoded, isNotNull);
      expect(decoded!.pointCount, geometry.pointCount);
      expect(decoded.start!.lat, geometry.start!.lat);
      expect(decoded.finish!.lon, geometry.finish!.lon);
    });

    test('личный трек приоритетнее официального', () async {
      final store = MemoryPosterGeometryStore();
      final personal = PosterTrackGeometry(
        segments: const [
          [PosterTrackPoint(56, 38), PosterTrackPoint(56.1, 38.1)],
        ],
      );
      await store.save('mine', personal);
      var officialRead = false;
      final loader = PosterTrackLoader(
        geometryStore: store,
        officialTrackReader: (_, _) async {
          officialRead = true;
          return _officialGpx;
        },
      );

      final loaded = await loader.load(
        personalTrackId: 'mine',
        eventName: 'Гонка',
        distanceName: '100 км',
      );
      expect(loaded, isNotNull);
      expect(loaded!.origin, PosterTrackOrigin.personal);
      expect(loaded.geometry.start!.lat, 56);
      expect(officialRead, isFalse);
    });

    test('без личного трека берётся официальный GPX', () async {
      final loader = PosterTrackLoader(
        geometryStore: MemoryPosterGeometryStore(),
        officialTrackReader: (_, _) async => _officialGpx,
      );
      final loaded = await loader.load(
        personalTrackId: 'missing',
        eventName: 'Гонка',
        distanceName: '100 км',
      );
      expect(loaded, isNotNull);
      expect(loaded!.origin, PosterTrackOrigin.official);
      expect(loaded.geometry.segments, hasLength(1));
      expect(loaded.geometry.points.length, 3);
    });
  });

  test('сетевой провайдер карты не падает на заголовках тайлов', () {
    final provider = createPosterNetworkTileProvider();
    addTearDown(provider.dispose);
    // TileLayer вызывает putIfAbsent для User-Agent. На неизменяемой карте
    // это раньше роняло весь фон-карту до загрузки тайлов.
    expect(
      () => TileLayer(
        urlTemplate: MapBasemap.cyclOsm.urlTemplate,
        subdomains: MapBasemap.cyclOsm.subdomains,
        tileProvider: provider,
        userAgentPackageName: 'com.reddragondisciple.uruncalc',
      ),
      returnsNormally,
    );
    expect(provider.headers['User-Agent'], posterMapUserAgent);
  });

  group('данные открытки', () {
    test('форматирует выбранные показатели и скрывает отсутствующие', () {
      final data = _data();
      expect(posterFieldValue(PosterField.chipTime, data), '03:25:45');
      expect(posterFieldValue(PosterField.gunTime, data), '03:26:40');
      expect(posterFieldValue(PosterField.placeOverall, data), '5');
      expect(posterFieldValue(PosterField.placeGender, data), '4');
      expect(posterFieldValue(PosterField.placeCategory, data), '2 · M40');
      expect(posterFieldValue(PosterField.gapWinner, data), '+0:10:00');
      expect(posterFieldValue(PosterField.gapCategory, data), '+0:02:00');
      expect(posterFieldValue(PosterField.bib, data), '123');
      expect(posterFieldValue(PosterField.status, data), 'Финиш');
      expect(posterFieldValue(PosterField.started, data), '100');
      expect(posterFieldValue(PosterField.finished, data), '80');
      expect(posterFieldValue(PosterField.dnf, data), '15');
      expect(posterFieldValue(PosterField.dsq, data), '5');
      expect(posterFieldValue(PosterField.pace, data), '6:00 /км');
      expect(posterFieldValue(PosterField.hrMax, data), isNull);
      expect(posterFieldValue(PosterField.fastestKm, data), isNull);
    });

    test('по умолчанию выбирает главное из доступного', () {
      final fields = posterDefaultFields(_data());
      expect(fields, [
        PosterField.chipTime,
        PosterField.placeOverall,
        PosterField.placeCategory,
        PosterField.pace,
      ]);
    });

    test('выбранные поля идут в порядке приоритета', () {
      final available = posterAvailableFields(_data(), {
        PosterField.placeOverall,
        PosterField.chipTime,
        PosterField.ascent,
      });
      expect(available, [PosterField.chipTime, PosterField.placeOverall]);
    });

    test('средний пульс, спуск и блоки показателей', () {
      final data = _trackData(previousFinishes: 2, isPersonalBest: true);
      expect(posterFieldValue(PosterField.hrAvg, data), '158 уд/мин');
      expect(posterFieldValue(PosterField.hrMax, data), '171 уд/мин');
      expect(posterFieldValue(PosterField.descent, data), '2300 м');
      final blocks = posterAvailableBlocks(data);
      final halves = blocks.firstWhere(
        (entry) => entry.block.title == AppStrings.raceLivePosterBlockHalves,
      );
      expect(halves.fields, [
        PosterField.firstHalf,
        PosterField.secondHalf,
        PosterField.fade,
      ]);
      final pulse = blocks.firstWhere(
        (entry) => entry.block.title == AppStrings.raceLivePosterBlockPulse,
      );
      expect(pulse.fields, [
        PosterField.hrAvg,
        PosterField.hrMax,
        PosterField.hrDrift,
      ]);
      final elevation = blocks.firstWhere(
        (entry) => entry.block.title == AppStrings.raceLivePosterBlockElevation,
      );
      expect(elevation.fields, [PosterField.ascent, PosterField.descent]);
    });

    test('личный рекорд и история только при наличии прошлых забегов', () {
      final firstRace = _trackData(previousFinishes: 0, isPersonalBest: true);
      expect(posterFieldValue(PosterField.personalRecord, firstRace), isNull);
      expect(posterFieldValue(PosterField.previousBest, firstRace), isNull);
      expect(
        posterFieldValue(PosterField.deltaPreviousBest, firstRace),
        isNull,
      );
      expect(
        posterAvailableBlocks(firstRace).any(
          (entry) => entry.block.title == AppStrings.raceLivePosterBlockHistory,
        ),
        isFalse,
      );

      final personalBest = _trackData(
        previousFinishes: 2,
        isPersonalBest: true,
      );
      expect(
        posterFieldValue(PosterField.personalRecord, personalBest),
        '03:25:45',
      );
      expect(
        posterFieldValue(PosterField.previousBest, personalBest),
        '04:11:40',
      );
      expect(
        posterFieldValue(PosterField.deltaPreviousBest, personalBest),
        '-0:03:20',
      );
      final history = posterAvailableBlocks(personalBest).firstWhere(
        (entry) => entry.block.title == AppStrings.raceLivePosterBlockHistory,
      );
      expect(history.fields, [
        PosterField.personalRecord,
        PosterField.previousBest,
        PosterField.deltaPreviousBest,
      ]);

      final notBest = _trackData(previousFinishes: 2, isPersonalBest: false);
      expect(posterFieldValue(PosterField.personalRecord, notBest), isNull);
      final notBestHistory = posterAvailableBlocks(notBest).firstWhere(
        (entry) => entry.block.title == AppStrings.raceLivePosterBlockHistory,
      );
      expect(notBestHistory.fields, [
        PosterField.previousBest,
        PosterField.deltaPreviousBest,
      ]);
    });
  });

  group('кадрирование фото', () {
    const canvas = ui.Size(360, 640);
    const image = ui.Size(400, 300);

    test('как есть: фото целиком по центру', () {
      final rect = posterFitRect(canvas, image);
      expect(rect.width, 360);
      expect(rect.height, 270);
      expect(rect.left, 0);
      expect(rect.top, closeTo(185, 0.001));
    });

    test('на весь экран: фото покрывает кадр без пустых полей', () {
      final rect = posterCoverRect(canvas, image);
      expect(rect.width, closeTo(853.333, 0.01));
      expect(rect.height, 640);
      expect(rect.left, lessThanOrEqualTo(0));
      expect(rect.right, greaterThanOrEqualTo(canvas.width));
      expect(rect.top, 0);
    });

    test('рамка: масштаб и сдвиг не открывают пустых полей', () {
      final rect = posterCoverRect(
        canvas,
        image,
        const PosterCropState(zoom: 2, panX: 1, panY: -1),
      );
      expect(rect.left, closeTo(0, 0.001));
      expect(rect.top + rect.height, closeTo(canvas.height, 0.001));
      expect(rect.width, greaterThan(canvas.width));
    });

    test('жест сохраняет точку под пальцем и ограничивает сдвиг', () {
      final start = posterCoverRect(canvas, image);
      final next = posterCropApplyGesture(
        startState: PosterCropState.identity,
        startRect: start,
        canvas: canvas,
        image: image,
        startFocalPoint: const ui.Offset(180, 320),
        currentFocalPoint: const ui.Offset(180, 900),
        scaleFactor: 1.5,
      );
      expect(next.zoom, 1.5);
      expect(next.panY, 1);
      expect(next.panX, closeTo(0, 1e-9));
    });
  });

  group('фотография', () {
    test('декодирует снимок и считает средний цвет каждого края', () async {
      final bytes = await _coloredPhotoPng();
      final photo = await decodePosterPhoto(bytes);
      addTearDown(photo.dispose);
      expect(photo.image.width, 96);
      expect(photo.image.height, 96);

      int channel(double value) => (value * 255).round();
      expect(channel(photo.edges.top.r), closeTo(0xE5, 4));
      expect(channel(photo.edges.top.g), closeTo(0x39, 4));
      expect(channel(photo.edges.top.b), closeTo(0x35, 4));
      expect(channel(photo.edges.bottom.b), closeTo(0xE5, 4));
      // Боковые края включают углы, окрашенные в цвета верхней и нижней полос.
      expect(channel(photo.edges.left.g), closeTo(136, 4));
      expect(channel(photo.edges.right.r), closeTo(204, 4));
      expect(channel(photo.edges.right.b), closeTo(86, 4));
    });

    test('пустые и битые данные дают понятную ошибку', () async {
      await expectLater(
        decodePosterPhoto(Uint8List(0)),
        throwsA(isA<PosterPhotoDecodeException>()),
      );
      await expectLater(
        decodePosterPhoto(Uint8List.fromList([1, 2, 3, 4])),
        throwsA(isA<PosterPhotoDecodeException>()),
      );
    });
  });
}
