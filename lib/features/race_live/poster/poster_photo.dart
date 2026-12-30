/// Декодирование фотографии и расчёт среднего цвета каждого её края.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Максимальная сторона декодированного фото: больше не нужно даже для
/// скриншота на планшете, зато память остаётся под контролем.
const int posterPhotoMaxDimension = 2048;

/// Средние цвета четырёх краёв фотографии.
class PosterEdgeColors {
  const PosterEdgeColors({
    required this.top,
    required this.bottom,
    required this.left,
    required this.right,
  });

  final ui.Color top;
  final ui.Color bottom;
  final ui.Color left;
  final ui.Color right;

  static const PosterEdgeColors fallback = PosterEdgeColors(
    top: ui.Color(0xFF202020),
    bottom: ui.Color(0xFF202020),
    left: ui.Color(0xFF202020),
    right: ui.Color(0xFF202020),
  );
}

/// Готовое фото для холста.
class PosterPhotoData {
  const PosterPhotoData({required this.image, required this.edges});

  final ui.Image image;
  final PosterEdgeColors edges;

  void dispose() => image.dispose();
}

/// Фото не удалось декодировать.
class PosterPhotoDecodeException implements Exception {
  const PosterPhotoDecodeException();
}

/// Декодирует снимок с уменьшением до [posterPhotoMaxDimension] и считает
/// средние цвета краёв по уменьшенной копии.
Future<PosterPhotoData> decodePosterPhoto(
  Uint8List bytes, {
  int maxDimension = posterPhotoMaxDimension,
}) async {
  if (bytes.isEmpty) throw const PosterPhotoDecodeException();
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final sourceWidth = descriptor.width;
    final sourceHeight = descriptor.height;
    if (sourceWidth <= 0 || sourceHeight <= 0) {
      throw const PosterPhotoDecodeException();
    }
    // Задаём только одну сторону: кодек сам сохранит пропорции. Вторая
    // сторона в JPEG с EXIF-поворотом может относиться к другому измерению
    // и исказила бы снимок.
    int? targetWidth;
    int? targetHeight;
    final longSide = math.max(sourceWidth, sourceHeight);
    if (longSide > maxDimension) {
      if (sourceWidth >= sourceHeight) {
        targetWidth = maxDimension;
      } else {
        targetHeight = maxDimension;
      }
    }
    codec = await descriptor.instantiateCodec(
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final edges = await _edgeColors(image);
    return PosterPhotoData(image: image, edges: edges);
  } catch (error) {
    if (error is PosterPhotoDecodeException) rethrow;
    throw const PosterPhotoDecodeException();
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

Future<PosterEdgeColors> _edgeColors(ui.Image image) async {
  const sampleSide = 96;
  const strip = 6;
  ui.Image? small;
  try {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      const ui.Rect.fromLTWH(0, 0, sampleSide * 1.0, sampleSide * 1.0),
      ui.Paint()..filterQuality = ui.FilterQuality.low,
    );
    final picture = recorder.endRecording();
    small = await picture.toImage(sampleSide, sampleSide);
    picture.dispose();
    final data = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return PosterEdgeColors.fallback;

    ui.Color average(bool Function(int x, int y) include) {
      var red = 0.0;
      var green = 0.0;
      var blue = 0.0;
      var count = 0;
      for (var y = 0; y < sampleSide; y++) {
        for (var x = 0; x < sampleSide; x++) {
          if (!include(x, y)) continue;
          final offset = (y * sampleSide + x) * 4;
          final alpha = data.getUint8(offset + 3);
          if (alpha < 16) continue;
          final scale = 255 / alpha;
          red += data.getUint8(offset) * scale;
          green += data.getUint8(offset + 1) * scale;
          blue += data.getUint8(offset + 2) * scale;
          count++;
        }
      }
      if (count == 0) return PosterEdgeColors.fallback.top;
      return ui.Color.fromARGB(
        255,
        (red / count).round().clamp(0, 255),
        (green / count).round().clamp(0, 255),
        (blue / count).round().clamp(0, 255),
      );
    }

    return PosterEdgeColors(
      top: average((_, y) => y < strip),
      bottom: average((_, y) => y >= sampleSide - strip),
      left: average((x, _) => x < strip),
      right: average((x, _) => x >= sampleSide - strip),
    );
  } catch (_) {
    return PosterEdgeColors.fallback;
  } finally {
    small?.dispose();
  }
}
