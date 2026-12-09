/// Доступ к резервной копии на текущей платформе.
///
/// На web файловой системы и каталога поддержки нет, поэтому фабрика
/// возвращает заглушку, а интерфейс объясняет ограничение.
library;

import 'backup_service_base.dart';
import 'backup_service_stub.dart'
    if (dart.library.io) 'backup_service_io.dart'
    as impl;

export 'backup_archive.dart'
    show BackupArchive, BackupBundle, BackupException, BackupTrackFile;
export 'backup_service_base.dart';

/// Открывает сервис для нативных платформ; на web — заглушку.
Future<BackupService> openBackupService() => impl.openBackupService();
