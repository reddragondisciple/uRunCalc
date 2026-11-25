/// Определение города/региона старта трека.
///
/// GPX почти никогда не содержит названия населённого пункта, поэтому
/// координаты старта разворачиваются через Nominatim. Сеть необязательна:
/// при ошибке карточка трека просто не показывает место.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

/// Место старта: город, а если его нет — регион.
class TrackPlace {
  const TrackPlace({this.city, this.region});

  final String? city;
  final String? region;

  String? get label => city ?? region;

  bool get isEmpty => label == null;

  static TrackPlace? tryFromNominatim(dynamic raw) {
    if (raw is! Map) return null;
    final address = raw['address'];
    if (address is! Map) return null;

    String? read(List<String> keys) {
      for (final key in keys) {
        final value = address[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
      return null;
    }

    final city = read(const [
      'city',
      'town',
      'village',
      'hamlet',
      'municipality',
    ]);
    final region = read(const ['state', 'region', 'state_district', 'county']);
    final place = TrackPlace(city: city, region: region);
    return place.isEmpty ? null : place;
  }
}

/// Контракт обратного геокодирования.
abstract class TrackPlaceProvider {
  Future<TrackPlace?> lookup({required double lat, required double lon});
}

/// Nominatim (OpenStreetMap): один запрос на старт трека.
class NominatimPlaceProvider implements TrackPlaceProvider {
  NominatimPlaceProvider({
    http.Client? client,
    this.endpoint = 'https://nominatim.openstreetmap.org/reverse',
    this.timeout = const Duration(seconds: 8),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String endpoint;
  final Duration timeout;

  @override
  Future<TrackPlace?> lookup({required double lat, required double lon}) async {
    if (!lat.isFinite || !lon.isFinite) return null;
    try {
      final uri = Uri.parse(endpoint).replace(
        queryParameters: {
          'format': 'jsonv2',
          'lat': lat.toStringAsFixed(6),
          'lon': lon.toStringAsFixed(6),
          'zoom': '10',
          'addressdetails': '1',
          'accept-language': 'ru',
        },
      );
      final response = await _client
          .get(
            uri,
            headers: const {
              'User-Agent': 'uRunCalc/2.0 (non-commercial)',
              'Accept': 'application/json',
            },
          )
          .timeout(timeout);
      if (response.statusCode != 200) return null;
      return TrackPlace.tryFromNominatim(
        jsonDecode(utf8.decode(response.bodyBytes)),
      );
    } catch (_) {
      return null;
    }
  }
}
