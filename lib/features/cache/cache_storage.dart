import 'cache_storage_base.dart';
import 'cache_storage_stub.dart'
    if (dart.library.io) 'cache_storage_io.dart'
    as impl;

export 'cache_storage_base.dart';

/// Открывает файловые кэши приложения. На web и при недоступном каталоге
/// возвращает no-op хранилище.
Future<CacheStorage> openCacheStorage() async {
  try {
    return await impl.openCacheStorage();
  } catch (_) {
    return const _FallbackCacheStorage();
  }
}

/// Запасной вариант, если каталог поддержки недоступен даже на телефоне.
class _FallbackCacheStorage implements CacheStorage {
  const _FallbackCacheStorage();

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
