/// Источник геолокации для карты.
///
/// Экран карты не знает про `geolocator`: он работает с [LivePositionSource],
/// поэтому в widget-тестах поток координат подменяется обычным `StreamController`.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'live_checkpoint.dart';

/// Результат проверки разрешений и службы геолокации.
enum LiveLocationPermission {
  granted,
  denied,
  deniedForever,
  servicesDisabled,
  unsupported,
}

/// Контракт источника координат.
abstract class LivePositionSource {
  /// Поддерживается ли геолокация на этой платформе. Сейчас — Android/iOS.
  bool get isSupported;

  /// Проверяет разрешение, при [request] = true запрашивает его у системы.
  /// Вызывать до подписки на [positions].
  Future<LiveLocationPermission> ensurePermission({bool request = true});

  /// Последняя известная точка: позволяет показать позицию до первого свежего
  /// измерения. Может быть `null`.
  Future<LivePosition?> lastKnownPosition();

  /// Поток свежих измерений, пока экран карты открыт.
  Stream<LivePosition> get positions;
}

/// Реализация для мобильных платформ.
///
/// На Android поток и последняя точка читаются через нативный канал
/// `uruncalc/live_gps` (`LocationManager`, GPS-провайдер): fused-провайдер
/// из `geolocator` при выключенном Wi-Fi запускает поиск сетей и повторяет
/// системный запрос о геолокации по Wi-Fi после каждого отказа. На iOS
/// используется `geolocator` с профилем тренировки и без фоновых обновлений.
class GeolocatorPositionSource implements LivePositionSource {
  const GeolocatorPositionSource();

  static const MethodChannel _androidMethods = MethodChannel(
    'uruncalc/live_gps',
  );
  static const EventChannel _androidEvents = EventChannel(
    'uruncalc/live_gps_events',
  );
  static Stream<LivePosition>? _androidStream;

  /// Настройки потока iOS.
  ///
  /// На Android интервал и фильтр заданы в нативном канале: 8 с и 8 м.
  /// На iOS выставлен профиль тренировки и запрет фоновых обновлений:
  /// экран карты сам останавливает поток при сворачивании.
  static LocationSettings get _settings {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 8,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: false,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 8,
    );
  }

  @override
  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<LiveLocationPermission> ensurePermission({bool request = true}) async {
    if (!isSupported) return LiveLocationPermission.unsupported;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LiveLocationPermission.servicesDisabled;
      }
      var permission = await Geolocator.checkPermission();
      if (request && permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      return switch (permission) {
        LocationPermission.always ||
        LocationPermission.whileInUse => LiveLocationPermission.granted,
        LocationPermission.deniedForever =>
          LiveLocationPermission.deniedForever,
        LocationPermission.denied ||
        LocationPermission.unableToDetermine => LiveLocationPermission.denied,
      };
    } catch (error) {
      debugPrint('uRunCalc: ошибка разрешения геолокации: $error');
      return LiveLocationPermission.denied;
    }
  }

  @override
  Future<LivePosition?> lastKnownPosition() async {
    if (!isSupported) return null;
    if (defaultTargetPlatform == TargetPlatform.android) {
      return _androidLastKnownPosition();
    }
    try {
      final position = await Geolocator.getLastKnownPosition();
      return position == null ? null : _convert(position);
    } catch (error) {
      debugPrint('uRunCalc: нет последней позиции: $error');
      return null;
    }
  }

  Future<LivePosition?> _androidLastKnownPosition() async {
    try {
      final raw = await _androidMethods.invokeMethod<Object?>(
        'lastKnownPosition',
      );
      return _decodePlatformPosition(raw);
    } catch (error) {
      debugPrint('uRunCalc: нет последней позиции Android: $error');
      return null;
    }
  }

  @override
  Stream<LivePosition> get positions {
    if (!isSupported) return const Stream<LivePosition>.empty();
    if (defaultTargetPlatform == TargetPlatform.android) {
      return _androidStream ??= _androidEvents.receiveBroadcastStream().map(
        _requirePlatform,
      );
    }
    return Geolocator.getPositionStream(locationSettings: _settings)
        .map(_convert);
  }

  LivePosition _requirePlatform(Object? raw) {
    final position = _decodePlatformPosition(raw);
    if (position == null) {
      throw const FormatException('Некорректное измерение GPS');
    }
    return position;
  }

  LivePosition _convert(Position position) {
    return LivePosition(
      point: LatLng(position.latitude, position.longitude),
      time: position.timestamp.toLocal(),
      accuracyM: position.accuracy,
      speedMps: position.speed,
    );
  }
}

LivePosition? _decodePlatformPosition(Object? raw) {
  if (raw is! Map) return null;
  final lat = raw['lat'];
  final lon = raw['lon'];
  final timeMs = raw['timeMs'];
  if (lat is! num || lon is! num || timeMs is! num) return null;
  if (!lat.isFinite || !lon.isFinite || !timeMs.isFinite) return null;
  if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null;
  final accuracy = raw['accuracy'];
  final speed = raw['speed'];
  return LivePosition(
    point: LatLng(lat.toDouble(), lon.toDouble()),
    time: DateTime.fromMillisecondsSinceEpoch(timeMs.toInt()),
    accuracyM: accuracy is num && accuracy.isFinite
        ? accuracy.toDouble()
        : null,
    speedMps: speed is num && speed.isFinite ? speed.toDouble() : null,
  );
}
