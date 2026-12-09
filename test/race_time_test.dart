import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/race_time.dart';

void main() {
  test('starts in the race zone, not the device zone', () {
    // 05:00 в Токио = 20:00 предыдущего дня UTC.
    final utc = raceUtcFromLocal(DateTime(2026, 7, 26, 5), 9 * 60);
    expect(utc, DateTime.utc(2026, 7, 25, 20));

    final back = raceLocalFromUtc(utc, 9 * 60);
    expect(back, DateTime(2026, 7, 26, 5));
    expect(back.hour, 5);
  });

  test('handles half-hour and negative offsets', () {
    final india = raceUtcFromLocal(DateTime(2026, 7, 26, 5), 330);
    expect(india, DateTime.utc(2026, 7, 25, 23, 30));

    final newYork = raceUtcFromLocal(DateTime(2026, 7, 26, 5), -4 * 60);
    expect(newYork, DateTime.utc(2026, 7, 26, 9));
  });

  test('wall clock ms keeps the entered components', () {
    final wall = DateTime(2026, 7, 26, 5, 5, 30, 250);
    final ms = wallClockMs(wall);
    expect(wallClockFromMs(ms), wall);
    expect(wallClockFromMs(ms).hour, 5);
    expect(wallClockFromMs(ms).minute, 5);
  });

  test('start time zone localizes by the stored offset', () {
    final zone = StartTimeZone()..offsetMinutes = 9 * 60;
    expect(
      zone.toLocal(DateTime.utc(2026, 7, 25, 20)),
      DateTime(2026, 7, 26, 5),
    );

    zone.offsetMinutes = null;
    expect(
      zone.toLocal(DateTime.utc(2026, 7, 25, 20)),
      DateTime.utc(2026, 7, 25, 20).toLocal(),
    );
  });

  test('zone rules respect daylight saving on the race date', () {
    // Женева/Париж: летом +02, зимой +01.
    expect(zoneOffsetMinutesAt(DateTime(2026, 7, 26, 5), 'Europe/Zurich'), 120);
    expect(zoneOffsetMinutesAt(DateTime(2026, 12, 10, 5), 'Europe/Zurich'), 60);
    expect(
      raceUtcFromWallAtZone(DateTime(2026, 7, 26, 5), 'Europe/Paris'),
      DateTime.utc(2026, 7, 26, 3),
    );
    expect(raceUtcFromWallAtZone(DateTime(2026, 7, 26, 5), 'No/Such'), isNull);
  });

  test('StartTimeZone localizes with the zone when it is known', () {
    final zone = StartTimeZone()..zoneId = 'Europe/Paris';
    expect(
      zone.toLocal(DateTime.utc(2026, 7, 26, 3)),
      DateTime(2026, 7, 26, 5),
    );
  });

  test('formats UTC offsets', () {
    expect(formatUtcOffset(180), 'UTC+03:00');
    expect(formatUtcOffset(330), 'UTC+05:30');
    expect(formatUtcOffset(-300), 'UTC-05:00');
    expect(formatUtcOffset(0), 'UTC+00:00');
  });
}
