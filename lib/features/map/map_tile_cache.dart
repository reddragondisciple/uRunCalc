import 'package:flutter_map/flutter_map.dart';

import 'map_tile_cache_base.dart';
import 'map_tile_cache_stub.dart'
    if (dart.library.io) 'map_tile_cache_io.dart'
    as impl;

export 'map_tile_cache_base.dart';

/// Создаёт файловый кэш тайлов. На web — no-op: там работает кэш браузера.
MapTileCacheManager createMapTileCacheManager({
  required String rootPath,
  int maxBytes = 250 * 1024 * 1024,
}) => impl.createMapTileCacheManager(rootPath: rootPath, maxBytes: maxBytes);

/// Провайдер тайлов с дисковым кэшем и поддержкой `NetworkTileProvider`.
TileProvider createCachedTileProvider({
  required String rootPath,
  required String sourceId,
  required Map<String, String> headers,
}) => impl.createCachedTileProvider(
  rootPath: rootPath,
  sourceId: sourceId,
  headers: headers,
);
