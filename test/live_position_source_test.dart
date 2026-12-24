import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultra_run_calc/features/map/live_position_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  test('Android читает последнюю точку из нативного GPS-канала', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const methods = MethodChannel('uruncalc/live_gps');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(methods, (call) async {
      expect(call.method, 'lastKnownPosition');
      return <String, Object?>{
        'lat': 55.75,
        'lon': 37.6,
        'timeMs': 1000,
        'accuracy': 5.5,
        'speed': 2.0,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(methods, null));
    const source = GeolocatorPositionSource();

    final position = await source.lastKnownPosition();

    expect(position, isNotNull);
    expect(position!.point.latitude, 55.75);
    expect(position.point.longitude, 37.6);
    expect(position.time.millisecondsSinceEpoch, 1000);
    expect(position.accuracyM, 5.5);
    expect(position.speedMps, 2.0);
  });

  test('Android получает измерения из нативного GPS-потока', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = EventChannel('uruncalc/live_gps_events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late MockStreamHandlerEventSink sink;
    messenger.setMockStreamHandler(
      channel,
      MockStreamHandler.inline(onListen: (_, events) => sink = events),
    );
    addTearDown(() => messenger.setMockStreamHandler(channel, null));
    const source = GeolocatorPositionSource();

    final next = source.positions.first;
    await Future<void>.delayed(Duration.zero);
    sink.success(<String, Object?>{
      'lat': 55.76,
      'lon': 37.62,
      'timeMs': 2000,
      'accuracy': 4.0,
    });

    final position = await next;
    expect(position.point.latitude, 55.76);
    expect(position.point.longitude, 37.62);
    expect(position.time.millisecondsSinceEpoch, 2000);
    expect(position.accuracyM, 4.0);
    expect(position.speedMps, isNull);
  });
}
