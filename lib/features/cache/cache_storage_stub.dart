import 'cache_storage_base.dart';

/// На web файловых кэшей приложения нет: тайлы кэширует браузер.
class _UnsupportedCacheStorage implements CacheStorage {
  const _UnsupportedCacheStorage();

  @override
  bool get isSupported => false;

  @override
  Future<CacheUsage> readUsage() async => const CacheUsage(
    mapBytes: 0,
    mapFiles: 0,
    environmentBytes: 0,
    environmentFiles: 0,
  );

  @override
  Future<int> clearMapTiles() async => 0;

  @override
  Future<int> clearEnvironment() async => 0;
}

Future<CacheStorage> openCacheStorage() async =>
    const _UnsupportedCacheStorage();
