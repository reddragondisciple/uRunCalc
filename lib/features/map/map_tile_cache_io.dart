import 'dart:async';
import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io';
import 'dart:ui' show Codec, ImmutableBuffer;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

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
  Future<int> countCachedTiles(PinnedMapRegion region) async {
    if (!region.isValid) return 0;
    var count = 0;
    try {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File || !entity.path.endsWith('.png')) continue;
        if (_isProtected(entity, region)) count++;
      }
    } catch (_) {
      // Ошибка чтения каталога не должна ломать сохранение района.
    }
    return count;
  }

  @override
  Future<void> prune() async {
    final pinned = await loadPinnedRegion();
    final files = <({File file, int size, DateTime modified})>[];
    final parts = <File>[];
    var total = 0;

    try {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        if (entity.path.endsWith('.part')) {
          parts.add(entity);
          continue;
        }
        if (!entity.path.endsWith('.png')) continue;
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

    // Незавершённые записи не нужны даже при небольшом кэше.
    for (final part in parts) {
      try {
        await part.delete();
      } catch (_) {
        // Удалим при следующей очистке.
      }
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
    // Подложка не важна: сохранённый район защищает тайлы всех источников.
    final z = int.tryParse(relative[1]);
    final x = int.tryParse(relative[2]);
    final yName = relative[3];
    final y = int.tryParse(yName.substring(0, yName.length - 4));
    if (z == null || x == null || y == null) return false;
    return region.intersectsTile(z: z, x: x, y: y);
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

/// Файловое хранилище тайлов для [OfflineTileLoader].
///
/// Свежесть тайла считаем по времени записи файла: если файл старше
/// [freshAge], его можно перепроверить на сервере. Сервер отвечает `304`, и
/// файл остаётся в кэше без повторной загрузки картинки. Устаревший тайл при
/// этом всё равно показывается офлайн — этим управляет [OfflineTileLoader].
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

/// Загрузчик тайлов «сначала диск, потом сеть».
///
/// Если файл есть в кэше, он возвращается сразу, даже когда просрочен
/// ([freshAge]). Устаревший тайл при этом в фоне перепроверяется на сервере:
/// `304` обновляет отметку свежести, `200` заменяет картинку. Ошибка сети,
/// белый список или таймаут не скрывают старый тайл — без интернета карта
/// продолжает показывать всё, что уже загружено.
class OfflineTileLoader {
  OfflineTileLoader({
    required this.cache,
    required this.client,
    required this.headers,
    this.requestTimeout = const Duration(seconds: 8),
  });

  final FileMapCachingProvider cache;
  final http.Client client;
  final Map<String, String> headers;
  final Duration requestTimeout;
  final Set<String> _refreshing = <String>{};

  /// Возвращает тайл с диска и признак просроченности. `null` — файла нет.
  Future<({Uint8List bytes, bool stale})?> readCached(String url) async {
    final cached = await cache.getTile(url);
    if (cached == null) return null;
    return (bytes: cached.bytes, stale: cached.metadata.isStale);
  }

  /// Скачивает тайл при отсутствии в кэше и сразу сохраняет его на диск.
  Future<Uint8List> downloadTile(
    String url, {
    Future<void>? abortTrigger,
  }) async {
    final response = await _get(url, abortTrigger: abortTrigger);
    final bytes = response.bodyBytes;
    if (response.statusCode != HttpStatus.ok || bytes.isEmpty) {
      throw NetworkImageLoadException(
        statusCode: response.statusCode,
        uri: Uri.parse(url),
      );
    }
    await _writeTile(url, bytes);
    return bytes;
  }

  /// Перепроверяет устаревший тайл в фоне. Ошибки проглатываются: старый
  /// файл остаётся пригодным для офлайна.
  Future<void> refreshTile(String url) async {
    if (!_refreshing.add(url)) return;
    try {
      final cached = await cache.getTile(url);
      if (cached == null || !cached.metadata.isStale) return;
      final response = await _get(
        url,
        lastModified: cached.metadata.lastModified,
        etag: cached.metadata.etag,
      );
      if (response.statusCode == HttpStatus.notModified) {
        await _touchFresh(url);
      } else if (response.statusCode == HttpStatus.ok &&
          response.bodyBytes.isNotEmpty) {
        await _writeTile(url, response.bodyBytes);
      }
    } catch (_) {
      // Нет сети, таймаут или сервер недоступен — оставляем старый тайл.
    } finally {
      _refreshing.remove(url);
    }
  }

  Future<http.Response> _get(
    String url, {
    DateTime? lastModified,
    String? etag,
    Future<void>? abortTrigger,
  }) async {
    final request = http.AbortableRequest(
      'GET',
      Uri.parse(url),
      abortTrigger: abortTrigger,
    );
    request.headers.addAll(headers);
    if (lastModified != null) {
      request.headers[HttpHeaders.ifModifiedSinceHeader] = HttpDate.format(
        lastModified,
      );
    }
    if (etag != null && etag.isNotEmpty) {
      request.headers[HttpHeaders.ifNoneMatchHeader] = etag;
    }
    Future<http.Response> send() async {
      final streamed = await client.send(request);
      return http.Response.fromStream(streamed);
    }

    return send().timeout(requestTimeout);
  }

  CachedMapTileMetadata _metadata() => CachedMapTileMetadata(
    staleAt: DateTime.now().add(cache.freshAge),
    lastModified: null,
    etag: null,
  );

  Future<void> _writeTile(String url, Uint8List bytes) {
    return cache.putTile(url: url, metadata: _metadata(), bytes: bytes);
  }

  Future<void> _touchFresh(String url) {
    return cache.putTile(url: url, metadata: _metadata());
  }
}

/// Провайдер тайлов, который отдаёт кэш с диска без ожидания сети.
class OfflineFirstTileProvider extends TileProvider {
  OfflineFirstTileProvider({
    required Directory root,
    super.headers,
    http.Client? client,
    Duration freshAge = const Duration(days: 14),
    this.requestTimeout = const Duration(seconds: 8),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null {
    _loader = OfflineTileLoader(
      cache: FileMapCachingProvider(root, freshAge: freshAge),
      client: _client,
      headers: headers,
      requestTimeout: requestTimeout,
    );
  }

  final http.Client _client;
  final bool _ownsClient;
  final Duration requestTimeout;
  late final OfflineTileLoader _loader;

  @override
  bool get supportsCancelLoading => true;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return _imageFor(coordinates, options);
  }

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) {
    return _imageFor(coordinates, options, abortTrigger: cancelLoading);
  }

  ImageProvider _imageFor(
    TileCoordinates coordinates,
    TileLayer options, {
    Future<void>? abortTrigger,
  }) {
    return _OfflineTileImageProvider(
      url: getTileUrl(coordinates, options),
      loader: _loader,
      abortTrigger: abortTrigger,
    );
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
    super.dispose();
  }
}

/// [ImageProvider] для [OfflineFirstTileProvider].
///
/// Сначала декодирует байты с диска (в том числе устаревшие), затем при
/// необходимости обновляет их в фоне. Если файл в кэше повреждён, пробует
/// скачать тайл заново.
class _OfflineTileImageProvider
    extends ImageProvider<_OfflineTileImageProvider> {
  const _OfflineTileImageProvider({
    required this.url,
    required this.loader,
    this.abortTrigger,
  });

  final String url;
  final OfflineTileLoader loader;
  final Future<void>? abortTrigger;

  @override
  Future<_OfflineTileImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture<_OfflineTileImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _OfflineTileImageProvider key,
    ImageDecoderCallback decode,
  ) {
    var loaded = false;
    abortTrigger?.then((_) {
      if (!loaded) {
        scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      }
    });
    return MultiFrameImageStreamCompleter(
      codec: _loadImage(key, decode)..then((_) => loaded = true),
      scale: 1,
      debugLabel: key.url,
    );
  }

  Future<Codec> _loadImage(
    _OfflineTileImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    final cached = await loader.readCached(url);
    if (cached != null) {
      try {
        final codec = await _decode(cached.bytes, decode);
        if (cached.stale) unawaited(loader.refreshTile(url));
        return codec;
      } catch (_) {
        // Повреждённый файл: пробуем перекачать его из сети.
        scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      }
    }
    try {
      final bytes = await loader.downloadTile(url, abortTrigger: abortTrigger);
      return await _decode(bytes, decode);
    } on http.RequestAbortedException {
      return _decode(TileProvider.transparentImage, decode);
    } catch (_) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  Future<Codec> _decode(Uint8List bytes, ImageDecoderCallback decode) async {
    final buffer = await ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _OfflineTileImageProvider && other.url == url);

  @override
  int get hashCode => url.hashCode;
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
  return OfflineFirstTileProvider(
    root: Directory('$rootPath/$sourceId'),
    headers: headers,
  );
}
