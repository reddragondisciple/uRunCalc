import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'cache_storage_base.dart';

/// Файловые кэши в каталоге поддержки приложения.
/// Открывает хранилище с путями приложения.
Future<CacheStorage> openCacheStorage() => IoCacheStorage.open();

class IoCacheStorage implements CacheStorage {
  IoCacheStorage({required this.mapRoot, required this.environmentRoot});

  /// Создаёт хранилище с путями приложения.
  static Future<IoCacheStorage> open() async {
    final support = await getApplicationSupportDirectory();
    final base = support.path;
    return IoCacheStorage(
      mapRoot: Directory('$base${Platform.pathSeparator}map_cache'),
      environmentRoot: Directory(
        '$base${Platform.pathSeparator}environment_network_cache',
      ),
    );
  }

  final Directory mapRoot;
  final Directory environmentRoot;

  @override
  bool get isSupported => true;

  @override
  Future<CacheUsage> readUsage() async {
    final map = await _measure(mapRoot, extension: '.png');
    final environment = await _measure(environmentRoot);
    return CacheUsage(
      mapBytes: map.bytes,
      mapFiles: map.files,
      environmentBytes: environment.bytes,
      environmentFiles: environment.files,
    );
  }

  @override
  Future<int> clearMapTiles() async {
    final freed = await _deleteFiles(mapRoot, extension: '.png');
    // Частично записанные тайлы тоже не нужны.
    return freed + await _deleteFiles(mapRoot, extension: '.part');
  }

  @override
  Future<int> clearEnvironment() => _deleteFiles(environmentRoot);

  Future<({int bytes, int files})> _measure(
    Directory root, {
    String? extension,
  }) async {
    var bytes = 0;
    var files = 0;
    try {
      if (!await root.exists()) return (bytes: 0, files: 0);
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        if (extension != null && !entity.path.endsWith(extension)) continue;
        try {
          bytes += await entity.length();
          files++;
        } catch (_) {
          // Файл исчез между list и length — пропускаем.
        }
      }
    } catch (error) {
      debugPrint('uRunCalc: кэш не измерен: $error');
    }
    return (bytes: bytes, files: files);
  }

  Future<int> _deleteFiles(Directory root, {String? extension}) async {
    var freed = 0;
    try {
      if (!await root.exists()) return 0;
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        if (extension != null && !entity.path.endsWith(extension)) continue;
        try {
          final size = await entity.length();
          await entity.delete();
          freed += size;
        } catch (error) {
          debugPrint('uRunCalc: кэш не очищен: $error');
        }
      }
    } catch (error) {
      debugPrint('uRunCalc: кэш не очищен: $error');
    }
    return freed;
  }
}
