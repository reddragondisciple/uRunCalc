/// Подписи источников погоды для интерфейса.
///
/// Настройки хранят перечисление, а показываем мы человеческое название —
/// в строке влияния погоды на профиле и в углу графика температуры.
library;

import '../../core/app_strings.dart';
import 'environment_data.dart';

/// Название источника погоды. Резерв (NASA POWER) не отражён: подпись
/// показывает выбранный пользователем источник.
String weatherSourceLabel(WeatherSource source) => switch (source) {
  WeatherSource.openMeteo => AppStrings.environmentWeatherSourceOpenMeteo,
  WeatherSource.visualCrossing =>
    AppStrings.environmentWeatherSourceVisualCrossing,
  WeatherSource.metNorway => AppStrings.environmentWeatherSourceMetNorway,
  WeatherSource.meteoblue => AppStrings.environmentWeatherSourceMeteoblue,
};
