/// Фон-фотография с кадрированием и управлением рамкой.
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';

import 'poster_options.dart';
import 'poster_photo.dart';
import 'poster_photo_math.dart';

class PosterPhotoBackground extends StatefulWidget {
  const PosterPhotoBackground({
    super.key,
    required this.photo,
    required this.mode,
    required this.crop,
    required this.onCropChanged,
    this.interactive = true,
  });

  final PosterPhotoData photo;
  final PosterPhotoMode mode;
  final PosterCropState crop;
  final ValueChanged<PosterCropState> onCropChanged;
  final bool interactive;

  @override
  State<PosterPhotoBackground> createState() => _PosterPhotoBackgroundState();
}

class _PosterPhotoBackgroundState extends State<PosterPhotoBackground> {
  PosterCropState? _startState;
  Rect? _startRect;
  Offset? _startFocal;

  bool get _canCrop =>
      widget.interactive && widget.mode == PosterPhotoMode.frame;

  void _begin(Size canvas, Size image, Offset focal) {
    _startState = widget.crop;
    _startRect = posterCoverRect(canvas, image, widget.crop);
    _startFocal = focal;
  }

  void _update(
    Size canvas,
    Size image,
    Offset focal, {
    double scaleFactor = 1,
  }) {
    final startState = _startState;
    final startRect = _startRect;
    final startFocal = _startFocal;
    if (startState == null || startRect == null || startFocal == null) return;
    final next = posterCropApplyGesture(
      startState: startState,
      startRect: startRect,
      canvas: canvas,
      image: image,
      startFocalPoint: startFocal,
      currentFocalPoint: focal,
      scaleFactor: scaleFactor,
    );
    if (next != widget.crop) widget.onCropChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final canvas = constraints.biggest;
        final image = Size(
          widget.photo.image.width.toDouble(),
          widget.photo.image.height.toDouble(),
        );
        final paint = CustomPaint(
          painter: _PosterPhotoPainter(
            photo: widget.photo,
            mode: widget.mode,
            crop: widget.crop,
          ),
          child: const SizedBox.expand(),
        );
        if (!_canCrop) return paint;
        return Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent) return;
            _begin(canvas, image, event.localPosition);
            _update(
              canvas,
              image,
              event.localPosition,
              scaleFactor: math.exp(-event.scrollDelta.dy * 0.0015),
            );
          },
          child: GestureDetector(
            key: const ValueKey('poster-photo-crop-gestures'),
            behavior: HitTestBehavior.opaque,
            onScaleStart: (details) =>
                _begin(canvas, image, details.localFocalPoint),
            onScaleUpdate: (details) => _update(
              canvas,
              image,
              details.localFocalPoint,
              scaleFactor: details.scale,
            ),
            onScaleEnd: (_) {
              _startState = null;
              _startRect = null;
              _startFocal = null;
            },
            child: paint,
          ),
        );
      },
    );
  }
}

class _PosterPhotoPainter extends CustomPainter {
  const _PosterPhotoPainter({
    required this.photo,
    required this.mode,
    required this.crop,
  });

  final PosterPhotoData photo;
  final PosterPhotoMode mode;
  final PosterCropState crop;

  @override
  void paint(Canvas canvas, Size size) {
    final image = photo.image;
    final source = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final imageSize = source.size;
    final paint = Paint()..filterQuality = FilterQuality.high;
    if (mode == PosterPhotoMode.fit) {
      final rect = posterFitRect(size, imageSize);
      final edges = photo.edges;
      canvas.drawRect(
        Rect.fromLTRB(0, 0, size.width, rect.top),
        Paint()..color = edges.top,
      );
      canvas.drawRect(
        Rect.fromLTRB(0, rect.bottom, size.width, size.height),
        Paint()..color = edges.bottom,
      );
      canvas.drawRect(
        Rect.fromLTRB(0, rect.top, rect.left, rect.bottom),
        Paint()..color = edges.left,
      );
      canvas.drawRect(
        Rect.fromLTRB(rect.right, rect.top, size.width, rect.bottom),
        Paint()..color = edges.right,
      );
      if (!rect.isEmpty) canvas.drawImageRect(image, source, rect, paint);
      return;
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final rect = posterCoverRect(
      size,
      imageSize,
      mode == PosterPhotoMode.frame ? crop : PosterCropState.identity,
    );
    if (!rect.isEmpty) canvas.drawImageRect(image, source, rect, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PosterPhotoPainter oldDelegate) =>
      oldDelegate.photo != photo ||
      oldDelegate.mode != mode ||
      oldDelegate.crop != crop;
}
