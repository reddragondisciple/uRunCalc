import 'backup_transfer_base.dart';

/// На web нет каталога приложения и файлового диалога для ZIP.
BackupTransfer createBackupTransfer() => const UnsupportedBackupTransfer();
