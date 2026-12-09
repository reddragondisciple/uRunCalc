import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/pace/start_time_zone_resolver.dart';

String _body({int offsetSeconds = 3 * 3600, String zone = 'Europe/Moscow'}) =>
    jsonEncode({
      'utc_offset_seconds': offsetSeconds,
      'timezone': zone,
      'hourly': {
        'time': ['2026-07-26T00:00'],
        'temperature_2m': [18.0],
      },
    });

void main() {
  test('reads offset and zone from the forecast response', () async {
    late Uri requested;
    final client = MockClient((request) async {
      requested = request.url;
      return http.Response(_body(), 200);
    });
    final resolver = OpenMeteoTimeZoneResolver(
      client: client,
      now: () => DateTime(2026, 7, 1),
    );

    final info = await resolver.resolve(
      lat: 55.75,
      lon: 37.62,
      localDate: DateTime(2026, 7, 26),
    );

    expect(info?.offsetMinutes, 180);
    expect(info?.zoneId, 'Europe/Moscow');
    expect(requested.host, 'api.open-meteo.com');
    expect(requested.queryParameters['timezone'], 'auto');
    expect(requested.queryParameters['start_date'], '2026-07-26');
    expect(requested.queryParameters['end_date'], '2026-07-26');
    expect(requested.queryParameters['latitude'], '55.75000');
    expect(requested.queryParameters['longitude'], '37.62000');
  });

  test('uses the archive for old dates', () async {
    final hosts = <String>[];
    final client = MockClient((request) async {
      hosts.add(request.url.host);
      return http.Response(_body(offsetSeconds: 2 * 3600), 200);
    });
    final resolver = OpenMeteoTimeZoneResolver(
      client: client,
      now: () => DateTime(2026, 12, 9),
    );

    final info = await resolver.resolve(
      lat: 48.85,
      lon: 2.35,
      localDate: DateTime(2026, 1, 1),
    );

    expect(info?.offsetMinutes, 120);
    expect(hosts, ['archive-api.open-meteo.com']);
  });

  test('falls back to the other endpoint', () async {
    final hosts = <String>[];
    final client = MockClient((request) async {
      hosts.add(request.url.host);
      if (hosts.length == 1) return http.Response('too old', 400);
      return http.Response(_body(), 200);
    });
    final resolver = OpenMeteoTimeZoneResolver(
      client: client,
      now: () => DateTime(2026, 12, 9),
    );

    final info = await resolver.resolve(
      lat: 55.75,
      lon: 37.62,
      localDate: DateTime(2026, 11, 1),
    );

    expect(info?.offsetMinutes, 180);
    expect(hosts, ['api.open-meteo.com', 'archive-api.open-meteo.com']);
  });

  test('returns null on a broken response', () async {
    final client = MockClient(
      (request) async => http.Response('not json', 200),
    );
    final resolver = OpenMeteoTimeZoneResolver(
      client: client,
      now: () => DateTime(2026, 7, 1),
    );

    final info = await resolver.resolve(
      lat: 55.75,
      lon: 37.62,
      localDate: DateTime(2026, 7, 26),
    );

    expect(info, isNull);
  });
}
