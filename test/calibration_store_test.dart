import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ultra_run_calc/features/pace/calibration.dart';
import 'package:ultra_run_calc/features/pace/calibration_store.dart';
import 'package:ultra_run_calc/features/pace/environment_data.dart';

Map<String, dynamic> _legacy(String id, String scenario) => {
  'id': id,
  'name': '$id.gpx',
  'scenario': scenario,
  'totalKm': 10,
  'movingKm': 10,
  'ascentM': 100,
  'flatPace': 320,
  'classified': 0,
  'classes': {
    if (scenario != 'city') 'dirt': {'m': 10000, 's': 3200},
    if (scenario == 'city') 'asphalt': {'m': 10000, 's': 3200},
  },
  'createdMs': DateTime.utc(2026, 1, 1).millisecondsSinceEpoch,
};

void main() {
  test('старые сводки v1 мигрируют в личные треки v2', () async {
    SharedPreferences.setMockInitialValues({
      CalibrationTrackStore.legacyTracksKeyV1: jsonEncode([
        _legacy('city', 'city'),
        _legacy('trail', 'dirt_dry'),
      ]),
    });
    final store = CalibrationTrackStore();
    final tracks = await store.load();
    expect(tracks, hasLength(2));
    expect(tracks[0].kind, CalibrationTrackKind.asphalt);
    expect(tracks[1].kind, CalibrationTrackKind.trail);
    // Старый запасной класс раздела не делал трек «неразобранным».
    expect(tracks[1].classifiedShare, 1);
    expect(tracks[1].hasAutoSurface, isTrue);

    final prefs = await SharedPreferences.getInstance();
    final saved =
        jsonDecode(prefs.getString(CalibrationTrackStore.tracksKey)!) as List;
    expect(saved, hasLength(2));
    expect((saved.first as Map)['kind'], 'asphalt');
    expect((saved.last as Map)['scenario'], isNull);
    expect(tracks[1].classes.keys, [SurfaceType.dirt]);
  });
}
