import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ultra_run_calc/features/map/map_tile_cache_base.dart';
import 'package:ultra_run_calc/features/map/map_tile_cache_io.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('uruncalc_map_cache_test_');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('район пересекается только с нужными тайлами', () {
    const region = PinnedMapRegion(
      south: 1,
      west: 10,
      north: 2,
      east: 20,
      savedAtMs: 0,
    );

    expect(region.intersectsTile(z: 1, x: 1, y: 0), isTrue);
    expect(region.intersectsTile(z: 1, x: 0, y: 0), isFalse);
    expect(region.intersectsTile(z: 1, x: 1, y: 1), isFalse);
  });

  test('манифест защищённого района сохраняется и читается', () async {
    final manager = IoMapTileCacheManager(temp);
    final tile = tileBounds(z: 10, x: 512, y: 512);
    final region = PinnedMapRegion(
      south: tile.south,
      west: tile.west,
      north: tile.north,
      east: tile.east,
      savedAtMs: 123,
    );

    await manager.savePinnedRegion(region);
    final loaded = await manager.loadPinnedRegion();

    expect(region.toJson()['version'], 2);
    expect(region.toJson().containsKey('sourceId'), isFalse);
    expect(loaded, isNotNull);
    expect(loaded!.south, closeTo(tile.south, 1e-12));
    expect(loaded.savedAtMs, 123);

    await manager.clearPinnedRegion();
    expect(await manager.loadPinnedRegion(), isNull);
  });

  test('старый манифест с sourceId читается как район для всех подложек', () {
    final region = PinnedMapRegion.tryFromJson({
      'sourceId': 'osm',
      'south': 1.0,
      'west': 10.0,
      'north': 2.0,
      'east': 20.0,
      'savedAtMs': 7,
    });

    expect(region, isNotNull);
    expect(region!.south, 1.0);
    expect(region.savedAtMs, 7);
  });

  test('prune защищает район для всех подложек, включая новые тайлы', () async {
    final manager = IoMapTileCacheManager(temp, maxBytes: 1);
    final protectedBounds = tileBounds(z: 10, x: 512, y: 512);
    await manager.savePinnedRegion(
      PinnedMapRegion(
        south: protectedBounds.south - 0.01,
        west: protectedBounds.west - 0.01,
        north: protectedBounds.north + 0.01,
        east: protectedBounds.east + 0.01,
        savedAtMs: 1,
      ),
    );

    Future<File> writeTile(String path) async {
      final file = File('${temp.path}/$path');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(Uint8List.fromList(List.filled(32, 7)));
      return file;
    }

    // Тайлы записываются после сохранения района и разными подложками:
    // все они внутри района должны пережить очистку.
    final protectedOsm = await writeTile('osm/10/512/512.png');
    final protectedCyclosm = await writeTile('cyclosm/10/512/512.png');
    // Соседний тайл через один: запас 0,01° не должен его защищать.
    final otherTile = await writeTile('osm/10/514/512.png');
    final otherSourceOutside = await writeTile('cyclosm/10/514/512.png');

    await manager.prune();

    expect(protectedOsm.existsSync(), isTrue);
    expect(protectedCyclosm.existsSync(), isTrue);
    expect(otherTile.existsSync(), isFalse);
    expect(otherSourceOutside.existsSync(), isFalse);
  });

  test('FileMapCachingProvider пишет и читает тайл', () async {
    final provider = FileMapCachingProvider(Directory('${temp.path}/osm'));
    const url = 'https://tile.openstreetmap.org/5/10/20.png';
    final metadata = CachedMapTileMetadata(
      staleAt: DateTime.now().add(const Duration(days: 1)),
      lastModified: null,
      etag: null,
    );

    await provider.putTile(
      url: url,
      metadata: metadata,
      bytes: Uint8List.fromList([1, 2, 3, 4]),
    );

    final file = File('${temp.path}/osm/5/10/20.png');
    expect(file.existsSync(), isTrue);
    final cached = await provider.getTile(url);
    expect(cached, isNotNull);
    expect(cached!.bytes, [1, 2, 3, 4]);

    // Ответ 304 обновляет свежесть, но не стирает картинку.
    await provider.putTile(url: url, metadata: metadata);
    expect(file.existsSync(), isTrue);
    expect((await provider.getTile(url))!.bytes, [1, 2, 3, 4]);
  });

  test('countCachedTiles считает тайлы района по всем подложкам', () async {
    final manager = IoMapTileCacheManager(temp);
    final bounds = tileBounds(z: 10, x: 512, y: 512);
    final region = PinnedMapRegion(
      south: bounds.south - 0.01,
      west: bounds.west - 0.01,
      north: bounds.north + 0.01,
      east: bounds.east + 0.01,
      savedAtMs: 1,
    );
    for (final path in [
      'osm/10/512/512.png',
      'osm/10/514/512.png',
      'cyclosm/10/512/512.png',
      'opentopomap/10/512/512.png',
      'osm/10/512/512.png.part',
    ]) {
      final file = File('${temp.path}/$path');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(Uint8List.fromList([1, 2, 3]));
    }

    expect(await manager.countCachedTiles(region), 3);
  });

  test('prune удаляет незавершённые .part даже при небольшом кэше', () async {
    final manager = IoMapTileCacheManager(temp, maxBytes: 1024 * 1024);
    final part = File('${temp.path}/osm/5/10/20.png.part');
    await part.parent.create(recursive: true);
    await part.writeAsBytes(Uint8List.fromList([1, 2, 3]));

    await manager.prune();

    expect(part.existsSync(), isFalse);
  });

  group('OfflineTileLoader', () {
    const url = 'https://tile.openstreetmap.org/5/10/20.png';
    late FileMapCachingProvider cache;
    late File file;

    Future<void> writeTile(
      List<int> bytes, {
      Duration age = Duration.zero,
    }) async {
      await cache.putTile(
        url: url,
        metadata: CachedMapTileMetadata(
          staleAt: DateTime.now().add(const Duration(days: 1)),
          lastModified: null,
          etag: null,
        ),
        bytes: Uint8List.fromList(bytes),
      );
      if (age > Duration.zero) {
        await file.setLastModified(DateTime.now().subtract(age));
      }
    }

    OfflineTileLoader loaderFor(MockClient mock) {
      return OfflineTileLoader(
        cache: cache,
        client: mock,
        headers: const {'User-Agent': 'uRunCalc-test'},
        requestTimeout: const Duration(milliseconds: 100),
      );
    }

    setUp(() {
      cache = FileMapCachingProvider(Directory('${temp.path}/osm'));
      file = File('${temp.path}/osm/5/10/20.png');
    });

    test('свежий тайл читается с диска без сети', () async {
      await writeTile([1, 2, 3]);
      var requests = 0;
      final loader = loaderFor(
        MockClient((request) async {
          requests++;
          return http.Response('', 500);
        }),
      );

      final cached = await loader.readCached(url);

      expect(cached, isNotNull);
      expect(cached!.stale, isFalse);
      expect(cached.bytes, [1, 2, 3]);
      expect(requests, 0);
    });

    test('просроченный тайл читается с диска без сети', () async {
      await writeTile([1, 2, 3], age: const Duration(days: 30));
      final loader = loaderFor(
        MockClient((request) async {
          throw http.ClientException('нет сети', request.url);
        }),
      );

      final cached = await loader.readCached(url);

      expect(cached, isNotNull);
      expect(cached!.stale, isTrue);
      expect(cached.bytes, [1, 2, 3]);
    });

    test('refreshTile заменяет тайл по ответу 200', () async {
      await writeTile([1, 2, 3], age: const Duration(days: 30));
      String? ifModifiedSince;
      String? userAgent;
      final loader = loaderFor(
        MockClient((request) async {
          ifModifiedSince = request.headers['If-Modified-Since'];
          userAgent = request.headers['User-Agent'];
          return http.Response.bytes([4, 5, 6], 200);
        }),
      );

      await loader.refreshTile(url);

      expect(ifModifiedSince, isNotNull);
      expect(userAgent, 'uRunCalc-test');
      expect(await file.readAsBytes(), [4, 5, 6]);
      final cached = await loader.readCached(url);
      expect(cached!.stale, isFalse);
    });

    test('refreshTile обновляет отметку по ответу 304', () async {
      final old = DateTime.now().subtract(const Duration(days: 30));
      await writeTile([1, 2, 3], age: const Duration(days: 30));
      await file.setLastModified(old);
      final loader = loaderFor(
        MockClient((request) async => http.Response('', 304)),
      );

      await loader.refreshTile(url);

      expect(await file.readAsBytes(), [1, 2, 3]);
      expect((await file.lastModified()).isAfter(old), isTrue);
      expect((await loader.readCached(url))!.stale, isFalse);
    });

    test('refreshTile без сети оставляет старый тайл', () async {
      await writeTile([1, 2, 3], age: const Duration(days: 30));
      final loader = loaderFor(
        MockClient((request) async {
          throw http.ClientException('нет сети', request.url);
        }),
      );

      await loader.refreshTile(url);

      expect(await file.readAsBytes(), [1, 2, 3]);
      expect((await loader.readCached(url))!.stale, isTrue);
    });

    test('downloadTile скачивает и сохраняет отсутствующий тайл', () async {
      String? userAgent;
      final loader = loaderFor(
        MockClient((request) async {
          userAgent = request.headers['User-Agent'];
          return http.Response.bytes([7, 8, 9], 200);
        }),
      );

      final bytes = await loader.downloadTile(url);

      expect(bytes, [7, 8, 9]);
      expect(userAgent, 'uRunCalc-test');
      expect(await file.readAsBytes(), [7, 8, 9]);
    });

    test('downloadTile сообщает об ошибке сервера', () async {
      final loader = loaderFor(
        MockClient((request) async => http.Response('', 503)),
      );

      await expectLater(
        loader.downloadTile(url),
        throwsA(isA<NetworkImageLoadException>()),
      );
      expect(file.existsSync(), isFalse);
    });

    test('downloadTile не ждёт сеть бесконечно', () async {
      final never = Completer<http.Response>();
      final loader = OfflineTileLoader(
        cache: cache,
        client: MockClient((_) => never.future),
        headers: const {},
        requestTimeout: const Duration(milliseconds: 20),
      );

      await expectLater(
        loader.downloadTile(url),
        throwsA(isA<TimeoutException>()),
      );
      never.complete(http.Response('', 500));
    });
  });

  testWidgets(
    'OfflineFirstTileProvider показывает просроченный тайл без сети',
    (tester) async {
      final root = Directory('${temp.path}/osm');
      final file = File('${root.path}/5/10/20.png');
      await tester.runAsync(() async {
        await file.parent.create(recursive: true);
        await file.writeAsBytes(TileProvider.transparentImage);
        await file.setLastModified(
          DateTime.now().subtract(const Duration(days: 30)),
        );
      });
      final provider = OfflineFirstTileProvider(
        root: root,
        headers: const {},
        client: MockClient((request) async {
          throw http.ClientException('нет сети', request.url);
        }),
        requestTimeout: const Duration(milliseconds: 50),
      );
      addTearDown(provider.dispose);

      final info = await tester.runAsync(() async {
        final image = provider.getImage(
          const TileCoordinates(10, 20, 5),
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          ),
        );
        final completer = Completer<ImageInfo>();
        final stream = image.resolve(ImageConfiguration.empty);
        final listener = ImageStreamListener(
          (info, _) {
            if (!completer.isCompleted) completer.complete(info);
          },
          onError: (error, stackTrace) {
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          },
        );
        stream.addListener(listener);
        final loaded = await completer.future.timeout(
          const Duration(seconds: 5),
        );
        stream.removeListener(listener);
        PaintingBinding.instance.imageCache.evict(image);
        return loaded;
      });

      expect(info, isNotNull);
      expect(info!.image.width, 1);
      info.dispose();
    },
  );
}
