import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// На web системное «Поделиться» при недоступности скачивает файл.
Future<bool> savePrintFile(
  Uint8List bytes, {
  required String suggestedName,
  required String mimeType,
}) async {
  final result = await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[
        XFile.fromData(bytes, mimeType: mimeType, name: suggestedName),
      ],
      fileNameOverrides: <String>[suggestedName],
      downloadFallbackEnabled: true,
    ),
  );
  return result.status != ShareResultStatus.dismissed;
}
