/// Занятое место файловыми кэшами приложения.
class CacheUsage {
  const CacheUsage({
    required this.mapBytes,
    required this.mapFiles,
    required this.environmentBytes,
    required this.environmentFiles,
    this.mapLimitBytes = defaultMapLimitBytes,
  });

  /// Лимит кэша тайлов: 250 МБ, как у `MapTileCacheManager`.
  static const int defaultMapLimitBytes = 250 * 1024 * 1024;

  /// Тайлы карты на диске.
  final int mapBytes;
  final int mapFiles;

  /// Ответы OSM и растров в `environment_network_cache`.
  final int environmentBytes;
  final int environmentFiles;

  final int mapLimitBytes;

  int get totalBytes => mapBytes + environmentBytes;
}

/// Чтение и очистка файловых кэшей.
///
/// Очистка не трогает таблицы, мероприятия, настройки и GPX-треки: только
/// скачиваемые заново тайлы карты и ответы OSM/растров.
abstract interface class CacheStorage {
  bool get isSupported;

  Future<CacheUsage> readUsage();

  /// Удаляет тайлы карты и возвращает освобождённые байты.
  ///
  /// Манифест сохранённого района остаётся: следующий `prune` снова защитит
  /// тайлы этого района. Сам район после очистки придётся скачать заново.
  Future<int> clearMapTiles();

  /// Удаляет кэш ответов OSM и растров, возвращает освобождённые байты.
  Future<int> clearEnvironment();
}

/// Размер в человекочитаемом виде: `512 Б`, `12 КБ`, `3,4 МБ`, `1,2 ГБ`.
String formatCacheBytes(int bytes) {
  if (bytes < 1024) return '$bytes Б';
  const units = <String>['КБ', 'МБ', 'ГБ'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final decimals = value >= 100 ? 0 : 1;
  final text = value.toStringAsFixed(decimals).replaceAll('.', ',');
  return '$text ${units[unit]}';
}
