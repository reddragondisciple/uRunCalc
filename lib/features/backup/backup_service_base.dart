import 'dart:typed_data';

/// Итог восстановления резервной копии.
class BackupRestoreResult {
  const BackupRestoreResult({
    required this.preferences,
    required this.tracks,
    this.safetyCopyPath,
    this.safetyCopyFailed = false,
  });

  /// Сколько ключей настроек удалось записать.
  final int preferences;

  /// Сколько файлов треков записано.
  final int tracks;

  /// Путь к автоматической копии данных, которая была до восстановления.
  final String? safetyCopyPath;

  /// Страховочную копию создать не удалось, но данные уже восстановлены.
  final bool safetyCopyFailed;
}

/// Создание и восстановление резервной копии.
abstract class BackupService {
  Future<Uint8List> createBackup();

  Future<BackupRestoreResult> restore(Uint8List bytes);
}
