import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/raster_sources.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('встроенное окружение тура содержит покрытие и погоду T100', () {
    final raw = jsonDecode(
      File('assets/tour/grut_t100_environment.json').readAsStringSync(),
    );
    final data = EnvironmentData.tryFromJson(raw);

    expect(data, isNotNull);
    expect(data!.settings.surfaceRaster, SurfaceRasterSource.ioLulc2021);
    expect(data.settings.surfaceEnabled, isTrue);
    expect(data.settings.weatherEnabled, isTrue);
    expect(data.weather, isNotEmpty);
    expect(data.surface, isNotEmpty);
    expect(data.surfaceCoverage, greaterThan(0.5));
    expect(data.rasterCoverage, greaterThan(0.3));
    expect(data.surface.last.endM, greaterThan(100000));
    // Погода в снимке уже стоит на дату и время тура: 26.07.2026 05:00
    // по Москве (02:00 UTC).
    final startWall = data.settings.startWallLocal;
    expect(startWall, isNotNull);
    expect([startWall!.year, startWall.month, startWall.day], [2026, 7, 26]);
    expect([startWall.hour, startWall.minute], [5, 0]);
    expect(
      data.weather.first.timeUtc.millisecondsSinceEpoch,
      data.settings.startUtc!.millisecondsSinceEpoch,
    );
  });

  test(
    'окружение тура объявлено в ассетах и читается через rootBundle',
    () async {
      final content = await rootBundle.loadString(
        'assets/tour/grut_t100_environment.json',
      );
      expect(EnvironmentData.tryFromJson(jsonDecode(content)), isNotNull);
    },
  );
}
