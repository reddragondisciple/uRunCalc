import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data_health.dart';

typedef JsonSnapshotBuilder = Map<String, dynamic> Function();

/// Хранит JSON-состояние в `SharedPreferences`.
///
/// Запись откладывается на [debounce], поэтому сериализация выполняется один
/// раз после серии изменений, а не на каждый `setState`. Все записи идут
/// последовательно: более новая не может завершиться раньше старой.
class PersistedJsonStore {
  PersistedJsonStore({
    required this.storageKey,
    this.legacyStorageKey,
    this.schemaVersion = 1,
    this.debounce = const Duration(milliseconds: 400),
  });

  final String storageKey;
  final String? legacyStorageKey;
  final int schemaVersion;
  final Duration debounce;

  Future<SharedPreferences>? _prefs;
  Timer? _timer;
  JsonSnapshotBuilder? _pending;
  Future<void> _writeQueue = Future<void>.value();
  bool _disposed = false;

  Future<SharedPreferences> get _prefsInstance =>
      _prefs ??= SharedPreferences.getInstance();

  /// Читает состояние. Повреждённые данные не роняют приложение: возвращается
  /// `null`, а исходная строка сохраняется под `<key>_corrupt`, чтобы её можно
  /// было восстановить вручную.
  Future<Map<String, dynamic>?> load() async {
    try {
      final prefs = await _prefsInstance;
      final data =
          await _decodeOrPreserve(prefs, storageKey) ??
          await _decodeOrPreserve(prefs, legacyStorageKey);
      if (data == null) return null;
      return _migrate(data);
    } catch (error) {
      debugPrint('uRunCalc: не удалось прочитать $storageKey: $error');
      return null;
    }
  }

  /// Планирует сохранение. Повторные вызовы в течение [debounce] заменяют
  /// предыдущий снимок, поэтому сериализация выполняется один раз.
  void schedule(JsonSnapshotBuilder build) {
    if (_disposed) return;
    _pending = build;
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(_flushPending()));
  }

  /// Записывает отложенные изменения немедленно — например, при сворачивании
  /// приложения.
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    await _flushPending();
    await _writeQueue;
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    if (_pending != null) unawaited(_flushPending());
    _disposed = true;
  }

  Future<void> _flushPending() async {
    final build = _pending;
    _pending = null;
    if (build == null) return;

    final String encoded;
    try {
      final payload = <String, dynamic>{'version': schemaVersion, ...build()};
      encoded = jsonEncode(payload);
    } catch (error) {
      debugPrint('uRunCalc: не удалось собрать состояние $storageKey: $error');
      return;
    }

    _writeQueue = _writeQueue
        .then((_) async {
          final prefs = await _prefsInstance;
          final saved = await prefs.setString(storageKey, encoded);
          if (!saved) {
            debugPrint('uRunCalc: не удалось сохранить $storageKey');
          }
        })
        .catchError((Object error) {
          debugPrint('uRunCalc: ошибка сохранения $storageKey: $error');
        });

    await _writeQueue;
  }

  Future<Map<String, dynamic>?> _decodeOrPreserve(
    SharedPreferences prefs,
    String? key,
  ) async {
    if (key == null || key.isEmpty) return null;
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      debugPrint('uRunCalc: неожиданный формат $key');
      await _preserveCorrupt(prefs, key, raw);
    } catch (error) {
      debugPrint('uRunCalc: повреждённые данные $key: $error');
      await _preserveCorrupt(prefs, key, raw);
    }
    return null;
  }

  /// Сохраняет исходную строку рядом с рабочим ключом. Одинаковые
  /// повреждённые данные не перезаписываются при каждом запуске.
  Future<void> _preserveCorrupt(
    SharedPreferences prefs,
    String key,
    String raw,
  ) async {
    // Больше двух мегабайт в prefs не кладём: это уже не «спасательная
    // копия», а риск раздуть хранилище.
    const maxChars = 2 * 1024 * 1024;
    if (raw.length > maxChars) {
      debugPrint('uRunCalc: повреждённые данные $key слишком велики');
      return;
    }
    final backupKey = '${key}_corrupt';
    try {
      if (prefs.getString(backupKey) == raw) return;
      final saved = await prefs.setString(backupKey, raw);
      if (!saved) return;
      await prefs.setString(
        '${key}_corrupt_at',
        DateTime.now().toUtc().toIso8601String(),
      );
      DataHealth.reportCorruptStore(key);
    } catch (error) {
      debugPrint('uRunCalc: не удалось сохранить копию $key: $error');
    }
  }

  /// Точка расширения для будущих миграций схемы. Сейчас старые записи
  /// (без поля `version`) читаются как есть.
  Map<String, dynamic> _migrate(Map<String, dynamic> data) {
    final version = data['version'];
    if (version is int && version >= schemaVersion) return data;
    return data;
  }
}
