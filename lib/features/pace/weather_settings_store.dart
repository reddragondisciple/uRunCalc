/// Хранение ключа Visual Crossing и дневного счётчика записей.
///
/// Ключ лежит отдельно от состояния таблицы: он не попадает в экспорт и не
/// сериализуется вместе с настройками окружения. Счётчик нужен, чтобы
/// бесплатный тариф в 1000 записей в сутки не закончился неожиданно.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'weather_provider.dart';

/// Минимальный интерфейс защищённого хранилища ключей.
///
/// Отдельный интерфейс нужен, чтобы тесты не зависели от платформенного
/// плагина и могли проверить отказ хранилища.
abstract class SecureKeyStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Реализация на `flutter_secure_storage`.
///
/// Android — Keystore, iOS/macOS — Keychain, Windows — Credential Manager,
/// Linux — libsecret/gnome-keyring, web — зашифрованное хранилище браузера.
class FlutterSecureKeyStorage implements SecureKeyStorage {
  const FlutterSecureKeyStorage([this.storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage storage;

  @override
  Future<String?> read(String key) => storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => storage.delete(key: key);
}

/// Состояние дневной квоты Visual Crossing.
class WeatherQuota {
  const WeatherQuota({
    required this.used,
    required this.limit,
    required this.day,
  });

  final int used;
  final int limit;

  /// Начало суток (UTC), к которым относится счётчик.
  final DateTime day;

  int get remaining => math.max(0, limit - used);
  bool get exhausted => used >= limit;

  WeatherQuota copyWith({int? used, int? limit, DateTime? day}) {
    return WeatherQuota(
      used: used ?? this.used,
      limit: limit ?? this.limit,
      day: day ?? this.day,
    );
  }
}

/// Читает и сохраняет API-ключ погодного источника.
///
/// Ключ живёт в защищённом хранилище платформы. Значения из старых версий,
/// лежавшие в `SharedPreferences`, переносятся при первом чтении и удаляются
/// из открытого хранилища.
class WeatherApiKeyStore {
  WeatherApiKeyStore({
    this.storageKey = visualCrossingStorageKey,
    SecureKeyStorage? storage,
  }) : _storage = storage ?? const FlutterSecureKeyStorage();

  static const String visualCrossingStorageKey = 'visual_crossing_api_key_v1';
  static const String meteoblueStorageKey = 'meteoblue_api_key_v1';

  final String storageKey;
  final SecureKeyStorage _storage;

  Future<String?> read() async {
    try {
      final value = (await _storage.read(storageKey))?.trim();
      if (value != null && value.isNotEmpty) {
        // Подчищаем ключ, оставшийся от старой версии или неудачного переноса.
        await _removeLegacyKey();
        return value;
      }
    } catch (error) {
      debugPrint('uRunCalc: защищённое хранилище недоступно: $error');
    }
    return _readLegacyKey();
  }

  /// `false` — записать ключ не удалось, интерфейс должен сообщить об ошибке.
  Future<bool> save(String key) async {
    final value = key.trim();
    if (value.isEmpty) return clear();
    try {
      await _storage.write(storageKey, value);
      await _removeLegacyKey();
      return true;
    } catch (error) {
      debugPrint(
        'uRunCalc: не удалось сохранить ключ в защищённом хранилище: $error',
      );
      return false;
    }
  }

  /// `false` — ключ мог остаться в защищённом хранилище.
  Future<bool> clear() async {
    var ok = true;
    try {
      await _storage.delete(storageKey);
    } catch (error) {
      ok = false;
      debugPrint(
        'uRunCalc: не удалось удалить ключ из защищённого хранилища: $error',
      );
    }
    await _removeLegacyKey();
    return ok;
  }

  /// Переносит ключ старой версии. Если защищённое хранилище недоступно,
  /// возвращает значение, чтобы текущая сессия продолжила работать; ключ
  /// останется в `SharedPreferences` до следующей попытки.
  Future<String?> _readLegacyKey() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(storageKey)?.trim();
      if (legacy == null || legacy.isEmpty) return null;
      try {
        await _storage.write(storageKey, legacy);
        await prefs.remove(storageKey);
      } catch (error) {
        debugPrint(
          'uRunCalc: не удалось перенести ключ в защищённое хранилище: $error',
        );
      }
      return legacy;
    } catch (error) {
      debugPrint('uRunCalc: не удалось прочитать старый ключ: $error');
      return null;
    }
  }

  Future<void> _removeLegacyKey() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(storageKey)) {
        await prefs.remove(storageKey);
      }
    } catch (error) {
      debugPrint('uRunCalc: не удалось удалить старый ключ: $error');
    }
  }
}

