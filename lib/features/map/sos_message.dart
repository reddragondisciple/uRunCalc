/// Форматирование координат и сообщений для SOS-кнопки карты.
library;

import 'package:latlong2/latlong.dart';

import '../../core/app_strings.dart';

/// Координата с шестью знаками после запятой: около 0.1 м на местности.
String formatSosCoordinate(double value) => value.toStringAsFixed(6);

/// Готовая строка координат для крупного показа в диалоге.
String formatSosCoordinates(LatLng point) =>
    '${formatSosCoordinate(point.latitude)}, '
    '${formatSosCoordinate(point.longitude)}';

/// Ссылка на Яндекс Карты с точкой в формате `долгота,широта`.
String sosYandexMapsLink(LatLng point) {
  final lon = formatSosCoordinate(point.longitude);
  final lat = formatSosCoordinate(point.latitude);
  return 'https://yandex.ru/maps/?pt=$lon,$lat&z=16&l=map';
}

/// Текст сообщения, который уйдёт в SMS или мессенджер.
String sosMessageText(LatLng point) => AppStrings.trackMapSosMessage(
  latitude: formatSosCoordinate(point.latitude),
  longitude: formatSosCoordinate(point.longitude),
  mapLink: sosYandexMapsLink(point),
);

/// Ссылка на приложение SMS с уже заполненным текстом сообщения.
Uri sosSmsUri(String message) =>
    Uri.parse('sms:?body=${Uri.encodeComponent(message)}');
