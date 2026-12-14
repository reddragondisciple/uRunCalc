import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:ultra_run_calc/features/map/sos_message.dart';

void main() {
  test('координаты форматируются с шестью знаками', () {
    expect(formatSosCoordinate(55.755), '55.755000');
    expect(
      formatSosCoordinates(const LatLng(55.755, 37.61)),
      '55.755000, 37.610000',
    );
  });

  test('SOS-сообщение содержит координаты и ссылку на Яндекс Карты', () {
    const point = LatLng(55.755, 37.61);
    final message = sosMessageText(point);

    expect(
      message,
      'Мои координаты - 55.755000, 37.610000\n'
      'https://yandex.ru/maps/?pt=37.610000,55.755000&z=16&l=map',
    );
    expect(message, isNot(contains('SOS')));
    expect(
      sosYandexMapsLink(point),
      'https://yandex.ru/maps/?pt=37.610000,55.755000&z=16&l=map',
    );
  });

  test('SMS-ссылка передаёт текст сообщения в body', () {
    const message = 'Мои координаты - 55.755000, 37.610000';
    final uri = sosSmsUri(message);

    expect(uri.scheme, 'sms');
    expect(uri.queryParameters['body'], message);
  });
}
