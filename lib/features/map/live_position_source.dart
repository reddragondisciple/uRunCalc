/// Источник геолокации для карты.
///
/// Экран карты не знает про `geolocator`: он работает с [LivePositionSource],
/// поэтому в widget-тестах поток координат подменяется обычным `StreamController`.
library;

import 'package:flutter/foundation.dart';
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

/// Реализация на `geolocator` для мобильных платформ.
class GeolocatorPositionSource implements LivePositionSource {
  const GeolocatorPositionSource();

  /// Настройки потока.
  ///
  /// На Android интервал по умолчанию — 5 с, а `distanceFilter` только
  /// отсекает выдачу: приёмник всё равно работает на высокой точности.
  /// Поэтому интервал задан явно: 8 с при беге — это точка раз в ~24 м,
  /// чего хватает для окна темпа в 10 минут, но заметно меньше пробуждений
  /// чипа. На iOS выставлен профиль тренировки и запрет фоновых обновлений:
  /// экран карты сам останавливает поток при сворачивании.
  static LocationSettings get _settings {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 8,
        intervalDuration: const Duration(seconds: 8),
      );
    }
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
    try {
      final position = await Geolocator.getLastKnownPosition();
      return position == null ? null : _convert(position);
    } catch (error) {
      debugPrint('uRunCalc: нет последней позиции: $error');
      return null;
    }
  }

  @override
  Stream<LivePosition> get positions {
    if (!isSupported) return const Stream<LivePosition>.empty();
    return Geolocator.getPositionStream(
      locationSettings: _settings,
    ).map(_convert);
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
