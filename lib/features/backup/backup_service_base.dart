import 'dart:typed_data';

/// Итог восстановления резервной копии.
class BackupRestoreResult {
  const BackupRestoreResult({required this.preferences, required this.tracks});

  /// Сколько ключей настроек удалось записать.
  final int preferences;

  /// Сколько файлов треков записано.
  final int tracks;
}

/// Создание и восстановление резервной копии.
abstract class BackupService {
  Future<Uint8List> createBackup();

  Future<BackupRestoreResult> restore(Uint8List bytes);
}
