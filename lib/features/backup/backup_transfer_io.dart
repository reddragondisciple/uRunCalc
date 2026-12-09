import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_strings.dart';
import 'backup_archive.dart';
import 'backup_transfer_base.dart';

const XTypeGroup _zipGroup = XTypeGroup(
  label: 'ZIP',
  extensions: <String>['zip'],
  mimeTypes: <String>['application/zip'],
  uniformTypeIdentifiers: <String>['public.zip-archive'],
);

/// Нативные диалоги выбора и сохранения.
///
/// На Android и iOS системный диалог сохранения файла недоступен, поэтому
/// архив отдаётся через системное «Поделиться». На десктопе используется
/// обычный диалог сохранения.
class PlatformBackupTransfer implements BackupTransfer {
  const PlatformBackupTransfer();

  @override
  bool get isSupported => true;

  @override
  Future<Uint8List?> pickBackup() async {
    final file = await openFile(acceptedTypeGroups: const [_zipGroup]);
    if (file == null) return null;
    // Читаем файл в память, поэтому не даём выбрать гигантский архив.
    if (await file.length() > BackupArchive.maxUncompressedBytes) {
      throw const BackupException(AppStrings.backupTooLarge);
    }
    return file.readAsBytes();
  }

  @override
  Future<bool> saveBackup(
    Uint8List bytes, {
    required String suggestedName,
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      final directory = await getTemporaryDirectory();
      final file = File(
        '${directory.path}${Platform.pathSeparator}$suggestedName',
      );
      await file.writeAsBytes(bytes, flush: true);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'application/zip')],
          fileNameOverrides: <String>[suggestedName],
          title: AppStrings.backupShareTitle,
        ),
      );
      return result.status != ShareResultStatus.dismissed;
    }

    final location = await getSaveLocation(suggestedName: suggestedName);
    if (location == null) return false;
    await XFile.fromData(
      bytes,
      mimeType: 'application/zip',
      name: suggestedName,
    ).saveTo(location.path);
    return true;
  }
}

BackupTransfer createBackupTransfer() => const PlatformBackupTransfer();
