import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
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
      sourceId: 'osm',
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
      sourceId: 'cyclosm',
      south: tile.south,
      west: tile.west,
      north: tile.north,
      east: tile.east,
      savedAtMs: 123,
    );

    await manager.savePinnedRegion(region);
    final loaded = await manager.loadPinnedRegion();

    expect(loaded, isNotNull);
    expect(loaded!.sourceId, 'cyclosm');
    expect(loaded.south, closeTo(tile.south, 1e-12));
    expect(loaded.savedAtMs, 123);

    await manager.clearPinnedRegion();
    expect(await manager.loadPinnedRegion(), isNull);
  });

  test('prune удаляет незащищённые тайлы и оставляет район', () async {
    final manager = IoMapTileCacheManager(temp, maxBytes: 1);
    final protectedBounds = tileBounds(z: 10, x: 512, y: 512);
    await manager.savePinnedRegion(
      PinnedMapRegion(
        sourceId: 'osm',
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

    final protectedFile = await writeTile('osm/10/512/512.png');
    // Соседний тайл через один: запас 0,01° не должен его защищать.
    final otherTile = await writeTile('osm/10/514/512.png');
    final otherSource = await writeTile('cyclosm/10/512/512.png');

    await manager.prune();

    expect(protectedFile.existsSync(), isTrue);
    expect(otherTile.existsSync(), isFalse);
    expect(otherSource.existsSync(), isFalse);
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
}
