import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../core/app_strings.dart';

/// Один GPX/вспомогательный файл трека внутри архива.
class BackupTrackFile {
  const BackupTrackFile({required this.relativePath, required this.bytes});

  /// Путь относительно каталога `tracks`, всегда с `/`.
  final String relativePath;
  final Uint8List bytes;
}

/// Разобранное содержимое резервной копии.
class BackupBundle {
  const BackupBundle({
    required this.preferences,
    required this.tracks,
    required this.createdAt,
  });

  final Map<String, Object?> preferences;
  final List<BackupTrackFile> tracks;
  final DateTime? createdAt;
}

/// Ошибка формата или ограничений резервной копии.
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Формат ZIP-архива резервной копии.
///
/// Раскладка:
/// - `manifest.json` — формат, версия, дата;
/// - `preferences.json` — значения `SharedPreferences`;
/// - `tracks/...` — файлы каталога треков как есть.
class BackupArchive {
  BackupArchive._();

  static const String format = 'uruncalc-backup';
  static const int formatVersion = 1;
  static const String manifestEntry = 'manifest.json';
  static const String preferencesEntry = 'preferences.json';
  static const String tracksPrefix = 'tracks/';

  /// Ограничение на распакованный размер: защита от zip-бомб и от
  /// нехватки памяти на телефоне.
  static const int maxUncompressedBytes = 200 * 1024 * 1024;

  static Uint8List encode({
    required Map<String, Object?> preferences,
    required List<BackupTrackFile> tracks,
    required DateTime createdAt,
  }) {
    final archive = Archive();
    final manifest = <String, Object?>{
      'format': format,
      'formatVersion': formatVersion,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'preferences': preferences.length,
      'tracks': tracks.length,
    };
    archive.add(ArchiveFile.string(manifestEntry, jsonEncode(manifest)));
    archive.add(ArchiveFile.string(preferencesEntry, jsonEncode(preferences)));
    for (final track in tracks) {
      archive.add(
        ArchiveFile.bytes('$tracksPrefix${track.relativePath}', track.bytes),
      );
    }
    return ZipEncoder().encodeBytes(archive);
  }

  static BackupBundle decode(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } catch (_) {
      throw const BackupException(AppStrings.backupInvalid);
    }

    final manifestFile = _find(archive, manifestEntry);
    final preferencesFile = _find(archive, preferencesEntry);
    if (manifestFile == null || preferencesFile == null) {
      throw const BackupException(AppStrings.backupInvalid);
    }

    final Map<String, Object?> manifest;
    try {
      final decoded = jsonDecode(utf8.decode(manifestFile.content));
      if (decoded is! Map) {
        throw const FormatException('manifest is not an object');
      }
      manifest = decoded.cast<String, Object?>();
    } catch (_) {
      throw const BackupException(AppStrings.backupInvalid);
    }

    if (manifest['format'] != format) {
      throw const BackupException(AppStrings.backupInvalid);
    }
    final version = manifest['formatVersion'];
    if (version is! int) {
      throw const BackupException(AppStrings.backupInvalid);
    }
    if (version > formatVersion) {
      throw const BackupException(AppStrings.backupNewerVersion);
    }

    final Map<String, Object?> preferences;
    try {
      final decoded = jsonDecode(utf8.decode(preferencesFile.content));
      if (decoded is! Map) {
        throw const FormatException('preferences is not an object');
      }
      preferences = <String, Object?>{};
      for (final entry in decoded.entries) {
        final key = entry.key;
        if (key is! String || key.isEmpty) continue;
        preferences[key] = entry.value;
      }
    } catch (_) {
      throw const BackupException(AppStrings.backupInvalid);
    }

    final tracks = <BackupTrackFile>[];
    var total = 0;
    for (final file in archive.files) {
      if (!file.isFile || !file.name.startsWith(tracksPrefix)) continue;
      final relative = file.name.substring(tracksPrefix.length);
      _validateRelativePath(relative);
      total += file.size;
      if (total > maxUncompressedBytes) {
        throw const BackupException(AppStrings.backupTooLarge);
      }
      final content = file.content;
      if (content.length > maxUncompressedBytes ||
          total > maxUncompressedBytes) {
        throw const BackupException(AppStrings.backupTooLarge);
      }
      tracks.add(BackupTrackFile(relativePath: relative, bytes: content));
    }

    DateTime? createdAt;
    final created = manifest['createdAt'];
    if (created is String) createdAt = DateTime.tryParse(created);

    return BackupBundle(
      preferences: preferences,
      tracks: tracks,
      createdAt: createdAt,
    );
  }

  static ArchiveFile? _find(Archive archive, String name) {
    for (final file in archive.files) {
      if (file.name == name && file.isFile) return file;
    }
    return null;
  }

  /// Не даём архиву выйти за пределы каталога треков или подменить файл.
  static void _validateRelativePath(String path) {
    if (path.isEmpty ||
        path.startsWith('/') ||
        path.startsWith('\\') ||
        path.contains('\\') ||
        path.contains(':')) {
      throw const BackupException(AppStrings.backupInvalid);
    }
    final parts = path.split('/');
    if (parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw const BackupException(AppStrings.backupInvalid);
    }
  }
}
