import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';

import 'map_tile_cache_base.dart';

/// Файловый кэш тайлов для нативных платформ.
///
/// Раскладка: `<корень>/<sourceId>/<z>/<x>/<y>.png`. Рядом лежит
/// `pinned_region.json` — единственный защищённый район.
class IoMapTileCacheManager implements MapTileCacheManager {
  IoMapTileCacheManager(this.root, {this.maxBytes = defaultMaxBytes});

  static const int defaultMaxBytes = 250 * 1024 * 1024;

  final Directory root;
  final int maxBytes;

  File get _manifest => File('${root.path}/pinned_region.json');

  @override
  bool get isSupported => true;

  @override
  Future<PinnedMapRegion?> loadPinnedRegion() async {
    try {
      if (!await _manifest.exists()) return null;
      final raw = jsonDecode(await _manifest.readAsString());
      return PinnedMapRegion.tryFromJson(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> savePinnedRegion(PinnedMapRegion region) async {
    await root.create(recursive: true);
    final temp = File('${_manifest.path}.tmp');
    await temp.writeAsString(jsonEncode(region.toJson()), flush: true);
    await temp.rename(_manifest.path);
  }

  @override
  Future<void> clearPinnedRegion() async {
    try {
      if (await _manifest.exists()) await _manifest.delete();
    } catch (_) {
      // Манифест не критичен: следующий `prune` просто удалит лишнее.
    }
  }

  @override
  Future<void> prune() async {
    final pinned = await loadPinnedRegion();
    final files = <({File file, int size, DateTime modified})>[];
    var total = 0;

    try {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File || !entity.path.endsWith('.png')) continue;
        try {
          final stat = await entity.stat();
          total += stat.size;
          files.add((file: entity, size: stat.size, modified: stat.modified));
        } catch (_) {
          // Файл мог исчезнуть между list и stat — пропускаем.
        }
      }
    } catch (_) {
      return;
    }

    if (total <= maxBytes) return;
    files.sort((a, b) => a.modified.compareTo(b.modified));

    for (final item in files) {
      if (total <= maxBytes) break;
      if (_isProtected(item.file, pinned)) continue;
      try {
        await item.file.delete();
        total -= item.size;
      } catch (_) {
        // Не смогли удалить — попробуем в следующий раз.
      }
    }
  }

  bool _isProtected(File file, PinnedMapRegion? region) {
    if (region == null) return false;
    final relative = _relativePath(file.path);
    if (relative == null || relative.length != 4) return false;
    final sourceId = relative[0];
    final z = int.tryParse(relative[1]);
    final x = int.tryParse(relative[2]);
    final yName = relative[3];
    final y = int.tryParse(yName.substring(0, yName.length - 4));
    if (z == null || x == null || y == null) return false;
    return sourceId == region.sourceId &&
        region.intersectsTile(z: z, x: x, y: y);
  }

  List<String>? _relativePath(String path) {
    final normalizedRoot = root.path.endsWith(Platform.pathSeparator)
        ? root.path
        : '${root.path}${Platform.pathSeparator}';
    if (!path.startsWith(normalizedRoot)) return null;
    return path
        .substring(normalizedRoot.length)
        .split(Platform.pathSeparator)
        .where((part) => part.isNotEmpty)
        .toList();
  }
}

/// `MapCachingProvider` поверх [IoMapTileCacheManager].
///
/// Свежесть тайла считаем по времени записи файла: если файл старше
/// [freshAge], `NetworkTileProvider` перепроверит его на сервере. Сервер
/// отвечает `304`, и файл остаётся в кэше без повторной загрузки картинки.
class FileMapCachingProvider implements MapCachingProvider {
  FileMapCachingProvider(this.root, {this.freshAge = const Duration(days: 14)});

  final Directory root;
  final Duration freshAge;

  @override
  bool get isSupported => true;

  @override
  Future<CachedMapTile?> getTile(String url) async {
    final file = _fileFor(url);
    if (file == null || !await file.exists()) return null;
    try {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final modified = await file.lastModified();
      return (
        bytes: bytes,
        metadata: CachedMapTileMetadata(
          staleAt: modified.add(freshAge),
          lastModified: modified,
          etag: null,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> putTile({
    required String url,
    required CachedMapTileMetadata metadata,
    Uint8List? bytes,
  }) async {
    final file = _fileFor(url);
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      if (bytes == null) {
        // Ответ 304: обновляем отметку свежести, не перезаписывая картинку.
        if (await file.exists()) {
          await file.setLastModified(DateTime.now());
        }
        return;
      }
      final temp = File('${file.path}.part');
      // `flush: true` заставлял ОС сбрасывать каждый тайл на диск: при
      // панорамировании это десятки синхронных записей. Кэш не критичен —
      // при сбое питания потеряется один незавершённый `.part`.
      await temp.writeAsBytes(bytes);
      await temp.rename(file.path);
    } catch (_) {
      // Кэш не должен ронять карту: при ошибке тайл загрузится из сети.
    }
  }

  File? _fileFor(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final segments = uri.pathSegments;
    if (segments.length < 3) return null;
    final z = int.tryParse(segments[segments.length - 3]);
    final x = int.tryParse(segments[segments.length - 2]);
    final fileName = segments.last;
    final dot = fileName.lastIndexOf('.');
    final y = int.tryParse(dot >= 0 ? fileName.substring(0, dot) : fileName);
    if (z == null || x == null || y == null) return null;
    return File('${root.path}/$z/$x/$y.png');
  }
}

MapTileCacheManager createMapTileCacheManager({
  required String rootPath,
  int maxBytes = IoMapTileCacheManager.defaultMaxBytes,
}) => IoMapTileCacheManager(Directory(rootPath), maxBytes: maxBytes);

TileProvider createCachedTileProvider({
  required String rootPath,
  required String sourceId,
  required Map<String, String> headers,
}) {
  return NetworkTileProvider(
    headers: headers,
    cachingProvider: FileMapCachingProvider(Directory('$rootPath/$sourceId')),
  );
}
