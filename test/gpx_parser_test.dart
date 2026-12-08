import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/gpx/gpx_parser.dart';
import 'package:ultra_run_calc/features/gpx/gpx_track.dart';

void main() {
  group('parseGpx', () {
    test('склеивает несколько trkseg и запоминает границы', () {
      final track = parseGpx(File('test/fixtures/hill.gpx').readAsStringSync());
      expect(track.segmentStarts, [0, 3]);
      expect(track.hasElevation, isTrue);
      expect(track.waypoints.map((w) => w.name), ['Start', 'CP1 (Заброска)']);
    });

    test('пропускает дубликаты внутри сегмента', () {
      final track = parseGpx(File('test/fixtures/hill.gpx').readAsStringSync());
      // Четвёртая точка — дубликат третьей.
      expect(track.droppedPoints, 1);
      expect(track.length, 5);
    });

    test('без ele hasElevation = false', () {
      final track = parseGpx(
        File('test/fixtures/no_ele.gpx').readAsStringSync(),
      );
      expect(track.hasElevation, isFalse);
    });

    test('сохраняет время точек в epoch seconds UTC', () {
      const source = '''
<?xml version="1.0"?>
<gpx version="1.1" creator="test">
  <trk><trkseg>
    <trkpt lat="56.0" lon="38.0">
      <ele>100</ele><time>2026-07-24T19:03:33Z</time>
    </trkpt>
    <trkpt lat="56.0001" lon="38.0">
      <ele>101</ele><time>2026-07-24T19:04:03Z</time>
    </trkpt>
  </trkseg></trk>
</gpx>
''';
      final track = parseGpx(source);
      expect(track.hasTime, isTrue);
      final expected =
          DateTime.utc(2026, 7, 24, 19, 3, 33).millisecondsSinceEpoch / 1000.0;
      expect(track.timesSec[0], closeTo(expected, 0.001));
      expect(track.timesSec[1] - track.timesSec[0], closeTo(30, 0.001));
    });

    test('читает пульс из расширений и считает средний', () {
      const source = '''
<?xml version="1.0"?>
<gpx version="1.1" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
  <trk><trkseg>
    <trkpt lat="56.0" lon="38.0">
      <extensions><gpxtpx:TrackPointExtension>
        <gpxtpx:hr>120</gpxtpx:hr>
      </gpxtpx:TrackPointExtension></extensions>
    </trkpt>
    <trkpt lat="56.0001" lon="38.0">
      <extensions><gpxtpx:TrackPointExtension>
        <gpxtpx:hr>140</gpxtpx:hr>
      </gpxtpx:TrackPointExtension></extensions>
    </trkpt>
    <trkpt lat="56.0002" lon="38.0"></trkpt>
  </trkseg></trk>
</gpx>
''';
      final track = parseGpx(source);
      expect(track.heartRates[0], 120);
      expect(track.heartRates[1], 140);
      expect(track.heartRates[2].isNaN, isTrue);
      expect(track.averageHeartRate, 130);
    });

    test('читает итоги устройства из extensions', () {
      const source = '''
<?xml version="1.0"?>
<gpx version="1.1">
  <trk>
    <extensions>
      <totalDistance>21610.0</totalDistance>
      <totalTime>8789.0</totalTime>
    </extensions>
    <trkseg>
      <trkpt lat="56.0" lon="38.0"><time>2026-04-26T06:37:50Z</time></trkpt>
      <trkpt lat="56.001" lon="38.0"><time>2026-04-26T06:38:20Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>
''';
      final track = parseGpx(source);
      expect(track.deviceTotalDistanceM, 21610);
      expect(track.deviceTotalTimeSec, 8789);
    });

    test('без extensions итоги устройства пустые', () {
      final track = parseGpx(File('test/fixtures/hill.gpx').readAsStringSync());
      expect(track.deviceTotalDistanceM, isNull);
      expect(track.deviceTotalTimeSec, isNull);
    });

    test('без time hasTime = false, значения NaN', () {
      final track = parseGpx(File('test/fixtures/hill.gpx').readAsStringSync());
      expect(track.hasTime, isFalse);
      expect(track.timesSec.every((t) => t.isNaN), isTrue);
    });

    test('читает маршрут rte/rtept как трек без времени', () {
      const source = '''
<?xml version="1.0"?>
<gpx version="1.1" creator="Suunto app">
  <rte>
    <name>suuntoapp-TrailRunning-2026-07-24</name>
    <rtept lat="56.4338" lon="40.4175"><ele>108.6</ele></rtept>
    <rtept lat="56.4337" lon="40.4176"><ele>108.8</ele></rtept>
    <rtept lat="56.4336" lon="40.4178"><ele>109.0</ele></rtept>
  </rte>
</gpx>
''';
      final track = parseGpx(source);
      expect(track.length, 3);
      expect(track.segmentStarts, [0]);
      expect(track.hasElevation, isTrue);
      expect(track.hasTime, isFalse);
      expect(track.eles[2], 109.0);
    });

    test('не GPX — ошибка', () {
      expect(
        () => parseGpx('<html></html>'),
        throwsA(isA<GpxFormatException>()),
      );
    });

    test('сломанный XML — ошибка', () {
      expect(() => parseGpx('<gpx>'), throwsA(isA<GpxFormatException>()));
    });

    test('реальный трек GRUT: 19 wpt и высоты', () {
      final file = File('test/fixtures/GRUT100 - T100.gpx');
      expect(
        file.existsSync(),
        isTrue,
        reason: 'фикстура должна лежать в test/fixtures',
      );
      final track = parseGpx(file.readAsStringSync());
      expect(track.waypoints.length, 19);
      expect(track.hasElevation, isTrue);
    });
  });

  group('parseWaypointsGpx', () {
    test('файл только с wpt не требует трека', () {
      final file = parseWaypointsGpx(
        File('test/fixtures/malidak-checkpoints.gpx').readAsStringSync(),
      );
      expect(file.waypoints, hasLength(19));
      expect(file.segments, isEmpty);
      expect(file.name, isEmpty);
      expect(file.waypoints.first.name.trim(), 'ПП Ширдау');
    });

    test('имена точек из других организаторов сохраняются как есть', () {
      final file = parseWaypointsGpx(
        File('test/fixtures/kyrgyz-points.gpx').readAsStringSync(),
      );
      expect(file.waypoints, hasLength(19));
      expect(file.waypoints.map((w) => w.name), contains('КП Шартыли'));
    });

    test('короткий trk файла знаковых мест становится линией', () {
      final file = parseWaypointsGpx(
        File('test/fixtures/mfu-landmarks.gpx').readAsStringSync(),
      );
      expect(file.waypoints, hasLength(13));
      expect(file.segments, hasLength(2));
      expect(file.segments.map((s) => s.length), [8, 4]);
      expect(file.name, 'Знаковые места');
    });

    test('пустой файл точек — ошибка с понятным текстом', () {
      expect(
        () => parseWaypointsGpx('<gpx version="1.1"/>'),
        throwsA(
          isA<GpxFormatException>().having(
            (error) => error.message,
            'message',
            'В файле нет точек',
          ),
        ),
      );
    });

    test('обычный GPX без точек тоже отклоняется', () {
      expect(
        () => parseWaypointsGpx('<html/>'),
        throwsA(isA<GpxFormatException>()),
      );
    });
  });
}