/// Считает израсходованные записи Visual Crossing за текущие сутки.
///
/// Запись сериализуется общей очередью: провайдер и кнопка «Проверить ключ»
/// могут обновлять счётчик почти одновременно.
class WeatherQuotaStore implements WeatherQuotaSink {
  WeatherQuotaStore({this.limit = defaultLimit, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static const String storageKey = 'weather_quota_v1';
  static const int defaultLimit = 1000;
  static Future<void> _writeQueue = Future<void>.value();

  final int limit;
  final DateTime Function() _now;

  Future<WeatherQuota> read() async {
    await _writeQueue;
    try {
      final prefs = await SharedPreferences.getInstance();
      return _read(prefs);
    } catch (error) {
      debugPrint('uRunCalc: не удалось прочитать квоту погоды: $error');
      return _empty();
    }
  }

  @override
  Future<void> add(int records) async {
    if (records <= 0) return;
    _writeQueue = _writeQueue
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          final current = _read(prefs);
          final used = current.used + records;
          await prefs.setString(
            storageKey,
            jsonEncode({'day': _dayKey(current.day), 'used': used}),
          );
        })
        .catchError((Object error) {
          debugPrint('uRunCalc: не удалось сохранить квоту погоды: $error');
        });
    await _writeQueue;
  }

  WeatherQuota _read(SharedPreferences prefs) {
    final today = _today();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return _empty(today);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return _empty(today);
      final rawDay = decoded['day'];
      final day = rawDay is String
          ? DateTime.tryParse('${rawDay}T00:00:00Z')
          : null;
      final used = decoded['used'];
      if (day == null || used is! num || !used.isFinite || used < 0) {
        return _empty(today);
      }
      final normalized = _startOfDay(day);
      if (normalized != today) return _empty(today);
      return WeatherQuota(used: used.round(), limit: limit, day: today);
    } catch (error) {
      debugPrint('uRunCalc: повреждена квота погоды: $error');
      return _empty(today);
    }
  }

  WeatherQuota _empty([DateTime? day]) =>
      WeatherQuota(used: 0, limit: limit, day: day ?? _today());

  DateTime _today() => _startOfDay(_now().toUtc());

  static DateTime _startOfDay(DateTime time) {
    final utc = time.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day);
  }

  static String _dayKey(DateTime day) {
    final month = day.month.toString().padLeft(2, '0');
    final date = day.day.toString().padLeft(2, '0');
    return '${day.year}-$month-$date';
  }
}

/// Годовая квота кредитов meteoblue.
class MeteoblueQuota {
  const MeteoblueQuota({
    required this.used,
    required this.limit,
    required this.year,
  });

  final int used;
  final int limit;

  /// Год (UTC), к которому относится счётчик.
  final int year;

  int get remaining => math.max(0, limit - used);
}

/// Считает израсходованные кредиты meteoblue за текущий год.
///
/// Бесплатный тариф даёт 10 млн кредитов на год. Счётчик хранится отдельно от
/// ключа и таблицы, поэтому переживает перезапуск и не попадает в экспорт.
class MeteoblueQuotaStore implements WeatherQuotaSink {
  MeteoblueQuotaStore({this.limit = defaultLimit, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static const String storageKey = 'meteoblue_quota_v1';
  static const int defaultLimit = 10000000;
  static Future<void> _writeQueue = Future<void>.value();

  final int limit;
  final DateTime Function() _now;

  Future<MeteoblueQuota> read() async {
    await _writeQueue;
    try {
      final prefs = await SharedPreferences.getInstance();
      return _read(prefs);
    } catch (error) {
      debugPrint('uRunCalc: не удалось прочитать квоту meteoblue: $error');
      return _empty();
    }
  }

  @override
  Future<void> add(int credits) async {
    if (credits <= 0) return;
    _writeQueue = _writeQueue
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          final current = _read(prefs);
          await prefs.setString(
            storageKey,
            jsonEncode({'year': current.year, 'used': current.used + credits}),
          );
        })
        .catchError((Object error) {
          debugPrint('uRunCalc: не удалось сохранить квоту meteoblue: $error');
        });
    await _writeQueue;
  }

  MeteoblueQuota _read(SharedPreferences prefs) {
    final year = _now().toUtc().year;
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return _empty(year);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return _empty(year);
      final storedYear = decoded['year'];
      final used = decoded['used'];
      if (storedYear is! num ||
          !storedYear.isFinite ||
          used is! num ||
          !used.isFinite ||
          used < 0) {
        return _empty(year);
      }
      if (storedYear.round() != year) return _empty(year);
      return MeteoblueQuota(used: used.round(), limit: limit, year: year);
    } catch (error) {
      debugPrint('uRunCalc: повреждена квота meteoblue: $error');
      return _empty(year);
    }
  }

  MeteoblueQuota _empty([int? year]) =>
      MeteoblueQuota(used: 0, limit: limit, year: year ?? _now().toUtc().year);
}
