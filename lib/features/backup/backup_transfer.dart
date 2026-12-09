/// Выбор и сохранение ZIP-файла резервной копии.
library;

import 'backup_transfer_base.dart';
import 'backup_transfer_stub.dart'
    if (dart.library.io) 'backup_transfer_io.dart'
    as impl;

export 'backup_transfer_base.dart';

BackupTransfer createBackupTransfer() => impl.createBackupTransfer();
