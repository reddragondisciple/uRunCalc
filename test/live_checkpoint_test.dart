import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:ultra_run_calc/features/map/live_checkpoint.dart';
import 'package:ultra_run_calc/features/map/track_map_data.dart';

TrackMapTrack _track() => TrackMapTrack(
  id: 't',
  label: 'Тест',
  colorValue: 0xFFFFFFFF,
  segments: const [
    [LatLng(0, 0), LatLng(0, 0.01)],
  ],
  markers: const [
    TrackMapMarker(
      point: LatLng(0, 0),
      label: 'Старт',
      kind: TrackMapMarkerKind.start,
      distanceM: 0,
    ),
    TrackMapMarker(
      point: LatLng(0, 0.003),
      label: 'ПП 1',
      kind: TrackMapMarkerKind.checkpoint,
      number: 1,
      distanceM: 3000,
      limitMinutes: 60,
      planMinutes: 55,
      limitClockMinutes: 7 * 60,
      planClockMinutes: 6 * 60 + 55,
    ),
    TrackMapMarker(
      point: LatLng(0, 0.006),
      label: 'ПП 2',
      kind: TrackMapMarkerKind.checkpoint,
      number: 2,
      distanceM: 6000,
      limitMinutes: 180,
      planMinutes: 170,
      limitClockMinutes: 1 * 60,
      planClockMinutes: 50,
      limitDay: 1,
      planDay: 1,
    ),
    TrackMapMarker(
      point: LatLng(0, 0.01),
      label: 'Финиш',
      kind: TrackMapMarkerKind.finish,
      distanceM: 10000,
      limitMinutes: 300,
      limitClockMinutes: 2 * 60,
      limitDay: 1,
    ),
  ],
);

