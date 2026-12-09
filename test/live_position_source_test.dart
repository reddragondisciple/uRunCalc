import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/map/live_position_source.dart';

void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test('unsupported platform reports no permission and no positions', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    const source = GeolocatorPositionSource();

    expect(source.isSupported, isFalse);
    expect(await source.ensurePermission(), LiveLocationPermission.unsupported);
    expect(await source.lastKnownPosition(), isNull);
    expect(await source.positions.toList(), isEmpty);
  });
}
