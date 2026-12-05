/// Контракт дискового кэша сетевых ответов окружения.
library;

import 'osm_provider.dart';
import 'raster_coverage.dart';

/// Хранит «сырые» ответы OSM и растров по сигнатуре точек трека.
///
/// Они не зависят от времени старта и множителей, поэтому переживают смену
/// времени старта и перезапуск приложения.
abstract interface class EnvironmentDiskCache {
  /// OSM для сигнатуры точек трека.
  Future<OsmData?> readOsm(String pointsKey);

  Future<void> writeOsm(String pointsKey, OsmData data);

  /// Растровые коды и кандидаты для сигнатуры точек и источника.
  Future<RasterCoverageResult?> readRaster(String key);

  Future<void> writeRaster(String key, RasterCoverageResult result);
}

/// Отключённый кэш для тестов и платформ без файловой системы.
class NoopEnvironmentDiskCache implements EnvironmentDiskCache {
  const NoopEnvironmentDiskCache();

  @override
  Future<OsmData?> readOsm(String pointsKey) async => null;

  @override
  Future<void> writeOsm(String pointsKey, OsmData data) async {}

  @override
  Future<RasterCoverageResult?> readRaster(String key) async => null;

  @override
  Future<void> writeRaster(String key, RasterCoverageResult result) async {}
}
