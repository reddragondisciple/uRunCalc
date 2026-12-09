import 'dart:typed_data';

import '../../core/app_strings.dart';
import 'backup_archive.dart';
import 'backup_service_base.dart';

class _UnsupportedBackupService implements BackupService {
  const _UnsupportedBackupService();

  @override
  Future<Uint8List> createBackup() async {
    throw const BackupException(AppStrings.backupUnsupported);
  }

  @override
  Future<BackupRestoreResult> restore(Uint8List bytes) async {
    throw const BackupException(AppStrings.backupUnsupported);
  }
}

/// На web резервных копий нет.
Future<BackupService> openBackupService() async =>
    const _UnsupportedBackupService();
