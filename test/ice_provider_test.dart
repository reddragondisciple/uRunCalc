import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/pace/ice_estimate.dart';
import 'package:ultra_run_calc/features/pace/ice_provider.dart';

String _body() {
  final t2m = <String, double>{};
  final snow = <String, double>{};
  for (var day = 1; day <= 30; day++) {
    final key = '202411${day.toString().padLeft(2, '0')}';
    t2m[key] = day < 10 ? 2 : -5;
    snow[key] = day < 10 ? 0 : 22;
  }
  for (var day = 1; day <= 20; day++) {
    final key = '202412${day.toString().padLeft(2, '0')}';
    t2m[key] = -5;
    snow[key] = 22;
  }
  return jsonEncode({
    'properties': {
      'parameter': {'T2M': t2m, 'SNODP': snow, 'PRECTOTCORR': {}},
    },
  });
}

String _archiveBody({bool fillTail = false}) {
  final t2m = <String, double>{};
  final snow = <String, double>{};
  var date = DateTime(2024, 10, 1);
  final end = DateTime(2024, 12, 10);
  while (!date.isAfter(end)) {
    final key =
        '${date.year}${date.month.toString().padLeft(2, '0')}'
        '${date.day.toString().padLeft(2, '0')}';
    final missing = fillTail && date.isAfter(DateTime(2024, 12, 7));
    t2m[key] = missing ? -999 : -5;
    snow[key] = missing ? -999 : 30;
    date = date.add(const Duration(days: 1));
  }
  return jsonEncode({
    'properties': {
      'parameter': {'T2M': t2m, 'SNODP': snow, 'PRECTOTCORR': {}},
    },
  });
}

String _forecastBody() {
  final days = <String>[];
  final maxs = <double>[];
  final mins = <double>[];
  final times = <String>[];
  final snow = <double>[];
  var date = DateTime(2024, 12, 11);
  final end = DateTime(2024, 12, 20);
  while (!date.isAfter(end)) {
    days.add(
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}',
    );
    maxs.add(-10);
    mins.add(-15);
    for (var hour = 0; hour < 24; hour += 6) {
      times.add(
        '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}T'
        '${hour.toString().padLeft(2, '0')}:00',
      );
      // Open-Meteo отдаёт глубину снега в метрах.
      snow.add(0.5);
    }
    date = date.add(const Duration(days: 1));
  }
  return jsonEncode({
    'daily': {
      'time': days,
      'temperature_2m_max': maxs,
      'temperature_2m_min': mins,
      'precipitation_sum': List.filled(days.length, 0),
      'snowfall_sum': List.filled(days.length, 0),
    },
    'hourly': {'time': times, 'snow_depth': snow},
  });
}

void main() {
  test('NASA ice estimate counts FDD and snow', () async {
    late Uri requested;
    final provider = NasaPowerIceProvider(
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(_body(), 200);
      }),
    );

    final estimate = await provider.estimate(
      lat: 56.797,
      lon: 38.785,
      startLocal: DateTime(2024, 12, 20),
    );

    expect(requested.queryParameters['start'], '20241001');
    expect(requested.queryParameters['end'], '20241220');
    expect(estimate, isNotNull);
    expect(estimate!.freezeDate, DateTime(2024, 11, 10));
    expect(estimate.fdd, greaterThan(200));
    expect(estimate.thicknessCm, greaterThan(14));
    expect(estimate.snowCm, 22);
    expect(estimate.hasIce, isTrue);
  });

  test('future race uses archive plus forecast', () async {
    final provider = NasaPowerIceProvider(
      now: () => DateTime(2024, 12, 10),
      client: MockClient((request) async {
        if (request.url.host.contains('open-meteo')) {
          return http.Response(_forecastBody(), 200);
        }
        return http.Response(_archiveBody(), 200);
      }),
    );

    final estimate = await provider.estimate(
      lat: 56.797,
      lon: 38.785,
      startLocal: DateTime(2024, 12, 20),
    );

    expect(estimate, isNotNull);
    expect(estimate!.isForecast, isTrue);
    expect(estimate.archiveUntil, DateTime(2024, 12, 10));
    expect(estimate.fdd, greaterThan(400));
    expect(estimate.snowCm, 50);
    expect(estimate.source, contains('Open-Meteo'));
  });

  test('−999 в архиве не считается морозом', () async {
    late Uri forecastUri;
    final provider = NasaPowerIceProvider(
      now: () => DateTime(2024, 12, 10),
      client: MockClient((request) async {
        if (request.url.host.contains('open-meteo')) {
          forecastUri = request.url;
          return http.Response(_forecastBody(), 200);
        }
        return http.Response(_archiveBody(fillTail: true), 200);
      }),
    );

    final estimate = await provider.estimate(
      lat: 56.797,
      lon: 38.785,
      startLocal: DateTime(2024, 12, 20),
    );

    expect(estimate, isNotNull);
    // Последние настоящие сутки — 7 декабря, дальше прогноз.
    expect(forecastUri.queryParameters['start_date'], '2024-12-08');
    expect(estimate!.archiveUntil, DateTime(2024, 12, 7));
    expect(estimate.fdd, lessThan(600));
    expect(estimate.snowCm, 50);
  });

  test('ice estimate survives JSON', () {
    final estimate = IceEstimate(
      lat: 56.797,
      lon: 38.785,
      startDate: DateTime(2024, 12, 20),
      freezeDate: DateTime(2024, 11, 10),
      fdd: 300,
      thicknessCm: 17.8,
      thicknessMinCm: 13.4,
      thicknessMaxCm: 22.3,
      snowCm: 53,
      source: 'NASA POWER',
    );
    final restored = IceEstimate.tryFromJson(estimate.toJson())!;
    expect(restored.lat, 56.797);
    expect(restored.startDate, DateTime(2024, 12, 20));
    expect(restored.thicknessMaxCm, 22.3);
    expect(restored.snowCm, 53);
  });

  test('NASA ice estimate reports no freeze-up', () async {
    final provider = NasaPowerIceProvider(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'properties': {
              'parameter': {
                'T2M': {'20241220': 2.0},
                'SNODP': {'20241220': 0.0},
              },
            },
          }),
          200,
        );
      }),
    );

    final estimate = await provider.estimate(
      lat: 56.797,
      lon: 38.785,
      startLocal: DateTime(2024, 12, 20),
    );

    expect(estimate, isNotNull);
    expect(estimate!.hasIce, isFalse);
    expect(estimate.warning, contains('ледостав'));
  });
}
