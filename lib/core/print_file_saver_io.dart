import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Сохранение файла печати на мобильных и десктопных платформах.
Future<bool> savePrintFile(
  Uint8List bytes, {
  required String suggestedName,
  required String mimeType,
}) async {
  if (Platform.isAndroid || Platform.isIOS) {
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}$suggestedName',
    );
    await file.writeAsBytes(bytes, flush: true);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(file.path, mimeType: mimeType)],
        fileNameOverrides: <String>[suggestedName],
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }

  final location = await getSaveLocation(suggestedName: suggestedName);
  if (location == null) return false;
  await XFile.fromData(
    bytes,
    mimeType: mimeType,
    name: suggestedName,
  ).saveTo(location.path);
  return true;
}
