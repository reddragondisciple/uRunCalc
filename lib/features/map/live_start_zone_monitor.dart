/// Фоновая геозона старта.
///
/// Экран карты сам следит за выходом из стартовой зоны, пока открыт. Когда
/// приложение уходит в фон или экран блокируется, GPS-поток останавливается,
/// а системная геозона должна разбудить приложение и сохранить якорь старта.
/// Контракт отделён от платформенного канала, чтобы в тестах подменять
/// геозону обычной заглушкой.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import 'live_checkpoint.dart';

/// Контракт системной геозоны старта.
abstract class LiveStartZoneMonitor {
  /// Регистрирует зону вокруг [center] радиусом [radiusM].
  ///
  /// Событие выхода до [notBefore] игнорируется. [initiallyInside] задаёт
  /// стартовое состояние: был ли пользователь внутри зоны в момент включения.
  Future<void> start({
    required LatLng center,
    required double radiusM,
    required DateTime notBefore,
    required bool initiallyInside,
  });

  /// Снимает геозону и очищает незавершённые фоновые данные.
  Future<void> stop();

  /// Забирает якорь старта, сохранённый фоновым событием, и очищает его.
  Future<LiveStartAnchor?> takePendingAnchor();

  /// Просит у пользователя фоновый доступ к геолокации.
  ///
  /// Возвращает `true`, если доступ уже есть или запрос отправлен. На
  /// платформах без геозоны это no-op.
  Future<bool> requestBackgroundPermission();
}

/// Реализация через платформенный канал `uruncalc/live_start_zone`.
class PlatformLiveStartZoneMonitor implements LiveStartZoneMonitor {
  const PlatformLiveStartZoneMonitor();

  static const MethodChannel _channel = MethodChannel(
    'uruncalc/live_start_zone',
  );

  @override
  Future<void> start({
    required LatLng center,
    required double radiusM,
    required DateTime notBefore,
    required bool initiallyInside,
  }) async {
    try {
      await _channel.invokeMethod<void>('start', {
        'centerLat': center.latitude,
        'centerLon': center.longitude,
        'radiusM': radiusM,
        'notBeforeMs': notBefore.millisecondsSinceEpoch,
        'initiallyInside': initiallyInside,
      });
    } catch (error) {
      debugPrint('uRunCalc: геозона старта недоступна: $error');
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (error) {
      debugPrint('uRunCalc: не удалось снять геозону старта: $error');
    }
  }

  @override
  Future<LiveStartAnchor?> takePendingAnchor() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('takePendingAnchor');
      return LiveStartAnchor.tryFromJson(raw);
    } catch (error) {
      debugPrint('uRunCalc: нет якоря старта из фона: $error');
      return null;
    }
  }

  @override
  Future<bool> requestBackgroundPermission() async {
    try {
      final granted = await _channel.invokeMethod<bool>(
        'requestBackgroundPermission',
      );
      return granted ?? false;
    } catch (error) {
      debugPrint('uRunCalc: фоновый доступ к геолокации недоступен: $error');
      return false;
    }
  }
}
