import 'dart:typed_data';

/// Выбор и сохранение файла резервной копии.
abstract class BackupTransfer {
  bool get isSupported;

  /// Возвращает содержимое выбранного ZIP или `null`, если пользователь
  /// отменил выбор.
  Future<Uint8List?> pickBackup();

  /// Сохраняет архив. `false` — пользователь отменил сохранение.
  Future<bool> saveBackup(Uint8List bytes, {required String suggestedName});
}

/// Заглушка для платформ без файловой системы.
class UnsupportedBackupTransfer implements BackupTransfer {
  const UnsupportedBackupTransfer();

  @override
  bool get isSupported => false;

  @override
  Future<Uint8List?> pickBackup() async => null;

  @override
  Future<bool> saveBackup(
    Uint8List bytes, {
    required String suggestedName,
  }) async => false;
}
