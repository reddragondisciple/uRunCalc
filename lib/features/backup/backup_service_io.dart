import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_strings.dart';
import 'backup_archive.dart';
import 'backup_service_base.dart';

/// Читает и восстанавливает пользовательские данные приложения.
///
/// В копию не попадают кэши: их можно скачать заново, а размер архива они
/// раздувают. Единственный источник правды — `SharedPreferences` и каталог
/// `tracks`.
class IoBackupService implements BackupService {
  IoBackupService({
    required this.preferences,
    required this.tracksRoot,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SharedPreferences preferences;
  final Directory tracksRoot;
  final DateTime Function() _clock;

  /// Ключи, которые не входят в резервную копию: кэши и API-ключи.
  ///
  /// Ключи погоды теперь лежат в защищённом хранилище, но у старых версий
  /// могли остаться в `SharedPreferences`. Архив не должен их содержать.
  static bool shouldBackupKey(String key) =>
      !key.startsWith('environment_cache_v4') &&
      key != 'map_cache_last_prune_v1' &&
      !key.endsWith('_api_key_v1');

  @override
  Future<Uint8List> createBackup() async {
    await preferences.reload();
    final values = <String, Object?>{};
    final keys = preferences.getKeys().where(shouldBackupKey).toList()..sort();
    for (final key in keys) {
      final value = _normalize(preferences.get(key));
      if (value != null) values[key] = value;
    }
    final tracks = await _readTracks();
    return BackupArchive.encode(
      preferences: values,
      tracks: tracks,
      createdAt: _clock(),
    );
  }

  @override
  Future<BackupRestoreResult> restore(Uint8List bytes) async {
    final bundle = BackupArchive.decode(bytes);

    var restoredTracks = 0;
    for (final track in bundle.tracks) {
      await _writeTrack(track);
      restoredTracks++;
    }

    // Сначала удаляем ключи, которых нет в копии: иначе после восстановления
    // остались бы мероприятия и настройки, которых в архиве не было.
    final incoming = bundle.preferences.keys.toSet();
    for (final key in preferences.getKeys().toList()) {
      if (!shouldBackupKey(key) || incoming.contains(key)) continue;
      await preferences.remove(key);
    }

    var restoredPreferences = 0;
    for (final entry in bundle.preferences.entries) {
      if (!shouldBackupKey(entry.key)) continue;
      if (await _writePreference(entry.key, entry.value)) {
        restoredPreferences++;
      }
    }

    await preferences.reload();
    return BackupRestoreResult(
      preferences: restoredPreferences,
      tracks: restoredTracks,
    );
  }

  Future<List<BackupTrackFile>> _readTracks() async {
    if (!await tracksRoot.exists()) return const [];
    final tracks = <BackupTrackFile>[];
    var total = 0;
    await for (final entity in tracksRoot.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final size = await entity.length();
      total += size;
      if (total > BackupArchive.maxUncompressedBytes) {
        throw const BackupException(AppStrings.backupTooLarge);
      }
      final relative = _relativePath(entity.path);
      if (relative == null) continue;
      final bytes = await entity.readAsBytes();
      if (total > BackupArchive.maxUncompressedBytes) {
        throw const BackupException(AppStrings.backupTooLarge);
      }
      tracks.add(BackupTrackFile(relativePath: relative, bytes: bytes));
    }
    tracks.sort((a, b) => a.relativePath.compareTo(b.relativePath));
    return tracks;
  }

  Future<void> _writeTrack(BackupTrackFile track) async {
    final relative = track.relativePath.split('/').join(Platform.pathSeparator);
    final rootPrefix = tracksRoot.path.endsWith(Platform.pathSeparator)
        ? tracksRoot.path
        : '${tracksRoot.path}${Platform.pathSeparator}';
    final target = File('$rootPrefix$relative');
    // Проверка уже есть в декодере, но дублируем перед записью на диск.
    if (!target.path.startsWith(rootPrefix)) {
      throw const BackupException(AppStrings.backupInvalid);
    }
    await target.parent.create(recursive: true);
    final temp = File('${target.path}.restore');
    await temp.writeAsBytes(track.bytes, flush: true);
    await temp.rename(target.path);
  }

  Future<bool> _writePreference(String key, Object? value) async {
    if (value is String) return preferences.setString(key, value);
    if (value is bool) return preferences.setBool(key, value);
    if (value is int) return preferences.setInt(key, value);
    if (value is double) return preferences.setDouble(key, value);
    if (value is List) {
      final strings = value.whereType<String>().toList(growable: false);
      if (strings.length != value.length) return false;
      return preferences.setStringList(key, strings);
    }
    debugPrint('uRunCalc: пропущено значение $key в резервной копии');
    return false;
  }

  Object? _normalize(Object? value) {
    if (value == null ||
        value is String ||
        value is bool ||
        value is int ||
        value is double) {
      return value;
    }
    if (value is List) {
      final strings = value.whereType<String>().toList(growable: false);
      return strings.length == value.length ? strings : null;
    }
    return null;
  }

  String? _relativePath(String path) {
    final rootPrefix = tracksRoot.path.endsWith(Platform.pathSeparator)
        ? tracksRoot.path
        : '${tracksRoot.path}${Platform.pathSeparator}';
    if (!path.startsWith(rootPrefix)) return null;
    return path
        .substring(rootPrefix.length)
        .split(Platform.pathSeparator)
        .join('/');
  }
}

/// Открывает сервис с реальными каталогами приложения.
Future<BackupService> openBackupService() async {
  final preferences = await SharedPreferences.getInstance();
  final support = await getApplicationSupportDirectory();
  return IoBackupService(
    preferences: preferences,
    tracksRoot: Directory('${support.path}${Platform.pathSeparator}tracks'),
  );
}
