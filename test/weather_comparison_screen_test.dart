import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/gpx/track_parse.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/environment_sampling.dart';
import 'package:ultra_run_calc/features/pace/factor_profile.dart';
import 'package:ultra_run_calc/features/pace/weather_comparison.dart';
import 'package:ultra_run_calc/features/pace/weather_comparison_screen.dart';

import 'elevation_row_widget_test.dart' show usePhoneSize;

class _RecordingLoader implements WeatherComparisonLoader {
  final List<double> distances = [];
  final List<DateTime> times = [];

  @override
  Future<WeatherComparisonResult> compare({
    required WeatherSamplePoint point,
    required DateTime timeUtc,
    required FactorProfile profile,
  }) async {
    distances.add(point.distanceM);
    times.add(timeUtc);
    return WeatherComparisonResult(
      point: point,
      timeUtc: timeUtc,
      columns: [
        WeatherComparisonColumn(
          source: WeatherSource.openMeteo,
          sample: _sample(point, 10),
        ),
        WeatherComparisonColumn(
          source: WeatherSource.visualCrossing,
          sample: _sample(point, 12),
        ),
        WeatherComparisonColumn(
          source: WeatherSource.metNorway,
          error: 'нет ключа',
        ),
        WeatherComparisonColumn(
          source: WeatherSource.meteoblue,
          sample: _sample(point, 14),
        ),
      ],
    );
  }
}

WeatherSample _sample(WeatherSamplePoint point, double tempC) {
  return WeatherSample(
    distanceM: point.distanceM,
    timeUtc: DateTime.utc(2026, 7, 26, 5),
    lat: point.lat,
    lon: point.lon,
    elevationM: point.elevationM,
    tempC: tempC,
    apparentC: tempC - 1,
    humidityPct: 70,
    precipMm: 1,
    rainMm: 1,
    et0Mm: 0,
    windKmh: 12,
    snowfallCm: 0,
    snowDepthM: 0.05,
    soilMoistureTop: 0.3,
    soilMoistureDeep: 0.3,
    soilMoistureEff: 0.3,
    freezingLevelM: 2500,
    mode: WeatherMode.forecast,
    windDirectionDeg: 270,
    weatherCode: 61,
  );
}

void main() {
  testWidgets('таблица показывает источники и причину ошибки', (tester) async {
    usePhoneSize(tester);
    final parsed = parseTrackContent(
      content: File('test/fixtures/hill.gpx').readAsStringSync(),
    ).parsed!;
    final loader = _RecordingLoader();

    await tester.pumpWidget(
      MaterialApp(
        home: WeatherComparisonScreen(
          parsed: parsed,
          profile: FactorProfile.defaults(),
          startUtc: DateTime.utc(2026, 7, 26, 2),
          loader: loader,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('weather-comparison-date')),
      findsOneWidget,
    );
    expect(find.text(AppStrings.weatherComparisonDate), findsOneWidget);
    expect(find.text(AppStrings.weatherComparisonMetric), findsOneWidget);
    expect(
      find.text(AppStrings.environmentWeatherSourceOpenMeteo),
      findsWidgets,
    );
    expect(
      find.text(AppStrings.environmentWeatherSourceVisualCrossing),
      findsOneWidget,
    );
    expect(
      find.text(AppStrings.environmentWeatherSourceMeteoblue),
      findsOneWidget,
    );
    expect(find.text(AppStrings.weatherComparisonTemperature), findsOneWidget);
    expect(find.text(AppStrings.weatherComparisonWind), findsOneWidget);
    expect(find.text('+10'), findsOneWidget);
    expect(find.text('+12'), findsOneWidget);

    final vertical = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    await tester.scrollUntilVisible(
      find.textContaining('нет ключа'),
      300,
      scrollable: vertical.first,
    );
    expect(find.textContaining('нет ключа'), findsOneWidget);
  });

  testWidgets('километр трека пересчитывает точку и время', (tester) async {
    usePhoneSize(tester);
    final parsed = parseTrackContent(
      content: File('test/fixtures/hill.gpx').readAsStringSync(),
    ).parsed!;
    final loader = _RecordingLoader();

    await tester.pumpWidget(
      MaterialApp(
        home: WeatherComparisonScreen(
          parsed: parsed,
          profile: FactorProfile.defaults(),
          startUtc: DateTime.utc(2026, 7, 26, 2),
          loader: loader,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.weatherComparisonPlaceKm));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('weather-comparison-km')),
      '1',
    );
    await tester.tap(find.byKey(const ValueKey('weather-comparison-km-apply')));
    await tester.pumpAndSettle();

    expect(loader.distances.last, closeTo(1000, 60));
    expect(find.textContaining('1 км'), findsWidgets);
  });

  testWidgets('дата сравнения меняется и не трогает дату гонки', (
    tester,
  ) async {
    usePhoneSize(tester);
    final parsed = parseTrackContent(
      content: File('test/fixtures/hill.gpx').readAsStringSync(),
    ).parsed!;
    final loader = _RecordingLoader();
    final startUtc = DateTime.utc(2026, 7, 26, 2);

    await tester.pumpWidget(
      MaterialApp(
        home: WeatherComparisonScreen(
          parsed: parsed,
          profile: FactorProfile.defaults(),
          startUtc: startUtc,
          loader: loader,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(loader.times.last, startUtc);

    await tester.tap(find.byKey(const ValueKey('weather-comparison-date')));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final selected = loader.times.last.toLocal();
    expect(selected.year, 2026);
    expect(selected.month, 7);
    expect(selected.day, 15);
    expect(selected.hour, startUtc.toLocal().hour);
    expect(startUtc, DateTime.utc(2026, 7, 26, 2));
  });

  testWidgets('некорректный километр показывает ошибку и не делает запрос', (
    tester,
  ) async {
    usePhoneSize(tester);
    final parsed = parseTrackContent(
      content: File('test/fixtures/hill.gpx').readAsStringSync(),
    ).parsed!;
    final loader = _RecordingLoader();

    await tester.pumpWidget(
      MaterialApp(
        home: WeatherComparisonScreen(
          parsed: parsed,
          profile: FactorProfile.defaults(),
          startUtc: DateTime.utc(2026, 7, 26, 2),
          loader: loader,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final requests = loader.distances.length;

    await tester.tap(find.text(AppStrings.weatherComparisonPlaceKm));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('weather-comparison-km')),
      '999',
    );
    await tester.tap(find.byKey(const ValueKey('weather-comparison-km-apply')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.weatherComparisonKmInvalid), findsOneWidget);
    expect(loader.distances, hasLength(requests));
  });
}
