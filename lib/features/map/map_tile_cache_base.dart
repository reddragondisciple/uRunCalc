import 'dart:math' as math;

/// Сохранённый район карты, тайлы которого нельзя удалять при очистке кэша.
///
/// Защита действует для всех растровых подложек: и для уже загруженных
/// тайлов, и для тех, что попадут в кэш позже. Защищённым может быть только
/// один район. При сохранении нового района предыдущий манифест заменяется —
/// старый район теряет защиту.
class PinnedMapRegion {
  const PinnedMapRegion({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
    required this.savedAtMs,
  });

  final double south;
  final double west;
  final double north;
  final double east;
  final int savedAtMs;

  bool get isValid =>
      south.isFinite &&
      west.isFinite &&
      north.isFinite &&
      east.isFinite &&
      south <= north &&
      west <= east;

  /// Пересекается ли тайл `z/x/y` с сохранённым районом.
  bool intersectsTile({required int z, required int x, required int y}) {
    if (!isValid || z < 0 || x < 0 || y < 0) return false;
    final bounds = tileBounds(z: z, x: x, y: y);
    return !(bounds.east < west ||
        bounds.west > east ||
        bounds.north < south ||
        bounds.south > north);
  }

  Map<String, dynamic> toJson() => {
    'version': 2,
    'south': south,
    'west': west,
    'north': north,
    'east': east,
    'savedAtMs': savedAtMs,
  };

  static PinnedMapRegion? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    // Поле `sourceId` из старого манифеста намеренно игнорируется: сохранённый
    // район теперь общий для всех подложек.
    final south = _readDouble(raw['south']);
    final west = _readDouble(raw['west']);
    final north = _readDouble(raw['north']);
    final east = _readDouble(raw['east']);
    if (south == null || west == null || north == null || east == null) {
      return null;
    }
    final region = PinnedMapRegion(
      south: south,
      west: west,
      north: north,
      east: east,
      savedAtMs: raw['savedAtMs'] is int ? raw['savedAtMs'] as int : 0,
    );
    return region.isValid ? region : null;
  }
}

/// Интерфейс файлового кэша тайлов. На web возвращается no-op реализация:
/// там кэшем управляет браузер.
abstract interface class MapTileCacheManager {
  bool get isSupported;

  Future<PinnedMapRegion?> loadPinnedRegion();

  Future<void> savePinnedRegion(PinnedMapRegion region);

  Future<void> clearPinnedRegion();

  /// Сколько тайлов указанного района уже лежит в кэше.
  Future<int> countCachedTiles(PinnedMapRegion region);

  /// Удаляет незащищённые тайлы, если кэш превысил лимит.
  Future<void> prune();
}

double? _readDouble(dynamic value) {
  if (value is num && value.isFinite) return value.toDouble();
  return null;
}

/// Географические границы тайла в проекции Web Mercator.
({double south, double west, double north, double east}) tileBounds({
  required int z,
  required int x,
  required int y,
}) {
  final scale = 1 << z;
  final west = x / scale * 360.0 - 180.0;
  final east = (x + 1) / scale * 360.0 - 180.0;
  final north = _latFromTileY(y, scale);
  final south = _latFromTileY(y + 1, scale);
  return (south: south, west: west, north: north, east: east);
}

double _latFromTileY(int y, int scale) {
  final n = math.pi - 2 * math.pi * y / scale;
  return 180 / math.pi * math.atan(0.5 * (math.exp(n) - math.exp(-n)));
}
