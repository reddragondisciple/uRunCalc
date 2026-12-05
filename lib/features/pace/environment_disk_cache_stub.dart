import 'environment_disk_cache_base.dart';

/// На web каталога поддержки нет: кэш отключён.
EnvironmentDiskCache createEnvironmentDiskCache() =>
    const NoopEnvironmentDiskCache();

/// На web настраивать нечего.
void configureEnvironmentDiskCacheRoot(String? rootPath) {}