void main() {
  final raceStart = DateTime(2026, 1, 1, 6, 0);

  test('чекпойнты собираются по километражу и времени дня гонки', () {
    final checkpoints = buildLiveCheckpoints(_track(), raceStart);

    expect(checkpoints.map((checkpoint) => checkpoint.label), [
      'Старт',
      'ПП 1',
      'ПП 2',
      'Финиш',
    ]);
    expect(checkpoints[1].planAt, DateTime(2026, 1, 1, 6, 55));
    expect(checkpoints[1].limitAt, DateTime(2026, 1, 1, 7, 0));
    // После полуночи лимит/план переходят на следующий день гонки.
    expect(checkpoints[2].planAt, DateTime(2026, 1, 2, 0, 50));
    expect(checkpoints[2].limitAt, DateTime(2026, 1, 2, 1, 0));
    expect(checkpoints[3].limitAt, DateTime(2026, 1, 2, 2, 0));
  });

  test('авто-цель — первый чекпойнт впереди, с запасом на дрожание GPS', () {
    final checkpoints = buildLiveCheckpoints(_track(), raceStart);

    expect(autoLiveCheckpointIndex(checkpoints, null), 1);
    expect(autoLiveCheckpointIndex(checkpoints, 1000), 1);
    // На самом ПП и чуть дальше цель ещё не переключилась.
    expect(autoLiveCheckpointIndex(checkpoints, 3000), 1);
    expect(autoLiveCheckpointIndex(checkpoints, 3100), 2);
    expect(autoLiveCheckpointIndex(checkpoints, 9999), 3);
  });

  test('требуемый пейс бывает обычным и отрицательным', () {
    final target = DateTime(2026, 1, 1, 10, 0);

    expect(
      requiredPaceSecPerKm(
        now: DateTime(2026, 1, 1, 8, 0),
        targetAt: target,
        remainingM: 10000,
      ),
      720,
    );
    expect(
      requiredPaceSecPerKm(
        now: DateTime(2026, 1, 1, 12, 0),
        targetAt: target,
        remainingM: 10000,
      ),
      -720,
    );
    expect(
      requiredPaceSecPerKm(
        now: DateTime(2026, 1, 1, 8, 0),
        targetAt: null,
        remainingM: 10000,
      ),
      isNull,
    );
    expect(
      requiredPaceSecPerKm(
        now: DateTime(2026, 1, 1, 8, 0),
        targetAt: target,
        remainingM: 0,
      ),
      isNull,
    );
  });

  test('текущий пейс считается только по точкам внутри окна', () {
    final history = [
      LivePosition(point: const LatLng(0, 0), time: DateTime(2026, 1, 1, 8, 0)),
      LivePosition(
        point: const LatLng(0, 0.01),
        time: DateTime(2026, 1, 1, 8, 10),
      ),
    ];

    expect(
      actualPaceSecPerKm(
        history: history,
        distanceResolver: (point) => point.longitude * 100000,
      ),
      600,
    );

    // Разрыв больше окна: первая точка не складывается с новой.
    expect(
      actualPaceSecPerKm(
        history: [
          LivePosition(
            point: const LatLng(0, 0),
            time: DateTime(2026, 1, 1, 7, 0),
          ),
          LivePosition(
            point: const LatLng(0, 0.01),
            time: DateTime(2026, 1, 1, 8, 0),
          ),
        ],
        distanceResolver: (point) => point.longitude * 100000,
      ),
      isNull,
    );

    // Точки до якоря старта не участвуют в текущем темпе.
    expect(
      actualPaceSecPerKm(
        history: history,
        distanceResolver: (point) => point.longitude * 100000,
        since: DateTime(2026, 1, 1, 8, 5),
      ),
      isNull,
    );
  });

  test('общий темп гонки считается от якоря старта', () {
    expect(
      racePaceSecPerKm(
        now: DateTime(2026, 1, 1, 8, 0),
        anchorTime: raceStart,
        anchorDistanceM: 0,
        currentDistanceM: 12000,
      ),
      600,
    );
    expect(
      racePaceSecPerKm(
        now: DateTime(2026, 1, 1, 8, 0),
        anchorTime: DateTime(2026, 1, 1, 6, 30),
        anchorDistanceM: 1000,
        currentDistanceM: 13000,
      ),
      450,
    );
    expect(
      racePaceSecPerKm(
        now: DateTime(2026, 1, 1, 8, 0),
        anchorTime: raceStart,
        anchorDistanceM: 0,
        currentDistanceM: 40,
      ),
      isNull,
    );
  });

  test('радиус стартовой зоны растёт ступенями до 500 метров', () {
    expect(liveStartZoneRadiusForDistance(null), 150);
    expect(liveStartZoneRadiusForDistance(0), 150);
    expect(liveStartZoneRadiusForDistance(150), 150);
    expect(liveStartZoneRadiusForDistance(151), 200);
    expect(liveStartZoneRadiusForDistance(200), 200);
    expect(liveStartZoneRadiusForDistance(201), 300);
    expect(liveStartZoneRadiusForDistance(300), 300);
    expect(liveStartZoneRadiusForDistance(301), 400);
    expect(liveStartZoneRadiusForDistance(400), 400);
    expect(liveStartZoneRadiusForDistance(401), 500);
    expect(liveStartZoneRadiusForDistance(5000), 500);
  });

  test('стартовая точка берётся из метки старта или начала трека', () {
    final withStart = _track();
    expect(liveStartPoint(withStart), const LatLng(0, 0));

    final noStart = TrackMapTrack(
      id: 'no-start',
      label: 'Без метки',
      colorValue: 0xFFFFFFFF,
      segments: const [
        [LatLng(1, 2), LatLng(1.01, 2)],
      ],
    );
    expect(liveStartPoint(noStart), const LatLng(1, 2));
    expect(liveStartPoint(null), isNull);
    expect(
      insideLiveStartZone(
        start: const LatLng(0, 0),
        point: const LatLng(0, 0.001),
        radiusM: 150,
      ),
      isTrue,
    );
    expect(
      insideLiveStartZone(
        start: const LatLng(0, 0),
        point: const LatLng(0, 0.01),
        radiusM: 150,
      ),
      isFalse,
    );
  });

  test('прогноз прибытия и форматирование учитывают следующие сутки', () {
    final now = DateTime(2026, 1, 1, 8, 0);
    final eta = estimatedArrival(
      now: now,
      remainingM: 10000,
      paceSecPerKm: 600,
    );

    expect(eta, DateTime(2026, 1, 1, 9, 40));
    expect(formatArrivalClock(eta, relativeTo: now), '09:40');
    expect(
      formatArrivalClock(DateTime(2026, 1, 2, 1, 5), relativeTo: now),
      '01:05 (+1)',
    );
    expect(formatPace(-720), '-12:00');
    expect(formatPace(600), '10:00');
    expect(formatCountdown(const Duration(hours: 2, minutes: 5)), '2:05');
    expect(formatCountdown(const Duration(hours: -1, minutes: -3)), '-1:03');
    expect(
      formatCountdown(const Duration(days: 3, hours: 2, minutes: 5)),
      '3 д 2:05',
    );
    expect(formatCountdown(null), '—');
    expect(formatClockMinutes(1 * 60 + 5), '01:05');
    expect(formatLiveDistance(350), '350 м');
    expect(formatLiveDistance(1250), '1.3 км');
  });

  test('значок цели повторяет метку на карте', () {
    final checkpoints = buildLiveCheckpoints(_track(), raceStart);

    expect(liveBadgeText(checkpoints[0].marker), 'С');
    expect(liveBadgeText(checkpoints[1].marker), '1');
    expect(liveBadgeText(checkpoints[2].marker), '2');
    expect(liveBadgeText(checkpoints[3].marker), 'Ф');
    expect(
      liveBadgeText(
        const TrackMapMarker(
          point: LatLng(0, 0),
          label: 'Точка',
          kind: TrackMapMarkerKind.waypoint,
        ),
      ),
      isNull,
    );
  });

  test('прямое расстояние считается по координатам', () {
    final checkpoints = buildLiveCheckpoints(_track(), raceStart);
    final distance = directDistanceM(checkpoints[1], const LatLng(0, 0));

    expect(distance, isNotNull);
    expect(distance!, closeTo(333, 10));
  });
}
