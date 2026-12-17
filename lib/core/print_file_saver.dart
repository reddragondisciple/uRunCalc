import 'dart:typed_data';

import 'print_file_saver_web.dart'
    if (dart.library.io) 'print_file_saver_io.dart'
    as impl;

/// Сохраняет готовый файл печати на устройство или отдаёт его в «Поделиться».
///
/// Возвращает `false`, если пользователь отменил выбор места или закрыл
/// системное окно без сохранения.
Future<bool> savePrintFile(
  Uint8List bytes, {
  required String suggestedName,
  required String mimeType,
}) {
  return impl.savePrintFile(
    bytes,
    suggestedName: suggestedName,
    mimeType: mimeType,
  );
}
