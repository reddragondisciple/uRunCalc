import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Небольшая корона для отметки рекомендуемой модели.
///
/// Отдельная иконка, потому что в наборе Material Icons короны нет. Размер
/// задаётся снаружи, чтобы вписать её в подпись переключателя.
class CrownIcon extends StatelessWidget {
  const CrownIcon({
    super.key,
    this.size = 16,
    this.color = AppColors.secondary,
  });

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        size: Size.square(size),
        painter: _CrownPainter(color),
      ),
    );
  }
}

class _CrownPainter extends CustomPainter {
  const _CrownPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final crown = Path()
      ..moveTo(w * 0.14, h * 0.72)
      ..lineTo(w * 0.05, h * 0.28)
      ..lineTo(w * 0.31, h * 0.50)
      ..lineTo(w * 0.50, h * 0.13)
      ..lineTo(w * 0.69, h * 0.50)
      ..lineTo(w * 0.95, h * 0.28)
      ..lineTo(w * 0.86, h * 0.72)
      ..close();
    canvas.drawPath(crown, paint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.14, h * 0.78, w * 0.86, h * 0.91),
        Radius.circular(h * 0.06),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CrownPainter oldDelegate) =>
      oldDelegate.color != color;
}
