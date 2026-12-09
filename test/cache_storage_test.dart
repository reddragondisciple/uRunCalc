import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/cache/cache_storage_base.dart';
import 'package:ultra_run_calc/features/cache/cache_storage_io.dart';

Future<File> _write(Directory root, String relative, int bytes) async {
  final file = File(
    '${root.path}${Platform.pathSeparator}'
    '${relative.split('/').join(Platform.pathSeparator)}',
  );
  await file.parent.create(recursive: true);
  await file.writeAsBytes(List<int>.filled(bytes, 0));
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory mapRoot;
  late Directory environmentRoot;

  setUp(() async {
    mapRoot = await Directory.systemTemp.createTemp('uruncalc-map-cache-');
    environmentRoot = await Directory.systemTemp.createTemp(
      'uruncalc-environment-cache-',
    );
  });

  tearDown(() async {
    if (await mapRoot.exists()) await mapRoot.delete(recursive: true);
    if (await environmentRoot.exists()) {
      await environmentRoot.delete(recursive: true);
    }
  });

  test('formatCacheBytes uses Russian units and comma', () {
    expect(formatCacheBytes(0), '0 Б');
    expect(formatCacheBytes(512), '512 Б');
    expect(formatCacheBytes(1024), '1,0 КБ');
    expect(formatCacheBytes(512 * 1024), '512 КБ');
    expect(formatCacheBytes(3 * 1024 * 1024 + 512 * 1024), '3,5 МБ');
    expect(formatCacheBytes(2 * 1024 * 1024 * 1024), '2,0 ГБ');
  });

  test('usage counts tiles and environment files', () async {
    await _write(mapRoot, 'cyclosm/10/1/2.png', 100);
    await _write(mapRoot, 'cyclosm/10/3/4.png', 50);
    await _write(mapRoot, 'pinned_region.json', 20);
    await _write(environmentRoot, 'osm/abc.json', 30);
    await _write(environmentRoot, 'raster/def.json', 40);

    final storage = IoCacheStorage(
      mapRoot: mapRoot,
      environmentRoot: environmentRoot,
    );
    final usage = await storage.readUsage();

    expect(usage.mapBytes, 150);
    expect(usage.mapFiles, 2);
    expect(usage.environmentBytes, 70);
    expect(usage.environmentFiles, 2);
    expect(usage.totalBytes, 220);
    expect(usage.mapLimitBytes, CacheUsage.defaultMapLimitBytes);
  });

  test('missing directories read as empty', () async {
    final storage = IoCacheStorage(
      mapRoot: Directory('${mapRoot.path}${Platform.pathSeparator}none'),
      environmentRoot: Directory(
        '${environmentRoot.path}${Platform.pathSeparator}none',
      ),
    );

    final usage = await storage.readUsage();

    expect(usage.mapBytes, 0);
    expect(usage.environmentBytes, 0);
  });

  test('clearing map tiles keeps the pinned region manifest', () async {
    final first = await _write(mapRoot, 'cyclosm/10/1/2.png', 100);
    final second = await _write(mapRoot, 'cyclosm/10/3/4.png', 50);
    final manifest = await _write(mapRoot, 'pinned_region.json', 20);

    final storage = IoCacheStorage(
      mapRoot: mapRoot,
      environmentRoot: environmentRoot,
    );
    final freed = await storage.clearMapTiles();

    expect(freed, 150);
    expect(await first.exists(), isFalse);
    expect(await second.exists(), isFalse);
    expect(await manifest.exists(), isTrue);
    final usage = await storage.readUsage();
    expect(usage.mapBytes, 0);
    expect(usage.mapFiles, 0);
  });

  test('clearing the environment cache removes its files', () async {
    final osm = await _write(environmentRoot, 'osm/abc.json', 30);
    final raster = await _write(environmentRoot, 'raster/def.json', 40);

    final storage = IoCacheStorage(
      mapRoot: mapRoot,
      environmentRoot: environmentRoot,
    );
    final freed = await storage.clearEnvironment();

    expect(freed, 70);
    expect(await osm.exists(), isFalse);
    expect(await raster.exists(), isFalse);
    final usage = await storage.readUsage();
    expect(usage.environmentBytes, 0);
    expect(usage.environmentFiles, 0);
  });
}
