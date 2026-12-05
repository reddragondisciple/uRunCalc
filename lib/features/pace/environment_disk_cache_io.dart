import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'environment_cache_codec.dart';
import 'environment_disk_cache_base.dart';
import 'osm_provider.dart';
import 'raster_coverage.dart';

/// Файловый кэш ответов OSM и растров.
///
/// Раскладка: `<корень>/osm/<hash>.json` и `<корень>/raster/<hash>.json`.
/// Имя — стабильный FNV-1a от сигнатуры точек, поэтому ключ не зависит от
/// `String.hashCode` и версии Dart.
class FileEnvironmentDiskCache implements EnvironmentDiskCache {
  FileEnvironmentDiskCache({
    Directory? root,
    this.maxEntriesPerFolder = 48,
    this.osmTtl = const Duration(days: 30),
    this.rasterTtl = const Duration(days: 180),
    this.maxFileBytes = 16 * 1024 * 1024,
  }) : _root = root;

  final Directory? _root;

  /// Сколько файлов держать в каждой папке. Старые вытесняются по времени
  /// изменения, чтобы кэш не рос вместе с числом треков.
  final int maxEntriesPerFolder;

  final Duration osmTtl;
  final Duration rasterTtl;

  /// Защита от повреждённого файла на диске.
  final int maxFileBytes;

  @override
  Future<OsmData?> readOsm(String pointsKey) async {
    final file = await _file('osm', pointsKey);
    if (file == null) return null;
    final raw = await _readJson(file, ttl: osmTtl);
    if (raw == null) return null;
    final data = osmDataFromJson(raw);
    if (data == null) {
      await _deleteQuietly(file);
      return null;
    }
    return data;
  }

  @override
  Future<void> writeOsm(String pointsKey, OsmData data) =>
      _writeJson('osm', pointsKey, osmDataToJson(data));

  @override
  Future<RasterCoverageResult?> readRaster(String key) async {
    final file = await _file('raster', key);
    if (file == null) return null;
    final raw = await _readJson(file, ttl: rasterTtl);
    if (raw == null) return null;
    final result = rasterResultFromJson(raw);
    if (result == null) {
      await _deleteQuietly(file);
      return null;
    }
    return result;
  }

  @override
  Future<void> writeRaster(String key, RasterCoverageResult result) =>
      _writeJson('raster', key, rasterResultToJson(result));

  Future<Directory?> _rootDirectory() async => _root;

  Future<File?> _file(String folder, String key) async {
    final root = await _rootDirectory();
    if (root == null) return null;
    return File(
      '${root.path}${Platform.pathSeparator}$folder'
      '${Platform.pathSeparator}${_hash(key)}.json',
    );
  }

  Future<Map<String, dynamic>?> _readJson(
    File file, {
    required Duration ttl,
  }) async {
    try {
      if (!await file.exists()) return null;
      final stat = await file.stat();
      if (DateTime.now().difference(stat.modified) > ttl) {
        await _deleteQuietly(file);
        return null;
      }
      if (stat.size <= 0 || stat.size > maxFileBytes) return null;
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (error) {
      debugPrint('uRunCalc: кэш окружения не прочитан: $error');
      return null;
    }
  }

  Future<void> _writeJson(
    String folder,
    String key,
    Map<String, dynamic> payload,
  ) async {
    final file = await _file(folder, key);
    if (file == null) return;
    final String encoded;
    try {
      encoded = jsonEncode(payload);
    } catch (error) {
      debugPrint('uRunCalc: кэш окружения не собран: $error');
      return;
    }
    if (encoded.length > maxFileBytes) return;

    try {
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.part');
      await temp.writeAsString(encoded);
      await temp.rename(file.path);
    } catch (error) {
      debugPrint('uRunCalc: кэш окружения не сохранён: $error');
      return;
    }
    unawaited(_pruneFolder(folder));
  }

  Future<void> _pruneFolder(String folder) async {
    try {
      final root = await _rootDirectory();
      if (root == null) return;
      final dir = Directory('${root.path}${Platform.pathSeparator}$folder');
      if (!await dir.exists()) return;
      final files = <File>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.json')) files.add(entity);
      }
      if (files.length <= maxEntriesPerFolder) return;

      final entries = <({File file, DateTime modified})>[];
      for (final file in files) {
        try {
          final stat = await file.stat();
          entries.add((file: file, modified: stat.modified));
        } catch (_) {
          // Файл исчез между list и stat — пропускаем.
        }
      }
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      var excess = entries.length - maxEntriesPerFolder;
      for (final entry in entries) {
        if (excess <= 0) break;
        await _deleteQuietly(entry.file);
        excess--;
      }
    } catch (error) {
      debugPrint('uRunCalc: старый кэш окружения не очищен: $error');
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Не смогли удалить — попробуем при следующей записи.
    }
  }
}

/// Корень кэша, заданный при старте приложения.
///
/// `path_provider` не вызывается из расчёта: в виджет-тестах и на раннем
/// старте он может не ответить. `main()` один раз передаёт путь, а сервис
/// получает уже готовый каталог.
String? _configuredRootPath;

void configureEnvironmentDiskCacheRoot(String? rootPath) {
  _configuredRootPath = rootPath;
}

EnvironmentDiskCache createEnvironmentDiskCache() {
  final path = _configuredRootPath;
  return FileEnvironmentDiskCache(root: path == null ? null : Directory(path));
}

/// FNV-1a 64: стабильный ключ файла между версиями Dart.
String _hash(String value) {
  final offsetBasis = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = BigInt.parse('ffffffffffffffff', radix: 16);

  var hash = offsetBasis;
  for (final unit in value.codeUnits) {
    for (final byte in [unit & 0xff, (unit >> 8) & 0xff]) {
      hash = (hash ^ BigInt.from(byte)) & mask;
      hash = (hash * prime) & mask;
    }
  }
  return hash.toRadixString(16).padLeft(16, '0');
}
