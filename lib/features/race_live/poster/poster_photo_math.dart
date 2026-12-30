/// Геометрия кадрирования фотографии на холсте открытки.
library;

import 'dart:math' as math;
import 'dart:ui';

/// Максимальное увеличение фотографии в ручной рамке.
const double posterPhotoMaxZoom = 6;

/// Сдвиг и масштаб фотографии в режиме ручной рамки.
///
/// [zoom] — множитель к заполняющему масштабу (не меньше 1), [panX] и
/// [panY] — доля доступного хода от -1 до 1. Нормировка позволяет менять
/// размер экрана и формат кадра, не теряя выбранную область.
class PosterCropState {
  const PosterCropState({this.zoom = 1, this.panX = 0, this.panY = 0});

  final double zoom;
  final double panX;
  final double panY;

  static const PosterCropState identity = PosterCropState();

  PosterCropState copyWith({double? zoom, double? panX, double? panY}) {
    return PosterCropState(
      zoom: zoom ?? this.zoom,
      panX: panX ?? this.panX,
      panY: panY ?? this.panY,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PosterCropState &&
      other.zoom == zoom &&
      other.panX == panX &&
      other.panY == panY;

  @override
  int get hashCode => Object.hash(zoom, panX, panY);
}

/// Прямоугольник фотографии в режиме «как есть»: целиком и по центру.
Rect posterFitRect(Size canvas, Size image) {
  if (_isEmpty(canvas) || _isEmpty(image)) return Rect.zero;
  final scale = math.min(
    canvas.width / image.width,
    canvas.height / image.height,
  );
  final width = image.width * scale;
  final height = image.height * scale;
  return Rect.fromCenter(
    center: Offset(canvas.width / 2, canvas.height / 2),
    width: width,
    height: height,
  );
}

/// Прямоугольник фотографии в режиме заполнения или ручной рамки.
///
/// Фотография всегда покрывает холст целиком: пустых полей не возникает.
Rect posterCoverRect(
  Size canvas,
  Size image, [
  PosterCropState state = PosterCropState.identity,
]) {
  if (_isEmpty(canvas) || _isEmpty(image)) return Rect.zero;
  final coverScale = math.max(
    canvas.width / image.width,
    canvas.height / image.height,
  );
  final zoom = state.zoom.isFinite
      ? state.zoom.clamp(1.0, posterPhotoMaxZoom)
      : 1.0;
  final width = image.width * coverScale * zoom;
  final height = image.height * coverScale * zoom;
  final maxDx = math.max(0.0, (width - canvas.width) / 2);
  final maxDy = math.max(0.0, (height - canvas.height) / 2);
  final panX = state.panX.isFinite ? state.panX.clamp(-1.0, 1.0) : 0.0;
  final panY = state.panY.isFinite ? state.panY.clamp(-1.0, 1.0) : 0.0;
  final center = Offset(
    canvas.width / 2 + panX * maxDx,
    canvas.height / 2 + panY * maxDy,
  );
  return Rect.fromCenter(center: center, width: width, height: height);
}

/// Применяет жест масштабирования/перетаскивания к состоянию рамки.
///
/// [startRect] — прямоугольник фотографии до жеста, [startFocalPoint] и
/// [currentFocalPoint] — локальные точки жеста. Точка фотографии под
/// пальцем остаётся под ним, пока это позволяет заполнение кадра.
PosterCropState posterCropApplyGesture({
  required PosterCropState startState,
  required Rect startRect,
  required Size canvas,
  required Size image,
  required Offset startFocalPoint,
  required Offset currentFocalPoint,
  required double scaleFactor,
}) {
  if (_isEmpty(canvas) || _isEmpty(image) || startRect.isEmpty) {
    return startState;
  }
  final zoom = (startState.zoom * scaleFactor).clamp(1.0, posterPhotoMaxZoom);
  final baseRect = posterCoverRect(
    canvas,
    image,
    PosterCropState(zoom: zoom, panX: 0, panY: 0),
  );
  final u = (startFocalPoint.dx - startRect.left) / startRect.width;
  final v = (startFocalPoint.dy - startRect.top) / startRect.height;
  final centerX = currentFocalPoint.dx - (u - 0.5) * baseRect.width;
  final centerY = currentFocalPoint.dy - (v - 0.5) * baseRect.height;
  final maxDx = math.max(0.0, (baseRect.width - canvas.width) / 2);
  final maxDy = math.max(0.0, (baseRect.height - canvas.height) / 2);
  final dx = centerX - canvas.width / 2;
  final dy = centerY - canvas.height / 2;
  return PosterCropState(
    zoom: zoom,
    panX: maxDx <= 0 ? 0 : (dx / maxDx).clamp(-1.0, 1.0),
    panY: maxDy <= 0 ? 0 : (dy / maxDy).clamp(-1.0, 1.0),
  );
}

bool _isEmpty(Size size) =>
    !size.width.isFinite ||
    !size.height.isFinite ||
    size.width <= 0 ||
    size.height <= 0;
