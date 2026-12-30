/// Выбор фотографии из галереи устройства.
library;

import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// Тестовая подмена выбора фото.
typedef PosterPhotoPick = Future<Uint8List?> Function();

/// Фото не выбрано (пользователь отменил) — `null`; ошибки бросаются выше.
class GalleryPhotoPicker {
  GalleryPhotoPicker._();

  /// Предел на исходный файл после уменьшения плагином.
  static const int maxBytes = 50 * 1024 * 1024;

  static Future<Uint8List?> pick() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 4096,
      maxHeight: 4096,
      imageQuality: 95,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    if (await file.length() > maxBytes) {
      throw const GalleryPhotoTooLargeException();
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    return bytes;
  }
}

class GalleryPhotoTooLargeException implements Exception {
  const GalleryPhotoTooLargeException();
}
