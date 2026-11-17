import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/features/map/map_basemap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CyclOSM идёт первой и является подложкой по умолчанию', () {
    expect(MapBasemap.values.first, MapBasemap.cyclOsm);
    expect(MapBasemap.byId(null), MapBasemap.cyclOsm);
    expect(MapBasemap.byId('unknown'), MapBasemap.cyclOsm);
    expect(MapBasemap.byId('cyclosm'), MapBasemap.cyclOsm);
  });

  test('набор подложек согласован', () {
    expect(MapBasemap.values.map((basemap) => basemap.id), [
      'cyclosm',
      'opentopomap',
      'osm',
      'none',
    ]);
    expect(MapBasemap.cyclOsm.subdomains, isNotEmpty);
    expect(MapBasemap.cyclOsm.urlTemplate, contains('{s}'));
    expect(MapBasemap.osmStandard.urlTemplate, isNot(contains('{s}')));
    expect(MapBasemap.none.hasTiles, isFalse);
    for (final basemap in MapBasemap.values.where((b) => b.hasTiles)) {
      expect(basemap.urlTemplate, contains('{z}/{x}/{y}'));
      expect(basemap.attribution, isNotEmpty);
    }
  });

  test('выбранная подложка сохраняется и восстанавливается', () async {
    SharedPreferences.setMockInitialValues({});
    final store = MapBasemapStore();

    expect(await store.load(), MapBasemap.cyclOsm);
    await store.save(MapBasemap.openTopoMap);
    expect((await store.load()).id, MapBasemap.openTopoMap.id);
  });
}
