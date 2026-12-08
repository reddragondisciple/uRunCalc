import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/core/app_strings.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';
import 'package:ultra_run_calc/features/pace/weather_source_label.dart';

void main() {
  test('у каждого источника погоды есть подпись', () {
    expect(
      weatherSourceLabel(WeatherSource.openMeteo),
      AppStrings.environmentWeatherSourceOpenMeteo,
    );
    expect(
      weatherSourceLabel(WeatherSource.visualCrossing),
      AppStrings.environmentWeatherSourceVisualCrossing,
    );
    expect(
      weatherSourceLabel(WeatherSource.metNorway),
      AppStrings.environmentWeatherSourceMetNorway,
    );
    expect(
      weatherSourceLabel(WeatherSource.meteoblue),
      AppStrings.environmentWeatherSourceMeteoblue,
    );
  });
}
