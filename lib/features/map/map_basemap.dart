import 'package:shared_preferences/shared_preferences.dart';

/// Растровая подложка карты трека.
///
/// Первым в [values] идёт CyclOSM: он лучше всего показывает велосипедные и
/// грунтовые дороги. OSM Standard и OpenTopoMap оставлены для сравнения
/// наполнения, «без подложки» — чтобы видеть только линию трека.
class MapBasemap {
  const MapBasemap._({
    required this.id,
    required this.label,
    required this.urlTemplate,
    required this.subdomains,
    required this.maxNativeZoom,
    required this.attribution,
    this.hasTiles = true,
  });

  /// Подложка по умолчанию.
  static const MapBasemap cyclOsm = MapBasemap._(
    id: 'cyclosm',
    label: 'CyclOSM',
    urlTemplate:
        'https://{s}.tile-cyclosm.openstreetmap.fr/cyclosm/{z}/{x}/{y}.png',
    subdomains: ['a', 'b', 'c'],
    maxNativeZoom: 19,
    attribution: 'CyclOSM · © OpenStreetMap contributors',
  );

  static const MapBasemap openTopoMap = MapBasemap._(
    id: 'opentopomap',
    label: 'OpenTopoMap',
    urlTemplate: 'https://{s}.tile.opentopomap.org/{z}/{x}/{y}.png',
    subdomains: ['a', 'b', 'c'],
    maxNativeZoom: 17,
    attribution: '© OpenTopoMap (CC-BY-SA) · © OpenStreetMap contributors',
  );

  static const MapBasemap osmStandard = MapBasemap._(
    id: 'osm',
    label: 'OSM Standard',
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    subdomains: <String>[],
    maxNativeZoom: 19,
    attribution: '© OpenStreetMap contributors',
  );

  /// Подложка не запрашивается: на фоне видны только трек и маркеры.
  static const MapBasemap none = MapBasemap._(
    id: 'none',
    label: 'Без подложки',
    urlTemplate: '',
    subdomains: <String>[],
    maxNativeZoom: 19,
    attribution: '',
    hasTiles: false,
  );

  static const List<MapBasemap> values = [
    cyclOsm,
    openTopoMap,
    osmStandard,
    none,
  ];

  /// Стабильный идентификатор для настроек и каталога кэша.
  final String id;
  final String label;
  final String urlTemplate;
  final List<String> subdomains;

  /// Максимальный зум, на котором сервер отдаёт настоящие тайлы.
  final int maxNativeZoom;

  /// Обязательная подпись источника под картой.
  final String attribution;

  /// `false` только для [none].
  final bool hasTiles;

  static MapBasemap byId(String? id) {
    for (final basemap in values) {
      if (basemap.id == id) return basemap;
    }
    return cyclOsm;
  }
}

/// Хранит выбранную подложку между открытиями карты.
class MapBasemapStore {
  static const String storageKey = 'map_basemap_v1';

  Future<MapBasemap> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return MapBasemap.byId(prefs.getString(storageKey));
    } catch (_) {
      return MapBasemap.cyclOsm;
    }
  }

  Future<void> save(MapBasemap basemap) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, basemap.id);
    } catch (_) {
      // Настройка не критична: при следующем запуске будет CyclOSM.
    }
  }
}
