import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/pace/track_location_provider.dart';

void main() {
  test('берёт город из ответа Nominatim', () async {
    final provider = NominatimPlaceProvider(
      client: MockClient((request) async {
        expect(request.url.queryParameters['lat'], '55.750000');
        expect(request.url.queryParameters['lon'], '37.620000');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'address': {'city': 'Москва', 'state': 'Москва'},
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final place = await provider.lookup(lat: 55.75, lon: 37.62);
    expect(place!.city, 'Москва');
    expect(place.label, 'Москва');
  });

  test('если города нет, остаётся регион', () async {
    final provider = NominatimPlaceProvider(
      client: MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'address': {'state': 'Алтайский край', 'county': 'Район'},
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );

    final place = await provider.lookup(lat: 53.0, lon: 83.0);
    expect(place!.city, isNull);
    expect(place.region, 'Алтайский край');
    expect(place.label, 'Алтайский край');
  });

  test('ошибка сети не ломает импорт', () async {
    final provider = NominatimPlaceProvider(
      client: MockClient((_) async => http.Response('nope', 500)),
    );
    expect(await provider.lookup(lat: 55.75, lon: 37.62), isNull);
  });

  test('пустой адрес — null', () {
    expect(
      TrackPlace.tryFromNominatim({'address': <String, dynamic>{}}),
      isNull,
    );
    expect(TrackPlace.tryFromNominatim(null), isNull);
  });
}
