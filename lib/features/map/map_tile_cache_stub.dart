import 'package:flutter_map/flutter_map.dart';

import 'map_tile_cache_base.dart';

/// На web файлового кэша нет: тайлы кэширует браузер.
class _NoopMapTileCacheManager implements MapTileCacheManager {
  @override
  bool get isSupported => false;

  @override
  Future<PinnedMapRegion?> loadPinnedRegion() async => null;

  @override
  Future<void> savePinnedRegion(PinnedMapRegion region) async {}

  @override
  Future<void> clearPinnedRegion() async {}

  @override
  Future<int> countCachedTiles(PinnedMapRegion region) async => 0;

  @override
  Future<void> prune() async {}
}

MapTileCacheManager createMapTileCacheManager({
  required String rootPath,
  int maxBytes = 0,
}) => _NoopMapTileCacheManager();

TileProvider createCachedTileProvider({
  required String rootPath,
  required String sourceId,
  required Map<String, String> headers,
}) => NetworkTileProvider(headers: headers);
