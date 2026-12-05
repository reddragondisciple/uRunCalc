/// Создание дискового кэша сетевых ответов окружения.
///
/// Файловая реализация доступна только на нативных платформах; на web
/// возвращается [NoopEnvironmentDiskCache].
library;

import 'environment_disk_cache_base.dart';
import 'environment_disk_cache_stub.dart'
    if (dart.library.io) 'environment_disk_cache_io.dart'
    as impl;

export 'environment_disk_cache_base.dart';

/// Создаёт файловый кэш приложения; на web возвращает no-op.
EnvironmentDiskCache createEnvironmentDiskCache() =>
    impl.createEnvironmentDiskCache();

/// Задаёт каталог кэша один раз при старте. `null` — кэш выключен.
void configureEnvironmentDiskCacheRoot(String? rootPath) =>
    impl.configureEnvironmentDiskCacheRoot(rootPath);
